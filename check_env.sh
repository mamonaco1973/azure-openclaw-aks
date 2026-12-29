#!/bin/bash
# ==============================================================================
# check_env.sh - confirm the tools, the Azure login and the models
# ------------------------------------------------------------------------------
# Azure: a service principal in ARM_CLIENT_ID, ARM_CLIENT_SECRET,
#        ARM_SUBSCRIPTION_ID and ARM_TENANT_ID, which Terraform reads too. It
#        needs Owner, or Contributor plus User Access Administrator: the lab
#        gives roles to its own identities.
# ==============================================================================

set -euo pipefail

cd "$(dirname "$0")"

echo "NOTE: Checking for the required commands."
for cmd in az terraform jq docker kubectl python3 curl; do
  if ! command -v "${cmd}" > /dev/null 2>&1; then
    echo "ERROR: Required command not found: ${cmd}" >&2
    exit 1
  fi
done

docker info > /dev/null 2>&1 || {
  echo "ERROR: Can't reach Docker. Start it, or add this user to the docker" \
       "group." >&2
  exit 1
}
echo "NOTE: All required commands are available, and Docker is running."

for var in ARM_CLIENT_ID ARM_CLIENT_SECRET ARM_SUBSCRIPTION_ID ARM_TENANT_ID; do
  if [[ -z "${!var:-}" ]]; then
    echo "ERROR: ${var} is not set." >&2
    exit 1
  fi
done

if ! az login --service-principal --username "${ARM_CLIENT_ID}" \
    --password "${ARM_CLIENT_SECRET}" --tenant "${ARM_TENANT_ID}" \
    > /dev/null 2>&1; then
  echo "ERROR: Azure login failed. Check the ARM_ variables." >&2
  exit 1
fi
az account set --subscription "${ARM_SUBSCRIPTION_ID}"
echo "NOTE: Signed in to Azure."

# A new subscription has most of these switched off.
echo "NOTE: Checking Azure resource providers."
for ns in Microsoft.ContainerService Microsoft.ContainerRegistry \
          Microsoft.CognitiveServices Microsoft.KeyVault Microsoft.Network \
          Microsoft.Storage Microsoft.Compute Microsoft.ManagedIdentity; do
  state=$(az provider show -n "${ns}" --query registrationState -o tsv)
  if [[ "${state}" != "Registered" ]]; then
    echo "NOTE: Registering ${ns}. This can take a few minutes."
    az provider register -n "${ns}" --wait
  fi
done

# ==============================================================================
# MODELS
# A model in Azure's list can still fail to deploy: wrong version, retired, or
# no quota. Better to find out now than halfway through the build.
# ==============================================================================

source ./azure-config.sh

if ! azure_model_aliases | grep -qxF "${AZURE_PRIMARY}"; then
  echo "ERROR: AZURE_PRIMARY is '${AZURE_PRIMARY}', which is not in" \
       "AZURE_MODELS." >&2
  exit 1
fi

# The lab's own models use quota, which would fail this check on a rerun.
if az cognitiveservices account list -g openclaw-aks-rg \
    --query '[0].name' -o tsv 2> /dev/null | grep -q .; then
  echo "NOTE: The models are already deployed."
  exit 0
fi

echo "NOTE: Checking the models in ${AZURE_LOCATION}."
failed=0
for model in $(azure_model_checks); do
  if result=$(python3 ./probe_azure.py --check "${model}" \
      --location "${AZURE_LOCATION}" --sku "${AZURE_SKU}" 2>&1); then
    echo "NOTE: ${result}"
  else
    echo "ERROR: ${result}" >&2
    failed=1
  fi
done

if [[ "${failed}" -ne 0 ]]; then
  echo "ERROR: Run ./probe_azure.py to see what can be deployed, then update" \
       "azure-config.sh." >&2
  exit 1
fi
echo "NOTE: Every model in azure-config.sh can be deployed."
