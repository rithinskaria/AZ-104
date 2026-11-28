#!/usr/bin/env bash
# Learner-initiated ONLY, via Run Command on one instance; no apt/pip packages.
# systemd stops this one named unit after ten minutes even if the caller disconnects.
set -euo pipefail
systemd-run --unit=az104-p05-cpu --collect --property=RuntimeMaxSec=600 \
  /usr/bin/python3 -c 'while True: pass'
