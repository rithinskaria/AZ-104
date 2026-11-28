#!/usr/bin/env python3
"""Run repository and lab-local Python regressions in isolated processes."""
import json
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
results = []
selectors = [('shared-engines', ROOT / 'tests', 'test_*.py')]
for lab in json.loads((ROOT / 'catalog.json').read_text())['labs']:
    directory = ROOT / lab['path']
    if (directory / 'tests').is_dir():
        selectors.append((lab['id'], directory / 'tests', 'test_*.py'))
    if (directory / 'infra/test_app.py').is_file():
        selectors.append((lab['id'] + '-http', directory / 'infra', 'test_app.py'))
for name, directory, pattern in selectors:
    started = time.monotonic()
    result = subprocess.run([sys.executable, '-B', '-m', 'unittest', 'discover',
                             '-s', str(directory), '-p', pattern, '-v'],
                            cwd=ROOT, text=True, capture_output=True, timeout=300)
    results.append({'suite': name, 'exitCode': result.returncode,
                    'seconds': round(time.monotonic() - started, 2),
                    'output': result.stdout + result.stderr})
    print(('PASS' if result.returncode == 0 else 'FAIL') + ': ' + name, flush=True)
    if result.returncode:
        print(result.stdout + result.stderr)
destination = ROOT / 'validation/results'
destination.mkdir(parents=True, exist_ok=True)
(destination / 'local-tests.json').write_text(json.dumps(results, indent=2))
raise SystemExit(1 if any(result['exitCode'] for result in results) else 0)
