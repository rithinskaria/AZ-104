#!/usr/bin/env bash
# Does not emit logger events, start CPU load, enable alerts or send notifications.
set -euo pipefail
lab_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
source "$lab_dir/../../../scripts/common.sh"
export AZ104_STATE_PATH="${1:?Pass the state path.}"
[ "$(jq -er '.labId' "$AZ104_STATE_PATH")" = p09 ] || az104_fail 'Wrong lab state.'
export AZ104_SUBSCRIPTION_ID="$(jq -er '.subscriptionId' "$AZ104_STATE_PATH")"
export AZ104_RESOURCE_GROUP="$(jq -er '.resourceGroup' "$AZ104_STATE_PATH")" AZ104_LAB_ID=p09
az104_ownership
status=$(az104_az vm extension show -g "$AZ104_RESOURCE_GROUP" --vm-name "$(az104_output vmName)" \
  -n AzureMonitorLinuxAgent --query provisioningState -o tsv)
[ "$status" = Succeeded ] || az104_fail 'AMA extension is not Succeeded yet.'
printf '%s\n' 'AMA infrastructure ready; allow 10-15 minutes for initial DCR download and ingestion.' \
  'Setup emits NO teaching event/load and adds NO recipients. CPU alert is disabled unless explicitly opted in.' \
  'Verify Heartbeat, send the one local0.warning event, then enable and exercise the CPU rule manually.'
