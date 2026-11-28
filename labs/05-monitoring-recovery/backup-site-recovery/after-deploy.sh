#!/usr/bin/env bash
set -euo pipefail
lab_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
source "$lab_dir/../../../scripts/common.sh"
export AZ104_STATE_PATH="$1"
vm=$(az104_output virtualMachineName)
kernel='6.8.0-1070-azure'
prepare_kernel() {
  az104_az vm run-command invoke --resource-group "$AZ104_RESOURCE_GROUP" --name "$vm" \
    --command-id RunShellScript --scripts "@$lab_dir/infra/prepare-asr-kernel.sh" --output json |
    jq -er '[.value[].message] | join("\n")'
}
result=$(prepare_kernel)
if [[ "$result" == *AZ104_ASR_REBOOT_REQUIRED:* ]]; then
  printf 'Trial-booting the supported kernel; the original kernel remains installed.\n'
  az104_az vm restart --resource-group "$AZ104_RESOURCE_GROUP" --name "$vm" --output none
  ready=false
  for attempt in $(seq 1 36); do
    status=$(az104_az vm get-instance-view --resource-group "$AZ104_RESOURCE_GROUP" --name "$vm" --query 'vmAgent.statuses[0].displayStatus' --output tsv)
    if [ "$status" = Ready ]; then ready=true; break; fi
    printf 'Waiting for the VM agent after reboot (%s/36).\n' "$attempt"
    sleep 5
  done
  "$ready" || az104_fail 'VM agent did not become ready after the trial reboot.'
  result=$(prepare_kernel)
fi
[[ "$result" == *"AZ104_ASR_KERNEL_READY:$kernel"* ]] ||
  az104_fail "Running kernel was not verified as $kernel. ASR must not be enabled."
printf 'Verified running kernel: %s. Configure Backup/ASR during the learner tasks.\n' "$kernel"
