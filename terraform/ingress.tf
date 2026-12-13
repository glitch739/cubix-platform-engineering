# Ingress controller: Traefik, Argo CD Applicationként (platform projekt).
# A values ugyanaz, mint a 4. héten, csak most az Argo CD telepíti.

module "app_traefik" {
  source = "./modules/argocd-app"

  name             = "traefik"
  argocd_namespace = local.argocd_namespace
  project          = local.argocd_project_platform
  namespace        = "ingress-controller"
  repo_url         = "https://traefik.github.io/charts"
  chart            = "traefik"
  target_revision  = "41.2.0"

  values = {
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
  }

  # A Traefik CRD-i túl nagyok a kliensoldali applyhoz (annotáció méretkorlát).
  sync_options = ["ServerSideApply=true"]

  depends_on = [helm_release.argocd, helm_release.argocd_projects]
}
