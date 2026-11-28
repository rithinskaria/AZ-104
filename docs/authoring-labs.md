# Lab authoring contract

Each supported lab lives at `labs/<domain>/<slug>/` and contains:

```text
README.md
lab.json
deploy.sh       deploy.ps1
verify.sh       verify.ps1
cleanup.sh      cleanup.ps1
infra/main.bicep
```

Optional `after-deploy.sh` / `after-deploy.ps1` prepare fixtures; optional
`verify-scenario.sh` / `verify-scenario.ps1` make read-only scenario checks.
Optional `app/`, `samples/` and `queries/` contain small public teaching assets.

## Learner guide

Start each lab with what learners will prove, what setup creates, and what can
cost money. Show one setup command per operating system, then short portal
steps, a visible result and safe cleanup. Label every required terminal step
with where it runs (local terminal, VM, or container). Put CLI alternatives,
troubleshooting and optional exercises under **Detailed instructions**.
Do not hide required permissions, costs or destructive-step safeguards there.

## Metadata

`lab.json` is a JSON object with `id`, `title`, `domain`, `proposalId` (or null),
`curriculum` (array of section strings), `cost` (`very-low`, `low`, `moderate`),
`requiresSsh` (boolean), `requiresRoleAssignment` (boolean), `paid` (boolean) and
`description`. Optional `mode` is `bicep` (the default), `acr-build` or
`aca-revisions`. Optional `defaultLocation` selects a supported default region
for a region-limited offering; otherwise it is `eastus`. An explicit learner
location always wins, with no silent region or paid-SKU fallback. The template
is always `infra/main.bicep`.

All Bicep is resource-group scoped. Common entry points supply only parameters
actually declared by the compiled template:

- `location`, `namePrefix`, `labId`, `tags`
- `adminPublicKey` (or `sshPublicKey`), `allowedSshIp` (or `allowedSourceIp`)
- `operatorObjectId` (or `uploaderObjectId`) when role assignment is needed
- `vmSize` only if the learner explicitly overrides it

Recommended defaults: Ubuntu 24.04, SSH keys, small explicitly chosen VM SKUs,
Standard LRS disks, TLS 1.2+, anonymous Storage and ACR access disabled. Public
teaching endpoints, SAS policy demonstrations and ACI Files credentials must be
explicitly explained; never hardcode a credential. Do not silently use paid
Bastion or a paid fallback for F1.

## Entry points

Thin wrappers invoke the common engine:

```sh
exec bash "$repo/scripts/lab.sh" deploy "$lab_dir" "$@"
```

```powershell
& "$repo/scripts/lab.ps1" -Action Deploy -LabDirectory $PSScriptRoot @PSBoundParameters
```

Common arguments:

| Bash | PowerShell | Meaning |
| --- | --- | --- |
| `--resource-group NAME` | `-ResourceGroup NAME` | Required; learner-owned dedicated scope |
| `--location eastus` | `-Location eastus` | Region |
| `--subscription ID` | `-Subscription ID` | Optional explicit subscription |
| `--allowed-ssh-ip IP` | `-AllowedSshIp IP` | Single IPv4; otherwise detect |
| `--vm-size SKU` | `-VmSize SKU` | Explicit paid-size override |
| `--parameters FILE` | `-ParametersFile FILE` | ARM parameter JSON for extra declared parameters |
| `--what-if` | `-WhatIf` | Non-mutating preview, including for a new resource group |
| `--allow-paid` | `-AllowPaid` | Explicit acknowledgment for a higher-cost lab |
| `--yes` | `-Yes` | Required for cleanup |

The engines create ownership tags `az104-managed=learning-labs` and
`az104-lab=<id>`. Never reuse/delete a group without those exact tags. No shared
subscription-wide resources are automatically removed. Runtime state and keys
must remain outside Git.

## Hook contract

Hooks run **only after real deployment**, never during what-if. Bash hooks receive
the state path as argument 1; PowerShell hooks take `[string]$StatePath`.

State shape:

```json
{
  "schemaVersion": 1,
  "labId": "p01",
  "resourceGroup": "learner-chosen",
  "subscriptionId": "runtime-only",
  "location": "eastus",
  "deploymentName": "az104-lab",
  "outputs": {
    "storageAccountName": { "type": "String", "value": "runtime-only" }
  }
}
```

Bash hooks can source `../../../scripts/common.sh` for `az104_output NAME`
and `az104_az ...`. PowerShell hooks can import
`../../../scripts/Az104.Common.psm1` for `Read-LabState`, `Get-LabOutput`,
and `Invoke-Az`. Hooks must set `AZ104_STATE_PATH` (Bash) from argument 1.
The common engine exports `AZ104_SUBSCRIPTION_ID` and `AZ104_SSH_PRIVATE_KEY`.
Never emit SAS tokens, keys or bearer tokens as deployment outputs.

Keep the learner task manual unless the guide explicitly says setup performs it.
Verification must distinguish infrastructure prerequisites from the completed
scenario. Never report a mocked test or what-if as a live deployment.

## Local regressions

Put behavior regressions in the lab's `tests/test_*.py`; use a fake Azure CLI,
never a real deployment. `python3 -B tools/test.py` runs those tests, the shared
engine safety tests and the backend HTTP tests in isolated processes.
PowerShell tests must support Windows paths and a native `az.cmd` fake launcher.
Bash cases run on Linux/macOS, not Windows WSL. Node application tests remain in
the application's own test command.

Run `python3 -B tools/validate.py` for structural/syntax/Bicep checks.
Optional local-only IaC scanning requires Checkov 3.2.471 and runs through
`python3 -B tools/security.py`; CI installs it in an isolated environment.
Do not add an exception to conceal a fixable defect or claim scanner coverage
where an expression or parser is unsupported.
