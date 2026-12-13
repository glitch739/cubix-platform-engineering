# AKS klaszter és a hozzáférés: Entra ID csoport + Azure RBAC, helyi fiók nélkül.

variable "node_vm_size" {
  description = "A system node pool VM-mérete."
  type        = string
  default     = "Standard_D2as_v5"
}

variable "node_count" {
  description = "A system node pool node-jainak száma."
  type        = number
  default     = 1
}

variable "additional_platform_admin_object_ids" {
  description = "További platformadminok Entra ID object ID-i. A Terraformot futtató identitás mindig tag."
  type        = list(string)
  default     = []
}

resource "azurerm_resource_group" "aks" {
  name     = "${local.resource_basename}-aks"
  location = var.location
  tags     = local.tags
}

resource "azurerm_kubernetes_cluster" "aks" {
  name                = local.resource_basename
  resource_group_name = azurerm_resource_group.aks.name
  location            = azurerm_resource_group.aks.location
  dns_prefix          = local.resource_basename

  # A VNet, a VM scale set, a load balancer és a publikus IP-k ide kerülnek.
  node_resource_group = "${azurerm_resource_group.aks.name}-nodes"

  node_provisioning_profile {
    mode = "Manual"
  }

  default_node_pool {
    name       = "system"
    node_count = var.node_count
    vm_size    = var.node_vm_size

    # Az Azure ezeket az alapértékeket állítja be. Ha nem rögzítem őket,
    # minden plan eltérést mutatna.
    upgrade_settings {
      max_surge                     = "10%"
      drain_timeout_in_minutes      = 0
      node_soak_duration_in_minutes = 0
    }
  }

  identity {
    type = "SystemAssigned"
  }

  network_profile {
    network_plugin      = "azure"
    network_plugin_mode = "overlay"
  }

  # Entra ID hitelesítés, Azure RBAC jogosultságkezelés, helyi admin fiók nélkül.
  role_based_access_control_enabled = true
  azure_active_directory_role_based_access_control {
    tenant_id              = data.azurerm_client_config.current.tenant_id
    admin_group_object_ids = []
    azure_rbac_enabled     = true
  }
  local_account_disabled = true

  # Ez a kettő az ExternalDNS workload identity federationjéhez kell.
  oidc_issuer_enabled       = true
  workload_identity_enabled = true

  tags = local.tags
}

resource "azuread_group" "platform_admins" {
  display_name     = "${local.resource_basename}-platform-admins"
  description      = "${local.resource_basename} AKS klaszter platformadminjai"
  security_enabled = true
}

locals {
  platform_admins = toset(concat(
    [data.azurerm_client_config.current.object_id],
    var.additional_platform_admin_object_ids,
  ))
}

resource "azuread_group_member" "platform_admins" {
  for_each         = local.platform_admins
  group_object_id  = azuread_group.platform_admins.object_id
  member_object_id = each.key
}

# A jogot a csoport kapja, egyéni usernek nem osztok ki semmit.
resource "azurerm_role_assignment" "kube_admin" {
  scope                = azurerm_kubernetes_cluster.aks.id
  role_definition_name = "Azure Kubernetes Service RBAC Cluster Admin"
  principal_id         = azuread_group.platform_admins.object_id
  principal_type       = "Group"
}

resource "azurerm_role_assignment" "kube_user" {
  scope                = azurerm_kubernetes_cluster.aks.id
  role_definition_name = "Azure Kubernetes Service Cluster User Role"
  principal_id         = azuread_group.platform_admins.object_id
  principal_type       = "Group"
}

# Kivétel: a Terraformot futtató identitás közvetlenül is megkapja az admin
# jogot. Egy frissen létrehozott csoporttagság csak percek múlva érvényesül,
# a pipeline viszont ugyanabban a futásban már telepíteni akar a klaszterre.
resource "azurerm_role_assignment" "kube_admin_runner" {
  scope                = azurerm_kubernetes_cluster.aks.id
  role_definition_name = "Azure Kubernetes Service RBAC Cluster Admin"
  principal_id         = data.azurerm_client_config.current.object_id
}

# A szerepkörök néhány perc alatt lépnek életbe. A Helm-telepítések csak
# ezután indulnak, különben 403-at kapnának.
resource "time_sleep" "rbac_propagation" {
  create_duration = "180s"

  depends_on = [
    azurerm_role_assignment.kube_admin,
    azurerm_role_assignment.kube_user,
    azurerm_role_assignment.kube_admin_runner,
    azuread_group_member.platform_admins,
  ]
}
