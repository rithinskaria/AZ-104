#!/usr/bin/env bash
# Real-deployment fixture only. Common what-if never invokes this hook.
set -euo pipefail
lab_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
source "$lab_dir/../../../scripts/common.sh"
export AZ104_STATE_PATH="${1:?Pass the state path.}"
[ "$(jq -er '.labId' "$AZ104_STATE_PATH")" = p08 ] || az104_fail 'Wrong lab state.'
export AZ104_SUBSCRIPTION_ID="$(jq -er '.subscriptionId' "$AZ104_STATE_PATH")"
export AZ104_RESOURCE_GROUP="$(jq -er '.resourceGroup' "$AZ104_STATE_PATH")" AZ104_LAB_ID=p08
az104_ownership
az104_require zip
app=$(az104_output appName)
temporary=$(mktemp -d)
remove_archives() {
  rm -f -- "$temporary/v1.zip" "$temporary/v2.zip"
  rmdir -- "$temporary"
}
trap remove_archives EXIT
for version in v1 v2; do
  # -j puts default.aspx and web.config at the ZIP root, not in a parent folder.
  zip -q -j "$temporary/$version.zip" "$lab_dir/samples/$version/default.aspx" "$lab_dir/samples/web.config"
done
# SCM basic authentication is disabled by Bicep. az webapp deploy uses Entra ID;
# never query publishing credentials/profiles or enable basic authentication.
az104_az webapp deploy -g "$AZ104_RESOURCE_GROUP" -n "$app" --type zip \
  --src-path "$temporary/v1.zip" --clean true --restart true --timeout 600000 -o none
az104_az webapp deploy -g "$AZ104_RESOURCE_GROUP" -n "$app" --slot staging --type zip \
  --src-path "$temporary/v2.zip" --clean true --restart true --timeout 600000 -o none
printf '%s\n' 'Prepared v1 in production and v2 in staging using Entra-authenticated ZIP deployment.' \
  'Temporary ZIPs are removed on exit. Warmup, swap and rollback are learner tasks, NOT setup.'
