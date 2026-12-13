# cert-manager és a Let's Encrypt ClusterIssuer.

variable "acme_email" {
  description = "A Let's Encrypt értesítési címe."
  type        = string
  default     = "szilagyi.gabor739@gmail.com"
}

variable "acme_server" {
  description = "Az ACME végpont. Teszteléshez átállítható a staging végpontra."
  type        = string
  default     = "https://acme-v02.api.letsencrypt.org/directory"
}

# cert-manager Argo CD Applicationként (platform projekt).
module "app_cert_manager" {
  source = "./modules/argocd-app"

  name             = "cert-manager"
  argocd_namespace = local.argocd_namespace
  project          = local.argocd_project_platform
  namespace        = "cert-manager"
  repo_url         = "https://charts.jetstack.io"
  chart            = "cert-manager"
  target_revision  = "v1.21.3"

  values = {
    crds = { enabled = true }
    # A chart a leader election Role-jait alapból a kube-system-be teszi, a
    # platform projekt viszont oda nem telepíthet. A saját namespace-ében is
    # ugyanúgy működik, így a kube-system-hez nem kell jogot adnom.
    global = { leaderElection = { namespace = "cert-manager" } }
  }

  sync_options = ["ServerSideApply=true", "RespectIgnoreDifferences=true"]

  # A webhookok namespaceSelectorát az AKS utólag kiegészíti (admissions
  # enforcer). Ez nem valódi eltérés, nélküle az app folyamatosan OutOfSync
  # lenne, a selfHeal pedig folyton visszaírná.
  ignore_differences = [
    {
      group        = "admissionregistration.k8s.io"
      kind         = "ValidatingWebhookConfiguration"
      name         = "cert-manager-webhook"
      jsonPointers = ["/webhooks/0/namespaceSelector/matchExpressions"]
    },
    {
      group        = "admissionregistration.k8s.io"
      kind         = "MutatingWebhookConfiguration"
      name         = "cert-manager-webhook"
      jsonPointers = ["/webhooks/0/namespaceSelector"]
    },
  ]

  depends_on = [helm_release.argocd, helm_release.argocd_projects]
}

# A ClusterIssuer sima Kubernetes-erőforrás, nem chart, ezért a bedag/raw
# chart viszi be, most már az Argo CD-n keresztül. A CRD-jét a cert-manager
# hozza: amíg az nincs kész, a sync hibát ad, és az Argo CD újrapróbálja.
module "app_cluster_issuer" {
  source = "./modules/argocd-app"

  name             = "cluster-issuer"
  argocd_namespace = local.argocd_namespace
  project          = local.argocd_project_platform
  namespace        = "cert-manager"
  repo_url         = "https://bedag.github.io/helm-charts"
  chart            = "raw"
  target_revision  = "2.0.2"

  values = {
    resources = [{
      apiVersion = "cert-manager.io/v1"
      kind       = "ClusterIssuer"
      metadata   = { name = "letsencrypt" }
      spec = {
        acme = {
          email               = var.acme_email
          server              = var.acme_server
          privateKeySecretRef = { name = "letsencrypt-account-key" }
          solvers = [{
            http01 = { ingress = { ingressClassName = "traefik" } }
          }]
        }
      }
    }]
  }

  sync_options = ["SkipDryRunOnMissingResource=true"]

  depends_on = [
    helm_release.argocd,
    helm_release.argocd_projects,
    module.app_cert_manager,
  ]
}
