# ==============================================================================
# main.tf - provider, and what phase 01 built
# ------------------------------------------------------------------------------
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
  features {}
}

data "terraform_remote_state" "directory" {
  backend = "local"
  config  = { path = "${path.module}/../01-directory/terraform.tfstate" }
}

locals {
  dir = data.terraform_remote_state.directory.outputs
}
