#!/bin/bash
# ==============================================================================
# get_password.sh - print the application URL and the lab logins
# ------------------------------------------------------------------------------
# Usage:
#   ./get_password.sh            print the URL and every user's password
#   ./get_password.sh <user>     print only that user's password
#
# Users:
#   edavis, akumar    the demo users
#   jsmith, rpatel    also see ShinyProxy's admin page; validate.sh signs in
#                     as them and restarts any session they have open
#   admin             AD "Admin" domain admin; cannot use the web page
# ==============================================================================

set -euo pipefail

RG="openclaw-aks-rg"
USERS=(edavis akumar jsmith rpatel admin)

# Otherwise an expired login looks like a lab that isn't there.
if ! az account show > /dev/null 2>&1; then
  echo "ERROR: Not signed in to Azure. Run ./check_env.sh to sign in." >&2
  exit 1
fi

vault=$(az keyvault list -g "${RG}" --query '[0].name' -o tsv 2> /dev/null) \
  || vault=""

password_for() {
  az keyvault secret show --vault-name "${vault}" --name "$1-credentials" \
    --query value -o tsv | jq -r .password
}

if [[ $# -eq 0 ]]; then
  host=$(az network public-ip show -g "${RG}" -n openclaw-aks-gateway-pip \
    --query dnsSettings.fqdn -o tsv 2> /dev/null) || host=""
  printf "%-8s %s\n\n" "URL" "${host:+https://}${host:-(not found)}"
  for user in "${USERS[@]}"; do
    printf "%-8s %s\n" "${user}" \
      "$(password_for "${user}" 2>/dev/null || echo '(not found)')"
  done
  exit 0
fi

user="$1"
if [[ " ${USERS[*]} " != *" ${user} "* ]]; then
  echo "ERROR: Unknown user '${user}'. Known users: ${USERS[*]}" >&2
  exit 1
fi

password_for "${user}"
