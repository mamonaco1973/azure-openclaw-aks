# ==============================================================================
# acr.tf - the registry for the five images
# ------------------------------------------------------------------------------
# Private: the cluster pulls with its own identity (phase 04), and apply.sh
# pushes with the caller's login.
# ==============================================================================

resource "azurerm_container_registry" "lab" {
  name                = "openclaw${local.dir.suffix}"
  resource_group_name = local.dir.resource_group
  location            = local.dir.location
  sku                 = "Basic"
  admin_enabled       = false
  tags                = local.dir.tags
}

output "registry_id" { value = azurerm_container_registry.lab.id }
output "registry_name" { value = azurerm_container_registry.lab.name }
output "registry" { value = azurerm_container_registry.lab.login_server }
