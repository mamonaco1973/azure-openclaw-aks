# ==============================================================================
# gateway.tf - the public HTTPS entrance
# ------------------------------------------------------------------------------
# Browser -> Application Gateway -> internal load balancer -> ShinyProxy pod.
# Pods have addresses only the cluster can reach, so ShinyProxy's service gets
# a fixed private address in the node subnet, and the gateway sends to that.
# ==============================================================================

locals {
  # The last usable address of the node subnet; Azure hands them out from the
  # bottom.
  shinyproxy_ip = "10.0.3.254"
}

resource "azurerm_public_ip" "gateway" {
  name                = "openclaw-aks-gateway-pip"
  resource_group_name = local.dir.resource_group
  location            = local.dir.location
  allocation_method   = "Static"
  sku                 = "Standard"
  domain_name_label   = "openclaw-${local.dir.suffix}"
  tags                = local.dir.tags
}

# Self-signed, so the browser warns once.
resource "azurerm_key_vault_certificate" "gateway" {
  name         = "gateway"
  key_vault_id = local.dir.vault_id
  tags         = local.dir.tags

  certificate_policy {
    issuer_parameters {
      name = "Self"
    }

    key_properties {
      exportable = true
      key_type   = "RSA"
      key_size   = 2048
      reuse_key  = true
    }

    secret_properties {
      content_type = "application/x-pkcs12"
    }

    x509_certificate_properties {
      subject            = "CN=${azurerm_public_ip.gateway.fqdn}"
      validity_in_months = 12
      key_usage          = ["digitalSignature", "keyEncipherment"]
      extended_key_usage = ["1.3.6.1.5.5.7.3.1"] # server authentication

      subject_alternative_names {
        dns_names = [azurerm_public_ip.gateway.fqdn]
      }
    }
  }
}

# The certificate with its private key. Handed over directly, the gateway needs
# no access to the vault.
data "azurerm_key_vault_secret" "gateway" {
  name         = azurerm_key_vault_certificate.gateway.name
  key_vault_id = local.dir.vault_id
}

resource "azurerm_application_gateway" "lab" {
  name                = "openclaw-aks-gateway"
  resource_group_name = local.dir.resource_group
  location            = local.dir.location
  tags                = local.dir.tags

  sku {
    name     = "Standard_v2"
    tier     = "Standard_v2"
    capacity = 1
  }

  ssl_policy {
    policy_type = "Predefined"
    policy_name = "AppGwSslPolicy20220101"
  }

  gateway_ip_configuration {
    name      = "gateway"
    subnet_id = local.dir.subnet_ids["gateway"]
  }

  frontend_ip_configuration {
    name                 = "public"
    public_ip_address_id = azurerm_public_ip.gateway.id
  }

  frontend_port {
    name = "http"
    port = 80
  }

  frontend_port {
    name = "https"
    port = 443
  }

  ssl_certificate {
    name     = "gateway"
    data     = data.azurerm_key_vault_secret.gateway.value
    password = ""
  }

  # --------------------------------------------------------------------------
  # ShinyProxy
  # --------------------------------------------------------------------------
  backend_address_pool {
    name         = "shinyproxy"
    ip_addresses = [local.shinyproxy_ip]
  }

  # An hour, because a quiet chat keeps its connection open.
  backend_http_settings {
    name                  = "shinyproxy"
    protocol              = "Http"
    port                  = 8080
    cookie_based_affinity = "Disabled"
    request_timeout       = 3600
    probe_name            = "shinyproxy"
  }

  probe {
    name                = "shinyproxy"
    protocol            = "Http"
    host                = "shinyproxy"
    port                = 9090
    path                = "/actuator/health"
    interval            = 15
    timeout             = 5
    unhealthy_threshold = 3
  }

  http_listener {
    name                           = "https"
    frontend_ip_configuration_name = "public"
    frontend_port_name             = "https"
    protocol                       = "Https"
    ssl_certificate_name           = "gateway"
  }

  request_routing_rule {
    name                       = "shinyproxy"
    rule_type                  = "Basic"
    priority                   = 100
    http_listener_name         = "https"
    backend_address_pool_name  = "shinyproxy"
    backend_http_settings_name = "shinyproxy"
  }

  # --------------------------------------------------------------------------
  # Plain HTTP goes to HTTPS
  # --------------------------------------------------------------------------
  http_listener {
    name                           = "http"
    frontend_ip_configuration_name = "public"
    frontend_port_name             = "http"
    protocol                       = "Http"
  }

  redirect_configuration {
    name                 = "to-https"
    redirect_type        = "Permanent"
    target_listener_name = "https"
    include_path         = true
    include_query_string = true
  }

  request_routing_rule {
    name                        = "to-https"
    rule_type                   = "Basic"
    priority                    = 200
    http_listener_name          = "http"
    redirect_configuration_name = "to-https"
  }
}

output "shinyproxy_ip" { value = local.shinyproxy_ip }
output "public_host" { value = azurerm_public_ip.gateway.fqdn }
