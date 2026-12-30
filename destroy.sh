#!/bin/bash
# ==============================================================================
# destroy.sh - tear the lab down, then check nothing is left
# ==============================================================================

set -euo pipefail

cd "$(dirname "$0")"
./check_env.sh > /dev/null

RG="openclaw-aks-rg"
CLUSTER="openclaw-aks"
NS="openclaw"

source ./azure-config.sh
azure_export_tf_vars

# Azure sometimes accepts a request and never answers. Left alone, az waits
# five minutes and then fails, so cut it short and ask again.
az_retry() {
  local try
  for try in 1 2 3 4 5; do
    timeout 60 az "$@" && return 0
    echo "NOTE: Azure did not answer (try ${try} of 5)." >&2
    sleep 5
  done
  return 1
}

# Names with a random part, noted while the state still has them.
suffix=$(terraform -chdir=01-directory output -raw suffix 2> /dev/null) \
  || suffix=""
dc_rg=$(terraform -chdir=01-directory output -raw dc_resource_group \
  2> /dev/null) || dc_rg=""

# ==============================================================================
# SESSIONS AND APPS
# While a pod mounts the file share, Kubernetes won't delete the claim and
# Terraform waits on it forever. So ShinyProxy goes first, then its sessions.
# ==============================================================================
# A list, not a lookup: a failed lookup would pass for "no cluster".
found=$(az_retry aks list --query "[?name=='${CLUSTER}'].name" -o tsv)
if [[ -n "${found}" ]]; then
  echo "NOTE: Stopping ShinyProxy and removing session pods..."
  KUBECONFIG=$(mktemp)
  export KUBECONFIG
  trap 'rm -f "${KUBECONFIG}"' EXIT
  az_retry aks get-credentials -g "${RG}" -n "${CLUSTER}" \
    --overwrite-existing > /dev/null
  kubectl -n "${NS}" delete deployment shinyproxy \
    --ignore-not-found --wait=true --timeout=180s
  kubectl -n "${NS}" delete pod -l openanalytics.eu/sp-proxied-app=true \
    --ignore-not-found --wait=true --timeout=300s

  echo "NOTE: Destroying 05-shinyproxy..."
  terraform -chdir=05-shinyproxy init
  terraform -chdir=05-shinyproxy destroy -auto-approve
else
  echo "NOTE: Cluster ${CLUSTER} not found; skipping 05-shinyproxy."
fi

# ==============================================================================
# EVERYTHING ELSE
# ==============================================================================
for phase in 04-aks 03-images 02-storage 01-directory; do
  echo "NOTE: Destroying ${phase}..."
  terraform -chdir="${phase}" init
  terraform -chdir="${phase}" destroy -auto-approve
done

# ==============================================================================
# LEFTOVERS
# Asks Azure, not Terraform. Fails if Azure can't be asked: no answer must not
# look like "nothing left".
# ==============================================================================
leftovers() {
  local rg out
  for rg in "${RG}" openclaw-aks-nodes-rg ${dc_rg}; do
    out=$(az group exists -n "${rg}") || return 1
    [[ "${out}" == "false" ]] || echo "resource group ${rg}"
  done
  # Deleted, but still holding a name or model quota until purged.
  if [[ -n "${suffix}" ]]; then
    az keyvault list-deleted --resource-type vault \
      --query "[?name=='openclaw-kv-${suffix}'].id" -o tsv || return 1
    az cognitiveservices account list-deleted \
      --query "[?name=='openclaw-ai-${suffix}'].id" -o tsv || return 1
  fi
}

echo "NOTE: Checking for anything the lab left behind."
left="could not ask Azure"
for _ in $(seq 1 12); do
  left=$(leftovers) || left="could not ask Azure"
  [[ -z "${left}" ]] && break
  sleep 15
done

if [[ -n "${left}" ]]; then
  echo "ERROR: Still present: ${left}" >&2
  exit 1
fi
echo "NOTE: Nothing left in Azure. Teardown complete."
