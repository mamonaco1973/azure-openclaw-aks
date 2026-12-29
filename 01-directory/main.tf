# ==============================================================================
# main.tf - providers and the resource group
# ------------------------------------------------------------------------------
# One resource group holds the lab. The mini-AD module and AKS each add one of
# their own, and those go when the lab is destroyed.
# ==============================================================================

terraform {
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.13"
    }
  }
}

provider "azurerm" {
  features {
    # A deleted vault keeps its name reserved until it is purged.
    key_vault {
      purge_soft_delete_on_destroy    = true
      recover_soft_deleted_key_vaults = false
    }
  }
}

data "azurerm_client_config" "current" {}

locals {
  tags = { lab = "azure-openclaw-aks" }
}

resource "azurerm_resource_group" "lab" {
  name     = "openclaw-aks-rg"
  location = var.location
  tags     = local.tags
}
