# ExternalDNS: managed identity, workload identity federation és jogosultság.
# Magát az ExternalDNS-t kézzel telepítem Helmmel, ehhez itt generálom le a values fájlt.

resource "azurerm_user_assigned_identity" "external_dns" {
  name                = "${local.resource_basename}-externaldns"
  resource_group_name = azurerm_resource_group.aks.name
  location            = azurerm_resource_group.aks.location
  tags                = local.tags
}

# Az external-dns namespace external-dns ServiceAccountja titok nélkül,
# a klaszter OIDC tokenjével jelentkezik be ezzel az identitással.
resource "azurerm_federated_identity_credential" "external_dns" {
  name                      = "external-dns"
  user_assigned_identity_id = azurerm_user_assigned_identity.external_dns.id
  issuer                    = azurerm_kubernetes_cluster.aks.oidc_issuer_url
  subject                   = "system:serviceaccount:external-dns:external-dns"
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

# A kézi Helm-telepítéshez szükséges fájlok: k8s/generated/<env>/
resource "local_file" "external_dns_azure_json" {
  filename = "${path.root}/../k8s/generated/${var.env_name}/azure.json"
  content = jsonencode({
    tenantId                     = data.azurerm_client_config.current.tenant_id
    subscriptionId               = data.azurerm_client_config.current.subscription_id
    resourceGroup                = azurerm_resource_group.dns.name
    useWorkloadIdentityExtension = true
  })
}

resource "local_file" "external_dns_values" {
  filename = "${path.root}/../k8s/generated/${var.env_name}/external-dns.values.yaml"
  content = yamlencode({
    provider = { name = "azure" }
    serviceAccount = {
      name        = "external-dns"
      labels      = { "azure.workload.identity/use" = "true" }
      annotations = { "azure.workload.identity/client-id" = azurerm_user_assigned_identity.external_dns.client_id }
    }
    podLabels = { "azure.workload.identity/use" = "true" }
    extraVolumes = [{
      name   = "azure-config-file"
      secret = { secretName = "external-dns-azure" }
    }]
    extraVolumeMounts = [{
      name      = "azure-config-file"
      mountPath = "/etc/kubernetes"
      readOnly  = true
    }]
    sources       = ["ingress"]
    domainFilters = [azurerm_dns_zone.env.name]
    txtOwnerId    = local.resource_basename
    policy        = "sync"
  })
}
