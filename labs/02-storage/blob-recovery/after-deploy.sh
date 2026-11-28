#!/usr/bin/env bash
# Bash 3.2+. Called only after a real deployment; never by what-if.
set -euo pipefail
lab_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
source "$lab_dir/../../../scripts/common.sh"
export AZ104_STATE_PATH="${1:?Pass the lab state path.}"
[ "$(jq -er '.labId' "$AZ104_STATE_PATH")" = p01 ] || az104_fail 'Expected p01 state.'
AZ104_SUBSCRIPTION_ID=$(jq -er '.subscriptionId' "$AZ104_STATE_PATH")
AZ104_RESOURCE_GROUP=$(jq -er '.resourceGroup' "$AZ104_STATE_PATH")
export AZ104_SUBSCRIPTION_ID AZ104_RESOURCE_GROUP
export AZ104_LAB_ID=p01
az104_ownership
account=$(az104_output storageAccountName)
container=$(az104_output containerName)
blob=$(az104_output blobName)

# Do not overwrite learner work on redeployment. All data commands explicitly use OAuth.
attempt=1
while [ "$attempt" -le 18 ]; do
  printf 'OAuth fixture readiness attempt %s/18 (10-second retry interval).\n' "$attempt"
  if exists=$(az104_az storage blob exists --account-name "$account" --container-name "$container" \
      --name "$blob" --auth-mode login --timeout 15 --query exists --output tsv); then
    if [ "$exists" = true ]; then
      printf 'Fixture already exists; learner content and versions were not changed.\n'
      exit 0
    fi
    if [ "$exists" = false ] && az104_az storage blob upload --account-name "$account" \
        --container-name "$container" --name "$blob" --file "$lab_dir/samples/v1.txt" \
        --auth-mode login --overwrite false --no-progress --content-type text/plain \
        --timeout 15 --output none; then
      printf 'Uploaded v1 with the signed-in user and container-scoped data role.\n'
      exit 0
    fi
  fi
  [ "$attempt" -eq 18 ] || sleep 10
  attempt=$((attempt + 1))
done
az104_fail 'OAuth fixture upload is still unavailable. Review the errors and RBAC propagation; rerun this hook later. No key fallback was attempted.'
