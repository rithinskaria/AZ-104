#!/usr/bin/env bash
# Only GETs and HTTP reads; does not deploy, swap or reset releases.
set -euo pipefail
lab_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
source "$lab_dir/../../../scripts/common.sh"
export AZ104_STATE_PATH="${1:?Pass the state path.}"
[ "$(jq -er '.labId' "$AZ104_STATE_PATH")" = p08 ] || az104_fail 'Wrong lab state.'
export AZ104_SUBSCRIPTION_ID="$(jq -er '.subscriptionId' "$AZ104_STATE_PATH")"
export AZ104_RESOURCE_GROUP="$(jq -er '.resourceGroup' "$AZ104_STATE_PATH")" AZ104_LAB_ID=p08
az104_ownership
az104_require curl
app=$(az104_output appName); app_id=$(az104_output appId)
production_url=$(az104_output productionUrl); staging_url=$(az104_output stagingUrl)
actual=$(az104_az webapp show -g "$AZ104_RESOURCE_GROUP" -n "$app" -o json)
[ "https://$(jq -er '.defaultHostName' <<< "$actual")/" = "$production_url" ] ||
  az104_fail 'Production hostname changed.'
jq -e '.httpsOnly == true' <<< "$actual" >/dev/null || az104_fail 'Production HTTPS-only is disabled.'
for slot in production staging; do
  scope="$app_id"
  if [ "$slot" = staging ]; then scope="$app_id/slots/staging"; fi
  # Bash 3.2 with nounset cannot safely expand an empty array: branch explicitly.
  if [ "$slot" = staging ]; then
    config=$(az104_az webapp config show -g "$AZ104_RESOURCE_GROUP" -n "$app" --slot staging -o json)
    site=$(az104_az webapp show -g "$AZ104_RESOURCE_GROUP" -n "$app" --slot staging -o json)
    jq -e '.httpsOnly == true' <<< "$site" >/dev/null || az104_fail 'Staging HTTPS-only is disabled.'
  else
    config=$(az104_az webapp config show -g "$AZ104_RESOURCE_GROUP" -n "$app" -o json)
  fi
  jq -e '.ftpsState == "Disabled" and .minTlsVersion == "1.2" and .scmMinTlsVersion == "1.2"' \
    <<< "$config" >/dev/null || az104_fail "$slot: expected FTP disabled and TLS 1.2 on app + SCM."
  for method in ftp scm; do
    policy=$(az104_az resource show --ids "$scope/basicPublishingCredentialsPolicies/$method" --api-version 2024-11-01 -o json)
    jq -e '.properties.allow == false' <<< "$policy" >/dev/null || az104_fail "$slot: $method basic publishing is enabled."
  done
done
sticky=$(az104_az resource show --ids "$app_id/config/slotConfigNames" --api-version 2024-11-01 -o json)
jq -e '.properties.appSettingNames | index("LAB_SLOT") != null' <<< "$sticky" >/dev/null ||
  az104_fail 'LAB_SLOT is no longer slot-sticky.'
production=$(curl --fail --silent --show-error --connect-timeout 10 --max-time 60 "$production_url")
staging=$(curl --fail --silent --show-error --connect-timeout 10 --max-time 60 "$staging_url")
printf '%s' "$production" | grep -Fq '<p id="slot-label">production</p>' || az104_fail 'Production lost its sticky setting.'
printf '%s' "$staging" | grep -Fq '<p id="slot-label">staging</p>' || az104_fail 'Staging lost its sticky setting.'
prod_release=$(printf '%s' "$production" | sed -n 's/.*name="az104-release" content="\([^"]*\)".*/\1/p')
stage_release=$(printf '%s' "$staging" | sed -n 's/.*name="az104-release" content="\([^"]*\)".*/\1/p')
case "$prod_release/$stage_release" in
  v1/v2) printf '%s\n' 'Baseline OR rollback observed: production=v1, staging=v2. Swap history is not inferred.' ;;
  v2/v1) printf '%s\n' 'Swapped mapping verified: production=v2, staging=v1.' ;;
  *) az104_fail "Unexpected release mapping: $prod_release/$stage_release. Check asset deployment." ;;
esac
printf 'Verified HTTPS/TLS/basic-auth policies, sticky labels and unchanged production hostname: %s\n' "$production_url"
