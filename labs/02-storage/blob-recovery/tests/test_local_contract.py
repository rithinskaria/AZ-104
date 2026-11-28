#!/usr/bin/env python3
"""Local-only regression checks for the five jointly authored labs.

Co-located in an owned lab because the repository-wide tests directory is shared.
Requires Python 3; Bash/jq and PowerShell are exercised when available. Every hook
gets a fake Azure CLI at the front of PATH. No login, deployment or cloud request.
"""
import ast
from contextlib import redirect_stdout
import hashlib
import importlib.util
import io
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

ROOT = Path(__file__).resolve().parents[4]
LABS = {
    "p01": ROOT / "labs/02-storage/blob-recovery",
    "p02": ROOT / "labs/01-identity-governance/rbac-data-access",
    "p03": ROOT / "labs/01-identity-governance/policy-guardrails",
    "p07": ROOT / "labs/02-storage/sas-revocation",
    "p10": ROOT / "labs/03-compute/aci-persistence",
}
FIXTURES = {"p01": "v1.txt", "p02": "message.txt", "p07": "handoff.txt"}
ROLE_READER = "acdd72a7-3385-48ef-bd42-f606fba81ae7"
STUB = r'''#!/usr/bin/env python3
import json, os, sys
from pathlib import Path
a = sys.argv[1:]
lab, mode = os.environ["TEST_LAB"], os.environ["TEST_MODE"]
with Path(os.environ["TEST_LOG"]).open("a") as log:
    log.write(json.dumps(a) + "\n")
def value(flag):
    return a[a.index(flag) + 1]
def emit(value):
    print(json.dumps(value))
scope = "/subscriptions/local-only/resourceGroups/rg-local-only"
if a[:2] == ["group", "show"]:
    emit({"tags": {} if mode == "foreign" else {"az104-managed":"learning-labs", "az104-lab":lab}})
elif a[:3] == ["storage", "blob", "exists"]:
    marker = Path(os.environ["TEST_RETRY"])
    if mode == "denied" or (mode == "retry" and not marker.exists()):
        marker.touch()
        sys.stderr.write("Simulated AuthorizationPermissionMismatch; no cloud call.\n")
        raise SystemExit(1)
    print("false" if mode in ("fresh", "retry") else "true")
elif a[:3] == ["storage", "blob", "upload"]:
    assert value("--auth-mode") == "login"
    assert value("--overwrite") == "false"
    assert Path(value("--file")).is_file()
elif a[:3] == ["storage", "account", "show"]:
    shared = lab in ("p07", "p10")
    shared = not shared if mode == "wrong-key" else shared
    if lab == "p10":
        emit({"sharedKey":shared, "anonymous":False, "tls":"TLS1_2", "sku":"Standard_LRS"})
    elif lab == "p03":
        emit({"name":"stlocalonly", "projectTag":None, "sharedKey":False})
    else:
        settings = {"allowSharedKeyAccess":shared, "allowBlobPublicAccess":False,
          "minimumTlsVersion":"TLS1_2", "publicNetworkAccess":"Enabled",
          "sku":{"name":"Standard_LRS"}, "networkRuleSet":{"defaultAction":"Allow"}}
        settings["supportsHttpsTrafficOnly" if mode == "https-alias" else "enableHttpsTrafficOnly"] = True
        emit(settings)
elif a[:4] == ["storage", "account", "blob-service-properties", "show"]:
    emit({"isVersioningEnabled":True, "containerDeleteRetentionPolicy":{"enabled":True,"days":7}})
elif a[:3] == ["storage", "container-rm", "show"]:
    print("None")
elif a[:3] == ["storage", "blob", "download"]:
    source = Path(os.environ["TEST_FIXTURE"])
    Path(value("--file")).write_bytes(b"not v1\n" if mode == "bad-bytes" else source.read_bytes())
elif a[:2] == ["vm", "show"]:
    emit({"provisioningState":"Succeeded", "identity":{"principalId":"local-principal"}})
elif a[:3] == ["role", "assignment", "list"]:
    emit([] if mode == "missing-role" else [{"principalId":"local-principal",
      "roleDefinitionId":"/providers/Microsoft.Authorization/roleDefinitions/acdd72a7-3385-48ef-bd42-f606fba81ae7"}])
elif a[:3] == ["policy", "assignment", "show"]:
    definition = {"p03-audit-tags":"871b6d14-10aa-478d-b590-94f262ecfa99",
      "p03-inherit-tag":"ea3f2387-9b95-492a-a190-fcdc54f7b070",
      "p03-allowed-locations":"e56962a6-4747-49cd-b67b-bf8b01975c4c"}[value("--name")]
    emit({"scope":"/subscriptions/local-only" if mode == "wrong-scope" else scope,
      "policyDefinitionId":"/providers/Microsoft.Authorization/policyDefinitions/" + definition,
      "enforcementMode":"DoNotEnforce"})
elif a[:3] == ["storage", "share-rm", "show"]:
    emit({"protocol":"SMB", "quota":1})
elif a[:2] == ["container", "show"]:
    assert "--query" in a and "storageAccountKey" not in value("--query")
    emit({"state":"Succeeded", "runtime":"Pending" if mode == "not-running" else "Running",
      "os":"Linux", "root":1000 if mode == "non-root" else 0, "mount":"/mnt/az104-data"})
else:
    raise SystemExit("Unexpected fake Azure command (refused): " + repr(a))
'''


class LocalContractTests(unittest.TestCase):
    def run_hook(self, lab_id, hook, engine, mode="present"):
        if engine == "bash":
            if os.name == "nt":
                self.skipTest("Bash entry points target native Linux/macOS, not Windows/WSL")
            if not shutil.which("bash") or not shutil.which("jq"):
                self.skipTest("Bash/jq not available")
        elif not shutil.which(engine):
            self.skipTest(f"{engine} not available")
        with tempfile.TemporaryDirectory(prefix="az104-owned-hook-") as directory:
            temporary = Path(directory)
            binary = temporary / "bin"
            binary.mkdir()
            if os.name == "nt":
                (binary / "azstub.py").write_text(STUB, encoding="utf-8")
                (binary / "az.cmd").write_text(
                    f'@echo off\n"{sys.executable}" "%~dp0azstub.py" %*\nexit /b %errorlevel%\n',
                    encoding="utf-8",
                )
            else:
                stub = binary / "az"
                stub.write_text(STUB)
                stub.chmod(0o755)
                # Hook sleeps are replaced, so exhausted propagation tests finish locally.
                sleep = binary / "sleep"
                sleep.write_text("#!/bin/sh\nexit 0\n")
                sleep.chmod(0o755)
            log = temporary / "commands.jsonl"
            scope = "/subscriptions/local-only/resourceGroups/rg-local-only"
            values = {
                "storageAccountName": "stlocalonly", "containerName": "documents",
                "blobName": "document.txt", "storageAccountId": scope + "/providers/Microsoft.Storage/storageAccounts/stlocalonly",
                "resourceGroupScope": scope, "vmName": "vm-local", "vmPrincipalId": "local-principal",
                "auditAssignmentName": "p03-audit-tags", "inheritAssignmentName": "p03-inherit-tag",
                "locationAssignmentName": "p03-allowed-locations", "fileShareName": "lab-data",
                "containerGroupName": "aci-local", "mountPath": "/mnt/az104-data",
            }
            state_path = temporary / "state.json"
            state_path.write_text(json.dumps({
                "schemaVersion": 1, "labId": lab_id, "subscriptionId": "local-only",
                "resourceGroup": "rg-local-only", "location": "eastus",
                "deploymentName": "az104-lab",
                "outputs": {key: {"type": "String", "value": value} for key, value in values.items()},
            }))
            suffix = "sh" if engine == "bash" else "ps1"
            env = dict(os.environ, PATH=str(binary) + os.pathsep + os.environ["PATH"],
                       TEST_LAB=lab_id, TEST_MODE=mode, TEST_LOG=str(log),
                       TEST_RETRY=str(temporary / "retried"),
                       TEST_FIXTURE=str(LABS[lab_id] / "samples" / FIXTURES.get(lab_id, "unused")),
                       TEST_HOOK=str(LABS[lab_id] / f"{hook}.{suffix}"),
                       TEST_STATE=str(state_path))
            if engine == "bash":
                command = ["/bin/bash", env["TEST_HOOK"], str(state_path)]
            else:
                command = [
                    "pwsh", "-NoLogo", "-NoProfile", "-NonInteractive", "-Command",
                    "$ErrorActionPreference='Stop'; function global:Start-Sleep { param([int]$Seconds) }; "
                    "& $env:TEST_HOOK -StatePath $env:TEST_STATE",
                ]
            result = subprocess.run(command, env=env, text=True, capture_output=True, timeout=45)
            calls = [json.loads(line) for line in log.read_text().splitlines()] if log.exists() else []
            return result, calls

    def test_metadata_and_fixture_hashes(self):
        required = {"id", "title", "domain", "proposalId", "curriculum", "cost",
                    "requiresSsh", "requiresRoleAssignment", "paid", "description"}
        catalog = {entry["id"]: entry for entry in json.loads((ROOT / "catalog.json").read_text())["labs"]}
        for lab_id, path in LABS.items():
            with self.subTest(lab=lab_id):
                manifest = json.loads((path / "lab.json").read_text())
                self.assertTrue(required <= manifest.keys())
                self.assertEqual(manifest["id"], lab_id)
                self.assertEqual(path, ROOT / catalog[lab_id]["path"])
                self.assertTrue(manifest["curriculum"])
                self.assertIn(manifest["cost"], ("very-low", "low", "moderate"))
                for field in ("requiresSsh", "requiresRoleAssignment", "paid"):
                    self.assertIsInstance(manifest[field], bool)
                for source in path.rglob("*.py"):
                    ast.parse(source.read_text(), filename=str(source))
        for lab_id, names in (("p01", {"v1": "v1.txt", "v2": "v2.txt"}),
                              ("p02", {"message": "message.txt"})):
            base = LABS[lab_id] / "samples"
            expected = json.loads((base / "checksums.json").read_text())
            for key, name in names.items():
                self.assertEqual(hashlib.sha256((base / name).read_bytes()).hexdigest(), expected[key])

    def test_compiled_security_baselines(self):
        az = shutil.which("az")
        if not az:
            self.skipTest("Azure CLI/Bicep compiler not available; no installation attempted")
        for lab_id, path in LABS.items():
            with self.subTest(lab=lab_id):
                # This command only compiles local Bicep; it cannot deploy resources.
                result = subprocess.run(
                    [az, "bicep", "build", "--file", str(path / "infra/main.bicep"),
                     "--stdout", "--only-show-errors"], text=True, capture_output=True, timeout=90,
                )
                self.assertEqual(result.returncode, 0, result.stderr)
                template = json.loads(result.stdout)
                values = template["resources"]
                resources = list(values.values()) if isinstance(values, dict) else values
                accounts = [item for item in resources if item["type"] == "Microsoft.Storage/storageAccounts"]
                self.assertEqual(len(accounts), 1)
                account = accounts[0]
                settings = account["properties"]
                self.assertEqual(account["sku"]["name"], "Standard_LRS")
                self.assertIs(settings["allowBlobPublicAccess"], False)
                self.assertIs(settings["supportsHttpsTrafficOnly"], True)
                self.assertEqual(settings["minimumTlsVersion"], "TLS1_2")
                self.assertEqual(settings["encryption"]["keySource"], "Microsoft.Storage")
                self.assertEqual(settings["allowSharedKeyAccess"], lab_id in ("p07", "p10"))
                self.assertEqual(settings["publicNetworkAccess"], "Disabled" if lab_id == "p03" else "Enabled")
                self.assertEqual(settings["networkAcls"]["defaultAction"], "Deny" if lab_id == "p03" else "Allow")
                self.assertNotIn("listKeys(", json.dumps(template["outputs"]))
                self.assertNotIn("listServiceSas(", json.dumps(template))
                if lab_id == "p02":
                    self.assertNotIn("2a2b9908-6ea1-4ae2-8e65-a410df84e7d1", json.dumps(template))
                if lab_id == "p03":
                    self.assertFalse(any(item["type"] == "Microsoft.Authorization/policyDefinitions" for item in resources))
                    assignments = [item for item in resources if item["type"] == "Microsoft.Authorization/policyAssignments"]
                    self.assertEqual(len(assignments), 3)
                    self.assertTrue(all(item["properties"]["enforcementMode"] == "DoNotEnforce" for item in assignments))
                    self.assertEqual(template["parameters"]["allowedLocations"]["items"]["type"], "string")
                if lab_id == "p10":
                    group = next(item for item in resources if item["type"] == "Microsoft.ContainerInstance/containerGroups")
                    container = group["properties"]["containers"][0]["properties"]
                    self.assertEqual(container["securityContext"]["runAsUser"], 0)
                    self.assertEqual(container["resources"]["requests"], {"cpu": 1, "memoryInGB": 1})
                    self.assertIn("listKeys(", group["properties"]["volumes"][0]["azureFile"]["storageAccountKey"])
                    self.assertNotIn("ipAddress", group["properties"])

    def test_fixture_hooks_retry_using_oauth_only(self):
        for lab_id in FIXTURES:
            for engine in ("bash", "pwsh"):
                with self.subTest(lab=lab_id, engine=engine):
                    result, calls = self.run_hook(lab_id, "after-deploy", engine, "retry")
                    self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                    self.assertIn("attempt 2/18", result.stdout)
                    uploads = [call for call in calls if call[:3] == ["storage", "blob", "upload"]]
                    self.assertEqual(len(uploads), 1)
                    for call in calls:
                        if call[:2] == ["storage", "blob"]:
                            self.assertEqual(call[call.index("--auth-mode") + 1], "login")
                        self.assertNotIn("keys", call)
                        self.assertNotIn("generate-sas", call)

    def test_fixture_hooks_preserve_existing_work_and_refuse_foreign_groups(self):
        for lab_id in FIXTURES:
            for engine in ("bash", "pwsh"):
                for mode in ("present", "foreign"):
                    with self.subTest(lab=lab_id, engine=engine, mode=mode):
                        result, calls = self.run_hook(lab_id, "after-deploy", engine, mode)
                        self.assertEqual(result.returncode == 0, mode == "present", result.stdout + result.stderr)
                        self.assertFalse(any(call[:3] == ["storage", "blob", "upload"] for call in calls))
                        if mode == "foreign":
                            self.assertEqual(len(calls), 1)

    def test_fixture_hooks_stop_after_eighteen_denials(self):
        for lab_id in FIXTURES:
            for engine in ("bash", "pwsh"):
                with self.subTest(lab=lab_id, engine=engine):
                    result, calls = self.run_hook(lab_id, "after-deploy", engine, "denied")
                    self.assertNotEqual(result.returncode, 0)
                    self.assertEqual(sum(call[:3] == ["storage", "blob", "exists"] for call in calls), 18)
                    self.assertFalse(any(call[:3] == ["storage", "blob", "upload"] for call in calls))

    def test_verify_hooks_are_read_only_and_distinguish_prerequisites(self):
        allowed = {
            ("group", "show"), ("storage", "account", "show"),
            ("storage", "account", "blob-service-properties", "show"),
            ("storage", "container-rm", "show"), ("storage", "blob", "download"),
            ("vm", "show"), ("role", "assignment", "list"), ("storage", "blob", "exists"),
            ("policy", "assignment", "show"), ("storage", "share-rm", "show"), ("container", "show"),
        }
        for lab_id in LABS:
            for engine in ("bash", "pwsh"):
                with self.subTest(lab=lab_id, engine=engine):
                    result, calls = self.run_hook(lab_id, "verify-scenario", engine)
                    self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                    self.assertTrue(calls)
                    self.assertTrue(all(any(tuple(call[:len(prefix)]) == prefix for prefix in allowed) for call in calls))
                    self.assertTrue("prerequisites" in result.stdout.lower() or "also passes" in result.stdout.lower())

    def test_verify_rejects_bad_content_scope_permissions_and_mount(self):
        cases = (("p01", "bad-bytes"), ("p02", "missing-role"), ("p03", "wrong-scope"),
                 ("p07", "wrong-key"), ("p10", "non-root"), ("p10", "not-running"))
        for lab_id, mode in cases:
            for engine in ("bash", "pwsh"):
                with self.subTest(lab=lab_id, engine=engine, mode=mode):
                    result, _ = self.run_hook(lab_id, "verify-scenario", engine, mode)
                    self.assertNotEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_optional_https_alias_works_in_both_shells(self):
        for engine in ("bash", "pwsh"):
            with self.subTest(engine=engine):
                result, _ = self.run_hook("p01", "verify-scenario", engine, "https-alias")
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_vm_probe_checks_expected_denials_and_hash_without_printing_tokens(self):
        source = LABS["p02"] / "samples/probe-access.py"
        spec = importlib.util.spec_from_file_location("az104_local_probe", source)
        module = importlib.util.module_from_spec(spec)
        # Execute source directly to avoid creating __pycache__ in a lab.
        exec(compile(source.read_text(), str(source), "exec"), module.__dict__)
        content = (LABS["p02"] / "samples/message.txt").read_bytes()
        digest = hashlib.sha256(content).hexdigest()
        cases = (("before", 403, 403, b"denied", 0), ("after", 200, 403, content, 0),
                 ("after", 200, 201, content, 1), ("after", 200, 403, b"wrong bytes", 1))
        for phase, read, write, body, expected in cases:
            argv = ["probe", "--storage-account", "stlocalonly", "--storage-id", "/subscriptions/local-only",
                    "--container", "evidence", "--blob", "message.txt", "--expected-sha256", digest, "--phase", phase]
            output = io.StringIO()
            with mock.patch("sys.argv", argv), mock.patch.object(module, "token", return_value="LOCAL-ONLY-TOKEN") as tokens, \
                    mock.patch.object(module, "request", side_effect=[(200, b"{}"), (read, body), (write, b"")]), redirect_stdout(output):
                self.assertEqual(module.main(), expected)
            self.assertEqual(tokens.call_args_list, [mock.call("https://management.azure.com/"), mock.call("https://storage.azure.com/")])
            self.assertNotIn("LOCAL-ONLY-TOKEN", output.getvalue())

    def test_aci_bootstrap_never_reseeds_learner_proof(self):
        class StopLoop(Exception):
            pass

        with tempfile.TemporaryDirectory(prefix="az104-proof-unit-") as directory:
            root = Path(directory)
            data = root / "data"
            data.mkdir()
            ephemeral = root / "ephemeral.txt"

            def source(name):
                text = (LABS["p10"] / "samples" / name).read_text()
                return text.replace('Path("/mnt/az104-data")', f"Path({str(data)!r})").replace(
                    'Path("/tmp/ephemeral.txt")', f"Path({str(ephemeral)!r})"
                )

            def start():
                with mock.patch("time.sleep", side_effect=StopLoop), redirect_stdout(io.StringIO()):
                    with self.assertRaises(StopLoop):
                        exec(compile(source("start.py"), "start.py", "exec"), {})

            start()
            self.assertFalse((data / "proof.txt").exists())
            with redirect_stdout(io.StringIO()):
                exec(compile(source("create-proof.py"), "create-proof.py", "exec"), {})
            before = (data / "proof.txt").read_bytes()
            digest = hashlib.sha256(before).hexdigest()
            self.assertTrue(ephemeral.exists())
            ephemeral.unlink()  # Unit simulation of disposable storage, NOT a cloud persistence test.
            start()
            self.assertEqual((data / "proof.txt").read_bytes(), before)
            self.assertEqual((data / "proof.sha256").read_text().strip(), digest)
            with redirect_stdout(io.StringIO()):
                exec(compile(source("check-proof.py"), "check-proof.py", "exec"), {})


if __name__ == "__main__":
    unittest.main(verbosity=2)
