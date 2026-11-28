#!/usr/bin/env python3
"""Run local-only Checkov scans and enforce resource-scoped source exceptions."""
import concurrent.futures
import json
import os
import re
import shutil
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
RESULTS = ROOT / 'validation/results'


def source_exceptions(paths):
    exceptions = {}
    for path in paths:
        resource_type = None
        for line in path.read_text().splitlines():
            resource = re.match(r"\s*resource\s+\w+\s+'([^@']+)@[^']+'\s*=", line)
            if resource:
                resource_type = resource.group(1)
            elif re.match(r'\s*(?:module|param|output)\s+', line):
                resource_type = None
            annotation = re.search(r'//\s*checkov:skip=(CKV_[A-Z0-9_]+):(.+)', line)
            if annotation:
                if resource_type is None:
                    raise ValueError(f'Exception must be inside an explicit resource: {path}')
                exceptions[(annotation.group(1), resource_type)] = annotation.group(2).strip()
    return exceptions


def report_list(text):
    value = json.loads(text)
    return value if isinstance(value, list) else [value]


def main():
    if not shutil.which('checkov'):
        raise SystemExit('Checkov is unavailable. No clean-security claim is made; install the documented development tool.')
    RESULTS.mkdir(parents=True, exist_ok=True)
    catalog = json.loads((ROOT / 'catalog.json').read_text())['labs']
    exceptions = {}
    for lab in catalog:
        paths = list((ROOT / lab['path'] / 'infra').rglob('*.bicep'))
        if any('linux-vm.bicep' in path.read_text() for path in paths):
            paths += [ROOT / 'infra/modules/linux-vm.bicep']
        exceptions[lab['id']] = source_exceptions(paths)
    exceptions['_shared'] = source_exceptions((ROOT / 'infra/modules').glob('*.bicep'))
    env = dict(os.environ)
    env.pop('BC_API_KEY', None)
    env.pop('PRISMA_API_URL', None)
    common = ['--output', 'json', '--quiet', '--skip-results-upload', '--skip-download']
    source = subprocess.run(
        ['checkov', '-d', str(ROOT), '--framework', 'bicep', '--skip-path',
         r'archive|node_modules|dist|validation/results|\.azure|\.what-if-'] + common,
        text=True, capture_output=True, env=env, timeout=300)
    (RESULTS / 'security-source.json').write_text(source.stdout)
    reports = [('bicep', record) for record in report_list(source.stdout)]
    with tempfile.TemporaryDirectory(prefix='az104-security-') as temporary:
        directory = Path(temporary)

        def compile_one(lab):
            path = directory / (lab['id'] + '.json')
            subprocess.run(['az', 'bicep', 'build', '--file',
                            str(ROOT / lab['path'] / 'infra/main.bicep'),
                            '--outfile', str(path)], check=True, capture_output=True, text=True)
            document = json.loads(path.read_text())
            counter = [0]

            def children(template):
                resources = template.get('resources', [])
                if isinstance(resources, dict):
                    resources = list(resources.values())
                    template['resources'] = resources
                # Checkov's ARM reader expects the v1 resource-list representation.
                # This scanner-only projection is never used for Azure deployment.
                template.pop('languageVersion', None)
                for resource in resources:
                    nested = resource.get('properties', {}).get('template')
                    if resource.get('type') == 'Microsoft.Resources/deployments' and nested:
                        counter[0] += 1
                        number = counter[0]
                        children(nested)
                        (directory / f'{lab["id"]}__module{number}.json').write_text(json.dumps(nested))
            children(document)
            path.write_text(json.dumps(document))

        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
            list(pool.map(compile_one, catalog))
        arm = subprocess.run(['checkov', '-d', str(directory), '--framework', 'arm'] + common,
                             text=True, capture_output=True, env=env, timeout=300)
        (RESULTS / 'security-arm.json').write_text(arm.stdout)
        reports += [('arm', record) for record in report_list(arm.stdout)]
    waived = []
    unexpected = []
    passed = 0
    source_parser_errors = 0
    arm_parser_errors = 0
    for framework, report in reports:
        summary = report.get('summary', {})
        passed += summary.get('passed', 0)
        if framework == 'bicep':
            source_parser_errors += summary.get('parsing_errors', 0)
        else:
            arm_parser_errors += summary.get('parsing_errors', 0)
        for finding in report.get('results', {}).get('failed_checks', []):
            path = finding['file_path'].lstrip('/')
            if framework == 'arm':
                identifier = Path(path).stem.split('__', 1)[0]
            else:
                identifier = next((lab['id'] for lab in catalog if path.startswith(lab['path'] + '/')), '_shared')
            match = re.match(r'^(Microsoft\.[A-Za-z0-9.]+/[A-Za-z0-9/]+)\.', finding['resource'])
            resource_type = match.group(1) if match else ''
            key = (finding['check_id'], resource_type)
            reason = exceptions.get(identifier, {}).get(key)
            detail = {'lab': identifier, 'check': finding['check_id'],
                      'resourceType': resource_type, 'framework': framework,
                      'name': finding['check_name']}
            if reason:
                detail['reason'] = reason
                waived.append(detail)
            else:
                unexpected.append(detail)
    # Source-suppressed checks remain explicit evidence, not silently counted as passes.
    for identifier, values in exceptions.items():
        for (check, resource_type), reason in values.items():
            if not any(item['lab'] == identifier and item['check'] == check and item['resourceType'] == resource_type for item in waived):
                waived.append({'lab': identifier, 'check': check, 'resourceType': resource_type,
                               'framework': 'source-annotation', 'name': 'Resource-scoped source exception', 'reason': reason})
    summary = {
        'scanner': subprocess.check_output(['checkov', '--version'], text=True).strip(),
        'passed': passed, 'waived': len(waived), 'unexpected': len(unexpected),
        'parserErrors': source_parser_errors + arm_parser_errors,
        'bicepParserErrors': source_parser_errors, 'armParserErrors': arm_parser_errors,
        'unexpectedFindings': unexpected
    }
    (RESULTS / 'security-summary.json').write_text(json.dumps(summary, indent=2))
    lines = [
        '# IaC security exceptions and scan coverage', '',
        'Checkov runs locally with result upload disabled and without a Prisma API key.',
        'Both Bicep source and compiled ARM (including extracted module templates) are',
        'scanned. No scan performs Azure deployment.', '',
        '**Exceptions are scoped to a lab, resource type and check ID.** They are',
        'written next to the relevant Bicep resource with an explanatory comment.',
        'An unexpected finding fails the security runner; there is no global skip-all.',
        '',
        f'- Passed checks across representations: {passed}.',
        f'- Explicitly waived/annotated findings: {len(waived)}.',
        f'- Unexpected failures: {len(unexpected)}.',
        f'- Parser errors: Bicep {source_parser_errors}; compiled ARM {arm_parser_errors}.',
        '',
        'Scanner graph evaluation has limits for ARM expressions, copy loops and',
        'not-yet-created resource IDs. Compiled ARM complements the Bicep parser;',
        'symbolic resource maps are projected to lists for the ARM scanner only.',
        'this does not certify every runtime graph edge or replace live acceptance.',
        'A waived finding is not an unqualified production-security pass.',
        '',
        '| Lab | Check | Resource type | Why this explicit exception exists |',
        '| --- | --- | --- | --- |'
    ]
    seen = set()
    for item in sorted(waived, key=lambda value: (value['lab'], value['check'], value['resourceType'])):
        key = (item['lab'], item['check'], item['resourceType'])
        if key in seen:
            continue
        seen.add(key)
        lines.append(f'| {item["lab"].upper()} | {item["check"]} | `{item["resourceType"]}` | {item["reason"].replace("|", "/")} |')
    if unexpected:
        lines += ['', '## Findings requiring review', '']
        lines += [f'- {item["lab"]}: {item["check"]} — {item["name"]} (`{item["resourceType"]}`)' for item in unexpected]
    lines += ['', 'See [cost/security tradeoffs](costs-and-cleanup.md#intentional-teaching-exceptions)',
              'and [validation limits](validation.md).']
    (ROOT / 'docs/security-exceptions.md').write_text('\n'.join(lines) + '\n')
    print(json.dumps({key: value for key, value in summary.items() if key != 'unexpectedFindings'}))
    if unexpected or arm_parser_errors:
        for item in unexpected:
            print(json.dumps(item))
        raise SystemExit(1)


if __name__ == '__main__':
    main()
