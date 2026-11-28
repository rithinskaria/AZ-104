#!/usr/bin/env bash
# Shared functions; sourcing this file does not create or change Azure resources.
az104_fail() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
az104_require() { command -v "$1" >/dev/null 2>&1 || az104_fail "Missing '$1'. See docs/getting-started.md."; }
az104_az() {
  if [ -n "${AZ104_SUBSCRIPTION_ID:-}" ] && [[ "$1" != ad && "$1" != bicep && "$1" != version ]]; then
    az "$@" --subscription "$AZ104_SUBSCRIPTION_ID" --only-show-errors
  else
    az "$@" --only-show-errors
  fi
}
az104_output() {
  [ -f "${AZ104_STATE_PATH:-}" ] || az104_fail 'Lab state is missing. Run deploy or verify first.'
  local value
  value=$(jq -er --arg key "$1" '.outputs[$key].value | select(. != null and . != "")' "$AZ104_STATE_PATH") ||
    az104_fail "Missing deployment output '$1'."
  printf '%s\n' "$value"
}
az104_ipv4() {
  [[ "$1" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]] || return 1
  local parts part
  IFS=. read -r -a parts <<< "$1"
  for part in "${parts[@]}"; do
    [ "$part" = 0 ] || [[ "$part" != 0* ]] || return 1
    [ "$((10#$part))" -le 255 ] || return 1
  done
}
az104_ownership() {
  local group_json
  group_json=$(az104_az group show --name "$AZ104_RESOURCE_GROUP" --output json) || return
  jq -e --arg id "$AZ104_LAB_ID" \
    '.tags["az104-managed"] == "learning-labs" and .tags["az104-lab"] == $id' \
    <<< "$group_json" >/dev/null ||
    az104_fail "Refusing '$AZ104_RESOURCE_GROUP': its ownership tags do not match this lab."
}
az104_print_outputs() {
  jq -r '.outputs | to_entries[] | "\(.key): \(.value.value | if type == "string" then . else tojson end)"' "$AZ104_STATE_PATH"
  if [ -n "${AZ104_SSH_PRIVATE_KEY:-}" ]; then
    local target
    while IFS= read -r target; do
      [ -n "$target" ] && printf 'ssh -i "%s" %s\n' "$AZ104_SSH_PRIVATE_KEY" "$target"
    done < <(jq -r '[.outputs.sshTarget.value?, .outputs.clientSshTarget.value?,
      (.outputs.virtualMachines.value[]?.sshTarget)] | .[] | select(type == "string" and length > 0)' "$AZ104_STATE_PATH")
  fi
}
