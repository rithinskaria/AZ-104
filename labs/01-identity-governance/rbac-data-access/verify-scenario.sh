#!/usr/bin/env bash
# Prerequisites only. NEVER creates the learner's Blob Data Reader assignment.
set -euo pipefail
lab_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
source "$lab_dir/../../../scripts/common.sh"
export AZ104_STATE_PATH="${1:?Pass the lab state path.}"
[ "$(jq -er '.labId' "$AZ104_STATE_PATH")" = p02 ] || az104_fail 'Expected p02 state.'
AZ104_SUBSCRIPTION_ID=$(jq -er '.subscriptionId' "$AZ104_STATE_PATH")
AZ104_RESOURCE_GROUP=$(jq -er '.resourceGroup' "$AZ104_STATE_PATH")
export AZ104_SUBSCRIPTION_ID AZ104_RESOURCE_GROUP AZ104_LAB_ID=p02
az104_ownership
account=$(az104_output storageAccountName)
principal=$(az104_output vmPrincipalId)
scope=$(az104_output resourceGroupScope)
settings=$(az104_az storage account show --name "$account" --resource-group "$AZ104_RESOURCE_GROUP" --output json)
jq -e '.allowSharedKeyAccess == false and .allowBlobPublicAccess == false and
  .minimumTlsVersion == "TLS1_2" and .publicNetworkAccess == "Enabled" and
  .networkRuleSet.defaultAction == "Allow"' <<< "$settings" >/dev/null ||
  az104_fail 'Storage prerequisites changed; keep networking open for authenticated API access.'
machine=$(az104_az vm show --name "$(az104_output vmName)" --resource-group "$AZ104_RESOURCE_GROUP" --output json)
jq -e --arg id "$principal" '.provisioningState == "Succeeded" and .identity.principalId == $id' \
  <<< "$machine" >/dev/null || az104_fail 'VM/system identity is not ready.'
roles=$(az104_az role assignment list --scope "$scope" --all --include-inherited --output json)
jq -e --arg id "$principal" 'any(.[]; .principalId == $id and
  (.roleDefinitionId | ascii_downcase | endswith("/acdd72a7-3385-48ef-bd42-f606fba81ae7")))' \
  <<< "$roles" >/dev/null || az104_fail 'The initial VM ARM Reader assignment was not found.'
exists=$(az104_az storage blob exists --account-name "$account" --container-name "$(az104_output containerName)" \
  --name "$(az104_output blobName)" --auth-mode login --timeout 15 --query exists --output tsv)
[ "$exists" = true ] || az104_fail 'Operator fixture missing; rerun after-deploy after reviewing RBAC.'
printf 'Infrastructure/fixture prerequisites verified. No learner role was granted. Run the VM IMDS probe before and after the manual role assignment to prove 200/403 and 200/200/403; this check does not prove either phase.\n'
