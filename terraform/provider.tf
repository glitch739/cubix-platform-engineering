# Terraform, backend és providerek.
#
# A state az Azure Storage-ban él (course-baseline / platencbglitch739 / tfstate),
# környezetenként külön kulccsal. A kulcsot az envs/<env>/backend.hcl adja meg:
#   terraform -chdir=terraform init -reconfigure -backend-config=../envs/sbx/backend.hcl

terraform {
  required_version = ">= 1.4"

  backend "azurerm" {
    use_cli              = true
    use_azuread_auth     = true
    resource_group_name  = "course-baseline"
    storage_account_name = "platencbglitch739"
    container_name       = "tfstate"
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
    local = {
      source  = "hashicorp/local"
      version = "2.9.0"
    }
  }
}

provider "azurerm" {
  features {}
  subscription_id = var.subscription_id
}

provider "azuread" {}
