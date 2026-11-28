#!/usr/bin/env bash
set -euo pipefail
lab_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
source "$lab_dir/../../../scripts/common.sh"
export AZ104_STATE_PATH="$1"
account=$(az104_output storageAccountName)
for attempt in $(seq 1 30); do
  if error=$(az104_az storage blob upload --account-name "$account" --container-name images \
    --name golden-retriever.jpg --file "$lab_dir/infra/golden-retriever.jpg" \
    --content-type image/jpeg --auth-mode login --overwrite --output none 2>&1); then
    printf 'Uploaded the one CC0 image with Entra authentication.\n'
    exit 0
  fi
  if [[ "$error" != *AuthorizationPermissionMismatch* && "$error" != *AuthorizationFailure* ]]; then
    az104_fail "Image upload failed: $error"
  fi
  [ "$attempt" -lt 30 ] || az104_fail "Storage authorization did not propagate: $error"
  printf 'Waiting for Storage role/network propagation (%s/30).\n' "$attempt" >&2
  sleep 10
done
