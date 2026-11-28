#!/usr/bin/env bash
set -euo pipefail
lab_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
source "$lab_dir/../../../scripts/common.sh"
export AZ104_STATE_PATH="${1:?Pass the lab state path.}"
[ "$(jq -er '.labId' "$AZ104_STATE_PATH")" = p02 ] || az104_fail 'Expected p02 state.'
AZ104_SUBSCRIPTION_ID=$(jq -er '.subscriptionId' "$AZ104_STATE_PATH")
AZ104_RESOURCE_GROUP=$(jq -er '.resourceGroup' "$AZ104_STATE_PATH")
export AZ104_SUBSCRIPTION_ID AZ104_RESOURCE_GROUP
export AZ104_LAB_ID=p02
az104_ownership
account=$(az104_output storageAccountName)
container=$(az104_output containerName)
blob=$(az104_output blobName)
attempt=1
while [ "$attempt" -le 18 ]; do
  printf 'Operator OAuth fixture readiness attempt %s/18 (10-second retry interval).\n' "$attempt"
  if exists=$(az104_az storage blob exists --account-name "$account" --container-name "$container" \
      --name "$blob" --auth-mode login --timeout 15 --query exists --output tsv); then
    if [ "$exists" = true ]; then
      printf 'Fixture exists; no learner role or data was changed.\n'
      exit 0
    fi
    if [ "$exists" = false ] && az104_az storage blob upload --account-name "$account" \
        --container-name "$container" --name "$blob" --file "$lab_dir/samples/message.txt" \
        --auth-mode login --overwrite false --no-progress --content-type text/plain \
        --timeout 15 --output none; then
      printf 'Operator uploaded the fixture. The VM still has no Blob Data Reader grant from setup.\n'
      exit 0
    fi
  fi
  [ "$attempt" -eq 18 ] || sleep 10
  attempt=$((attempt + 1))
done
az104_fail 'Operator OAuth upload remains unavailable. Review RBAC/errors and rerun this hook later. No VM data role or key fallback was added.'
