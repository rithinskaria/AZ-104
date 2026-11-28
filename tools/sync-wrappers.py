#!/usr/bin/env python3
"""Generate or check the six native entry points shared by every catalog lab."""
import argparse
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def expected(action):
    shell = (
        '#!/usr/bin/env bash\nset -euo pipefail\n'
        'lab_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"\n'
        f'exec bash "$lab_dir/../../../scripts/lab.sh" {action} "$lab_dir" "$@"\n'
    )
    powershell = '''#Requires -Version 7.3
[CmdletBinding()]
param(
    [string]$ResourceGroup,
    [string]$Location = 'eastus',
    [string]$Subscription,
    [string]$AllowedSshIp,
    [string]$VmSize,
    [string]$ParametersFile,
    [switch]$WhatIf,
    [switch]$AllowPaid,
    [switch]$Yes
)
$ErrorActionPreference = 'Stop'
& (Join-Path $PSScriptRoot '../../../scripts/lab.ps1') -Action ACTION -LabDirectory $PSScriptRoot @PSBoundParameters
'''.replace('ACTION', action.capitalize())
    return shell, powershell


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check', action='store_true')
    options = parser.parse_args()
    errors = []
    for lab in json.loads((ROOT / 'catalog.json').read_text())['labs']:
        directory = ROOT / lab['path']
        for action in ('deploy', 'verify', 'cleanup'):
            for suffix, content in zip(('sh', 'ps1'), expected(action)):
                path = directory / f'{action}.{suffix}'
                if options.check:
                    if not path.is_file() or path.read_text() != content:
                        errors.append(str(path.relative_to(ROOT)))
                else:
                    path.parent.mkdir(parents=True, exist_ok=True)
                    path.write_text(content)
                    if suffix == 'sh':
                        path.chmod(0o755)
    if errors:
        raise SystemExit('Entry points differ from the shared contract:\n' + '\n'.join(errors))
    print('PASS: native Bash/PowerShell entry points match the shared contract' if options.check
          else 'Generated native deploy/verify/cleanup entry points for every lab.')


if __name__ == '__main__':
    main()
