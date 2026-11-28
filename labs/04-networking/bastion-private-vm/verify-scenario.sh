#!/usr/bin/env bash
set -euo pipefail
lab_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
source "$lab_dir/../../../scripts/common.sh"
export AZ104_STATE_PATH="${1:?Pass the state path.}"
[ "$(jq -er '.labId' "$AZ104_STATE_PATH")" = p06 ] || az104_fail 'Wrong lab state.'
export AZ104_SUBSCRIPTION_ID="$(jq -er '.subscriptionId' "$AZ104_STATE_PATH")"
export AZ104_RESOURCE_GROUP="$(jq -er '.resourceGroup' "$AZ104_STATE_PATH")" AZ104_LAB_ID=p06
az104_ownership
host=$(az104_az network bastion show -g "$AZ104_RESOURCE_GROUP" -n "$(az104_output bastionName)" -o json)
jq -e '.sku.name == "Developer" and (.virtualNetwork.id | length) > 0 and
  ((.ipConfigurations // []) | length) == 0 and
  (.networkAcls.ipRules | length) == 1 and (.networkAcls.ipRules[0].addressPrefix | endswith("/32"))' \
  <<< "$host" >/dev/null || az104_fail 'BLOCKED: expected free Developer, virtualNetwork and caller /32 ACL; never substitute a paid SKU.'
nic=$(az104_az network nic show --ids "$(az104_output nicId)" -o json)
jq -e 'all(.ipConfigurations[]; .publicIpAddress == null and (.privateIpAddress | length) > 0)' \
  <<< "$nic" >/dev/null || az104_fail 'Workload NIC must have private IPs only.'
pips=$(az104_az network public-ip list -g "$AZ104_RESOURCE_GROUP" -o json)
[ "$(jq 'length' <<< "$pips")" -eq 0 ] || az104_fail 'Unexpected public IP resource in this isolated lab.'
nsg=$(az104_az network nsg show -g "$AZ104_RESOURCE_GROUP" -n "$(az104_output nsgName)" -o json)
jq -e 'any(.securityRules[]; .access == "Allow" and .direction == "Inbound" and
  .sourceAddressPrefix == "VirtualNetwork" and .destinationPortRange == "22") and
  all(.securityRules[] | select(.direction == "Inbound" and .access == "Allow");
    .sourceAddressPrefix == "VirtualNetwork" and .destinationPortRange == "22")' \
  <<< "$nsg" >/dev/null || az104_fail 'Unexpected workload inbound permissions.'
printf '%s\n' 'Infrastructure verified: Developer SKU, browser /32 ACL, private-only VM NIC, no public IP resources.' \
  'Portal guest-login evidence PENDING/manual: CLI inspection cannot prove an interactive Bastion session.' \
  'VirtualNetwork SSH source is broader than Bastion-only. Keep this dedicated VNet unpeered.'
