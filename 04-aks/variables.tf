# ==============================================================================
# variables.tf - versions and models
# ------------------------------------------------------------------------------
# apply.sh fills the model variables from azure-config.sh.
# ==============================================================================

variable "kubernetes_version" {
  description = "Kubernetes version for the cluster"
  type        = string
  default     = "1.36"
}

variable "models" {
  description = "Models to deploy"
  type = list(object({
    alias    = string
    model    = string
    version  = string
    capacity = number
    display  = string
  }))
}

variable "deployment_sku" {
  description = "Azure OpenAI deployment type"
  type        = string
}
