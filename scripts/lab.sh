#!/usr/bin/env bash
set -euo pipefail
script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
source "$script_dir/common.sh"
action="${1:-}"; lab_dir="${2:-}"
[ -n "$action" ] && [ -d "$lab_dir" ] || az104_fail 'Usage: lab.sh deploy|verify|cleanup LAB_DIRECTORY --resource-group NAME [options]'
shift 2
resource_group=''; location=''; location_set=false; subscription=''; source_ip=''; vm_size=''
parameters_file=''; preview=false; allow_paid=false; confirmed=false
while [ "$#" -gt 0 ]; do
  case "$1" in
    --resource-group|--location|--subscription|--allowed-ssh-ip|--vm-size|--parameters)
      [ "$#" -ge 2 ] || az104_fail "Missing value for $1."
      case "$1" in
        --resource-group) resource_group="$2" ;; --location) location="$2"; location_set=true ;;
        --subscription) subscription="$2" ;; --allowed-ssh-ip) source_ip="$2" ;;
        --vm-size) vm_size="$2" ;; --parameters) parameters_file="$2" ;;
      esac; shift 2 ;;
    --what-if) preview=true; shift ;; --allow-paid) allow_paid=true; shift ;;
    --yes) confirmed=true; shift ;;
    --help|-h)
      printf '%s\n' 'Required: --resource-group NAME. Options: --location REGION --subscription ID --allowed-ssh-ip IPv4 --vm-size SKU --parameters ARM_JSON --what-if --allow-paid. Cleanup requires --yes.'
      exit 0 ;;
    *) az104_fail "Unknown option: $1" ;;
  esac
done
[ -n "$resource_group" ] || az104_fail 'Choose a dedicated --resource-group. Existing course groups are never guessed.'
case "$action" in deploy|verify|cleanup) ;; *) az104_fail "Unknown action: $action" ;; esac
az104_require az; az104_require jq
manifest="$lab_dir/lab.json"; template="$lab_dir/infra/main.bicep"
[ -f "$manifest" ] && [ -f "$template" ] || az104_fail 'Missing lab.json or infra/main.bicep.'
lab_id=$(jq -er '.id' "$manifest")
[[ "$lab_id" =~ ^[a-z0-9-]+$ ]] || az104_fail 'Invalid lab ID in lab.json.'
if ! "$location_set"; then location=$(jq -er '.defaultLocation // "eastus"' "$manifest"); fi
[[ "$location" =~ ^[a-z][a-z0-9]+$ ]] || az104_fail 'Use a canonical Azure region code, such as eastus2.'
if [ "$action" = deploy ] && ! "$preview" && [ "$(jq -r '.paid' "$manifest")" = true ] && ! "$allow_paid"; then
  az104_fail 'This lab has an explicit paid-SKU gate. Review its README and add --allow-paid to deploy.'
fi
export AZ104_LAB_ID="$lab_id" AZ104_RESOURCE_GROUP="$resource_group"
if [ -n "$subscription" ]; then export AZ104_SUBSCRIPTION_ID="$subscription"; fi
if [ -n "$subscription" ]; then
  AZ104_SUBSCRIPTION_ID=$(az account show --subscription "$subscription" --query id --output tsv --only-show-errors)
else
  AZ104_SUBSCRIPTION_ID=$(az account show --query id --output tsv --only-show-errors)
fi
export AZ104_SUBSCRIPTION_ID AZ104_LOCATION="$location"
export AZ104_STATE_PATH="$lab_dir/.lab-state.json"
deployment='az104-lab'
key="$HOME/.ssh/az104-$lab_id"
export AZ104_SSH_PRIVATE_KEY="$key"
printf 'Lab: %s | Subscription: %s | Resource group: %s\n' "$lab_id" "$AZ104_SUBSCRIPTION_ID" "$resource_group"

if "$preview" && [ "$action" != deploy ]; then
  az104_ownership
  printf '%s preview only. No hooks, deletion or resource changes were run.\n' "$action"
  exit 0
fi

if [ "$action" = cleanup ]; then
  "$confirmed" || az104_fail 'Cleanup requires --yes after reviewing the resource-group name.'
  az104_ownership
  az104_az group delete --name "$resource_group" --yes --output none
  [ "$(az104_az group exists --name "$resource_group" --output tsv)" = false ] ||
    az104_fail 'Azure has not confirmed resource-group deletion.'
  rm -f -- "$AZ104_STATE_PATH"
  printf 'Deleted only the owned lab group: %s\n' "$resource_group"
  exit 0
fi

if [ "$action" = verify ]; then
  az104_ownership
  state=$(az104_az deployment group show --resource-group "$resource_group" --name "$deployment" --output json)
  [ "$(jq -r '.properties.provisioningState' <<< "$state")" = Succeeded ] ||
    az104_fail 'The infrastructure deployment is not Succeeded.'
  location=$(jq -er '.properties.parameters.location.value | select(type == "string" and length > 0)' <<< "$state") ||
    az104_fail 'Deployment has no location parameter. Verify a deployment made with the supported entry point.'
  export AZ104_LOCATION="$location"
  jq -n --arg id "$lab_id" --arg rg "$resource_group" --arg sub "$AZ104_SUBSCRIPTION_ID" \
    --arg loc "$location" --arg deployment "$deployment" --argjson outputs "$(jq '.properties.outputs' <<< "$state")" \
    '{schemaVersion:1,labId:$id,resourceGroup:$rg,subscriptionId:$sub,location:$loc,deploymentName:$deployment,outputs:$outputs}' > "$AZ104_STATE_PATH"
  if [ -f "$lab_dir/verify-scenario.sh" ]; then
    bash "$lab_dir/verify-scenario.sh" "$AZ104_STATE_PATH"
  else
    printf 'Infrastructure verified. Complete the learner outcome checks in README.md; no live scenario result is inferred.\n'
  fi
  az104_print_outputs
  exit 0
fi

umask 077
temporary=$(mktemp -d)
wrapper=''
cleanup_temporary() {
  [ -z "$wrapper" ] || rm -f -- "$wrapper"
  rm -f -- "$temporary/template.json" "$temporary/auto.json" "$temporary/user.json" "$temporary/parameters.json" "$temporary/preview.json" "$temporary/preview-key" "$temporary/preview-key.pub"
  rmdir -- "$temporary"
}
trap cleanup_temporary EXIT
az bicep build --file "$template" --outfile "$temporary/template.json" --only-show-errors
if [ -n "$parameters_file" ]; then
  [ -f "$parameters_file" ] || az104_fail 'The --parameters file does not exist.'
  cp -- "$parameters_file" "$temporary/user.json"
else
  printf '{"parameters":{}}\n' > "$temporary/user.json"
fi
jq -e '.parameters | type == "object"' "$temporary/user.json" >/dev/null ||
  az104_fail 'Use ARM parameter JSON with a parameters object.'

public_key=''
if [ "$(jq -r '.requiresSsh' "$manifest")" = true ]; then
  az104_require ssh-keygen
  if "$preview" && [ ! -e "$key" ] && [ ! -e "$key.pub" ]; then key="$temporary/preview-key"; fi
  if [ ! -e "$key" ] && [ ! -e "$key.pub" ]; then
    mkdir -p -- "$HOME/.ssh"
    ssh-keygen -q -t rsa -b 3072 -N '' -f "$key"
  fi
  [ -f "$key" ] && [ -f "$key.pub" ] || az104_fail "Incomplete key pair: $key. Existing keys are never overwritten."
  ssh-keygen -l -f "$key.pub" >/dev/null
  public_key=$(cat "$key.pub")
fi
if jq -e '.parameters | has("allowedSshIp") or has("allowedSourceIp")' "$temporary/template.json" >/dev/null; then
  if [ -z "$source_ip" ]; then
    az104_require curl
    source_ip=$(curl --fail --silent --show-error --max-time 15 https://api4.ipify.org) ||
      az104_fail 'IP detection failed. Supply --allowed-ssh-ip with your public IPv4.'
  fi
  az104_ipv4 "$source_ip" || az104_fail 'SSH source must be one canonical IPv4, without CIDR or wildcard.'
fi
operator=''
if jq -e '.parameters | has("operatorObjectId") or has("uploaderObjectId")' "$temporary/template.json" >/dev/null; then
  operator=$(az104_az rest --method get --url https://graph.microsoft.com/v1.0/me --query id --output tsv) ||
    az104_fail 'This lab needs an interactive Azure user for the initial container-scoped data role.'
  [ -n "$operator" ] || az104_fail 'Could not resolve the signed-in user object ID.'
fi
jq -n --arg location "$location" --arg prefix "az104-$lab_id" --arg id "$lab_id" \
  --arg key "$public_key" --arg ip "$source_ip" --arg operator "$operator" --arg vmSize "$vm_size" \
  '{parameters: {location:{value:$location},namePrefix:{value:$prefix},labId:{value:$id},
    tags:{value:{"az104-managed":"learning-labs","az104-lab":$id}},
    adminPublicKey:{value:$key},sshPublicKey:{value:$key},allowedSshIp:{value:$ip},
    allowedSourceIp:{value:$ip},operatorObjectId:{value:$operator},uploaderObjectId:{value:$operator}}
    + (if $vmSize == "" then {} else {vmSize:{value:$vmSize}} end)}' > "$temporary/auto.json"
jq -n --slurpfile template "$temporary/template.json" --slurpfile auto "$temporary/auto.json" --slurpfile user "$temporary/user.json" '
  ($template[0].parameters // {}) as $declared |
  ($auto[0].parameters | with_entries(select(.key as $k | $declared | has($k)))) as $defaults |
  ($user[0].parameters) as $custom |
  if (($custom | keys) - ($declared | keys) | length) > 0 then error("Unknown custom parameter")
  elif any($custom | to_entries[]; (.value | type) != "object" or (.value | has("value") | not))
  then error("Each custom parameter requires a value object")
  elif any($custom | to_entries[]; . as $entry |
    (["adminPublicKey","sshPublicKey","operatorObjectId","uploaderObjectId"] | index($entry.key)) != null and
    $entry.value.value != $defaults[$entry.key].value)
  then error("SSH keys and fixture operator IDs are managed by the entry point; do not override them in parameter files")
  else {parameters:($defaults + $custom)} end |
  . as $result |
  if any($declared | to_entries[]; . as $parameter |
    (.value | has("defaultValue") | not) and ($result.parameters | has($parameter.key) | not))
  then error("Missing required template parameter") else . end' > "$temporary/parameters.json"

if jq -e '.parameters | has("location")' "$temporary/parameters.json" >/dev/null; then
  location=$(jq -er '.parameters.location.value | select(type == "string" and test("^[a-z][a-z0-9]+$"))' "$temporary/parameters.json") ||
    az104_fail 'Use a canonical Azure region code, such as eastus2.'
  export AZ104_LOCATION="$location"
fi
while IFS= read -r effective_ip; do
  az104_ipv4 "$effective_ip" || az104_fail 'SSH source must be one canonical IPv4, without CIDR or wildcard.'
done < <(jq -r '.parameters | to_entries[] | select(.key == "allowedSshIp" or .key == "allowedSourceIp") | .value.value' "$temporary/parameters.json")

if "$preview"; then
  # A subscription-scoped preview can include a not-yet-created resource group.
  wrapper="$lab_dir/infra/.what-if-$$.bicep"
  {
    printf "targetScope = 'subscription'\nparam resourceGroupName string\nparam deploymentLocation string\n"
    while IFS= read -r name; do
      [[ "$name" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || az104_fail 'Unsupported parameter identifier.'
      kind=$(jq -r --arg name "$name" '.parameters[$name].type | ascii_downcase' "$temporary/template.json")
      case "$kind" in
        securestring) printf '@secure()\n'; kind=string ;;
        secureobject) printf '@secure()\n'; kind=object ;;
        string|object|array|bool|int) ;;
        *) az104_fail "Unsupported parameter type: $kind" ;;
      esac
      printf 'param p_%s %s\n' "$name" "$kind"
    done < <(jq -r '.parameters | keys[]' "$temporary/parameters.json")
    printf "resource group 'Microsoft.Resources/resourceGroups@2024-03-01' = {\n name: resourceGroupName\n location: deploymentLocation\n tags: {\n 'az104-managed': 'learning-labs'\n 'az104-lab': '%s'\n }\n}\n" "$lab_id"
    printf "module lab './main.bicep' = {\n scope: resourceGroup(resourceGroupName)\n params: {\n"
    while IFS= read -r name; do
      [[ "$name" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || az104_fail 'Unsupported parameter identifier.'
      printf '  %s: p_%s\n' "$name" "$name"
    done < <(jq -r '.parameters | keys[]' "$temporary/parameters.json")
    printf ' }\n dependsOn: [group]\n}\n'
  } > "$wrapper"
  jq --arg rg "$resource_group" --arg loc "$location" \
    '{parameters:((.parameters | with_entries(.key = "p_" + .key)) +
      {resourceGroupName:{value:$rg},deploymentLocation:{value:$loc}})}' \
    "$temporary/parameters.json" > "$temporary/preview.json"
  az104_az deployment sub what-if --name "az104-preview-$lab_id" --location "$location" \
    --template-file "$wrapper" --parameters "@$temporary/preview.json"
  printf 'What-if finished. No deployment, resource-group creation or fixture hook was run.\n'
  exit 0
fi

exists=$(az104_az group exists --name "$resource_group" --output tsv)
if [ "$exists" = true ]; then
  az104_ownership
elif [ "$exists" = false ]; then
  az104_az group create --name "$resource_group" --location "$location" \
    --tags az104-managed=learning-labs "az104-lab=$lab_id" --output none
else
  az104_fail "Unexpected group-exists response: $exists"
fi
az104_az deployment group what-if --resource-group "$resource_group" --template-file "$temporary/template.json" --parameters "@$temporary/parameters.json" --result-format ResourceIdOnly
outputs=$(az104_az deployment group create --name "$deployment" --resource-group "$resource_group" \
  --template-file "$temporary/template.json" --parameters "@$temporary/parameters.json" --query properties.outputs --output json)
jq -n --arg id "$lab_id" --arg rg "$resource_group" --arg sub "$AZ104_SUBSCRIPTION_ID" \
  --arg loc "$location" --arg deployment "$deployment" --argjson outputs "$outputs" \
  '{schemaVersion:1,labId:$id,resourceGroup:$rg,subscriptionId:$sub,location:$loc,deploymentName:$deployment,outputs:$outputs}' > "$AZ104_STATE_PATH"
if [ -f "$lab_dir/after-deploy.sh" ]; then bash "$lab_dir/after-deploy.sh" "$AZ104_STATE_PATH"; fi
printf 'Infrastructure deployed. Follow README.md for the learner tasks.\n'
az104_print_outputs
