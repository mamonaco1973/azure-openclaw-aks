# ==============================================================================
# accounts.tf - lab passwords, kept in Key Vault
# ------------------------------------------------------------------------------
# Users get a word and a number, easy to type in a demo. The accounts nobody
# types get random ones.
# ==============================================================================

locals {
  word_users = toset(["jsmith", "edavis", "rpatel", "akumar"])

  memorable_words = [
    "bright", "simple", "orange", "window", "little", "people", "friend",
    "yellow", "animal", "family", "circle", "moment", "summer", "button",
    "planet", "rocket", "silver", "forest", "stream", "butter", "castle",
    "wonder", "gentle", "driver", "coffee"
  ]

  passwords = {
    for user in local.word_users :
    user => format("%s-%d", random_shuffle.word[user].result[0],
    random_integer.num[user].result)
  }

  logins = merge(
    { for user in local.word_users : user => {
      username = "${var.netbios}\\${user}"
      password = local.passwords[user]
    } },
    {
      admin = {
        username = "${var.netbios}\\Admin"
        password = random_password.service["admin"].result
      }
      shinyproxy = {
        username = "CN=ShinyProxy Service,${var.user_base_dn}"
        password = random_password.service["shinyproxy"].result
      }
      sysadmin = {
        username = "sysadmin"
        password = random_password.service["sysadmin"].result
      }
    }
  )
}

resource "random_shuffle" "word" {
  for_each     = local.word_users
  input        = local.memorable_words
  result_count = 1
}

resource "random_integer" "num" {
  for_each = local.word_users
  min      = 100000
  max      = 999999
}

# admin is the domain admin, shinyproxy looks users up over LDAP, and sysadmin
# is the domain controller's own Linux login.
resource "random_password" "service" {
  for_each         = toset(["admin", "shinyproxy", "sysadmin"])
  length           = 24
  override_special = "_."
  min_upper        = 1
  min_lower        = 1
  min_numeric      = 1
  min_special      = 1
}

# Vault names are unique across all of Azure.
resource "random_string" "suffix" {
  length  = 8
  special = false
  upper   = false
}

resource "azurerm_key_vault" "lab" {
  name                       = "openclaw-kv-${random_string.suffix.result}"
  resource_group_name        = azurerm_resource_group.lab.name
  location                   = azurerm_resource_group.lab.location
  sku_name                   = "standard"
  tenant_id                  = data.azurerm_client_config.current.tenant_id
  purge_protection_enabled   = false
  rbac_authorization_enabled = true
  tags                       = local.tags
}

# Certificates is for phase 04. Granted here, so it has long taken effect.
resource "azurerm_role_assignment" "vault" {
  for_each = toset(["Secrets", "Certificates"])

  scope                = azurerm_key_vault.lab.id
  role_definition_name = "Key Vault ${each.key} Officer"
  principal_id         = data.azurerm_client_config.current.object_id
}

resource "azurerm_key_vault_secret" "login" {
  for_each = toset(concat(tolist(local.word_users),
  ["admin", "shinyproxy", "sysadmin"]))

  name         = "${each.key}-credentials"
  value        = jsonencode(local.logins[each.key])
  content_type = "application/json"
  key_vault_id = azurerm_key_vault.lab.id
  depends_on   = [azurerm_role_assignment.vault]
}
