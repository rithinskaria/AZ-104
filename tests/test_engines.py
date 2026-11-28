"""Exercise both native engines with a fake Azure CLI; never contact Azure."""
import json
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
STUB = r'''#!/usr/bin/env python3
import json, os, sys
from pathlib import Path
a = sys.argv[1:]
with open(os.environ['AZ104_TEST_LOG'], 'a') as log:
    log.write(json.dumps(a) + '\n')
def value(flag):
    return a[a.index(flag) + 1]
if a[:2] == ['account','show']:
    print('test-subscription')
elif a[:2] == ['bicep','build']:
    parameters = {'location': {'type':'string','defaultValue':'eastus'},
        'allowedSshIp': {'type':'string'}, 'tags': {'type':'object','defaultValue':{}}}
    if os.environ.get('AZ104_TEST_OPERATOR'):
        parameters['operatorObjectId'] = {'type':'string'}
    Path(value('--outfile')).write_text(json.dumps({'parameters':parameters}))
elif a[:3] == ['rest','--method','get'] and value('--url') == 'https://graph.microsoft.com/v1.0/me':
    print('00000000-0000-0000-0000-000000000001')
elif a[:2] == ['group','exists']:
    print('true' if os.environ.get('AZ104_TEST_EXISTS') == 'true' else 'false')
elif a[:2] == ['group','show']:
    tags = {} if os.environ.get('AZ104_TEST_FOREIGN') else {
      'az104-managed':'learning-labs','az104-lab':'fixture'}
    print(json.dumps({'tags':tags}))
elif a[:3] == ['deployment','sub','what-if']:
    Path(os.environ['AZ104_TEST_CAPTURE']).write_text(Path(value('--template-file')).read_text())
    params = json.loads(Path(value('--parameters')[1:]).read_text())
    assert params['parameters']['p_allowedSshIp']['value'] == '203.0.113.10'
elif a[:3] == ['deployment','group','what-if']:
    pass
elif a[:3] == ['deployment','group','create']:
    print(json.dumps({'webAppUrl':{'type':'String','value':'https://example.test'}}))
elif a[:3] == ['deployment','group','show']:
    print(json.dumps({'properties':{'provisioningState':'Succeeded','outputs':{},
        'parameters':{'location':{'value':os.environ.get('AZ104_TEST_DEPLOYMENT_LOCATION','eastus')}}}}))
elif a[:2] in (['group','create'], ['group','delete']):
    pass
else:
    raise SystemExit('Unexpected fake Azure command: ' + repr(a))
'''


class NativeEngineTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix='az104-engine-tests-')
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.lab = self.root / 'lab with spaces'
        (self.lab / 'infra').mkdir(parents=True)
        (self.lab / 'infra/main.bicep').write_text('param location string = resourceGroup().location\nparam allowedSshIp string\nparam tags object = {}\n')
        self.metadata = {
            'id': 'fixture', 'title': 'Fixture', 'requiresSsh': False,
            'requiresRoleAssignment': False, 'paid': False
        }
        self.write_manifest()
        binary = self.root / 'bin'
        binary.mkdir()
        stub = binary / 'azstub.py'
        stub.write_text(STUB)
        if os.name == 'nt':
            (binary / 'az.cmd').write_text('@echo off\r\npython "%~dp0azstub.py" %*\r\n')
        else:
            executable = binary / 'az'
            executable.write_text(STUB)
            executable.chmod(0o755)
        self.log = self.root / 'commands.jsonl'
        self.capture = self.root / 'preview.bicep'
        self.env = dict(os.environ, PATH=str(binary) + os.pathsep + os.environ['PATH'],
                        AZ104_TEST_LOG=str(self.log), AZ104_TEST_CAPTURE=str(self.capture))
        for key in ('AZ104_TEST_FOREIGN', 'AZ104_TEST_EXISTS', 'AZ104_SUBSCRIPTION_ID'):
            self.env.pop(key, None)

    def write_manifest(self):
        (self.lab / 'lab.json').write_text(json.dumps(self.metadata))

    def run_engine(self, engine, action='deploy', preview=False, yes=False, ip='203.0.113.10', parameters=None, location=None):
        if self.log.exists():
            self.log.unlink()
        if engine == 'bash':
            if os.name == 'nt':
                self.skipTest('Bash entry points target Linux/macOS, not Windows WSL')
            if not shutil.which('bash') or not shutil.which('jq'):
                self.skipTest('Bash/jq unavailable on this runner')
            command = ['bash', str(ROOT / 'scripts/lab.sh'), action, str(self.lab),
                       '--resource-group', 'rg-fixture', '--allowed-ssh-ip', ip]
            command += ['--what-if'] if preview else []
            command += ['--yes'] if yes else []
        else:
            if not shutil.which('pwsh'):
                self.skipTest('PowerShell unavailable on this runner')
            command = ['pwsh', '-NonInteractive', '-NoLogo', '-NoProfile', '-File',
                       str(ROOT / 'scripts/lab.ps1'), '-Action', action.capitalize(),
                       '-LabDirectory', str(self.lab), '-ResourceGroup', 'rg-fixture',
                       '-AllowedSshIp', ip]
            command += ['-WhatIf'] if preview else []
            command += ['-Yes'] if yes else []
        if parameters is not None:
            path = self.root / 'extra parameters.json'
            path.write_text(json.dumps(parameters))
            command += ['--parameters' if engine == 'bash' else '-ParametersFile', str(path)]
        if location is not None:
            command += ['--location' if engine == 'bash' else '-Location', location]
        result = subprocess.run(command, env=self.env, text=True, capture_output=True, timeout=60)
        calls = [json.loads(line) for line in self.log.read_text().splitlines()] if self.log.exists() else []
        return result, calls

    def test_preview_never_creates_group_or_runs_hooks(self):
        for engine in ('bash', 'powershell'):
            with self.subTest(engine=engine):
                result, calls = self.run_engine(engine, preview=True)
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                self.assertTrue(any(call[:3] == ['deployment', 'sub', 'what-if'] for call in calls))
                self.assertFalse(any(call[:2] == ['group', 'create'] or call[:3] == ['deployment', 'group', 'create'] for call in calls))
                self.assertIn("scope: resourceGroup(resourceGroupName)", self.capture.read_text())
                self.assertIn('param p_allowedSshIp string', self.capture.read_text())
                self.assertNotIn('param labParameters object', self.capture.read_text())
                self.assertEqual(list((self.lab / 'infra').glob('.what-if-*')), [])
                self.assertFalse((self.lab / '.lab-state.json').exists())

    def test_cleanup_preview_is_never_destructive_even_with_confirmation(self):
        for engine in ('bash', 'powershell'):
            with self.subTest(engine=engine):
                result, calls = self.run_engine(engine, action='cleanup', preview=True, yes=True)
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                self.assertFalse(any(call[:2] == ['group', 'delete'] for call in calls))

    def test_cleanup_refuses_foreign_group(self):
        self.env['AZ104_TEST_FOREIGN'] = 'true'
        for engine in ('bash', 'powershell'):
            with self.subTest(engine=engine):
                result, calls = self.run_engine(engine, action='cleanup', yes=True)
                self.assertNotEqual(result.returncode, 0)
                self.assertFalse(any(call[:2] == ['group', 'delete'] for call in calls))

    def test_invalid_ip_cannot_reach_resource_mutation(self):
        for engine in ('bash', 'powershell'):
            for ip in ('*', '0.0.0.0/0', '2001:db8::1', '999.1.1.1', '01.2.3.4'):
                with self.subTest(engine=engine, ip=ip):
                    result, calls = self.run_engine(engine, ip=ip)
                    self.assertNotEqual(result.returncode, 0)
                    self.assertFalse(any(call[:2] == ['group', 'create'] or call[:3] == ['deployment', 'group', 'create'] for call in calls))

    def test_paid_lab_needs_acknowledgment_but_preview_does_not(self):
        self.metadata['paid'] = True
        self.write_manifest()
        for engine in ('bash', 'powershell'):
            with self.subTest(engine=engine):
                result, calls = self.run_engine(engine)
                self.assertNotEqual(result.returncode, 0)
                self.assertFalse(calls)
                result, _ = self.run_engine(engine, preview=True)
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_deploy_saves_scope_and_runs_only_its_fixture_hook(self):
        (self.lab / 'after-deploy.sh').write_text('#!/usr/bin/env bash\nprintf "%s" "$1" > "$(dirname "$1")/hook-ran"\n')
        (self.lab / 'after-deploy.ps1').write_text('param([string]$StatePath)\n[System.IO.File]::WriteAllText((Join-Path $PSScriptRoot "hook-ran"), $StatePath)\n')
        for engine in ('bash', 'powershell'):
            with self.subTest(engine=engine):
                marker = self.lab / 'hook-ran'
                if marker.exists():
                    marker.unlink()
                result, calls = self.run_engine(engine)
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                self.assertTrue(marker.exists())
                state = json.loads((self.lab / '.lab-state.json').read_text())
                self.assertEqual(state['resourceGroup'], 'rg-fixture')
                self.assertEqual(state['labId'], 'fixture')
                self.assertTrue(any(call[:3] == ['deployment', 'group', 'create'] for call in calls))

    def test_cleanup_requires_confirmation_and_verifies_deletion(self):
        for engine in ('bash', 'powershell'):
            with self.subTest(engine=engine):
                result, calls = self.run_engine(engine, action='cleanup')
                self.assertNotEqual(result.returncode, 0)
                self.assertFalse(any(call[:2] == ['group', 'delete'] for call in calls))
                result, calls = self.run_engine(engine, action='cleanup', yes=True)
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                self.assertTrue(any(call[:2] == ['group', 'delete'] for call in calls))
                self.assertTrue(any(call[:2] == ['group', 'exists'] for call in calls))

    def test_bad_custom_parameters_cannot_create_a_group(self):
        examples = (
            {'parameters': {'unknownName': {'value': 'x'}}},
            {'parameters': {'allowedSshIp': {'reference': 'not-a-value'}}},
            {'parameters': {'allowedSshIp': 'not-an-object'}},
        )
        for engine in ('bash', 'powershell'):
            for parameters in examples:
                with self.subTest(engine=engine, parameters=parameters):
                    result, calls = self.run_engine(engine, parameters=parameters)
                    self.assertNotEqual(result.returncode, 0)
                    self.assertFalse(any(call[:2] == ['group', 'create'] for call in calls))

    def test_parameter_file_path_with_spaces_is_supported(self):
        for engine in ('bash', 'powershell'):
            with self.subTest(engine=engine):
                result, _ = self.run_engine(engine, preview=True, parameters={
                    'parameters': {'allowedSshIp': {'value': '203.0.113.10'}}
                })
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_operator_identity_uses_subscription_scoped_graph_rest(self):
        self.env['AZ104_TEST_OPERATOR'] = 'true'
        for engine in ('bash', 'powershell'):
            with self.subTest(engine=engine):
                result, calls = self.run_engine(engine, preview=True)
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                graph = [call for call in calls if call[:3] == ['rest', '--method', 'get']]
                self.assertEqual(len(graph), 1)
                self.assertIn('--subscription', graph[0])
                self.assertFalse(any(call[:1] == ['ad'] for call in calls))

    def test_lab_region_default_can_be_explicitly_overridden(self):
        self.metadata['defaultLocation'] = 'eastus2'
        self.write_manifest()
        for engine in ('bash', 'powershell'):
            for override, expected in ((None, 'eastus2'), ('westus', 'westus')):
                with self.subTest(engine=engine, override=override):
                    result, _ = self.run_engine(engine, location=override)
                    self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                    state = json.loads((self.lab / '.lab-state.json').read_text())
                    self.assertEqual(state['location'], expected)

    def test_verification_retains_deployed_region_instead_of_local_default(self):
        self.env['AZ104_TEST_DEPLOYMENT_LOCATION'] = 'westus'
        for engine in ('bash', 'powershell'):
            with self.subTest(engine=engine):
                result, _ = self.run_engine(engine, action='verify')
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                state = json.loads((self.lab / '.lab-state.json').read_text())
                self.assertEqual(state['location'], 'westus')

    def test_parameter_file_cannot_bypass_ssh_source_validation(self):
        for engine in ('bash', 'powershell'):
            with self.subTest(engine=engine):
                result, calls = self.run_engine(engine, parameters={
                    'parameters': {'allowedSshIp': {'value': '*'}}
                })
                self.assertNotEqual(result.returncode, 0)
                self.assertFalse(any(call[:2] == ['group', 'create'] for call in calls))

    def test_parameter_file_region_is_retained_in_state_and_group_creation(self):
        for engine in ('bash', 'powershell'):
            with self.subTest(engine=engine):
                result, calls = self.run_engine(engine, parameters={
                    'parameters': {'location': {'value': 'westus'}}
                })
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                state = json.loads((self.lab / '.lab-state.json').read_text())
                self.assertEqual(state['location'], 'westus')
                creation = next(call for call in calls if call[:2] == ['group', 'create'])
                self.assertEqual(creation[creation.index('--location') + 1], 'westus')

    def test_parameter_file_cannot_redirect_fixture_operator(self):
        self.env['AZ104_TEST_OPERATOR'] = 'true'
        for engine in ('bash', 'powershell'):
            with self.subTest(engine=engine):
                result, calls = self.run_engine(engine, parameters={
                    'parameters': {'operatorObjectId': {'value': '00000000-0000-0000-0000-000000000002'}}
                })
                self.assertNotEqual(result.returncode, 0)
                self.assertFalse(any(call[:2] == ['group', 'create'] for call in calls))


if __name__ == '__main__':
    unittest.main()
