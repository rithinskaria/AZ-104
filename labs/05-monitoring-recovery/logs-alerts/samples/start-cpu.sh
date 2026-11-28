#!/usr/bin/env bash
# Run inside the lab VM as root, only when YOU are ready to test the CPU rule.
# A transient systemd unit is automatically killed after eight minutes.
set -euo pipefail
systemd-run --unit=az104-p09-cpu --collect --property=RuntimeMaxSec=480 \
  /usr/bin/python3 -c 'while True: pass'
