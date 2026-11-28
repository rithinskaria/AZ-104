#!/usr/bin/env python3
"""Validate the supported catalog. --what-if never performs live deployment."""
import argparse
import ast
import concurrent.futures
import ipaddress
import json
import os
import re
import shutil
import subprocess
import tempfile
import time
from pathlib import Path
from urllib.parse import unquote

ROOT = Path(__file__).resolve().parents[1]
RESULTS = ROOT / 'validation/results'


def run(command, timeout=180):
    started = time.monotonic()
    result = subprocess.run(command, cwd=ROOT, text=True, capture_output=True, timeout=timeout)
    return {'exitCode': result.returncode, 'seconds': round(time.monotonic() - started, 2),
            'output': result.stdout + result.stderr}


def structural_checks(catalog):
    errors = []
    identifiers = [lab['id'] for lab in catalog]
    if len(identifiers) != len(set(identifiers)):
        errors.append('Duplicate catalog lab ID')
    suffixes = {'.md', '.bicep', '.sh', '.ps1', '.psm1', '.html', '.py', '.js', '.jsx', '.json'}
    for lab in catalog:
        directory = ROOT / lab['path']
        for name in ('README.md', 'lab.json', 'infra/main.bicep', 'deploy.sh', 'deploy.ps1',
                     'verify.sh', 'verify.ps1', 'cleanup.sh', 'cleanup.ps1'):
            if not (directory / name).is_file():
                errors.append(f'{lab["id"]}: missing {name}')
        if (directory / 'lab.json').exists():
            metadata = json.loads((directory / 'lab.json').read_text())
            for name in ('id', 'title', 'domain', 'curriculum', 'cost', 'requiresSsh',
                         'requiresRoleAssignment', 'paid', 'description'):
                if name not in metadata:
                    errors.append(f'{lab["id"]}: missing metadata {name}')
            if metadata.get('id') != lab['id']:
                errors.append(f'{lab["id"]}: metadata ID mismatch')
            if 'defaultLocation' in metadata and (
                    not isinstance(metadata['defaultLocation'], str) or
                    not re.fullmatch(r'[a-z][a-z0-9]+', metadata['defaultLocation'])):
                errors.append(f'{lab["id"]}: defaultLocation must be a canonical Azure region code')
        for stem in ('after-deploy', 'verify-scenario'):
            if (directory / f'{stem}.sh').exists() != (directory / f'{stem}.ps1').exists():
                errors.append(f'{lab["id"]}: {stem} needs both platform implementations')
    for path in ROOT.rglob('*'):
        if not path.is_file() or path.suffix not in suffixes or any(
                part in ('archive', 'node_modules', 'dist', '.git', '.azure', 'results', '__pycache__')
                for part in path.relative_to(ROOT).parts):
            continue
        text = path.read_text()
        if re.search(r'/Users/[A-Za-z]|(?i:/subscriptions/[0-9a-f]{8}-[0-9a-f-]{27})', text):
            errors.append(f'{path.relative_to(ROOT)}: recorded local/account identity')
        if path.suffix == '.md':
            for left, right in re.findall(r'\]\((?:<([^>]+)>|([^\s)]+))\)', text):
                target = unquote(left or right).split('#', 1)[0]
                if target and not re.match(r'^[a-zA-Z][a-zA-Z0-9+.-]*:', target):
                    linked = ROOT / target.lstrip('/') if target.startswith('/') else path.parent / target
                    if not linked.exists():
                        errors.append(f'{path.relative_to(ROOT)}: broken link {target}')
        if path.suffix in ('.md', '.sh', '.ps1', '.bicep'):
            for number, line in enumerate(text.splitlines(), 1):
                for value in re.findall(r'(?<![\d.])(?:\d{1,3}\.){3}\d{1,3}(?![\d.])', line):
                    try:
                        address = ipaddress.ip_address(value)
                    except ValueError:
                        continue
                    if address.is_global and value not in ('168.63.129.16', '8.8.8.8', '1.1.1.1'):
                        errors.append(f'{path.relative_to(ROOT)}:{number}: recorded/public IPv4 literal')
    return errors


def syntax_checks():
    files = [path for path in ROOT.rglob('*') if path.is_file() and not any(
        part in ('archive', 'node_modules', 'dist', '.git', '.azure', 'results', '__pycache__')
        for part in path.relative_to(ROOT).parts)]
    checked = {'shell': 0, 'python': 0, 'powershell': 0}
    for path in files:
        if path.suffix == '.sh':
            if os.name == 'nt':
                continue
            shell = 'sh' if path.read_text().startswith('#!/bin/sh\n') else 'bash'
            subprocess.run([shell, '-n', str(path)], check=True)
            checked['shell'] += 1
        elif path.suffix == '.py':
            ast.parse(path.read_text(), filename=str(path))
            checked['python'] += 1
    if os.name == 'nt':
        checked['shell'] = 'not-run: Bash targets Linux/macOS, not Windows WSL'
    if shutil.which('pwsh'):
        parser_script = r'''
$ErrorActionPreference = 'Stop'
$root = $args[0]
$files = Get-ChildItem -LiteralPath $root -Recurse -File |
    Where-Object { $_.Extension -in '.ps1', '.psm1' -and $_.FullName -notmatch '[/\\](archive|node_modules|dist|\.git|\.azure|results)[/\\]' }
foreach ($file in $files) {
    $tokens = $null; $errors = $null
    [System.Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$tokens, [ref]$errors) | Out-Null
    if ($errors.Count) { throw "$($file.FullName): $($errors | Out-String)" }
}
Write-Output $files.Count
'''
        with tempfile.TemporaryDirectory(prefix='az104-syntax-') as temporary:
            path = Path(temporary) / 'parse.ps1'
            path.write_text(parser_script)
            result = run(['pwsh', '-NonInteractive', '-NoLogo', '-NoProfile', '-File', str(path), str(ROOT)])
        if result['exitCode']:
            raise SystemExit(result['output'])
        checked['powershell'] = int(result['output'].strip())
    else:
        checked['powershell'] = 'not-run: pwsh unavailable'
    return checked


def compile_lab(lab):
    az = shutil.which('az')
    if not az:
        raise SystemExit('Missing Azure CLI; Bicep validation was not run.')
    with tempfile.TemporaryDirectory(prefix='az104-build-') as temporary:
        result = run([az, 'bicep', 'build', '--file',
                      str(ROOT / lab['path'] / 'infra/main.bicep'), '--outfile',
                      str(Path(temporary) / 'template.json')])
    return lab['id'], result


def preview_lab(lab, engines, location):
    records = {}
    if location is None:
        metadata = json.loads((ROOT / lab['path'] / 'lab.json').read_text())
        location = metadata.get('defaultLocation', 'eastus')
    for engine in engines:
        group = 'rg-az104-preview-' + lab['id']
        directory = ROOT / lab['path']
        if engine == 'bash':
            command = ['bash', str(directory / 'deploy.sh'), '--resource-group', group,
                       '--location', location, '--what-if']
        else:
            command = ['pwsh', '-NonInteractive', '-NoLogo', '-NoProfile', '-File',
                       str(directory / 'deploy.ps1'), '-ResourceGroup', group,
                       '-Location', location, '-WhatIf']
        result = run(command, timeout=600)
        if result['exitCode']:
            result['status'] = 'blocked'
        elif re.search(r'cannot be analyzed|could not be analyzed|Unsupported\)|short.circuit', result['output'], re.I):
            result['status'] = 'partial'
        else:
            result['status'] = 'completed'
        records[engine] = result
    return lab['id'], records


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--what-if', action='store_true')
    parser.add_argument('--engines', choices=('bash', 'powershell', 'both'), default='both')
    parser.add_argument('--location', help='Override the lab-specific default region')
    parser.add_argument('--lab', action='append', help='Limit to these catalog IDs')
    options = parser.parse_args()
    catalog = json.loads((ROOT / 'catalog.json').read_text())['labs']
    if options.lab:
        unknown = set(options.lab) - {lab['id'] for lab in catalog}
        if unknown:
            raise SystemExit('Unknown lab IDs: ' + ', '.join(sorted(unknown)))
        selected = [lab for lab in catalog if lab['id'] in options.lab]
    else:
        selected = catalog
    RESULTS.mkdir(parents=True, exist_ok=True)
    if not options.what_if:
        errors = structural_checks(catalog)
        (RESULTS / 'structure.json').write_text(json.dumps({'errors': errors}, indent=2))
        if errors:
            raise SystemExit('\n'.join(errors))
        print(f'PASS: catalog, metadata, native pairs, portable values and links ({len(catalog)} labs)')
        syntax = syntax_checks()
        (RESULTS / 'syntax.json').write_text(json.dumps(syntax, indent=2))
        print('Syntax: ' + json.dumps(syntax))
        compiled = {}
        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
            for identifier, result in pool.map(compile_lab, selected):
                compiled[identifier] = result
                print(('PASS' if result['exitCode'] == 0 else 'FAIL') + ': Bicep ' + identifier)
                if result['exitCode']:
                    print(result['output'])
        (RESULTS / 'bicep.json').write_text(json.dumps(compiled, indent=2))
        if any(result['exitCode'] for result in compiled.values()):
            raise SystemExit(1)
        return
    engines = ['bash', 'powershell'] if options.engines == 'both' else [options.engines]
    for engine in engines:
        binary = 'pwsh' if engine == 'powershell' else 'bash'
        if not shutil.which(binary):
            raise SystemExit(f'Missing {binary}; preview was not run.')
    preview_file = RESULTS / 'what-if.json'
    previews = json.loads(preview_file.read_text()) if options.lab and preview_file.exists() else {}
    per_lab = RESULTS / 'what-if'
    per_lab.mkdir(exist_ok=True)
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
        futures = {pool.submit(preview_lab, lab, engines, options.location): lab for lab in selected}
        for future in concurrent.futures.as_completed(futures):
            lab = futures[future]
            try:
                identifier, result = future.result()
            except subprocess.TimeoutExpired as error:
                identifier, result = lab['id'], {'runner': {'status': 'blocked', 'exitCode': -1, 'output': str(error)}}
            previews[identifier] = result
            print(identifier + ': ' + ', '.join(engine + '=' + record['status'] for engine, record in result.items()), flush=True)
            (per_lab / f'{identifier}.json').write_text(json.dumps(result, indent=2))
            (RESULTS / 'what-if.json').write_text(json.dumps(previews, indent=2))
    print('Only Azure what-if ran. No live deployment, fixture hook, image build or resource-group creation was requested.')
    if any(record['status'] == 'blocked' for result in previews.values() for record in result.values()):
        raise SystemExit(1)


if __name__ == '__main__':
    main()
