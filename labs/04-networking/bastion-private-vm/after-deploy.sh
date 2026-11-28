#!/usr/bin/env bash
set -euo pipefail
lab_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
bash "$lab_dir/verify-scenario.sh" "${1:?Pass the state path.}"
printf '%s\n' 'No packages, NAT, public IP, portal session or paid Bastion SKU was added by setup.' \
  'Connect in the portal using the generated private key, as described in README.md.'
