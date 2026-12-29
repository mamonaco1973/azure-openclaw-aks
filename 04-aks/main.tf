# ==============================================================================
# main.tf - provider, and what earlier phases built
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
  features {
    # A deleted account keeps its name and quota until it is purged.
    cognitive_account {
      purge_soft_delete_on_destroy = true
    }
  }
}

data "terraform_remote_state" "directory" {
  backend = "local"
  config  = { path = "${path.module}/../01-directory/terraform.tfstate" }
}

data "terraform_remote_state" "images" {
  backend = "local"
  config  = { path = "${path.module}/../03-images/terraform.tfstate" }
}

locals {
  dir    = data.terraform_remote_state.directory.outputs
  images = data.terraform_remote_state.images.outputs
}
