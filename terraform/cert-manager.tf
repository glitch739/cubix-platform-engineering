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

resource "helm_release" "cert_manager" {
  name             = "cert-manager"
  repository       = "https://charts.jetstack.io"
  chart            = "cert-manager"
  version          = "v1.21.3"
  namespace        = "cert-manager"
  create_namespace = true

  values = [yamlencode({
    crds = { enabled = true }
  })]

  depends_on = [time_sleep.rbac_propagation]
}

# A ClusterIssuer sima Kubernetes-erőforrás, nem chart. A tananyagban mutatott
# trükkel a bedag/raw charton keresztül telepítem, így nem kell külön
# kubernetes provider.
resource "helm_release" "cluster_issuer" {
  name       = "cluster-issuer"
  repository = "https://bedag.github.io/helm-charts"
  chart      = "raw"
  version    = "2.0.2"
  namespace  = "cert-manager"

  values = [yamlencode({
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
  })]

  # A ClusterIssuer CRD-jét a cert-manager hozza.
  depends_on = [helm_release.cert_manager]
}
