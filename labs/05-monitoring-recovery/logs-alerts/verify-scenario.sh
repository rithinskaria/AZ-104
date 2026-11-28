#!/usr/bin/env bash
# GETs/KQL only. Query errors are failures, never converted into a success.
set -euo pipefail
lab_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
source "$lab_dir/../../../scripts/common.sh"
export AZ104_STATE_PATH="${1:?Pass the state path.}"
[ "$(jq -er '.labId' "$AZ104_STATE_PATH")" = p09 ] || az104_fail 'Wrong lab state.'
export AZ104_SUBSCRIPTION_ID="$(jq -er '.subscriptionId' "$AZ104_STATE_PATH")"
export AZ104_RESOURCE_GROUP="$(jq -er '.resourceGroup' "$AZ104_STATE_PATH")" AZ104_LAB_ID=p09
az104_ownership
vm_id=$(az104_output vmId); dcr_id=$(az104_output dcrId)
vm=$(az104_az vm show -g "$AZ104_RESOURCE_GROUP" -n "$(az104_output vmName)" -o json)
jq -e '.identity.type | contains("SystemAssigned")' <<< "$vm" >/dev/null || az104_fail 'VM system identity missing.'
status=$(az104_az vm extension show -g "$AZ104_RESOURCE_GROUP" --vm-name "$(az104_output vmName)" \
  -n AzureMonitorLinuxAgent --query provisioningState -o tsv)
[ "$status" = Succeeded ] || az104_fail 'AMA extension not Succeeded.'
dcr=$(az104_az resource show --ids "$dcr_id" --api-version 2023-03-11 -o json)
jq -e '.properties.dataSources as $s |
  ($s.syslog | length) == 1 and $s.syslog[0].facilityNames == ["local0"] and
  $s.syslog[0].streams == ["Microsoft-Syslog"] and
  $s.syslog[0].logLevels == ["Warning","Error","Critical","Alert","Emergency"] and
  (($s.performanceCounters // []) | length) == 0 and
  (($s.logFiles // []) | length) == 0 and (($s.extensions // []) | length) == 0' \
  <<< "$dcr" >/dev/null || az104_fail 'DCR is no longer the narrow lesson configuration.'
association=$(az104_az resource show --ids "$vm_id/providers/Microsoft.Insights/dataCollectionRuleAssociations/p09-syslog" \
  --api-version 2023-03-11 -o json)
jq -e --arg id "$dcr_id" '.properties.dataCollectionRuleId | ascii_downcase == ($id | ascii_downcase)' \
  <<< "$association" >/dev/null || az104_fail 'DCR association points elsewhere.'
workspace=$(az104_az monitor log-analytics workspace show -g "$AZ104_RESOURCE_GROUP" -n "$(az104_output workspaceName)" -o json)
jq -e '.sku.name == "PerGB2018" and .retentionInDays == 30 and .workspaceCapping.dailyQuotaGb == 0.1' \
  <<< "$workspace" >/dev/null || az104_fail 'Workspace retention/cap/SKU changed.'
heartbeat_query="union isfuzzy=true Heartbeat, (datatable(TimeGenerated:datetime, _ResourceId:string, Category:string)[]) | where TimeGenerated > ago(30m) and _ResourceId =~ '$vm_id' and Category == 'Azure Monitor Agent' | count"
syslog_query="union isfuzzy=true Syslog, (datatable(TimeGenerated:datetime, _ResourceId:string, Facility:string, ProcessName:string, SyslogMessage:string)[]) | where TimeGenerated > ago(30m) and _ResourceId =~ '$vm_id' and Facility == 'local0' and ProcessName == 'AZ104P09' and SyslogMessage contains 'az104-p09-checkpoint' | count"
query_url="https://api.loganalytics.azure.com/v1/workspaces/$(az104_output workspaceCustomerId)/query"
# A POST to the Logs query API is a READ, not an Azure configuration write.
# az rest avoids requiring the optional log-analytics CLI extension.
heartbeat_result=$(az104_az rest --method post --url "$query_url" --resource https://api.loganalytics.io \
  --body "$(jq -cn --arg query "$heartbeat_query" '{query:$query,timespan:"PT30M"}')" -o json)
event_result=$(az104_az rest --method post --url "$query_url" --resource https://api.loganalytics.io \
  --body "$(jq -cn --arg query "$syslog_query" '{query:$query,timespan:"PT30M"}')" -o json)
heartbeat=$(jq -er '.tables[0].rows[0][0] | numbers' <<< "$heartbeat_result")
events=$(jq -er '.tables[0].rows[0][0] | numbers' <<< "$event_result")
[[ "$heartbeat" =~ ^[0-9]+$ && "$events" =~ ^[0-9]+$ ]] || az104_fail 'Unexpected KQL count result; no ingestion claim made.'
enabled=$(az104_az monitor metrics alert show -g "$AZ104_RESOURCE_GROUP" -n "$(az104_output cpuAlertName)" --query enabled -o tsv)
printf 'Infrastructure verified. Last 30 min: AMA Heartbeat=%s, course Syslog=%s; CPU rule enabled=%s.\n' "$heartbeat" "$events" "$enabled"
if [ "$heartbeat" -gt 0 ] && [ "$events" -gt 0 ]; then
  printf '%s\n' 'Guest ingestion VERIFIED. Fired/Resolved history and optional notification/suppression evidence remain manual.'
else
  printf '%s\n' 'Guest ingestion PENDING: wait/check AMA + DCR/rsyslog and emit the learner event. No live outcome is inferred.'
fi
