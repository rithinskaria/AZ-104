#!/usr/bin/env bash
# Read-only: Azure GET/list plus optional guest filesystem reads. Never prepares fixtures.
set -euo pipefail
lab_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
source "$lab_dir/../../../scripts/common.sh"
export AZ104_STATE_PATH="${1:?Pass the state path.}"
[ "$(jq -er '.labId' "$AZ104_STATE_PATH")" = p04 ] || az104_fail 'Wrong lab state.'
export AZ104_SUBSCRIPTION_ID="$(jq -er '.subscriptionId' "$AZ104_STATE_PATH")"
export AZ104_RESOURCE_GROUP="$(jq -er '.resourceGroup' "$AZ104_STATE_PATH")" AZ104_LAB_ID=p04
az104_ownership
vm=$(az104_output vmName); original=$(az104_output dataDiskId)
recovered=$(az104_output recoveredDiskName); snapshot=$(az104_output snapshotName)
model=$(az104_az vm show -g "$AZ104_RESOURCE_GROUP" -n "$vm" -o json)
jq -e --arg id "$original" \
  '[.storageProfile.dataDisks[] | select(.lun == 0 and (.managedDisk.id | ascii_downcase) == ($id | ascii_downcase))] | length == 1' \
  <<< "$model" >/dev/null || az104_fail 'Original data disk is no longer at LUN 0.'
disks=$(az104_az disk list -g "$AZ104_RESOURCE_GROUP" -o json)
snapshots=$(az104_az snapshot list -g "$AZ104_RESOURCE_GROUP" -o json)
if ! jq -e --arg name "$snapshot" 'any(.[]; .name == $name)' <<< "$snapshots" >/dev/null ||
   ! jq -e --arg name "$recovered" 'any(.[]; .name == $name)' <<< "$disks" >/dev/null; then
  printf '%s\n' 'Infrastructure verified. Scenario PENDING: snapshot and separate recovered disk are learner tasks.'
  exit 0
fi
snapshot_id=$(jq -er --arg name "$snapshot" --arg source "$original" \
  '.[] | select(.name == $name and (.creationData.sourceResourceId | ascii_downcase) == ($source | ascii_downcase)) | .id' <<< "$snapshots") ||
  az104_fail 'Snapshot is not sourced from the original managed disk.'
recovery_id=$(jq -er --arg name "$recovered" --arg source "$snapshot_id" \
  '.[] | select(.name == $name and (.creationData.sourceResourceId | ascii_downcase) == ($source | ascii_downcase)) | .id' <<< "$disks") ||
  az104_fail 'Recovered disk is not sourced from the expected snapshot.'
jq -e --arg id "$original" 'any(.[]; (.id | ascii_downcase) == ($id | ascii_downcase) and .diskSizeGb >= 16)' \
  <<< "$disks" >/dev/null || az104_fail 'Original disk has not grown to 16 GiB.'
lun=$(jq -er --arg id "$recovery_id" \
  '.storageProfile.dataDisks[] | select((.managedDisk.id | ascii_downcase) == ($id | ascii_downcase) and .lun > 0) | .lun' <<< "$model") ||
  az104_fail 'Recovered disk is not attached at a separate nonzero LUN.'
key="${AZ104_SSH_PRIVATE_KEY:-$HOME/.ssh/az104-p04}"
[ -f "$key" ] || az104_fail 'Control-plane progression is present, but the SSH private key is missing; checksum NOT verified.'
az104_require ssh
ssh -o BatchMode=yes -o ConnectTimeout=15 -o StrictHostKeyChecking=accept-new -i "$key" \
  "$(az104_output sshTarget)" "sudo python3 - verify $lun $recovered" < "$lab_dir/samples/data-disk.py"
