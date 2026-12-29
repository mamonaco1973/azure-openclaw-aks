# ==============================================================================
# network.tf - the virtual network
# ------------------------------------------------------------------------------
#   ad        10.0.0.0/25     the domain controller
#   storage   10.0.0.128/25   private endpoint for the file share
#   gateway   10.0.1.0/24     Application Gateway, the only public entrance
#   aks       10.0.2.0/23     cluster nodes; pods have their own range
#
# Nothing but the gateway has a public address. Outbound traffic from the
# nodes and the domain controller leaves through the NAT gateway.
# ==============================================================================

resource "azurerm_virtual_network" "lab" {
  name                = "openclaw-aks-vnet"
  address_space       = ["10.0.0.0/16"]
  location            = azurerm_resource_group.lab.location
  resource_group_name = azurerm_resource_group.lab.name
  tags                = local.tags

  # The mini-AD module points the network at the domain controller.
  lifecycle {
    ignore_changes = [dns_servers]
  }
}

locals {
  subnets = {
    ad      = "10.0.0.0/25"
    storage = "10.0.0.128/25"
    gateway = "10.0.1.0/24"
    aks     = "10.0.2.0/23"
  }
}

resource "azurerm_subnet" "lab" {
  for_each = local.subnets

  name                            = "${each.key}-subnet"
  resource_group_name             = azurerm_resource_group.lab.name
  virtual_network_name            = azurerm_virtual_network.lab.name
  address_prefixes                = [each.value]
  default_outbound_access_enabled = false

  # Subscriptions with private Application Gateways switched on insist on this,
  # and the others don't mind it.
  dynamic "delegation" {
    for_each = each.key == "gateway" ? [1] : []
    content {
      name = "application-gateway"
      service_delegation {
        name    = "Microsoft.Network/applicationGateways"
        actions = ["Microsoft.Network/virtualNetworks/subnets/join/action"]
      }
    }
  }
}

resource "azurerm_public_ip" "nat" {
  name                = "openclaw-aks-nat-pip"
  location            = azurerm_resource_group.lab.location
  resource_group_name = azurerm_resource_group.lab.name
  allocation_method   = "Static"
  sku                 = "Standard"
  tags                = local.tags
}

resource "azurerm_nat_gateway" "lab" {
  name                = "openclaw-aks-nat"
  location            = azurerm_resource_group.lab.location
  resource_group_name = azurerm_resource_group.lab.name
  sku_name            = "Standard"
  tags                = local.tags
}

resource "azurerm_nat_gateway_public_ip_association" "lab" {
  nat_gateway_id       = azurerm_nat_gateway.lab.id
  public_ip_address_id = azurerm_public_ip.nat.id
}

resource "azurerm_subnet_nat_gateway_association" "lab" {
  for_each = toset(["ad", "aks"])

  subnet_id      = azurerm_subnet.lab[each.key].id
  nat_gateway_id = azurerm_nat_gateway.lab.id

  depends_on = [azurerm_nat_gateway_public_ip_association.lab]
}
