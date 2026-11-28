#!/usr/bin/env python3
"""Offline tests for the five owned P04/P05/P06/P08/P09 labs.

Real tools: local Bicep compiler, Bash/PowerShell parsers, ZIP tools, stdlib HTTP.
Every Azure/SSH call from an engine/hook is replaced by a rejecting local stub.
No Azure credentials, deployments, resource groups, guest disks or workloads.
Run: python3 -B -m unittest discover -s tests -v (from this lab).
Windows skips Bash subtests only; PowerShell uses native .cmd -> Python stubs.
"""
import importlib.util
import json
import os
from pathlib import Path
import shutil
import socket
import subprocess
import sys
import tempfile
import threading
import unittest
import urllib.error
import urllib.request
import xml.etree.ElementTree as ET
from http.server import ThreadingHTTPServer

sys.dont_write_bytecode = True
ROOT = Path(__file__).resolve().parents[4]
LABS = {
    "p04": ROOT / "labs/03-compute/managed-disks",
    "p05": ROOT / "labs/03-compute/vmss-autoscale",
    "p06": ROOT / "labs/04-networking/bastion-private-vm",
    "p08": ROOT / "labs/03-compute/app-service-slots",
    "p09": ROOT / "labs/05-monitoring-recovery/logs-alerts",
}


def engine_executable(engine, platform=None, which=None):
    """Skip only the unavailable engine, inside the caller's subTest context."""
    platform = os.name if platform is None else platform
    which = shutil.which if which is None else which
    if engine == "bash":
        if platform == "nt":
            raise unittest.SkipTest("Bash fixtures are POSIX-only; native PowerShell runs separately.")
        executable = which("bash")
        if not executable or not which("jq"):
            raise unittest.SkipTest("Bash/jq unavailable; native PowerShell runs separately.")
    elif engine == "powershell":
        executable = which("pwsh")
        if not executable:
            raise unittest.SkipTest("PowerShell unavailable; Bash runs separately where supported.")
    else:
        raise ValueError(f"Unknown test engine: {engine}")
    return executable


def write_cli_stub(directory, name, content, windows=None):
    """Windows must execute a .cmd shim, never a POSIX shebang-only fake az."""
    windows = os.name == "nt" if windows is None else windows
    script = directory / (f"{name}-stub.py" if windows else name)
    script.write_bytes(content.encode("utf-8"))
    if windows:
        launcher = directory / f"{name}.cmd"
        launcher.write_bytes((
            "@echo off\r\n"
            f'"{sys.executable}" "%~dp0{name}-stub.py" %*\r\n'
            "exit /b %errorlevel%\r\n"
        ).encode("utf-8"))
        return launcher
    script.chmod(0o755)
    return script


AZ_STUB = r'''#!/usr/bin/env python3
import json, os, sys, pathlib, zipfile
a = sys.argv[1:]
lab = os.environ["TEST_LAB"]
bad = os.environ.get("TEST_BAD", "")
base = "/subscriptions/fixture/resourceGroups/rg-fixture/providers"
vmid = base + "/Microsoft.Compute/virtualMachines/fixture-vm"
diskid = base + "/Microsoft.Compute/disks/fixture-data"
snapid = base + "/Microsoft.Compute/snapshots/fixture-snapshot"
copyid = base + "/Microsoft.Compute/disks/fixture-recovered"
dcrid = base + "/Microsoft.Insights/dataCollectionRules/fixture-dcr"
def emit(value): print(json.dumps(value))
def value(*names):
    for name in names:
        if name in a: return a[a.index(name)+1]
    return None
with open(os.environ["TEST_LOG"], "a") as log: log.write(json.dumps(["az"]+a)+"\n")
if a[:2] == ["account","show"]:
    print("fixture-subscription")
elif a[:2] == ["bicep","build"]:
    pathlib.Path(value("--outfile")).write_text(pathlib.Path(os.environ["TEST_COMPILED"]).read_text())
elif a[:3] == ["deployment","sub","what-if"]:
    text = pathlib.Path(value("--template-file")).read_text()
    assert "main.bicep" in text and "resourceGroup(" in text
    print("OFFLINE what-if fixture only; no Azure call.")
elif a[:2] == ["group","show"]:
    emit({"tags":{"az104-managed":"learning-labs","az104-lab":lab}})
elif a[:2] == ["provider","show"]:
    print("Registered")
elif a[:2] == ["vm","show"]:
    if lab == "p04":
        disks = [{"lun":0,"name":"fixture-data","diskSizeGb":8,"managedDisk":{"id":diskid}}]
        if os.environ.get("TEST_PENDING") != "true":
            disks.append({"lun":1,"name":"fixture-recovered","diskSizeGb":8,"managedDisk":{"id":copyid}})
        emit({"storageProfile":{"dataDisks":disks}})
    else: emit({"identity":{"type":"SystemAssigned"}})
elif a[:2] == ["disk","list"]:
    data = [{"id":diskid,"name":"fixture-data","diskSizeGb":16}]
    if os.environ.get("TEST_PENDING") != "true":
        data.append({"id":copyid,"name":"fixture-recovered","diskSizeGb":8,
                     "creationData":{"sourceResourceId":"/wrong" if bad=="lineage" else snapid}})
    emit(data)
elif a[:2] == ["snapshot","list"]:
    emit([] if os.environ.get("TEST_PENDING")=="true" else
         [{"id":snapid,"name":"fixture-snapshot","creationData":{"sourceResourceId":diskid}}])
elif a[:2] == ["vmss","show"]:
    emit({"orchestrationMode":"Uniform","overprovision":False,
          "sku":{"capacity":3 if bad=="capacity" else int(os.environ.get("TEST_CAPACITY","1"))},
          "upgradePolicy":{"mode":"Manual"},
          "virtualMachineProfile":{"networkProfile":{"networkInterfaceConfigurations":[
              {"ipConfigurations":[{}]}]}}})
elif a[:2] == ["vmss","list-instances"]:
    emit([{"instanceId":str(i),"provisioningState":"Succeeded",
           "osProfile":{"computerName":"fixture-"+str(i)}}
          for i in range(int(os.environ.get("TEST_CAPACITY","1")))])
elif a[:3] == ["network","lb","show"]:
    emit({"outboundRules":[{}],"loadBalancingRules":[{"frontendPort":80,"disableOutboundSnat":True}],
          "probes":[{"port":80,"requestPath":"/healthz"}],"inboundNatPools":[],"inboundNatRules":[]})
elif a[:3] == ["monitor","autoscale","show"]:
    if value("--query") == "enabled": print("false")
    else: emit({"enabled":False,"profiles":[{"capacity":{"minimum":"1","maximum":"2","default":"1"},
                                           "rules":[{},{}]}]})
elif a[:3] == ["network","bastion","show"]:
    emit({"sku":{"name":"Standard" if bad=="paid" else "Developer"},"virtualNetwork":{"id":base+"/vnet"},
          "ipConfigurations":[],"networkAcls":{"ipRules":[{"addressPrefix":"203.0.113.10/32"}]}})
elif a[:3] == ["network","nic","show"]:
    emit({"ipConfigurations":[{"privateIpAddress":"10.66.0.4","publicIpAddress":None}]})
elif a[:3] == ["network","public-ip","list"]:
    emit([])
elif a[:3] == ["network","nsg","show"]:
    emit({"securityRules":[{"direction":"Inbound","access":"Allow","sourceAddressPrefix":"VirtualNetwork",
                           "destinationPortRange":"22"}]})
elif a[:2] == ["webapp","show"]:
    emit({"httpsOnly":True,"defaultHostName":"fixture.staging.test" if "--slot" in a else "fixture.production.test"})
elif a[:3] == ["webapp","config","show"]:
    emit({"ftpsState":"Disabled","minTlsVersion":"1.2","scmMinTlsVersion":"1.2"})
elif a[:2] == ["webapp","deploy"]:
    # This branch never calls Azure. Inspect the actual local hook-created archive.
    archive = pathlib.Path(value("--src-path"))
    with zipfile.ZipFile(archive) as z:
        assert sorted(z.namelist()) == ["default.aspx","web.config"]
        expected = b'content="v2"' if "--slot" in a else b'content="v1"'
        assert expected in z.read("default.aspx")
    assert "--type" in a and value("--type") == "zip"
elif a[:3] == ["vm","extension","show"]:
    print("Succeeded")
elif a[:4] == ["monitor","log-analytics","workspace","show"]:
    emit({"sku":{"name":"PerGB2018"},"retentionInDays":30,"workspaceCapping":{"dailyQuotaGb":0.1}})
elif a[:4] == ["monitor","metrics","alert","show"]:
    print("false")
elif a[:2] == ["resource","show"]:
    resource = value("--ids")
    if "/basicPublishingCredentialsPolicies/" in resource:
        emit({"properties":{"allow":bad=="basic"}})
    elif resource.endswith("/config/slotConfigNames"):
        emit({"properties":{"appSettingNames":["LAB_SLOT"]}})
    elif "/dataCollectionRuleAssociations/" in resource:
        emit({"properties":{"dataCollectionRuleId":dcrid}})
    elif resource == dcrid:
        emit({"properties":{"dataSources":{"syslog":[{
            "facilityNames":["*"] if bad=="dcr" else ["local0"],"streams":["Microsoft-Syslog"],
            "logLevels":["Warning","Error","Critical","Alert","Emergency"]}]}}})
    else: raise SystemExit("Unexpected resource read: "+str(resource))
elif a[:1] == ["rest"]:
    assert value("--method") == "post"
    assert value("--url").startswith("https://api.loganalytics.azure.com/v1/workspaces/")
    assert value("--url").endswith("/query")
    assert value("--resource") == "https://api.loganalytics.io"
    raw_body = value("--body")
    body = json.loads(pathlib.Path(raw_body[1:]).read_text() if raw_body.startswith("@") else raw_body)
    assert body["timespan"] == "PT30M" and "| count" in body["query"]
    if bad == "query": raise SystemExit("OFFLINE query authorization failure")
    emit({"tables":[{"columns":[{"name":"Count","type":"long"}],
                     "rows":[[0 if os.environ.get("TEST_PENDING")=="true" else 1]]}]})
else:
    raise SystemExit("REFUSED unapproved Azure command in offline test: "+repr(a))
'''

CURL_STUB = r'''#!/usr/bin/env python3
import json, os, pathlib, sys
url = sys.argv[-1]
if url == "http://fixture.p05.test/":
    counter = pathlib.Path(os.environ["TEST_COUNTER"])
    n = int(counter.read_text()) if counter.exists() else 0
    counter.write_text(str(n+1))
    print(json.dumps({"course":"AZ-104","release":"v1","instance":"fixture-"+str(n % int(os.environ.get("TEST_CAPACITY","1")))}))
else:
    body = "staging" if "staging" in url else "production"
    print(pathlib.Path(os.environ["TEST_"+body.upper()]).read_text())
'''

SSH_STUB = r'''#!/usr/bin/env python3
import json, os, sys
with open(os.environ["TEST_LOG"], "a") as log: log.write(json.dumps(["ssh"]+sys.argv[1:])+"\n")
assert sys.argv[-1] == "sudo python3 - verify 1 fixture-recovered"
assert "def verify(" in sys.stdin.read()
print("OFFLINE checksum-reader invocation fixture, not a live disk test.")
'''

KEYGEN_STUB = r'''#!/usr/bin/env python3
import os, pathlib, sys
if "-l" in sys.argv: raise SystemExit(0)
path = pathlib.Path(sys.argv[sys.argv.index("-f")+1])
home = pathlib.Path(os.environ["HOME"]).resolve()
temporary = pathlib.Path(os.environ["TEST_TEMP_ROOT"]).resolve()
assert home in path.resolve().parents or (
    temporary in path.resolve().parents and path.name == "preview-key"
), (str(path), str(home), str(temporary))
path.write_text("OFFLINE fake key, not a cryptographic credential")
path.with_suffix(".pub").write_text("ssh-rsa OFFLINE-fixture-only")
'''

PS_HTTP = r'''
param([string]$ScriptPath, [string]$ArgumentsPath)
$ErrorActionPreference = 'Stop'
# Keep the automatic HOME variable private to this child PowerShell process,
# including on Windows where its default is USERPROFILE rather than env:HOME.
Set-Variable -Name HOME -Scope Global -Value $env:TEST_HOME -Force
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
# Refuse to run a hook if PATH resolution could reach real Azure/SSH tools.
foreach ($name in @('az', 'ssh', 'ssh-keygen')) {
    $fileName = if ($IsWindows) { "$name.cmd" } else { $name }
    $expected = [System.IO.Path]::GetFullPath((Join-Path $env:TEST_BIN $fileName))
    $resolved = Get-Command $name -CommandType Application -ErrorAction Stop | Select-Object -First 1
    $actual = [System.IO.Path]::GetFullPath($resolved.Source)
    if ($actual -ne $expected) { throw "Fixture refused non-stub executable: $name (expected '$expected', got '$actual')" }
}
function Invoke-WebRequest {
    param([string]$Uri, [int]$TimeoutSec)
    $path = if ($Uri -like '*staging*') { $env:TEST_STAGING } else { $env:TEST_PRODUCTION }
    return [pscustomobject]@{ Content = (Get-Content -LiteralPath $path -Raw) }
}
$global:Az104FixtureCounter = 0
function Invoke-RestMethod {
    param([string]$Uri, $Headers, [int]$TimeoutSec, [switch]$DisableKeepAlive)
    $n = $global:Az104FixtureCounter % [int]$env:TEST_CAPACITY
    $global:Az104FixtureCounter++
    return [pscustomobject]@{ course = 'AZ-104'; release = 'v1'; instance = "fixture-$n" }
}
$testParameters = Get-Content -LiteralPath $ArgumentsPath -Raw | ConvertFrom-Json -AsHashtable
& $ScriptPath @testParameters
'''


class OwnedLabContractTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.temporary = tempfile.TemporaryDirectory(prefix="az104-owned-offline-")
        cls.addClassCleanup(cls.temporary.cleanup)
        # macOS /var is a symlink to /private/var; Get-Command canonicalizes it.
        cls.temp = Path(cls.temporary.name).resolve()
        cls.compiled = {}
        az = shutil.which("az")
        if not az:
            raise unittest.SkipTest("Local Azure CLI/Bicep compiler is required for compilation only.")
        for lab_id, lab in LABS.items():
            result = subprocess.run(
                [az, "bicep", "build", "--file", str(lab / "infra/main.bicep"),
                 "--stdout", "--only-show-errors"], capture_output=True, text=True, timeout=90)
            if result.returncode:
                raise RuntimeError(result.stderr)
            template = json.loads(result.stdout)
            cls.compiled[lab_id] = template
            (cls.temp / f"{lab_id}.json").write_text(json.dumps(template))
        cls.binary = cls.temp / "bin"
        cls.binary.mkdir()
        for name, content in (("az", AZ_STUB), ("curl", CURL_STUB),
                              ("ssh", SSH_STUB), ("ssh-keygen", KEYGEN_STUB)):
            write_cli_stub(cls.binary, name, content)
        cls.bootstrap = cls.temp / "http-fixture.ps1"
        cls.bootstrap.write_text(PS_HTTP)

    def setUp(self):
        # Exercise quoted paths in .cmd shims, PowerShell and the POSIX hooks.
        self.case = Path(tempfile.mkdtemp(prefix="case with spaces-", dir=self.temp))
        self.log = self.case / "commands.jsonl"
        self.state_path = self.case / "state.json"
        home = self.case / "home"
        home.mkdir()
        temporary = self.case / "tmp"
        temporary.mkdir()
        (home / ".ssh").mkdir()
        # Preseed complete non-credential fixture pairs. macOS mktemp -d can use
        # DARWIN_USER_TEMP_DIR rather than TMPDIR; never let a key stub escape HOME.
        for lab_id in ("p04", "p05", "p06", "p09"):
            key = home / f".ssh/az104-{lab_id}"
            key.write_text("OFFLINE non-credential")
            key.with_suffix(".pub").write_text("ssh-rsa OFFLINE-fixture-only")
        key = home / ".ssh/az104-p04"
        self.env = dict(
            os.environ, PATH=str(self.binary) + os.pathsep + os.environ["PATH"],
            HOME=str(home), TMPDIR=str(temporary), TEST_TEMP_ROOT=str(self.case),
            USERPROFILE=str(home), TEMP=str(temporary), TMP=str(temporary),
            TEST_HOME=str(home), TEST_BIN=str(self.binary),
            PYTHONUTF8="1", PYTHONIOENCODING="utf-8",
            TEST_LOG=str(self.log), TEST_COUNTER=str(self.case / "counter"),
            TEST_CAPACITY="1", AZ104_SSH_PRIVATE_KEY=str(key),
            TEST_PRODUCTION=str(self.case / "production.html"),
            TEST_STAGING=str(self.case / "staging.html"))
        for name in ("TEST_BAD", "TEST_PENDING", "AZ104_SUBSCRIPTION_ID", "BASH_ENV", "ENV"):
            self.env.pop(name, None)
        self.pages(swapped=False)

    def pages(self, swapped):
        for slot, version in (("production", "v2" if swapped else "v1"),
                              ("staging", "v1" if swapped else "v2")):
            text = (LABS["p08"] / "samples" / version / "default.aspx").read_text()
            import re
            text = re.sub(r"<%=.*?%>", lambda m: slot if "LAB_SLOT" in m[0] else
                          f"fixture.{slot}.test", text)
            Path(self.env["TEST_" + slot.upper()]).write_text(text)

    def prepare(self, lab_id):
        self.env["TEST_LAB"] = lab_id
        self.env["TEST_COMPILED"] = str(self.temp / f"{lab_id}.json")
        base = "/subscriptions/fixture/resourceGroups/rg-fixture/providers"
        values = {
            "vmName": "fixture-vm", "vmId": base + "/Microsoft.Compute/virtualMachines/fixture-vm",
            "sshTarget": "kodekloud@fixture.test", "dataDiskName": "fixture-data",
            "dataDiskId": base + "/Microsoft.Compute/disks/fixture-data", "dataDiskLun": 0,
            "snapshotName": "fixture-snapshot", "recoveredDiskName": "fixture-recovered",
            "vmssName": "fixture-vmss", "vmssId": base + "/Microsoft.Compute/virtualMachineScaleSets/fixture",
            "loadBalancerName": "fixture-lb", "autoscaleName": "fixture-autoscale",
            "nsgName": "fixture-nsg", "webUrl": "http://fixture.p05.test/",
            "nicId": base + "/Microsoft.Network/networkInterfaces/fixture", "privateIpAddress": "10.66.0.4",
            "bastionName": "fixture-bastion", "vnetName": "fixture-vnet",
            "appName": "fixture-app", "appId": base + "/Microsoft.Web/sites/fixture-app",
            "planName": "fixture-plan", "slotName": "staging",
            "productionUrl": "https://fixture.production.test/", "stagingUrl": "https://fixture.staging.test/",
            "workspaceName": "fixture-logs", "workspaceId": base + "/Microsoft.OperationalInsights/workspaces/fixture",
            "workspaceCustomerId": "fixture-workspace", "dcrName": "fixture-dcr",
            "dcrId": base + "/Microsoft.Insights/dataCollectionRules/fixture-dcr",
            "actionGroupName": "fixture-actions", "actionGroupId": base + "/Microsoft.Insights/actionGroups/fixture",
            "cpuAlertName": "fixture-cpu",
        }
        state = {
            "schemaVersion": 1, "labId": lab_id, "resourceGroup": "rg-fixture",
            "subscriptionId": "fixture-subscription", "location": "eastus2" if lab_id == "p06" else "eastus",
            "deploymentName": "az104-lab",
            "outputs": {name: {"type": "String", "value": values[name]}
                        for name in self.compiled[lab_id]["outputs"]},
        }
        self.state_path.write_text(json.dumps(state))
        if self.log.exists():
            self.log.unlink()
        counter = Path(self.env["TEST_COUNTER"])
        if counter.exists():
            counter.unlink()

    def powershell_command(self, script, parameters):
        executable = engine_executable("powershell")
        arguments_path = self.case / "powershell-arguments.json"
        arguments_path.write_text(json.dumps(parameters), encoding="utf-8")
        return [executable, "-NoLogo", "-NoProfile", "-NonInteractive", "-File",
                str(self.bootstrap), "-ScriptPath", str(script),
                "-ArgumentsPath", str(arguments_path)]

    def hook(self, lab_id, engine, name):
        executable = engine_executable(engine)
        self.prepare(lab_id)
        if engine == "bash":
            if lab_id == "p08" and name == "after-deploy" and not shutil.which("zip"):
                self.skipTest("zip unavailable for this Bash preparation fixture only.")
            command = [executable, str(LABS[lab_id] / f"{name}.sh"), str(self.state_path)]
        else:
            command = self.powershell_command(
                LABS[lab_id] / f"{name}.ps1", {"StatePath": str(self.state_path)})
        return subprocess.run(command, env=self.env, text=True, capture_output=True, timeout=90)

    def calls(self):
        return [json.loads(line) for line in self.log.read_text().splitlines()] if self.log.exists() else []

    def test_metadata_and_compiled_safety_contract(self):
        for lab_id, lab in LABS.items():
            with self.subTest(lab=lab_id):
                manifest = json.loads((lab / "lab.json").read_text())
                for key in ("id", "title", "domain", "proposalId", "curriculum", "cost",
                            "requiresSsh", "requiresRoleAssignment", "paid", "description"):
                    self.assertIn(key, manifest)
                self.assertEqual(manifest["id"], lab_id)
                self.assertFalse(manifest["requiresRoleAssignment"])
                self.assertEqual(manifest["paid"], lab_id in ("p05", "p08", "p09"))
                for shell in ("sh", "ps1"):
                    for hook in ("after-deploy", "verify-scenario"):
                        self.assertTrue((lab / f"{hook}.{shell}").is_file())
                self.assertEqual(self.compiled[lab_id]["$schema"],
                                 "https://schema.management.azure.com/schemas/2019-04-01/deploymentTemplate.json#")
        self.assertEqual(self.compiled["p05"]["parameters"]["instanceCount"]["minValue"], 1)
        self.assertEqual(self.compiled["p05"]["parameters"]["instanceCount"]["maxValue"], 2)
        self.assertIs(self.compiled["p05"]["parameters"]["enableAutoscale"]["defaultValue"], False)
        self.assertNotIn("eastus", self.compiled["p06"]["parameters"]["location"]["allowedValues"])
        bastion_manifest = json.loads((LABS["p06"] / "lab.json").read_text())
        self.assertEqual(bastion_manifest["defaultLocation"], "eastus2")
        self.assertEqual(bastion_manifest["validationLocation"], "eastus2")
        self.assertNotIn("sshTarget", self.compiled["p06"]["outputs"])
        app = next(r for r in self.compiled["p08"]["resources"] if r["type"] == "Microsoft.Web/sites")
        self.assertEqual(app["identity"]["type"], "SystemAssigned")
        self.assertIs(self.compiled["p09"]["parameters"]["enableCpuAlert"]["defaultValue"], False)

    def test_paired_after_hooks_only_prepare_documented_fixtures(self):
        for lab_id in LABS:
            for engine in ("bash", "powershell"):
                with self.subTest(lab=lab_id, engine=engine):
                    result = self.hook(lab_id, engine, "after-deploy")
                    self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                    uploads = [c for c in self.calls() if c[:3] == ["az", "webapp", "deploy"]]
                    self.assertEqual(len(uploads), 2 if lab_id == "p08" else 0)
                    for upload in uploads:
                        self.assertFalse(Path(upload[upload.index("--src-path") + 1]).exists())

    def test_paired_verifiers_accept_controlled_baselines(self):
        for lab_id in LABS:
            for engine in ("bash", "powershell"):
                with self.subTest(lab=lab_id, engine=engine):
                    result = self.hook(lab_id, engine, "verify-scenario")
                    self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                    self.assertFalse(any(c[:3] == ["az", "webapp", "deploy"] for c in self.calls()))
                    for call in self.calls():
                        if call[:2] == ["az", "rest"] and "--body" in call:
                            body = call[call.index("--body") + 1]
                            if body.startswith("@"):
                                self.assertFalse(Path(body[1:]).exists())

    def test_pending_is_not_reported_as_completed_recovery_or_ingestion(self):
        self.env["TEST_PENDING"] = "true"
        for lab_id in ("p04", "p09"):
            for engine in ("bash", "powershell"):
                with self.subTest(lab=lab_id, engine=engine):
                    result = self.hook(lab_id, engine, "verify-scenario")
                    self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                    self.assertIn("PENDING", result.stdout)
                    self.assertFalse(any(c[0] == "ssh" for c in self.calls()))

    def test_both_verifiers_reject_unsafe_drift_or_query_failure(self):
        for lab_id, bad in (("p04", "lineage"), ("p05", "capacity"), ("p06", "paid"),
                            ("p08", "basic"), ("p09", "dcr"), ("p09", "query")):
            for engine in ("bash", "powershell"):
                with self.subTest(lab=lab_id, bad=bad, engine=engine):
                    self.env["TEST_BAD"] = bad
                    result = self.hook(lab_id, engine, "verify-scenario")
                    self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)
                    self.assertTrue(self.calls(), "Failure occurred before the rejecting Azure fixture ran: " +
                                    result.stdout + result.stderr)

    def test_two_instance_and_swapped_page_evidence(self):
        self.env["TEST_CAPACITY"] = "2"
        self.pages(swapped=True)
        for engine in ("bash", "powershell"):
            for lab_id in ("p05", "p08"):
                with self.subTest(lab=lab_id, engine=engine):
                    result = self.hook(lab_id, engine, "verify-scenario")
                    self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                    if lab_id == "p08":
                        self.assertIn("Swapped mapping verified", result.stdout)

    def test_actual_owned_wrappers_preview_without_hooks_or_group_creation(self):
        for lab_id, lab in LABS.items():
            for engine in ("bash", "powershell"):
                with self.subTest(lab=lab_id, engine=engine):
                    executable = engine_executable(engine)
                    self.prepare(lab_id)
                    previews_before = set((lab / "infra").glob(".what-if-*"))
                    if engine == "bash":
                        command = [executable, str(lab / "deploy.sh"), "--resource-group", "rg-fixture",
                                   "--location", "eastus2", "--allowed-ssh-ip", "203.0.113.10", "--what-if"]
                    else:
                        command = self.powershell_command(lab / "deploy.ps1", {
                            "ResourceGroup": "rg-fixture", "Location": "eastus2",
                            "AllowedSshIp": "203.0.113.10", "WhatIf": True})
                    result = subprocess.run(command, env=self.env, text=True, capture_output=True, timeout=90)
                    self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                    calls = [c[1:] for c in self.calls()]
                    self.assertTrue(any(c[:3] == ["deployment", "sub", "what-if"] for c in calls))
                    self.assertTrue(all(c[:2] in (["account", "show"], ["bicep", "build"]) or
                                        c[:3] == ["deployment", "sub", "what-if"] for c in calls))
                    self.assertEqual(set((lab / "infra").glob(".what-if-*")), previews_before)

    def test_paid_gates_precede_any_azure_call(self):
        for lab_id in ("p05", "p08", "p09"):
            for engine in ("bash", "powershell"):
                with self.subTest(lab=lab_id, engine=engine):
                    executable = engine_executable(engine)
                    self.prepare(lab_id)
                    if engine == "bash":
                        command = [executable, str(LABS[lab_id] / "deploy.sh"), "--resource-group", "rg-fixture"]
                    else:
                        command = self.powershell_command(
                            LABS[lab_id] / "deploy.ps1", {"ResourceGroup": "rg-fixture"})
                    result = subprocess.run(command, env=self.env, text=True, capture_output=True, timeout=30)
                    self.assertNotEqual(result.returncode, 0)
                    self.assertIn("paid", (result.stdout + result.stderr).lower())
                    self.assertEqual(self.calls(), [])

    def test_unsupported_developer_region_blocks_before_azure(self):
        for engine in ("bash", "powershell"):
            with self.subTest(engine=engine):
                executable = engine_executable(engine)
                self.prepare("p06")
                if engine == "bash":
                    command = [executable, str(LABS["p06"] / "samples/preflight.sh"), "eastus"]
                else:
                    command = self.powershell_command(
                        LABS["p06"] / "samples/preflight.ps1", {"Location": "eastus"})
                result = subprocess.run(command, env=self.env, text=True, capture_output=True, timeout=30)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("BLOCKED", result.stdout + result.stderr)
                self.assertEqual(self.calls(), [])

    def test_windows_launcher_uses_explicit_python_and_preserves_exit_code(self):
        target = self.case / "windows launcher"
        target.mkdir()
        launcher = write_cli_stub(target, "az", AZ_STUB, windows=True)
        self.assertEqual(launcher.name, "az.cmd")
        text = launcher.read_bytes()
        self.assertIn(f'"{sys.executable}" "%~dp0az-stub.py" %*'.encode("utf-8"), text)
        self.assertIn(b"exit /b %errorlevel%\r\n", text)
        self.assertEqual((target / "az-stub.py").read_text(encoding="utf-8"), AZ_STUB)
        self.assertFalse((target / "az").exists())

    def test_windows_and_missing_bash_do_not_disable_powershell(self):
        lookup = lambda name: "fixture-pwsh" if name == "pwsh" else None
        for platform in ("nt", "posix"):
            with self.subTest(platform=platform):
                with self.assertRaises(unittest.SkipTest):
                    engine_executable("bash", platform=platform, which=lookup)
                self.assertEqual(engine_executable("powershell", platform=platform, which=lookup),
                                 "fixture-pwsh")

    @unittest.skipUnless(os.name == "nt", "Native Windows .cmd smoke test; POSIX uses executable stubs.")
    def test_native_windows_az_cmd_python_stub_without_bash(self):
        self.prepare("p06")
        command = self.powershell_command(
            LABS["p06"] / "samples/preflight.ps1", {"Location": "eastus2"})
        result = subprocess.run(command, env=self.env, text=True, capture_output=True, timeout=30)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(len(self.calls()), 2)
        self.assertTrue(all(call[:3] == ["az", "provider", "show"] for call in self.calls()))

    def test_assets_and_bounded_workloads(self):
        ET.parse(LABS["p08"] / "samples/web.config")
        for lab_id, seconds in (("p05", 600), ("p09", 480)):
            text = (LABS[lab_id] / "samples/start-cpu.sh").read_text()
            self.assertIn(f"RuntimeMaxSec={seconds}", text)
            commands = "\n".join(line for line in text.splitlines() if not line.startswith("#"))
            self.assertNotIn("apt ", commands)
            self.assertNotIn("pip ", commands)
        self.assertNotIn("packages:", (LABS["p05"] / "samples/cloud-init.yaml").read_text())

    def test_real_stdlib_server_on_ephemeral_localhost_port(self):
        spec = importlib.util.spec_from_file_location("course_server", LABS["p05"] / "samples/server.py")
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        server = ThreadingHTTPServer(("127.0.0.1", 0), module.Handler)
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            url = f"http://127.0.0.1:{server.server_port}"
            with urllib.request.urlopen(url + "/", timeout=5) as response:
                body = json.load(response)
                self.assertEqual(body["instance"], socket.gethostname())
                self.assertEqual(body["course"], "AZ-104")
            with urllib.request.urlopen(url + "/healthz", timeout=5) as response:
                self.assertEqual(response.read(), b"ok\n")
            with self.assertRaises(urllib.error.HTTPError) as error:
                urllib.request.urlopen(url + "/absent", timeout=5)
            self.assertEqual(error.exception.code, 404)
        finally:
            server.shutdown()
            server.server_close()
            thread.join(timeout=5)


if __name__ == "__main__":
    unittest.main(verbosity=2)
