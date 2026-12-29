#!/usr/bin/env bash
# ==============================================================================
# azure-config.sh - which Azure OpenAI models OpenClaw is offered
# ------------------------------------------------------------------------------
# The one place to edit that list. apply.sh and check_env.sh source this file
# and hand it to Terraform, so the deployments, LiteLLM, the OpenClaw model
# picker and the pre-flight check all describe the same models.
#
# A model must be deployed before it can be called, and one that Azure lists
# can still fail to deploy: wrong version, retired, or no quota. check_env.sh
# asks probe_azure.py about every entry before anything is built. To see what
# this subscription can deploy, run ./probe_azure.py.
#
# These are the models azure-openclaw serves. Claude is not offered: Azure
# won't deploy it without your organization's details.
#
# Format:
#   "<alias>|<model>|<version>|<capacity>|<display name>"
#
#   alias     deployment name, and what OpenClaw stores. Keep it stable.
#   capacity  quota in thousands of tokens a minute
#   display   what people see in the model picker
# ==============================================================================

AZURE_MODELS=(
  "gpt-4.1|gpt-4.1|2025-04-14|100|GPT-4.1"
  "gpt-4.1-nano|gpt-4.1-nano|2025-04-14|100|GPT-4.1 Nano"
  "gpt-6-sol|gpt-6-sol|2026-09-22|100|GPT-6 Sol"
  "gpt-5.4-mini|gpt-5.4-mini|2026-03-17|100|GPT-5.4 Mini"
)

# The model agents start with. Must be one of the aliases above. Asked for a
# workbook and a slide deck, GPT-6 Sol made both. GPT-4.1 wrote two text files
# with those names and said it was done.
AZURE_PRIMARY="gpt-6-sol"

# GlobalStandard has the widest choice of models and the most quota.
AZURE_SKU="GlobalStandard"

# Region for the whole lab. Model quota and server quota both depend on it.
export AZURE_LOCATION="${AZURE_LOCATION:-centralus}"

# ==============================================================================
# HELPERS
# ==============================================================================

# JSON array of model objects, for TF_VAR_models.
azure_models_json() {
  local entry alias model version capacity display
  for entry in "${AZURE_MODELS[@]}"; do
    IFS='|' read -r alias model version capacity display <<< "${entry}"
    jq -n --arg alias "${alias}" --arg model "${model}" \
      --arg version "${version}" --argjson capacity "${capacity}" \
      --arg display "${display}" \
      '{alias: $alias, model: $model, version: $version,
        capacity: $capacity, display: $display}'
  done | jq -s '.'
}

# "model:version:capacity", one per line, as probe_azure.py --check takes it.
azure_model_checks() {
  local entry model version capacity
  for entry in "${AZURE_MODELS[@]}"; do
    IFS='|' read -r _ model version capacity _ <<< "${entry}"
    printf '%s:%s:%s\n' "${model}" "${version}" "${capacity}"
  done
}

azure_model_aliases() {
  printf '%s\n' "${AZURE_MODELS[@]}" | cut -d'|' -f1
}

# Hand the list to Terraform.
azure_export_tf_vars() {
  TF_VAR_models="$(azure_models_json)"
  TF_VAR_primary_alias="${AZURE_PRIMARY}"
  TF_VAR_deployment_sku="${AZURE_SKU}"
  TF_VAR_location="${AZURE_LOCATION}"
  export TF_VAR_models TF_VAR_primary_alias TF_VAR_deployment_sku \
         TF_VAR_location
}
