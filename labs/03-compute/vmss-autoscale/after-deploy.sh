#!/usr/bin/env bash
set -euo pipefail
lab_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
source "$lab_dir/../../../scripts/common.sh"
export AZ104_STATE_PATH="${1:?Pass the state path.}"
[ "$(jq -er '.labId' "$AZ104_STATE_PATH")" = p05 ] || az104_fail 'Wrong lab state.'
export AZ104_SUBSCRIPTION_ID="$(jq -er '.subscriptionId' "$AZ104_STATE_PATH")"
export AZ104_RESOURCE_GROUP="$(jq -er '.resourceGroup' "$AZ104_STATE_PATH")" AZ104_LAB_ID=p05
az104_ownership
enabled=$(az104_az monitor autoscale show -g "$AZ104_RESOURCE_GROUP" -n "$(az104_output autoscaleName)" --query enabled -o tsv)
printf 'Infrastructure ready; autoscale enabled=%s. Cloud-init may need another 2-5 minutes.\n' "$enabled"
printf '%s\n' 'Setup starts no CPU load and performs no scaling. Complete the manual one-to-two baseline first.' \
  'SSH keys are configured, but there is NO public SSH/NAT endpoint. Use Run Command for the bounded learner load.'
