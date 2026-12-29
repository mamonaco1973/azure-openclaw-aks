# ==============================================================================
# share.tf - the shared file system
# ------------------------------------------------------------------------------
# One NFS share for home folders and team data, the same files in every
# session. NFS, not SMB, because it keeps each file's Linux owner and
# permissions, and those are what keep one user out of another's home.
# ==============================================================================

resource "azurerm_storage_account" "nfs" {
  name                     = "openclawnfs${local.dir.suffix}"
  resource_group_name      = local.dir.resource_group
  location                 = local.dir.location
  account_kind             = "FileStorage"
  account_tier             = "Premium" # NFS needs it
  account_replication_type = "LRS"
  public_network_access    = "Disabled"
  tags                     = local.dir.tags

  # Azure turns NFS away while this is on. The mounts are still encrypted, by
  # the storage driver (05-shinyproxy/storage.tf).
  https_traffic_only_enabled = false
}

# 100 GB is the smallest size, billed whether or not it is full.
resource "azurerm_storage_share" "nfs" {
  name               = "openclaw"
  storage_account_id = azurerm_storage_account.nfs.id
  enabled_protocol   = "NFS"
  quota              = 100
}

# ==============================================================================
# PRIVATE ENDPOINT
# ==============================================================================
# NFS has no password: whoever can reach the share can mount it. So it is
# reachable from inside the network only.
# ==============================================================================

resource "azurerm_private_dns_zone" "file" {
  name                = "privatelink.file.core.windows.net"
  resource_group_name = local.dir.resource_group
  tags                = local.dir.tags
}

resource "azurerm_private_dns_zone_virtual_network_link" "file" {
  name                = "openclaw-aks-vnet"
  private_dns_zone_id = azurerm_private_dns_zone.file.id
  virtual_network_id  = local.dir.vnet_id
  tags                = local.dir.tags
}

resource "azurerm_private_endpoint" "file" {
  name                = "openclaw-aks-nfs-pe"
  location            = local.dir.location
  resource_group_name = local.dir.resource_group
  subnet_id           = local.dir.subnet_ids["storage"]
  tags                = local.dir.tags

  private_service_connection {
    name                           = "nfs"
    private_connection_resource_id = azurerm_storage_account.nfs.id
    subresource_names              = ["file"]
    is_manual_connection           = false
  }

  private_dns_zone_group {
    name                 = "file"
    private_dns_zone_ids = [azurerm_private_dns_zone.file.id]
  }

  depends_on = [azurerm_private_dns_zone_virtual_network_link.file]
}

output "storage_account" { value = azurerm_storage_account.nfs.name }
output "share" { value = azurerm_storage_share.nfs.name }
