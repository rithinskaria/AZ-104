# KodeKloud AZ-104 | A governed project sandbox

**P03.** See how Azure Policy spots a missing tag and then fixes it. Setup
creates one empty storage account and three assignments inside your lab group.
Storage and requests can incur charges.

## Set up

This lab needs policy assignment/remediation and role-assignment permissions
in your lab group. The optional lock exercise also needs lock permissions.
Read [setup and preview](../../../docs/getting-started.md#3-run-a-lab).
From the repository folder, enter `cd labs/01-identity-governance/policy-guardrails`.
Replace `youralias` and use the line for your terminal.

| Your terminal | Setup command |
| --- | --- |
| Windows (PowerShell 7) | `./deploy.ps1 -ResourceGroup rg-az104-p03-youralias` |
| macOS/Linux | `./deploy.sh --resource-group rg-az104-p03-youralias` |

## Try it

1. In the portal, search for **Policy > Compliance** and filter to your
   lab group. Find the `p03-audit-tags` assignment. Once evaluated, the storage
   account should be **Non-compliant**: it has no `project` tag. Leave this
   assignment's enforcement disabled.
2. In your resource group's **Tags**, add `project` with value `az104-sandbox`.
   Keep the other tags. In **Policy > Assignments**, edit `p03-inherit-tag` to
   enable **Policy enforcement** at the same lab-group scope. Keep its existing
   identity and permissions. If the portal prompts to broaden access, use the
   scoped update in the detailed instructions instead.
3. In **Policy > Remediation**, create a remediation task for that inheritance
   assignment in your lab group. Choose to re-evaluate compliance if prompted.
   Wait for the task, then check **Tags** on the storage account. Do not add the
   account tag yourself.

## Check and clean up

The storage account should now show `project: az104-sandbox` because remediation
copied the group's tag. The detailed instructions also show how to test a
location denial without creating resources and how to verify a temporary lock.
Remove only that lab lock if you created it, then use
[guarded cleanup](../../../docs/getting-started.md#4-clean-up-when-you-finish).

<details>
<summary>Detailed instructions: scoped commands, deny and lock exercises, troubleshooting</summary>

**P03 · 25–35 minutes plus asynchronous policy evaluation · very-low cost**

> Rebuild validation is **local Bicep compilation and syntax/local tests only**.
> Real cloud deployment, policy evaluation/remediation and lock behavior are
> **not tested**. Parent what-if is only a non-mutating infrastructure preview.

## Scenario and objectives

Your project needs visible tag compliance, inherited project tags, approved
locations and a reversible deletion safeguard.

- Curriculum: **040 / 050 / 060**, resource management, Policy/locks and RBAC.
- AZ-104: manage governance; configure policy assignments, remediation, tags and locks.
- One tiny, empty **StorageV2 Standard LRS** account is the sandbox.
- All three **built-in policy assignments and their effects are RG-scoped**.
  No custom `policyDefinitions`, subscription assignments or tenant changes.
- Baseline assignments use **DoNotEnforce** so setup is not blocked. The learner
  enables inheritance/location enforcement, starts remediation and tests a lock.
  Setup creates **no remediation task and no lock**.

Storage uses platform-managed encryption, HTTPS/TLS 1.2, no Shared Key, and no
anonymous Blob access. Its **data-plane public network endpoint is disabled**:
all these tasks use the ARM management plane, so no private endpoint or trusted
service bypass is needed. There is no VM, paid policy SKU or premium service.
Storage/transactions still cost money; evaluation/remediation may take many
minutes. A resource lock is **not a backup** and does not protect data-plane deletes.

### The verified built-ins

| Purpose | Built-in ID | Important distinction |
| --- | --- | --- |
| Find missing tags | `871b6d14-10aa-478d-b590-94f262ecfa99` | **Require a tag on resources** has fixed `deny`; `DoNotEnforce` gives non-blocking compliance evaluation, not a fictional configurable Audit effect. |
| Inherit a missing tag | `ea3f2387-9b95-492a-a190-fcdc54f7b070` | **Inherit a tag from the resource group if missing**, `modify`; existing resources need remediation. |
| Location guardrail | `e56962a6-4747-49cd-b67b-bf8b01975c4c` | **Allowed locations**, default `deny`; excludes RGs and global resources. |

Sources and exact definition names are in `samples/builtin-policies.json`.
Do not create a policy definition at RG scope: Azure does not support that.
Do not modify a shared built-in definition or an inherited assignment.

## Prerequisites and deployment

Azure CLI/Bicep and either **Bash 3.2+ with jq** or **PowerShell 7.3+**.
Use Azure public cloud, permission to create a dedicated RG, Contributor within
it, policy assignment/remediation permissions (for example **Resource Policy
Contributor**) and `roleAssignments/write` for the policy identity. The lock
task also requires `Microsoft.Authorization/locks/write` and `/delete` (for
example Owner at this RG). No subscription-wide policy rights are required.

The inheritance identity receives **Tag Contributor at this RG**, not subscription
Contributor. The public built-in suggests Contributor, but tag-only remediation
needs the narrower tag permissions. Stop and investigate any permission failure;
do not grant a broader subscription role as a workaround.

Start from the repository root. Choose a **new learner-owned group**, never an
existing project. Real deployment examples are for later authorization only.

**Bash**

```bash
cd labs/01-identity-governance/policy-guardrails
read -r -p 'NEW dedicated resource group name: ' RG
[ -n "$RG" ] || exit 1
LOCATION=eastus
bash ./deploy.sh --resource-group "$RG" --location "$LOCATION" --what-if
# Later, only when real deployment is authorized:
bash ./deploy.sh --resource-group "$RG" --location "$LOCATION"
```

**PowerShell**

```powershell
Set-Location labs/01-identity-governance/policy-guardrails
$RG = Read-Host 'NEW dedicated resource group name'
if ([string]::IsNullOrWhiteSpace($RG)) { throw 'Resource group is required.' }
$LOCATION = 'eastus'
./deploy.ps1 -ResourceGroup $RG -Location $LOCATION -WhatIf
# Later, only when real deployment is authorized:
./deploy.ps1 -ResourceGroup $RG -Location $LOCATION
```

What-if never creates a group or runs hooks. The declared common parameters are
`location`, `namePrefix`, `labId`, and ownership `tags`. `allowedLocations`
defaults to `[location]`; `infra/parameters.example.json` shows its ARM parameter
format (`--parameters` / `-ParametersFile`). Keep the actual deployment location
in the allowed list. Do not supply a `project` resource tag in initial parameters:
its absence is the initial finding. Policy assignments depend on Storage setup.

## 1. Load outputs and audit the missing tag

**Bash**

```bash
RG=$(jq -er '.resourceGroup' .lab-state.json)
RG_SCOPE=$(jq -er '.outputs.resourceGroupScope.value' .lab-state.json)
ACCOUNT=$(jq -er '.outputs.storageAccountName.value' .lab-state.json)
STORAGE_ID=$(jq -er '.outputs.storageAccountId.value' .lab-state.json)
AUDIT=$(jq -er '.outputs.auditAssignmentName.value' .lab-state.json)
INHERIT=$(jq -er '.outputs.inheritAssignmentName.value' .lab-state.json)
INHERIT_ID=$(jq -er '.outputs.inheritAssignmentId.value' .lab-state.json)
LOCATIONS=$(jq -er '.outputs.locationAssignmentName.value' .lab-state.json)
REMEDIATION="p03-tags-$(date -u +%Y%m%d%H%M%S)"
LOCK=p03-temporary-delete-protection
az account set --subscription "$(jq -er '.subscriptionId' .lab-state.json)"
```

**PowerShell**

```powershell
$state = Get-Content .lab-state.json -Raw | ConvertFrom-Json
$RG = $state.resourceGroup
$RG_SCOPE = $state.outputs.resourceGroupScope.value
$ACCOUNT = $state.outputs.storageAccountName.value
$STORAGE_ID = $state.outputs.storageAccountId.value
$AUDIT = $state.outputs.auditAssignmentName.value
$INHERIT = $state.outputs.inheritAssignmentName.value
$INHERIT_ID = $state.outputs.inheritAssignmentId.value
$LOCATIONS = $state.outputs.locationAssignmentName.value
$REMEDIATION = 'p03-tags-' + [DateTime]::UtcNow.ToString('yyyyMMddHHmmss')
$LOCK = 'p03-temporary-delete-protection'
az account set --subscription $state.subscriptionId
```

The following one-line Azure CLI commands work in **both shells**:

```text
az policy assignment show --name "$AUDIT" --scope "$RG_SCOPE" --query "{scope:scope,mode:enforcementMode,definition:policyDefinitionId}" --output json
az storage account show --name "$ACCOUNT" --resource-group "$RG" --query tags --output json
az policy state trigger-scan --resource-group "$RG"
az policy state list --resource-group "$RG" --filter "PolicyAssignmentName eq '$AUDIT' and ResourceId eq '$STORAGE_ID'" --query "[].{assignment:policyAssignmentName,state:complianceState,time:timestamp}" --output table
```

Expected: only ownership tags initially; the account is eventually
**NonCompliant** for the missing `project` tag, while creation was allowed.
An empty policy-state result initially means **not evaluated yet**, not compliant.
Do not enable this fixed-deny tag assignment for the rest of the exercise.

## 2. Inherit a project tag and remediate existing Storage

**Both shells**

```text
az tag update --resource-id "$RG_SCOPE" --operation Merge --tags project=az104-sandbox --output none
az policy assignment update --name "$INHERIT" --scope "$RG_SCOPE" --enforcement-mode Default --output none
az policy assignment show --name "$INHERIT" --scope "$RG_SCOPE" --query "{mode:enforcementMode,identity:identity.principalId}" --output json
az policy remediation create --name "$REMEDIATION" --resource-group "$RG" --policy-assignment "$INHERIT_ID" --resource-discovery-mode ReEvaluateCompliance --output none
az policy remediation show --name "$REMEDIATION" --resource-group "$RG" --query "{state:provisioningState,deployments:deploymentStatus}" --output json
az storage account show --name "$ACCOUNT" --resource-group "$RG" --query tags.project --output tsv
```

`Merge` preserves the group's ownership tags. Expected after propagation and
remediation: `az104-sandbox`, successful remediation, and eventually compliant
tag policy states. Enabling `modify` affects **new/updated** requests; it does not
silently rewrite existing resources during an evaluation scan. That is why this
task explicitly starts remediation. The `if missing` built-in does not replace
an existing different project value.

Wait before retrying remediation; check the task status rather than launching
many tasks. If assignment/role propagation was incomplete, inspect its failure,
wait, and use a **new** remediation name. Do not manually add the Storage tag and
call that a successful policy remediation.

## 3. Deny a location without creating another resource

Enable the prepared **RG** location assignment:

```text
az policy assignment update --name "$LOCATIONS" --scope "$RG_SCOPE" --enforcement-mode Default --output none
az policy assignment show --name "$LOCATIONS" --scope "$RG_SCOPE" --query "{mode:enforcementMode,allowed:parameters.listOfAllowedLocations.value}" --output json
```

Choose a supported Azure region **outside** that list:

```bash
# Bash
read -r -p 'Supported Azure region OUTSIDE the allowed list: ' DENIED_LOCATION
[ -n "$DENIED_LOCATION" ] || exit 1
```

```powershell
# PowerShell
$DENIED_LOCATION = Read-Host 'Supported Azure region OUTSIDE the allowed list'
if (-not $DENIED_LOCATION) { throw 'A disallowed region is required.' }
```

**Both shells — validation only, never `create`:**

```text
az deployment group validate --resource-group "$RG" --template-file ./samples/location-probe.bicep --parameters location="$DENIED_LOCATION" --only-show-errors --output none
```

Expected denial: nonzero exit and **RequestDisallowedByPolicy**, naming this
lab's allowed-locations assignment. A random invalid region, SKU error, inherited
policy denial or `InvalidResourceLocation` is **not** the intended result.
The probe uses a different deterministic account name to avoid trying to move
the existing Storage account. **No resource is created by validation.**

Policy assignments may take several minutes to reach request evaluation. If
validation succeeds, stop: wait and verify the assignment mode/parameters, then
validate again. **Do not try a real deployment to find out.**

## 4. Test and remove a temporary resource-level delete lock

This task makes a deliberate delete **request**, only against the lab's empty
Storage account, after verifying the lock. Never use a group/subscription lock,
and never execute the delete request if lock verification fails.

**Bash**

```bash
LOCK_ID=$(az lock create --name "$LOCK" --resource "$STORAGE_ID" --lock-type CanNotDelete --notes 'Temporary AZ-104 learner lock; remove before cleanup.' --query id --output tsv --only-show-errors)
[ -n "$LOCK_ID" ] || exit 1
LEVEL=$(az lock show --ids "$LOCK_ID" --query level --output tsv --only-show-errors)
[ "$LEVEL" = CanNotDelete ] || { printf 'STOP: expected lock is absent.\n'; exit 1; }
```

**PowerShell**

```powershell
$LOCK_ID = az lock create --name $LOCK --resource $STORAGE_ID --lock-type CanNotDelete --notes 'Temporary AZ-104 learner lock; remove before cleanup.' --query id --output tsv --only-show-errors
if ($LASTEXITCODE -ne 0 -or -not $LOCK_ID) { throw 'Lock creation failed.' }
$LEVEL = az lock show --ids $LOCK_ID --query level --output tsv --only-show-errors
if ($LASTEXITCODE -ne 0 -or $LEVEL -ne 'CanNotDelete') { throw 'STOP: expected lock is absent.' }
```

**Only after the verified `CanNotDelete` result, both shells:**

```text
az storage account delete --name "$ACCOUNT" --resource-group "$RG" --yes --only-show-errors
```

Expected: **ScopeLocked** and a nonzero exit, not an actual deletion. Capture the
error, then remove **only this known lock** and prove the account still exists:

```text
az lock delete --ids "$LOCK_ID" --only-show-errors
az storage account show --name "$ACCOUNT" --resource-group "$RG" --query name --output tsv
```

Do **not** repeat the delete request after unlocking. Read/update operations are
not denied by a CanNotDelete lock, and Storage **data-plane** deletes are outside
the scope of ARM locks. Locks do not replace versioning, soft delete or backups.

## Verify, troubleshoot and reset

```bash
bash ./verify.sh --resource-group "$RG" --location "$LOCATION"
```

```powershell
./verify.ps1 -ResourceGroup $RG -Location $LOCATION
```

Verify only inspects RG-scoped assignments, modes and Storage tag state. It never
turns enforcement on, remediates or removes locks. It cannot certify evaluation
latency, the prior denial or successful remediation; keep those manual results.

- **No policy-state rows:** wait, trigger one RG scan, and inspect timestamps.
  Compliance has a scheduled evaluation cycle and isn't instantaneous.
- **Remediation authorization error:** inspect this assignment's system identity
  and its RG Tag Contributor role. Wait for propagation; do not broaden scope.
- **Wrong audit expectation:** RequireTag has fixed Deny. Non-blocking evaluation
  here is `DoNotEnforce`, not an unsupported `effect=Audit` parameter.
- **Cleanup ScopeLocked:** remove only your recorded lab lock. If an inherited
  lock/policy blocks the lab, stop and ask its owner; never clear inherited controls.
- **Reset:** remove your lab lock first; set the inheritance/location assignments
  to DoNotEnforce using the commands below. Remove only the Storage `project` tag
  with `az tag update --resource-id "$STORAGE_ID" --operation Delete --tags project`.
  Leave ownership tags intact. Use a fresh remediation name for another run.
  A reviewed redeployment resets the assignment modes but does not remove a
  manually created lock or a previously remediated tag.

## Safe cleanup

Do not leave a lock behind. If the task was interrupted, reconstruct **this
lab's** lock ID as `"$STORAGE_ID/providers/Microsoft.Authorization/locks/$LOCK"`
and inspect it before removing it with `az lock delete --ids ...`. A missing
lock needs no deletion. Never enumerate and delete arbitrary locks.

Before cleanup, in **either shell**, disable the two lab enforcement modes:

```text
az policy assignment update --name "$INHERIT" --scope "$RG_SCOPE" --enforcement-mode DoNotEnforce --output none
az policy assignment update --name "$LOCATIONS" --scope "$RG_SCOPE" --enforcement-mode DoNotEnforce --output none
```

Confirm `$RG` is the dedicated p03 group and the temporary lock is removed.
Both native wrappers require exact ownership tags and explicit confirmation:

```bash
bash ./cleanup.sh --resource-group "$RG" --location "$LOCATION" --yes
```

```powershell
./cleanup.ps1 -ResourceGroup $RG -Location $LOCATION -Yes
```

Only this group's Storage, assignments, remediation tasks and role grants are
removed. Shared built-in definitions and subscription-wide resources are untouched.

## Authoritative references

- [Verified built-in definitions](./samples/builtin-policies.json)
- [Assignment enforcement modes and scopes](https://learn.microsoft.com/azure/governance/policy/concepts/assignment-structure)
- [Modify evaluation and remediation](https://learn.microsoft.com/azure/governance/policy/concepts/effect-modify)
- [Resource locks and data-plane limitations](https://learn.microsoft.com/azure/azure-resource-manager/management/lock-resources)

### Maintainer validation limitation

The local Bicep compiler accepts the strongly typed `allowedLocations string[]`.
Checkov **3.2.471** cannot parse that syntax; its ARM runner also reports zero
resources for the compiler's ARM languageVersion 2.0 resource dictionary. Neither
result is counted as a complete security scan of this main template. The local
regression suite separately asserts its compiled security properties; keep the
strong type and use a compatible scanner rather than silently skipping the file.

</details>
