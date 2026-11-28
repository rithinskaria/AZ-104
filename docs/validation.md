# Validation evidence and limits

**No live Azure deployments were authorized for this rebuild.** No lab is
labelled live-tested. Current course environments were not used as test targets.

## What the status means

- **Build pass:** Azure Bicep compiled the template; this is not runtime proof.
- **What-if completed:** Azure accepted a non-mutating preview with no detected
  analysis limitation. The proposed resources were not created.
- **What-if partial:** Azure returned a preview but could not analyze every
  resource/expression. Do not treat this as full provider validation.
- **What-if blocked:** the command failed; inspect the local ignored log and
  resolve the reported permission, provider, SKU or template error before deployment.
- **Not run:** no evidence was collected for that check.

## Per-lab matrix

| Lab | Bicep build | Bash what-if | PowerShell what-if | Live learner workflow |
| --- | --- | --- | --- | --- |
| [P02](../labs/01-identity-governance/rbac-data-access/README.md) | Pass | Partial | Partial | Not run |
| [P03](../labs/01-identity-governance/policy-guardrails/README.md) | Pass | Completed | Completed | Not run |
| [P01](../labs/02-storage/blob-recovery/README.md) | Pass | Completed | Completed | Not run |
| [P07](../labs/02-storage/sas-revocation/README.md) | Pass | Completed | Completed | Not run |
| [C01](../labs/03-compute/arm-bicep/README.md) | Pass | Completed | Completed | Not run |
| [P04](../labs/03-compute/managed-disks/README.md) | Pass | Completed | Completed | Not run |
| [P05](../labs/03-compute/vmss-autoscale/README.md) | Pass | Completed | Completed | Not run |
| [P08](../labs/03-compute/app-service-slots/README.md) | Pass | Completed | Completed | Not run |
| [C02](../labs/03-compute/acr-tasks/README.md) | Pass | Completed | Completed | Not run |
| [C03](../labs/03-compute/container-app-revisions/README.md) | Pass | Completed | Completed | Not run |
| [P10](../labs/03-compute/aci-persistence/README.md) | Pass | Completed | Completed | Not run |
| [N01](../labs/04-networking/network-security-groups/README.md) | Pass | Completed | Completed | Not run |
| [N02](../labs/04-networking/application-security-groups/README.md) | Pass | Completed | Completed | Not run |
| [N03](../labs/04-networking/private-dns/README.md) | Pass | Completed | Completed | Not run |
| [N04](../labs/04-networking/vnet-peering/README.md) | Pass | Completed | Completed | Not run |
| [N05](../labs/04-networking/user-defined-routes/README.md) | Pass | Completed | Completed | Not run |
| [N06](../labs/04-networking/service-private-endpoints/README.md) | Pass | Completed | Completed | Not run |
| [N07](../labs/04-networking/load-balancer/README.md) | Pass | Completed | Completed | Not run |
| [N08](../labs/04-networking/application-gateway/README.md) | Pass | Completed | Completed | Not run |
| [P06](../labs/04-networking/bastion-private-vm/README.md) | Pass | Completed | Completed | Not run |
| [M01](../labs/05-monitoring-recovery/backup-site-recovery/README.md) | Pass | Completed | Completed | Not run |
| [M02](../labs/05-monitoring-recovery/platform-metrics/README.md) | Pass | Completed | Completed | Not run |
| [P09](../labs/05-monitoring-recovery/logs-alerts/README.md) | Pass | Completed | Completed | Not run |

## Local checks

- Recorded execution host: **Darwin**. PowerShell was exercised
  locally on that host; this is not proof of execution on Windows.
- The [GitHub workflow](../.github/workflows/validate.yml) defines Ubuntu, macOS
  and Windows jobs. Check the actual run for the published branch; the workflow
  definition alone is not evidence that those jobs passed.
- Native-engine tests use a fake Azure CLI and check non-mutating what-if,
  ownership/cleanup guards, paid acknowledgment, unsafe SSH input rejection,
  parameter handling and fixture execution. They do not prove Azure runtime behavior.
- Backend HTTP tests use temporary loopback servers. Build Studio has its own
  Node tests and Vite production build; they do not prove an ACR cloud build.
- Isolated Python suites: **6/6 passed**.
  These cover only the local fake-CLI/HTTP behavior exercised by those tests.
- Syntax evidence: `{"powershell": 92, "python": 20, "shell": 96}`.

## Security scan

- Scanner: `3.2.471`.
- Passed: **500**; narrowly waived: **129**;
  unexpected failures: **0**; parser errors: **7**.
- See [security exceptions](security-exceptions.md) for precise teaching
  exceptions and scanner limitations. A waived finding is not an unqualified pass.

## Reproduce the checks

Development tools: Python 3, Azure CLI/Bicep, Bash/jq and PowerShell 7.3+.
The optional offline IaC scan additionally requires Checkov 3.2.471.
No Azure login is needed for local compilation and fake-CLI tests.

```sh
python3 -B tools/sync-wrappers.py --check
python3 -B tools/test.py
python3 -B tools/validate.py
python3 -B tools/security.py
```

For authorized non-mutating Azure previews, sign in and choose the intended
subscription first, then run:

```sh
python3 -B tools/validate.py --what-if --engines both
python3 -B tools/report-validation.py
```

On Windows, use `python` instead of `python3` if that is the installed command.
Results and raw Azure logs are in ignored `validation/results/`; do not commit
them or copy subscription/resource identifiers into learner guides.

What-if does not prove data-plane roles will propagate, images will pull,
kernels/agents will match, slots will warm, disks will mount, telemetry will
arrive, alerts will fire, or failover will succeed. Those remain explicit
pre-release live acceptance tasks, not claims made by this local rebuild.

## Preview limitations observed

- **P02 / bash:** partial.
- **P02 / powershell:** partial.

P02: Azure cannot calculate the new managed identity's Reader role-assignment
resource ID until the VM receives its principal ID. The other resources
were previewed. The role-assignment name deliberately includes that
principal ID so a recreated identity is not mistaken for the old one.
