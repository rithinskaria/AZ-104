#!/usr/bin/env bash
set -euo pipefail
lab_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
source "$lab_dir/../../../scripts/common.sh"
export AZ104_STATE_PATH="${1:?Pass the state path.}"
[ "$(jq -er '.labId' "$AZ104_STATE_PATH")" = p05 ] || az104_fail 'Wrong lab state.'
export AZ104_SUBSCRIPTION_ID="$(jq -er '.subscriptionId' "$AZ104_STATE_PATH")"
export AZ104_RESOURCE_GROUP="$(jq -er '.resourceGroup' "$AZ104_STATE_PATH")" AZ104_LAB_ID=p05
az104_ownership
az104_require curl
model=$(az104_az vmss show -g "$AZ104_RESOURCE_GROUP" -n "$(az104_output vmssName)" -o json)
jq -e '.orchestrationMode == "Uniform" and .overprovision == false and
  .sku.capacity >= 1 and .sku.capacity <= 2 and .upgradePolicy.mode == "Manual" and
  all(.virtualMachineProfile.networkProfile.networkInterfaceConfigurations[].ipConfigurations[];
    .publicIpAddressConfiguration == null)' <<< "$model" >/dev/null ||
  az104_fail 'VMSS is no longer the bounded/private-management Uniform baseline.'
capacity=$(jq -er '.sku.capacity' <<< "$model")
instances=$(az104_az vmss list-instances -g "$AZ104_RESOURCE_GROUP" -n "$(az104_output vmssName)" -o json)
[ "$(jq 'length' <<< "$instances")" -eq "$capacity" ] || az104_fail 'Scale operation still converging; retry when instance count equals capacity.'
jq -e 'all(.[]; .provisioningState == "Succeeded" and (.osProfile.computerName | length) > 0)' \
  <<< "$instances" >/dev/null || az104_fail 'Not all VMSS instances have provisioned.'
lb=$(az104_az network lb show -g "$AZ104_RESOURCE_GROUP" -n "$(az104_output loadBalancerName)" -o json)
jq -e '(.outboundRules | length) == 1 and
  any(.loadBalancingRules[]; .frontendPort == 80 and .disableOutboundSnat == true) and
  any(.probes[]; .port == 80 and .requestPath == "/healthz") and
  ((.inboundNatPools // []) | length) == 0 and ((.inboundNatRules // []) | length) == 0' \
  <<< "$lb" >/dev/null || az104_fail 'Expected HTTP/probe/explicit outbound rule and NO management NAT.'
autoscale=$(az104_az monitor autoscale show -g "$AZ104_RESOURCE_GROUP" -n "$(az104_output autoscaleName)" -o json)
jq -e '(.profiles | length) == 1 and .profiles[0].capacity.minimum == "1" and
  .profiles[0].capacity.maximum == "2" and .profiles[0].capacity.default == "1" and
  (.profiles[0].rules | length) == 2' <<< "$autoscale" >/dev/null ||
  az104_fail 'Autoscale bounds/rules changed.'
observed=''
for ((attempt=0; attempt<24; attempt++)); do
  body=$(curl --fail --silent --show-error --connect-timeout 5 --max-time 10 \
    -H 'Connection: close' "$(az104_output webUrl)") ||
    az104_fail 'HTTP not ready: inspect cloud-init and probe health, then retry.'
  identity=$(jq -er 'select(.course == "AZ-104" and .release == "v1") | .instance | select(type == "string" and length > 0)' <<< "$body") ||
    az104_fail 'HTTP response is not the expected course application.'
  jq -e --arg identity "$identity" 'any(.[]; .osProfile.computerName == $identity)' \
    <<< "$instances" >/dev/null || az104_fail 'HTTP identity is not one of the provisioned instances.'
  observed=$(printf '%s\n%s\n' "$observed" "$identity" | sed '/^$/d' | sort -u)
  count=$(printf '%s\n' "$observed" | wc -l | tr -d ' ')
  [ "$count" -ge "$capacity" ] && break
  sleep 1
done
printf 'Infrastructure verified: capacity=%s, autoscale enabled=%s. Observed identities:\n%s\n' \
  "$capacity" "$(jq -r '.enabled' <<< "$autoscale")" "$observed"
if [ "$count" -lt "$capacity" ]; then
  printf '%s\n' 'Distribution evidence PENDING: sampling did not see every instance. LB uses a flow hash, NOT round robin.'
elif [ "$capacity" -eq 1 ]; then
  printf '%s\n' 'One-instance baseline observed. Manual scale-out/autoscale history remains a learner task.'
else
  printf '%s\n' 'Two distinct current web instances observed. This alone does NOT prove CPU autoscale caused the change; inspect Run history.'
fi
