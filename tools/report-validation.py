#!/usr/bin/env python3
"""Publish a sanitized validation matrix, never raw tenant IDs or what-if logs."""
import json
import platform
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
RESULTS = ROOT / 'validation/results'


def load(name, fallback):
    path = RESULTS / name
    return json.loads(path.read_text()) if path.exists() else fallback


catalog = json.loads((ROOT / 'catalog.json').read_text())['labs']
compiled = load('bicep.json', {})
previews = load('what-if.json', {})
for result_file in sorted((RESULTS / 'what-if').glob('*.json')):
    previews[result_file.stem] = json.loads(result_file.read_text())
syntax = load('syntax.json', {})
security = load('security-summary.json', {})
local_tests = load('local-tests.json', [])
lines = [
    '# Validation evidence and limits', '',
    '**No live Azure deployments were authorized for this rebuild.** No lab is',
    'labelled live-tested. Current course environments were not used as test targets.',
    '', '## What the status means', '',
    '- **Build pass:** Azure Bicep compiled the template; this is not runtime proof.',
    '- **What-if completed:** Azure accepted a non-mutating preview with no detected',
    '  analysis limitation. The proposed resources were not created.',
    '- **What-if partial:** Azure returned a preview but could not analyze every',
    '  resource/expression. Do not treat this as full provider validation.',
    '- **What-if blocked:** the command failed; inspect the local ignored log and',
    '  resolve the reported permission, provider, SKU or template error before deployment.',
    '- **Not run:** no evidence was collected for that check.',
    '', '## Per-lab matrix', '',
    '| Lab | Bicep build | Bash what-if | PowerShell what-if | Live learner workflow |',
    '| --- | --- | --- | --- | --- |',
]
for lab in catalog:
    record = compiled.get(lab['id'])
    build = 'Pass' if record and record['exitCode'] == 0 else ('Fail' if record else 'Not run')
    preview = previews.get(lab['id'], {})
    states = [preview.get(engine, {}).get('status', 'not run').capitalize() for engine in ('bash', 'powershell')]
    lines.append(f'| [{lab["id"].upper()}](../{lab["path"]}/README.md) | {build} | {states[0]} | {states[1]} | Not run |')
lines += [
    '', '## Local checks', '',
    f'- Recorded execution host: **{platform.system()}**. PowerShell was exercised',
    '  locally on that host; this is not proof of execution on Windows.',
    '- The GitHub workflow defines Ubuntu, macOS and Windows jobs, but it has not',
    '  run merely because the workflow file exists. No branch was pushed.',
    '- Native-engine tests use a fake Azure CLI and check non-mutating what-if,',
    '  ownership/cleanup guards, paid acknowledgment, unsafe SSH input rejection,',
    '  parameter handling and fixture execution. They do not prove Azure runtime behavior.',
    '- Backend HTTP tests use temporary loopback servers. Build Studio has its own',
    '  Node tests and Vite production build; they do not prove an ACR cloud build.',
    f'- Isolated Python suites: **{sum(result["exitCode"] == 0 for result in local_tests)}/{len(local_tests)} passed**.',
    '  These cover only the local fake-CLI/HTTP behavior exercised by those tests.',
    f'- Syntax evidence: `{json.dumps(syntax, sort_keys=True)}`.',
    '', '## Security scan', '',
]
if security:
    lines += [
        f'- Scanner: `{security.get("scanner", "Checkov")}`.',
        f'- Passed: **{security.get("passed", 0)}**; narrowly waived: **{security.get("waived", 0)}**;',
        f'  unexpected failures: **{security.get("unexpected", 0)}**; parser errors: **{security.get("parserErrors", 0)}**.',
        '- See [security exceptions](security-exceptions.md) for precise teaching',
        '  exceptions and scanner limitations. A waived finding is not an unqualified pass.',
    ]
else:
    lines += ['Security review results have not yet been published; do not infer a clean scan.']
lines += [
    '', '## Reproduce the checks', '',
    'Development tools: Python 3, Azure CLI/Bicep, Bash/jq and PowerShell 7.3+.',
    'The optional offline IaC scan additionally requires Checkov 3.2.471.',
    'No Azure login is needed for local compilation and fake-CLI tests.',
    '',
    '```sh',
    'python3 -B tools/sync-wrappers.py --check',
    'python3 -B tools/test.py',
    'python3 -B tools/validate.py',
    'python3 -B tools/security.py',
    '```',
    '',
    'For authorized non-mutating Azure previews, sign in and choose the intended',
    'subscription first, then run:',
    '',
    '```sh',
    'python3 -B tools/validate.py --what-if --engines both',
    'python3 -B tools/report-validation.py',
    '```',
    '',
    'On Windows, use `python` instead of `python3` if that is the installed command.',
    'Results and raw Azure logs are in ignored `validation/results/`; do not commit',
    'them or copy subscription/resource identifiers into learner guides.',
    '',
    'What-if does not prove data-plane roles will propagate, images will pull,',
    'kernels/agents will match, slots will warm, disks will mount, telemetry will',
    'arrive, alerts will fire, or failover will succeed. Those remain explicit',
    'pre-release live acceptance tasks, not claims made by this local rebuild.',
]
errors = []
for identifier, results in previews.items():
    for engine, result in results.items():
        if result.get('status') in ('blocked', 'partial'):
            codes = sorted(set(re.findall(r'(?:Code[=: ]+|\"code\"\\s*:\\s*\")([A-Za-z][A-Za-z0-9]+)', result.get('output', ''))))
            errors.append(f'- **{identifier.upper()} / {engine}:** {result["status"]}' +
                          ('; codes: ' + ', '.join(codes[:6]) if codes else '') + '.')
if errors:
    lines += ['', '## Preview limitations observed', ''] + errors
    if any(previews.get('p02', {}).get(engine, {}).get('status') == 'partial'
           for engine in ('bash', 'powershell')):
        lines += [
            '',
            'P02: Azure cannot calculate the new managed identity\'s Reader role-assignment',
            'resource ID until the VM receives its principal ID. The other resources',
            'were previewed. The role-assignment name deliberately includes that',
            'principal ID so a recreated identity is not mistaken for the old one.',
        ]
(ROOT / 'docs/validation.md').write_text('\n'.join(lines) + '\n')
print('Published sanitized docs/validation.md; raw tenant details remain untracked.')
