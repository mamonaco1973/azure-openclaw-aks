# ==============================================================================
# node_pool.tf - 8 vCPU servers reserved for sessions
# ------------------------------------------------------------------------------
# Left alone, AKS starts the smallest server that fits the one session it is
# waiting on, so everyone gets a server of their own. Here the first session
# starts an 8 vCPU server, and the next ones open on it in seconds with the
# images already there.
#
#   - The taint keeps everything but sessions off these nodes.
#   - WhenEmpty: a node goes five minutes after its last session ends, so
#     someone who signs straight back in doesn't wait.
#   - The CPU limit is two nodes, about six OpenClaw sessions. Check the
#     subscription's quota before raising it.
# ==============================================================================

# Our subnet and AKS's usual disk and image. The one difference from the
# built-in class: no localDNS, a DNS service on each node. Pods would reach it
# at an address on the node itself, which Cilium won't let the session policy
# allow.
resource "kubernetes_manifest" "session_node_class" {
  manifest = {
    apiVersion = "karpenter.azure.com/v1beta1"
    kind       = "AKSNodeClass"
    metadata   = { name = "sessions" }

    spec = {
      imageFamily = "Ubuntu"
    }
  }
}

resource "kubernetes_manifest" "session_node_pool" {
  manifest = {
    apiVersion = "karpenter.sh/v1"
    kind       = "NodePool"

    metadata = {
      name = "sessions"
    }

    spec = {
      template = {
        metadata = {
          labels = { "kubernetes.azure.com/ebpf-dataplane" = "cilium" }
        }

        spec = {
          nodeClassRef = {
            group = "karpenter.azure.com"
            kind  = "AKSNodeClass"
            name  = kubernetes_manifest.session_node_class.manifest.metadata.name
          }

          # General-purpose servers, 4 GiB of memory to each vCPU.
          requirements = [
            { key = "karpenter.sh/capacity-type", operator = "In", values = ["on-demand"] },
            { key = "karpenter.azure.com/sku-family", operator = "In", values = ["D"] },
            { key = "karpenter.azure.com/sku-cpu", operator = "In", values = ["8"] },
            { key = "karpenter.azure.com/sku-memory", operator = "Gt", values = ["30000"] },
            { key = "kubernetes.io/arch", operator = "In", values = ["amd64"] },
            { key = "kubernetes.io/os", operator = "In", values = ["linux"] },
          ]

          # The session pod patches in application.yml tolerate this.
          taints = [
            { key = "shinyproxy/session", value = "true", effect = "NoSchedule" },
          ]

          # A new node carries this until its networking is up. Unless it is
          # declared, AKS takes the node for unusable and starts a second one.
          startupTaints = [
            { key = "node.cilium.io/agent-not-ready", value = "true", effect = "NoExecute" },
          ]

          expireAfter = "336h"
        }
      }

      disruption = {
        consolidationPolicy = "WhenEmpty"
        consolidateAfter    = "5m"
      }

      limits = {
        cpu = "16"
      }
    }
  }
}
