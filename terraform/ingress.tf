# Ingress controller: Traefik. A tananyagban szereplő helm parancsot írtam át
# Terraformra.

resource "helm_release" "traefik" {
  name             = "traefik"
  repository       = "https://traefik.github.io/charts"
  chart            = "traefik"
  version          = "41.2.0"
  namespace        = "ingress-controller"
  create_namespace = true

  values = [yamlencode({
    service = {
      annotations = {
        # Az Azure Load Balancer ezen az útvonalon nézi, él-e a Traefik.
        "service.beta.kubernetes.io/azure-load-balancer-health-probe-request-path" = "/healthz"
      }
    }
    ports = {
      web = {
        http = {
          # Minden HTTP kérést HTTPS-re irányítok.
          redirections = {
            entryPoint = {
              to        = "websecure"
              scheme    = "https"
              permanent = true
            }
          }
        }
      }
    }
    providers = {
      # Az Ingress státuszába a LoadBalancer IP-je kerül, ebből dolgozik az ExternalDNS.
      kubernetesIngress = { publishedService = { enabled = true } }
    }
  })]

  depends_on = [time_sleep.rbac_propagation]
}
