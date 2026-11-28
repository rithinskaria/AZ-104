#!/usr/bin/env bash
set -euo pipefail
lab_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
source "$lab_dir/../../../scripts/common.sh"
export AZ104_STATE_PATH="${1:?Pass the lab state path.}"
[ "$(jq -er '.labId' "$AZ104_STATE_PATH")" = p03 ] || az104_fail 'Expected p03 state.'
AZ104_SUBSCRIPTION_ID=$(jq -er '.subscriptionId' "$AZ104_STATE_PATH")
AZ104_RESOURCE_GROUP=$(jq -er '.resourceGroup' "$AZ104_STATE_PATH")
export AZ104_SUBSCRIPTION_ID AZ104_RESOURCE_GROUP AZ104_LAB_ID=p03
az104_ownership
scope=$(az104_output resourceGroupScope)
for output in auditAssignmentName inheritAssignmentName locationAssignmentName; do
  name=$(az104_output "$output")
  assignment=$(az104_az policy assignment show --name "$name" --scope "$scope" --output json)
  jq -e --arg scope "$scope" '(.scope | ascii_downcase) == ($scope | ascii_downcase) and
    (.enforcementMode == "DoNotEnforce" or .enforcementMode == "Default") and
    (.policyDefinitionId | startswith("/providers/Microsoft.Authorization/policyDefinitions/"))' \
    <<< "$assignment" >/dev/null || az104_fail 'A lab assignment is not RG-scoped against a built-in definition.'
  printf '%s: %s\n' "$name" "$(jq -r '.enforcementMode' <<< "$assignment")"
done
az104_az storage account show --name "$(az104_output storageAccountName)" --resource-group "$AZ104_RESOURCE_GROUP" \
  --query '{name:name,projectTag:tags.project,sharedKey:allowSharedKeyAccess}' --output json
printf 'Prerequisites inspected without enforcing policies, starting remediation or removing locks. Manual policy-state, inherited-tag, RequestDisallowedByPolicy and ScopeLocked checkpoints are still required; compliance evaluation is asynchronous.\n'
