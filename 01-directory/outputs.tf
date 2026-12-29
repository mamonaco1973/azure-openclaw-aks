# ==============================================================================
# outputs.tf - what the later phases and destroy.sh need
# ------------------------------------------------------------------------------
# ==============================================================================

output "resource_group" { value = azurerm_resource_group.lab.name }
output "location" { value = azurerm_resource_group.lab.location }
output "tags" { value = local.tags }
output "suffix" { value = random_string.suffix.result }
output "vnet_id" { value = azurerm_virtual_network.lab.id }
output "subnet_ids" { value = { for k, s in azurerm_subnet.lab : k => s.id } }
output "gateway_cidr" { value = local.subnets["gateway"] }
output "vault_id" { value = azurerm_key_vault.lab.id }
output "vault_name" { value = azurerm_key_vault.lab.name }
output "dc_ip" { value = module.mini_ad.dns_server }
output "dc_resource_group" { value = module.mini_ad.resource_group_name }
