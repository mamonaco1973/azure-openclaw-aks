# ==============================================================================
# ad.tf - the mini-AD domain controller
# ------------------------------------------------------------------------------
# One Samba server running Active Directory: sign-in, group membership, and the
# user and group numbers the sessions run under.
# ==============================================================================

module "mini_ad" {
  source = "github.com/mamonaco1973/module-azure-mini-ad"

  location          = azurerm_resource_group.lab.location
  netbios           = var.netbios
  realm             = var.realm
  dns_zone          = var.dns_zone
  user_base_dn      = var.user_base_dn
  users_json        = local.users_json
  ad_admin_password = random_password.service["admin"].result
  admin_password    = random_password.service["sysadmin"].result
  vnet_id           = azurerm_virtual_network.lab.id
  subnet_id         = azurerm_subnet.lab["ad"].id

  # The server downloads Samba on first boot.
  depends_on = [azurerm_subnet_nat_gateway_association.lab]
}

locals {
  users_json = templatefile("./scripts/users.json.template", {
    USER_BASE_DN        = var.user_base_dn
    DNS_ZONE            = var.dns_zone
    REALM               = var.realm
    NETBIOS             = var.netbios
    jsmith_password     = local.passwords["jsmith"]
    edavis_password     = local.passwords["edavis"]
    rpatel_password     = local.passwords["rpatel"]
    akumar_password     = local.passwords["akumar"]
    shinyproxy_password = random_password.service["shinyproxy"].result
  })
}
