# Kimenetek: ezek kerülnek a pipeline összefoglalójába és az átadó üzenetbe.

output "aks_resource_group" {
  value = azurerm_resource_group.aks.name
}

output "aks_name" {
  value = azurerm_kubernetes_cluster.aks.name
}

output "aks_oidc_issuer_url" {
  value = azurerm_kubernetes_cluster.aks.oidc_issuer_url
}

output "platform_admins_group" {
  value = azuread_group.platform_admins.display_name
}

output "dns_resource_group" {
  value = azurerm_resource_group.dns.name
}

output "dns_zone_name" {
  value = azurerm_dns_zone.env.name
}

output "dns_zone_name_servers" {
  value = azurerm_dns_zone.env.name_servers
}

output "external_dns_identity_name" {
  value = azurerm_user_assigned_identity.external_dns.name
}

output "external_dns_client_id" {
  value = azurerm_user_assigned_identity.external_dns.client_id
}

output "argocd_url" {
  value = "https://${local.argocd_hostname}"
}

output "argocd_entra_app_client_id" {
  value = azuread_application.argocd.client_id
}

# Ha a demo app ki van kapcsolva, nincs mit ellenőrizni.
output "app_url" {
  value = var.demo_app_enabled ? "https://colors.${azurerm_dns_zone.env.name}" : null
}
