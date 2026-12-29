# ==============================================================================
# main.tf - providers, and what earlier phases built
# ------------------------------------------------------------------------------
# A separate phase from 04 so the Kubernetes provider is set up from a cluster
# that already exists. No kubeconfig is needed.
# ==============================================================================

terraform {
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.13"
    }
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 3.0"
    }
  }
}

provider "azurerm" {
  features {}
}

data "terraform_remote_state" "phase" {
  for_each = toset(["01-directory", "02-storage", "03-images", "04-aks"])

  backend = "local"
  config  = { path = "${path.module}/../${each.key}/terraform.tfstate" }
}

locals {
  dir     = data.terraform_remote_state.phase["01-directory"].outputs
  storage = data.terraform_remote_state.phase["02-storage"].outputs
  images  = data.terraform_remote_state.phase["03-images"].outputs
  aks     = data.terraform_remote_state.phase["04-aks"].outputs
}

data "azurerm_client_config" "current" {}

data "azurerm_kubernetes_cluster" "lab" {
  name                = local.aks.cluster_name
  resource_group_name = local.dir.resource_group
}

provider "kubernetes" {
  host                   = data.azurerm_kubernetes_cluster.lab.kube_config[0].host
  client_certificate     = base64decode(data.azurerm_kubernetes_cluster.lab.kube_config[0].client_certificate)
  client_key             = base64decode(data.azurerm_kubernetes_cluster.lab.kube_config[0].client_key)
  cluster_ca_certificate = base64decode(data.azurerm_kubernetes_cluster.lab.kube_config[0].cluster_ca_certificate)
}

# Copied into a Kubernetes Secret (shinyproxy.tf).
data "azurerm_key_vault_secret" "shinyproxy_ldap" {
  name         = "shinyproxy-credentials"
  key_vault_id = local.dir.vault_id
}

# ==============================================================================
# DERIVED VALUES
# ==============================================================================

locals {
  # By address, so sign-in doesn't depend on pods resolving the AD domain.
  ldap_url     = "ldap://${local.dir.dc_ip}:389"
  ldap_bind_dn = "CN=ShinyProxy Service,${var.user_base_dn}"

  web_image        = "${local.images.registry}/openclaw-web:${var.image_tag}"
  vscode_image     = "${local.images.registry}/openclaw-vscode:${var.image_tag}"
  openclaw_image   = "${local.images.registry}/openclaw-session:${var.image_tag}"
  litellm_image    = "${local.images.registry}/openclaw-litellm:${var.image_tag}"
  shinyproxy_image = "${local.images.registry}/openclaw-shinyproxy:${var.image_tag}"

  # ShinyProxy, LiteLLM and every session pod run here.
  namespace = "openclaw"

  shinyproxy_labels = { "app.kubernetes.io/name" = "shinyproxy" }
  litellm_labels    = { "app.kubernetes.io/name" = "litellm" }
}
