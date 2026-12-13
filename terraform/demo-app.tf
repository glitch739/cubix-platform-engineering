# colors-demo-app: ezzel ellenőrzöm, hogy a teljes lánc működik
# (Ingress -> ExternalDNS -> DNS-rekord -> Traefik -> cert-manager -> pod).
# Ez az egyetlen app a product projektben.

variable "demo_app_enabled" {
  description = "Települjön-e a colors-demo-app."
  type        = bool
  default     = true
}

module "app_colors" {
  source = "./modules/argocd-app"
  count  = var.demo_app_enabled ? 1 : 0

  name             = "colors"
  argocd_namespace = local.argocd_namespace
  project          = local.argocd_project_product
  namespace        = "colors"
  repo_url         = "oci://docker.io/ecklm/colors-demo-app"
  target_revision  = "1.1.0"

  values = {
    ingress = {
      host        = "colors.${azurerm_dns_zone.env.name}"
      annotations = { "cert-manager.io/cluster-issuer" = "letsencrypt" }
    }
  }

  # Lebontáskor az ExternalDNS-nek idő kell, hogy törölje a DNS-rekordot. Mivel
  # az app a platform appoktól függ, azok csak ez után a várakozás után törlődnek.
  destroy_wait = "90s"

  depends_on = [
    helm_release.argocd,
    helm_release.argocd_projects,
    module.app_traefik,
    module.app_external_dns,
    module.app_cluster_issuer,
  ]
}
