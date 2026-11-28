#!/usr/bin/env bash
# No key retrieval, policy changes, SAS generation or SAS URL persistence.
set -euo pipefail
lab_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
source "$lab_dir/../../../scripts/common.sh"
export AZ104_STATE_PATH="${1:?Pass the lab state path.}"
[ "$(jq -er '.labId' "$AZ104_STATE_PATH")" = p07 ] || az104_fail 'Expected p07 state.'
AZ104_SUBSCRIPTION_ID=$(jq -er '.subscriptionId' "$AZ104_STATE_PATH")
AZ104_RESOURCE_GROUP=$(jq -er '.resourceGroup' "$AZ104_STATE_PATH")
export AZ104_SUBSCRIPTION_ID AZ104_RESOURCE_GROUP AZ104_LAB_ID=p07
az104_ownership
account=$(az104_output storageAccountName)
container=$(az104_output containerName)
settings=$(az104_az storage account show --name "$account" --resource-group "$AZ104_RESOURCE_GROUP" --output json)
jq -e '.allowSharedKeyAccess == true and .allowBlobPublicAccess == false and
  .minimumTlsVersion == "TLS1_2" and .publicNetworkAccess == "Enabled" and .sku.name == "Standard_LRS"' \
  <<< "$settings" >/dev/null || az104_fail 'Storage differs from the documented service-SAS teaching exception.'
access=$(az104_az storage container-rm show --storage-account "$account" --resource-group "$AZ104_RESOURCE_GROUP" \
  --name "$container" --query publicAccess --output tsv)
[ -z "$access" ] || [ "$access" = None ] || az104_fail 'The lab container must be private.'
exists=$(az104_az storage blob exists --account-name "$account" --container-name "$container" \
  --name "$(az104_output blobName)" --auth-mode login --timeout 15 --query exists --output tsv)
[ "$exists" = true ] || az104_fail 'Fixture missing; review and rerun the OAuth after-deploy hook.'
printf 'Private fixture prerequisites verified using OAuth. No SAS/key was obtained. Only your manual same-URL 200 -> 403 and denied PUT checkpoints prove issuance/revocation.\n'
