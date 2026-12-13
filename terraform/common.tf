# Közös bemenetek, névkonvenció, adatforrások és a workspace-védelem.

variable "subscription_id" {
  description = "Az Azure-előfizetés azonosítója."
  type        = string
  default     = "a1e1352b-ea57-434e-8d3f-d8f9949664c5"
}

variable "project_name" {
  description = "A projekt rövid neve (az igénylő űrlap 'Projekt rövid neve' mezője)."
  type        = string
}

variable "env_name" {
  description = "A környezet rövid neve. Meg kell egyeznie a Terraform workspace nevével és az envs/<env>.tfvars fájl nevével."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9]{1,7}$", var.env_name))
    error_message = "Az env_name kisbetűvel kezdődjön, csak kisbetűt és számot tartalmazzon, legfeljebb 8 karakter."
  }
}

variable "location" {
  description = "Azure-régió."
  type        = string
  default     = "swedencentral"
}

variable "expires" {
  description = "A környezet lejárata (ÉÉÉÉ-HH-NN), az űrlap 'Tervezett használati időtartam' mezőjéből."
  type        = string
}

locals {
  resource_basename = "${var.project_name}-${var.env_name}"

  tags = {
    project     = var.project_name
    environment = var.env_name
    expires     = var.expires
    managed_by  = "terraform"
  }
}

# Annak az identitásnak az adatai, amelynek a nevében a Terraform fut
# (helyben én, a pipeline-ban a github-repos managed identity).
data "azurerm_client_config" "current" {}

# Biztonsági zár: ha a workspace és a tfvars nem ugyanarra a környezetre
# vonatkozik, a plan már az elején elhasal, így nem írhatom felül véletlenül
# a másik környezetet.
resource "terraform_data" "workspace_guard" {
  input = var.env_name

  lifecycle {
    precondition {
      condition     = terraform.workspace == var.env_name
      error_message = "A workspace (${terraform.workspace}) nem egyezik a környezettel (${var.env_name}). Futtasd: terraform workspace select -or-create ${var.env_name}"
    }
  }
}
