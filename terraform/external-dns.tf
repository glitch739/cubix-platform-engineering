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

# Az előző héten ezt a values fájlt a Terraform írta ki, és kézzel telepítettem.
# Most minden érték közvetlenül a Terraform-erőforrásokból jön.
resource "helm_release" "external_dns" {
  name             = "external-dns"
  repository       = "https://kubernetes-sigs.github.io/external-dns/"
  chart            = "external-dns"
  version          = "1.24.0"
  namespace        = local.external_dns_namespace
  create_namespace = true

  values = [yamlencode({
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
  })]

  depends_on = [
    time_sleep.rbac_propagation,
    azurerm_federated_identity_credential.external_dns,
    azurerm_role_assignment.external_dns_zone_contributor,
    azurerm_role_assignment.external_dns_rg_reader,
    azurerm_dns_ns_record.delegation,
  ]
}
