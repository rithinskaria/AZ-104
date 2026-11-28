#!/usr/bin/env bash
set -euo pipefail
lab_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
source "$lab_dir/../../../scripts/common.sh"
export AZ104_STATE_PATH="${1:?Pass the state path.}"
[ "$(jq -er '.labId' "$AZ104_STATE_PATH")" = p04 ] || az104_fail 'Wrong lab state.'
export AZ104_SUBSCRIPTION_ID="$(jq -er '.subscriptionId' "$AZ104_STATE_PATH")"
export AZ104_RESOURCE_GROUP="$(jq -er '.resourceGroup' "$AZ104_STATE_PATH")" AZ104_LAB_ID=p04
az104_ownership
vm=$(az104_output vmName)
disk=$(az104_output dataDiskName)
model=$(az104_az vm show --resource-group "$AZ104_RESOURCE_GROUP" --name "$vm" --output json)
jq -e --arg disk "$disk" \
  '[.storageProfile.dataDisks[] | select(.lun == 0 and .name == $disk and .diskSizeGb == 8)] | length == 1' \
  <<< "$model" >/dev/null || az104_fail 'Expected exactly the named 8-GiB data disk at LUN 0.'
printf '%s\n' 'Infrastructure ready. Setup did NOT format/mount a disk or create a snapshot.' \
  'Follow README: inspect IMDS + Azure LUN alias, explicitly initialize the blank disk, then snapshot.'
