#!/usr/bin/env bash
set -euo pipefail
lab_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
exec bash "$lab_dir/../../../scripts/lab.sh" cleanup "$lab_dir" "$@"
