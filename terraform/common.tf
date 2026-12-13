# Közös bemenetek, névkonvenció és adatforrások.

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
  description = "A környezet rövid neve: sbx vagy dev."
  type        = string

  validation {
    condition     = contains(["sbx", "dev"], var.env_name)
    error_message = "Az env_name értéke sbx vagy dev lehet."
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

# Annak az identitásnak az adatai, amelynek a nevében a Terraform fut.
data "azurerm_client_config" "current" {}
