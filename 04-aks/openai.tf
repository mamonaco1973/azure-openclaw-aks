# ==============================================================================
# openai.tf - the models, and who may call them
# ------------------------------------------------------------------------------
# API keys are switched off. The only way in is an Azure identity with the
# role below, and only the LiteLLM pod can use that identity.
# ==============================================================================

resource "azurerm_cognitive_account" "openai" {
  name                  = "openclaw-ai-${local.dir.suffix}"
  resource_group_name   = local.dir.resource_group
  location              = local.dir.location
  kind                  = "AIServices"
  sku_name              = "S0"
  custom_subdomain_name = "openclaw-ai-${local.dir.suffix}"
  local_auth_enabled    = false
  tags                  = local.dir.tags
}

resource "azurerm_cognitive_deployment" "model" {
  for_each = { for m in var.models : m.alias => m }

  name                 = each.key
  cognitive_account_id = azurerm_cognitive_account.openai.id
  rai_policy_name      = "Microsoft.DefaultV2"

  model {
    format  = "OpenAI"
    name    = each.value.model
    version = each.value.version
  }

  sku {
    name     = var.deployment_sku
    capacity = each.value.capacity
  }
}

resource "azurerm_user_assigned_identity" "litellm" {
  name                = "openclaw-aks-litellm"
  resource_group_name = local.dir.resource_group
  location            = local.dir.location
  tags                = local.dir.tags
}

resource "azurerm_role_assignment" "litellm" {
  scope                = azurerm_cognitive_account.openai.id
  role_definition_name = "Cognitive Services OpenAI User"
  principal_id         = azurerm_user_assigned_identity.litellm.principal_id
}

# Names the one Kubernetes service account that may act as this identity
# (05-shinyproxy/litellm.tf).
resource "azurerm_federated_identity_credential" "litellm" {
  name                      = "litellm"
  user_assigned_identity_id = azurerm_user_assigned_identity.litellm.id
  issuer                    = azurerm_kubernetes_cluster.lab.oidc_issuer_url
  subject                   = "system:serviceaccount:openclaw:litellm"
  audience                  = ["api://AzureADTokenExchange"]
}

output "openai_endpoint" { value = azurerm_cognitive_account.openai.endpoint }
output "litellm_client_id" {
  value = azurerm_user_assigned_identity.litellm.client_id
}
