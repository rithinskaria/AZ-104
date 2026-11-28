#!/usr/bin/env bash
# Read-only Azure checks. A local temporary download is removed on exit.
set -euo pipefail
lab_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
source "$lab_dir/../../../scripts/common.sh"
export AZ104_STATE_PATH="${1:?Pass the lab state path.}"
[ "$(jq -er '.labId' "$AZ104_STATE_PATH")" = p01 ] || az104_fail 'Expected p01 state.'
AZ104_SUBSCRIPTION_ID=$(jq -er '.subscriptionId' "$AZ104_STATE_PATH")
AZ104_RESOURCE_GROUP=$(jq -er '.resourceGroup' "$AZ104_STATE_PATH")
export AZ104_SUBSCRIPTION_ID AZ104_RESOURCE_GROUP AZ104_LAB_ID=p01
az104_ownership
account=$(az104_output storageAccountName)
container=$(az104_output containerName)
blob=$(az104_output blobName)
settings=$(az104_az storage account show --name "$account" --resource-group "$AZ104_RESOURCE_GROUP" --output json)
jq -e '.allowSharedKeyAccess == false and .allowBlobPublicAccess == false and
  .minimumTlsVersion == "TLS1_2" and .publicNetworkAccess == "Enabled" and .sku.name == "Standard_LRS" and
  (.enableHttpsTrafficOnly // .supportsHttpsTrafficOnly) == true' <<< "$settings" >/dev/null ||
  az104_fail 'Storage prerequisites differ from the documented baseline.'
protection=$(az104_az storage account blob-service-properties show --account-name "$account" \
  --resource-group "$AZ104_RESOURCE_GROUP" --output json)
jq -e '.isVersioningEnabled == true and .containerDeleteRetentionPolicy.enabled == true and
  .containerDeleteRetentionPolicy.days >= 7' <<< "$protection" >/dev/null ||
  az104_fail 'Blob versioning/container soft delete is not ready.'
access=$(az104_az storage container-rm show --storage-account "$account" --resource-group "$AZ104_RESOURCE_GROUP" \
  --name "$container" --query publicAccess --output tsv)
[ -z "$access" ] || [ "$access" = None ] || az104_fail 'The lab container must be private.'
temporary=$(mktemp -d)
trap 'rm -f -- "$temporary/current.txt"; rmdir -- "$temporary"' EXIT
az104_az storage blob download --account-name "$account" --container-name "$container" --name "$blob" \
  --auth-mode login --file "$temporary/current.txt" --no-progress --timeout 30 --output none
cmp -s "$lab_dir/samples/v1.txt" "$temporary/current.txt" ||
  az104_fail 'Current content is not v1. This is expected mid-exercise; finish the version/container restore, then verify again.'
printf 'Prerequisites and current v1 bytes verified. This also passes on initial setup: it does NOT prove that you performed either recovery. Keep the manual version/deleted-container checkpoints.\n'
