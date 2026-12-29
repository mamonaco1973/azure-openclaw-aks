# ==============================================================================
# aks.tf - the Kubernetes cluster
# ------------------------------------------------------------------------------
# One permanent node runs ShinyProxy, LiteLLM and the cluster's own services.
# Session nodes come and go: with node auto-provisioning on, AKS picks and
# starts a server when a session needs one, and removes it afterwards
# (05-shinyproxy/node_pool.tf).
#
# Cilium enforces the network policies that keep sessions apart.
# ==============================================================================

resource "azurerm_user_assigned_identity" "cluster" {
  name                = "openclaw-aks-cluster"
  resource_group_name = local.dir.resource_group
  location            = local.dir.location
  tags                = local.dir.tags
}

# The cluster adds nodes and an internal load balancer to our network.
resource "azurerm_role_assignment" "cluster_network" {
  scope                = local.dir.vnet_id
  role_definition_name = "Network Contributor"
  principal_id         = azurerm_user_assigned_identity.cluster.principal_id
}

resource "azurerm_kubernetes_cluster" "lab" {
  name                = "openclaw-aks"
  resource_group_name = local.dir.resource_group
  location            = local.dir.location
  dns_prefix          = "openclaw-aks"
  kubernetes_version  = var.kubernetes_version
  node_resource_group = "openclaw-aks-nodes-rg"
  tags                = local.dir.tags

  # Lets a pod prove who it is to Azure, so LiteLLM needs no API key.
  oidc_issuer_enabled       = true
  workload_identity_enabled = true

  default_node_pool {
    name           = "system"
    vm_size        = "Standard_D4s_v6"
    node_count     = 1
    vnet_subnet_id = local.dir.subnet_ids["aks"]

    upgrade_settings {
      max_surge = "10%"
    }
  }

  node_provisioning_profile {
    mode = "Auto"
  }

  network_profile {
    network_plugin      = "azure"
    network_plugin_mode = "overlay"
    network_data_plane  = "cilium"
    network_policy      = "cilium"
    load_balancer_sku   = "standard"
    outbound_type       = "userAssignedNATGateway"
    pod_cidr            = "10.244.0.0/16"
    service_cidr        = "10.245.0.0/16"
    dns_service_ip      = "10.245.0.10"
  }

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.cluster.id]
  }

  depends_on = [azurerm_role_assignment.cluster_network]
}

resource "azurerm_role_assignment" "pull_images" {
  scope                = local.images.registry_id
  role_definition_name = "AcrPull"
  principal_id         = azurerm_kubernetes_cluster.lab.kubelet_identity[0].object_id
}

output "cluster_name" { value = azurerm_kubernetes_cluster.lab.name }
