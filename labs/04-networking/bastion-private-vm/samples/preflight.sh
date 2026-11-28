#!/usr/bin/env bash
# No registration, creation, SKU upgrade or paid fallback.
set -euo pipefail
location="${1:-eastus2}"
case "$location" in
  eastus2|westus|northeurope|westeurope|australiaeast) ;;
  *) printf 'BLOCKED: %s is outside this lab Developer-region allowlist. No paid fallback.\n' "$location" >&2; exit 2 ;;
esac
command -v az >/dev/null 2>&1 || { printf '%s\n' 'BLOCKED: Azure CLI missing.' >&2; exit 2; }
for provider in Microsoft.Network Microsoft.Compute; do
  state=$(az provider show --namespace "$provider" --query registrationState -o tsv --only-show-errors)
  [ "$state" = Registered ] || { printf 'BLOCKED: %s not registered; ask the subscription administrator.\n' "$provider" >&2; exit 2; }
done
printf 'Region guard passed: %s. Developer availability is still subject to subscription restrictions; run what-if.\n' "$location"
