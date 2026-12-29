# ==============================================================================
# network_policy.tf - who may connect to whom, inside the cluster
# ------------------------------------------------------------------------------
#   - Sessions accept port 8080 from ShinyProxy only. The apps trust whoever
#     connects, because ShinyProxy has already signed the user in. This is what
#     makes that safe. Do not widen it.
#   - Sessions can't reach the server's metadata or platform addresses, so
#     neither a user nor their agent can get Azure credentials.
#   - LiteLLM accepts its port from sessions only.
#   - ShinyProxy accepts its ports from the Application Gateway only.
#
# With Cilium, an address range never matches a pod or a node. So "anywhere"
# below means anywhere outside the cluster, and each pod a session may reach
# has to be named.
# ==============================================================================

resource "kubernetes_network_policy_v1" "sessions" {
  metadata {
    name      = "app-sessions"
    namespace = kubernetes_namespace_v1.shinyproxy.metadata[0].name
  }

  spec {
    # ShinyProxy labels every pod it launches with this.
    pod_selector {
      match_labels = {
        "openanalytics.eu/sp-proxied-app" = "true"
      }
    }

    policy_types = ["Ingress", "Egress"]

    ingress {
      from {
        pod_selector {
          match_labels = local.shinyproxy_labels
        }
      }

      ports {
        port     = "8080"
        protocol = "TCP"
      }
    }

    # LDAP on the domain controller, and the internet through the NAT gateway.
    # The file share is mounted by the node, so it needs no rule.
    egress {
      to {
        ip_block {
          cidr   = "0.0.0.0/0"
          except = ["169.254.169.254/32", "168.63.129.16/32"]
        }
      }
    }

    egress {
      to {
        pod_selector {
          match_labels = local.litellm_labels
        }
      }

      ports {
        port     = "4000"
        protocol = "TCP"
      }
    }

    # Name lookups.
    egress {
      to {
        namespace_selector {
          match_labels = { "kubernetes.io/metadata.name" = "kube-system" }
        }
        pod_selector {
          match_labels = { "k8s-app" = "kube-dns" }
        }
      }

      ports {
        port     = "53"
        protocol = "UDP"
      }

      ports {
        port     = "53"
        protocol = "TCP"
      }
    }
  }
}

resource "kubernetes_network_policy_v1" "shinyproxy" {
  metadata {
    name      = "shinyproxy"
    namespace = kubernetes_namespace_v1.shinyproxy.metadata[0].name
  }

  spec {
    pod_selector {
      match_labels = local.shinyproxy_labels
    }

    # It may connect to anything: the Kubernetes API, LDAP and the sessions.
    policy_types = ["Ingress"]

    ingress {
      from {
        ip_block {
          cidr = local.dir.gateway_cidr
        }
      }

      ports {
        port     = "8080"
        protocol = "TCP"
      }

      ports {
        port     = "9090"
        protocol = "TCP"
      }
    }
  }
}

resource "kubernetes_network_policy_v1" "litellm" {
  metadata {
    name      = "litellm"
    namespace = kubernetes_namespace_v1.shinyproxy.metadata[0].name
  }

  spec {
    pod_selector {
      match_labels = local.litellm_labels
    }

    # It may connect to anything: Azure OpenAI and Azure's sign-in service.
    policy_types = ["Ingress"]

    ingress {
      from {
        pod_selector {
          match_labels = {
            "openanalytics.eu/sp-proxied-app" = "true"
          }
        }
      }

      ports {
        port     = "4000"
        protocol = "TCP"
      }
    }
  }
}
