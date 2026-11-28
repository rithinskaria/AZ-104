#!/usr/bin/env bash
# Select only non-secret properties; never request keys or persist an ACI resource body.
set -euo pipefail
lab_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
source "$lab_dir/../../../scripts/common.sh"
export AZ104_STATE_PATH="${1:?Pass the lab state path.}"
[ "$(jq -er '.labId' "$AZ104_STATE_PATH")" = p10 ] || az104_fail 'Expected p10 state.'
AZ104_SUBSCRIPTION_ID=$(jq -er '.subscriptionId' "$AZ104_STATE_PATH")
AZ104_RESOURCE_GROUP=$(jq -er '.resourceGroup' "$AZ104_STATE_PATH")
export AZ104_SUBSCRIPTION_ID AZ104_RESOURCE_GROUP AZ104_LAB_ID=p10
az104_ownership
account=$(az104_output storageAccountName)
settings=$(az104_az storage account show --name "$account" --resource-group "$AZ104_RESOURCE_GROUP" \
  --query '{sharedKey:allowSharedKeyAccess,anonymous:allowBlobPublicAccess,tls:minimumTlsVersion,sku:sku.name}' --output json)
jq -e '.sharedKey == true and .anonymous == false and .tls == "TLS1_2" and .sku == "Standard_LRS"' \
  <<< "$settings" >/dev/null || az104_fail 'Storage differs from the Azure Files mount teaching exception.'
share=$(az104_az storage share-rm show --resource-group "$AZ104_RESOURCE_GROUP" --storage-account "$account" \
  --name "$(az104_output fileShareName)" --query '{protocol:enabledProtocols,quota:shareQuota}' --output json)
jq -e '.protocol == "SMB" and .quota >= 1 and .quota <= 5' <<< "$share" >/dev/null ||
  az104_fail 'The bounded SMB share is not ready.'
machine=$(az104_az container show --resource-group "$AZ104_RESOURCE_GROUP" --name "$(az104_output containerGroupName)" \
  --query '{state:provisioningState,runtime:instanceView.state,os:osType,root:containers[0].securityContext.runAsUser,mount:containers[0].volumeMounts[0].mountPath}' --output json)
jq -e --arg mount "$(az104_output mountPath)" '.state == "Succeeded" and .runtime == "Running" and
  .os == "Linux" and .root == 0 and .mount == $mount' <<< "$machine" >/dev/null ||
  az104_fail 'ACI/root/mount prerequisites are not ready. Inspect non-secret state/events; do not change SKU automatically.'
printf 'ACI/share prerequisites verified without retrieving a key. This does NOT prove persistence or inspect learner files. Run the interactive checksum check and compare your pre-deletion outside record.\n'
