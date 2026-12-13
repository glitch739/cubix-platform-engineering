# ExternalDNS: managed identity, workload identity federation, jogosultság
# és maga a telepítés. Az Ingress hostjából ez hozza létre a DNS-rekordot.

locals {
  external_dns_namespace       = "external-dns"
  external_dns_service_account = "external-dns"
}

resource "azurerm_user_assigned_identity" "external_dns" {
  name                = "${local.resource_basename}-externaldns"
  resource_group_name = azurerm_resource_group.aks.name
  location            = azurerm_resource_group.aks.location
  tags                = local.tags
}

# Az external-dns ServiceAccount titok nélkül, a klaszter OIDC tokenjével
# jelentkezik be ezzel az identitással.
resource "azurerm_federated_identity_credential" "external_dns" {
  name                      = "external-dns"
  user_assigned_identity_id = azurerm_user_assigned_identity.external_dns.id
  issuer                    = azurerm_kubernetes_cluster.aks.oidc_issuer_url
  subject                   = "system:serviceaccount:${local.external_dns_namespace}:${local.external_dns_service_account}"
  audience                  = ["api://AzureADTokenExchange"]
}

# Írási jogot csak a környezet saját gyermekzónájára adok, máshoz nem nyúlhat.
resource "azurerm_role_assignment" "external_dns_zone_contributor" {
  scope                = azurerm_dns_zone.env.id
  role_definition_name = "DNS Zone Contributor"
  principal_id         = azurerm_user_assigned_identity.external_dns.principal_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_role_assignment" "external_dns_rg_reader" {
  scope                = azurerm_resource_group.dns.id
  role_definition_name = "Reader"
  principal_id         = azurerm_user_assigned_identity.external_dns.principal_id
  principal_type       = "ServicePrincipal"
}

# Maga az ExternalDNS Argo CD Applicationként (platform projekt). Minden érték
# közvetlenül a Terraform-erőforrásokból jön, mint a 4. héten.
module "app_external_dns" {
  source = "./modules/argocd-app"

  name             = "external-dns"
  argocd_namespace = local.argocd_namespace
  project          = local.argocd_project_platform
  namespace        = local.external_dns_namespace
  repo_url         = "https://kubernetes-sigs.github.io/external-dns/"
  chart            = "external-dns"
  target_revision  = "1.24.0"

  values = {
    provider = { name = "azure" }
    serviceAccount = {
      name        = local.external_dns_service_account
      labels      = { "azure.workload.identity/use" = "true" }
      annotations = { "azure.workload.identity/client-id" = azurerm_user_assigned_identity.external_dns.client_id }
    }
    podLabels = { "azure.workload.identity/use" = "true" }
    secretConfiguration = {
      enabled   = true
      mountPath = "/etc/kubernetes"
      data = {
        "azure.json" = jsonencode({
          tenantId                     = data.azurerm_client_config.current.tenant_id
          subscriptionId               = data.azurerm_client_config.current.subscription_id
          resourceGroup                = azurerm_resource_group.dns.name
          useWorkloadIdentityExtension = true
        })
      }
    }
    sources       = ["ingress"]
    domainFilters = [azurerm_dns_zone.env.name]
    txtOwnerId    = local.resource_basename
    policy        = "sync"
  }

  depends_on = [
    helm_release.argocd,
    helm_release.argocd_projects,
    azurerm_federated_identity_credential.external_dns,
    azurerm_role_assignment.external_dns_zone_contributor,
    azurerm_role_assignment.external_dns_rg_reader,
    azurerm_dns_ns_record.delegation,
  ]
}
