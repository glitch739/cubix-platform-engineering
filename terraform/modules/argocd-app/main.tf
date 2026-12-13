# Egy Argo CD Application, a bedag/raw charttal telepítve.
#
# Minden komponensnél ugyanaz a minta kell (projekt, AutoSync, finalizer,
# retry), ezért egy helyre tettem. A hívó csak azt adja meg, ami appról appra
# különbözik: a forrást, a célnamespace-t, a values-t és a sync opciókat.

terraform {
  required_providers {
    helm = { source = "hashicorp/helm" }
    time = { source = "hashicorp/time" }
  }
}

variable "name" {
  description = "Az Application neve."
  type        = string
}

variable "argocd_namespace" {
  description = "Az Argo CD namespace-e, ide kerül az Application leíró."
  type        = string
}

variable "project" {
  description = "Az Argo CD projekt (platform vagy product)."
  type        = string
}

variable "namespace" {
  description = "A célnamespace a klaszterben."
  type        = string
}

variable "repo_url" {
  description = "A chart forrása (Helm repó vagy oci:// cím)."
  type        = string
}

variable "chart" {
  description = "A chart neve Helm repó esetén. OCI forrásnál null, ott a chart a cím végén van."
  type        = string
  default     = null
}

variable "target_revision" {
  description = "A chart verziója."
  type        = string
}

variable "values" {
  description = "A chart values-a (valuesObject)."
  type        = any
  default     = {}
}

variable "sync_options" {
  description = "További sync opciók a CreateNamespace=true mellé."
  type        = list(string)
  default     = []
}

variable "ignore_differences" {
  description = "Mezők, amelyeket a klaszterben más ír át, és nem számítanak eltérésnek."
  type        = any
  default     = []
}

variable "destroy_wait" {
  description = "Lebontáskor ennyit várok az Application törlése után, hogy az Argo CD letakarítsa az erőforrásait."
  type        = string
  default     = "30s"
}

# Lebontáskor először a helm_release (vele az Application) törlődik, utána ez
# a várakozás, és csak ezután jöhet bármi, amitől az app függ (a többi app,
# a projektek, maga az Argo CD). Létrehozáskor nem lassít.
resource "time_sleep" "cleanup" {
  destroy_duration = var.destroy_wait
}

resource "helm_release" "this" {
  name       = "app-${var.name}"
  repository = "https://bedag.github.io/helm-charts"
  chart      = "raw"
  version    = "2.0.2"
  namespace  = var.argocd_namespace

  values = [yamlencode({
    resources = [{
      apiVersion = "argoproj.io/v1alpha1"
      kind       = "Application"
      metadata = {
        name      = var.name
        namespace = var.argocd_namespace
        # Az Application törlésekor az Argo CD a telepített erőforrásokat is
        # törli. Enélkül a Traefik, a DNS-rekordok stb. ott maradnának.
        finalizers = ["resources-finalizer.argocd.argoproj.io"]
      }
      spec = {
        project = var.project
        destination = {
          server    = "https://kubernetes.default.svc"
          namespace = var.namespace
        }
        source = merge(
          {
            repoURL        = var.repo_url
            targetRevision = var.target_revision
            helm           = { valuesObject = var.values }
          },
          var.chart == null ? { path = "." } : { chart = var.chart },
        )
        ignoreDifferences = var.ignore_differences
        syncPolicy = {
          automated   = { enabled = true, prune = true, selfHeal = true }
          syncOptions = concat(["CreateNamespace=true"], var.sync_options)
          # Ha egy app egy másiknak a CRD-jére vár (pl. a ClusterIssuer a
          # cert-managerére), az első sync elhasalhat. Így magától újrapróbálja.
          retry = {
            limit   = 10
            backoff = { duration = "15s", factor = 2, maxDuration = "5m" }
          }
        }
      }
    }]
  })]

  depends_on = [time_sleep.cleanup]
}
