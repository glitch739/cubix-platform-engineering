# Terraform, backend és providerek.
#
# Egy kód, több környezet: a környezetet a Terraform workspace választja ki,
# a bemeneteit az envs/<env>.tfvars adja. A state az Azure Storage-ban
# workspace-enként külön blobban van: project-x.tfstateenv:<workspace>
#
# Helyben a saját felhasználómmal (az login), a pipeline-ban a github-repos
# managed identityvel fut. Mindkét esetben az Azure CLI adja a tokent.

terraform {
  required_version = ">= 1.5"

  backend "azurerm" {
    use_cli              = true
    use_azuread_auth     = true
    resource_group_name  = "course-baseline"
    storage_account_name = "platencbglitch739"
    container_name       = "tfstate"
    key                  = "project-x.tfstate"
  }

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "5.3.0"
    }
    azuread = {
      source  = "hashicorp/azuread"
      version = "3.9.0"
    }
    helm = {
      source  = "hashicorp/helm"
      version = "3.2.0"
    }
    time = {
      source  = "hashicorp/time"
      version = "0.14.2"
    }
  }
}

provider "azurerm" {
  features {}
  subscription_id = var.subscription_id
}

provider "azuread" {}

# A Helm a környezet saját AKS-ét éri el. Helyi fiók nincs, ezért a tokent a
# kubelogin kéri az Azure CLI bejelentkezéséből.
provider "helm" {
  kubernetes = {
    host                   = azurerm_kubernetes_cluster.aks.kube_config[0].host
    cluster_ca_certificate = base64decode(azurerm_kubernetes_cluster.aks.kube_config[0].cluster_ca_certificate)
    exec = {
      api_version = "client.authentication.k8s.io/v1beta1"
      command     = "kubelogin"
      args = [
        "get-token",
        "--login", "azurecli",
        # az AKS Entra ID szerveralkalmazása (Azure public cloud)
        "--server-id", "6dae42f8-4368-4678-94ff-3960e28e3630",
      ]
    }
  }
}
