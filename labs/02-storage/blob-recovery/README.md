# KodeKloud AZ-104 | Recover overwritten and deleted Blob content

**P01.** Recover an older copy of one file, then recover the entire container.
These are two different protection features: versioning and container soft delete.

## Set up

You need role-assignment permission for setup to give your signed-in user
access to the lab container. Storage and requests can cost money. Read
[setup and preview](../../../docs/getting-started.md#3-run-a-lab), then enter
`cd labs/02-storage/blob-recovery` from the repository folder. Replace
`youralias` and use the line for your terminal.

| Your terminal | Setup command |
| --- | --- |
| Windows (PowerShell 7) | `./deploy.ps1 -ResourceGroup rg-az104-p01-youralias` |
| macOS/Linux | `./deploy.sh --resource-group rg-az104-p01-youralias` |

## Try it

1. Open your lab storage account in the portal. In **Data protection**, check
   that **Blob versioning** and **container soft delete** are on. Under
   **Containers**, open `documents` using **Microsoft Entra user account** for
   authentication. Read `document.txt`; it should be version 1.
2. On your computer, copy [v2.txt](samples/v2.txt) and name the copy
   `document.txt`. Upload it to that container, choosing to overwrite the
   existing blob. Open the blob's **Versions** tab. Download the earlier
   version and upload that recovered file as `document.txt`, overwriting
   again. Open the current blob to confirm version 1 is back.
3. Delete only the `documents` container in your lab account. Turn on
   **Show deleted containers** on the container list, then select
   **Undelete** in its menu. Do not recreate the container or rerun setup
   while it is deleted. If the portal cannot list or restore it with your
   scoped access, use the scoped commands below; do not switch to account keys.

## Check and clean up

The restored container should contain `document.txt` with the original
content and its version history. Use
[guarded cleanup](../../../docs/getting-started.md#4-clean-up-when-you-finish).

<details>
<summary>Detailed instructions: scoped commands, file checks and troubleshooting</summary>

**P01 · 20–25 minutes plus provisioning/RBAC propagation · very-low, not zero, cost**

> Rebuild validation is **local Bicep compilation and syntax/local tests only**.
> Real cloud deployment and runtime recovery are **not tested**. Azure what-if is
> a separate, non-mutating parent validation step, not evidence of deployment.

## Scenario and objectives

The approved document was overwritten. Recover its earlier **blob version**,
then separately delete and recover the **whole container**. Compare bytes and
SHA-256 after each recovery; do not confuse the two protection mechanisms.

- Curriculum: **180 / 190**, Azure Storage and Blob Storage.
- AZ-104: implement/manage storage; configure Blob data protection and recovery.
- Setup: one StorageV2 **Standard LRS** account, private `documents` container,
  versioning, seven-day container soft delete, and a tiny v1 fixture.
- The signed-in user receives **Storage Blob Data Contributor at this container
  only**. Setup uploads with OAuth, visibly retries propagation, and never uses a key.
- Shared Key and anonymous Blob access are disabled; HTTPS/TLS 1.2 and
  platform-managed encryption are enabled. The public network endpoint is
  intentional **authenticated learner API access**, not anonymous data access.

Versions and soft-deleted data incur capacity/transaction charges. No VM,
private endpoint, premium SKU, Key Vault or customer-managed key is needed.
Delete the dedicated lab group when finished.

## Prerequisites and permissions

Azure CLI with Bicep; either **Bash 3.2+ and jq**, or **PowerShell 7.3+**.
Use an interactive `az login` user, the intended Azure public-cloud subscription,
and permission to create a dedicated resource group. Within that group, use
Contributor plus `Microsoft.Authorization/roleAssignments/write` (for example
Owner, or Contributor plus RBAC Administrator). No tenant-wide role is required.
See [getting started](../../../docs/getting-started.md).

Start at this lab's root. **Enter a new, learner-chosen group, never an existing
course/production group.** Do not run deployment/cleanup commands during this
local-only rebuild; the real-deployment examples are for a later authorization.

### Bash

```bash
cd labs/02-storage/blob-recovery
read -r -p 'NEW dedicated resource group name: ' RG
[ -n "$RG" ] || exit 1
LOCATION=eastus
bash ./deploy.sh --resource-group "$RG" --location "$LOCATION" --what-if
# Later, only when real deployment is authorized:
bash ./deploy.sh --resource-group "$RG" --location "$LOCATION"
```

### PowerShell

```powershell
Set-Location labs/02-storage/blob-recovery
$RG = Read-Host 'NEW dedicated resource group name'
if ([string]::IsNullOrWhiteSpace($RG)) { throw 'Resource group is required.' }
$LOCATION = 'eastus'
./deploy.ps1 -ResourceGroup $RG -Location $LOCATION -WhatIf
# Later, only when real deployment is authorized:
./deploy.ps1 -ResourceGroup $RG -Location $LOCATION
```

What-if never creates a group or runs fixture hooks. Real setup supplies
`location`, `namePrefix`, `labId`, ownership `tags`, and `operatorObjectId`.
Optional `retentionDays` is 7–30; `infra/parameters.example.json` shows its ARM
parameter format (`--parameters` / `-ParametersFile`). Keep the same parameters
for a repeat deployment. Hooks preserve any existing learner blob.

## 1. Load your actual outputs

Only after a real deployment; no example contains real IDs or addresses.
The state file contains non-secret outputs, not credentials.

**Bash**

```bash
ACCOUNT=$(jq -er '.outputs.storageAccountName.value' .lab-state.json)
CONTAINER=$(jq -er '.outputs.containerName.value' .lab-state.json)
BLOB=$(jq -er '.outputs.blobName.value' .lab-state.json)
RG=$(jq -er '.resourceGroup' .lab-state.json)
az account set --subscription "$(jq -er '.subscriptionId' .lab-state.json)"
WORK=$(mktemp -d)
```

**PowerShell**

```powershell
$state = Get-Content .lab-state.json -Raw | ConvertFrom-Json
$ACCOUNT = $state.outputs.storageAccountName.value
$CONTAINER = $state.outputs.containerName.value
$BLOB = $state.outputs.blobName.value
$RG = $state.resourceGroup
az account set --subscription $state.subscriptionId
$WORK = Join-Path ([IO.Path]::GetTempPath()) "az104-p01-$([guid]::NewGuid().ToString('N'))"
New-Item -ItemType Directory -Path $WORK | Out-Null
```

The following one-line Azure CLI commands work in **both shells**, with the
variables above. Explicit `--auth-mode login` prevents a hidden key fallback.

```text
az storage account blob-service-properties show --resource-group "$RG" --account-name "$ACCOUNT" --query "{versioning:isVersioningEnabled,containerSoftDelete:containerDeleteRetentionPolicy}" --output json
az storage blob show --account-name "$ACCOUNT" --container-name "$CONTAINER" --name "$BLOB" --auth-mode login --query "{name:name,version:versionId}" --output json
```

Expected: versioning `true`, container retention enabled for at least seven days,
and a current version ID.

## 2. Overwrite, then restore a blob version

Capture the approved version **before** the overwrite:

**Bash**

```bash
OLD_VERSION=$(az storage blob show --account-name "$ACCOUNT" --container-name "$CONTAINER" --name "$BLOB" --auth-mode login --query versionId --output tsv --only-show-errors)
[ -n "$OLD_VERSION" ] || exit 1
```

**PowerShell**

```powershell
$OLD_VERSION = az storage blob show --account-name $ACCOUNT --container-name $CONTAINER --name $BLOB --auth-mode login --query versionId --output tsv --only-show-errors
if ($LASTEXITCODE -ne 0 -or -not $OLD_VERSION) { throw 'A version ID is required.' }
```

**Both shells**

```text
az storage blob upload --account-name "$ACCOUNT" --container-name "$CONTAINER" --name "$BLOB" --file ./samples/v2.txt --auth-mode login --overwrite true --no-progress --output none
az storage blob list --account-name "$ACCOUNT" --container-name "$CONTAINER" --prefix "$BLOB" --include v --auth-mode login --query "[].{name:name,version:versionId,current:isCurrentVersion}" --output table
az storage blob download --account-name "$ACCOUNT" --container-name "$CONTAINER" --name "$BLOB" --auth-mode login --file "$WORK/overwritten.txt" --no-progress --output none
az storage blob download --account-name "$ACCOUNT" --container-name "$CONTAINER" --name "$BLOB" --version-id "$OLD_VERSION" --auth-mode login --file "$WORK/previous.txt" --no-progress --output none
```

Expected: the current bytes are v2, while `previous.txt` is v1. Compare:

| Bash (macOS and Linux) | PowerShell |
| --- | --- |
| `cmp ./samples/v2.txt "$WORK/overwritten.txt"` | `(Get-FileHash ./samples/v2.txt).Hash -eq (Get-FileHash "$WORK/overwritten.txt").Hash` |
| `cmp ./samples/v1.txt "$WORK/previous.txt"` | `(Get-FileHash ./samples/v1.txt).Hash -eq (Get-FileHash "$WORK/previous.txt").Hash` |

`cmp` returns zero without output; the PowerShell expressions must be `True`.
For visible SHA-256, use `shasum -a 256 "$WORK/previous.txt"` on macOS,
`sha256sum "$WORK/previous.txt"` on Linux, or
`Get-FileHash "$WORK/previous.txt" -Algorithm SHA256` in PowerShell.
Expected fixture hashes are in `samples/checksums.json`.

Promote the **downloaded earlier version**, not the local sample, to the current
blob. This creates a new current version; it does not rewrite version history:

```text
az storage blob upload --account-name "$ACCOUNT" --container-name "$CONTAINER" --name "$BLOB" --file "$WORK/previous.txt" --auth-mode login --overwrite true --no-progress --output none
az storage blob download --account-name "$ACCOUNT" --container-name "$CONTAINER" --name "$BLOB" --auth-mode login --file "$WORK/recovered.txt" --no-progress --output none
```

Compare `recovered.txt` with v1 by the same method. Save the version list and hash
as your first checkpoint. Keep files tiny; every overwrite retains another version.

## 3. Separately delete and recover the container

**Do not rerun deployment while the container is deleted**: creating another
container with the same name blocks undelete of the original.

**Both shells**

```text
az storage container delete --account-name "$ACCOUNT" --name "$CONTAINER" --auth-mode login --output none
az storage blob show --account-name "$ACCOUNT" --container-name "$CONTAINER" --name "$BLOB" --auth-mode login --only-show-errors
az storage container-rm list --storage-account "$ACCOUNT" --resource-group "$RG" --include-deleted --query "[?name=='$CONTAINER'].{name:name,deleted:deleted,version:version}" --output table
```

Expected denial: Blob show fails with **404 / ContainerNotFound**. The deleted
row is retained. The final command deliberately uses the **management plane**:
account-wide data-plane container enumeration would require a wider data role.
Copy the `version` from the row with `deleted=true`:

```bash
# Bash
read -r -p 'Deleted CONTAINER version from that row: ' DELETED_VERSION
[ -n "$DELETED_VERSION" ] || exit 1
```

```powershell
# PowerShell
$DELETED_VERSION = Read-Host 'Deleted CONTAINER version from that row'
if (-not $DELETED_VERSION) { throw 'Deleted container version is required.' }
```

**Both shells**

```text
az storage container restore --account-name "$ACCOUNT" --name "$CONTAINER" --deleted-version "$DELETED_VERSION" --auth-mode login --output none
az storage blob download --account-name "$ACCOUNT" --container-name "$CONTAINER" --name "$BLOB" --auth-mode login --file "$WORK/container-restored.txt" --no-progress --output none
```

Compare `container-restored.txt` with v1 and record its hash. Expected: same bytes,
and the blob versions return with the container. Container retention is not
protection against deleting the **storage account**.

## Verify, troubleshoot and reset

```bash
bash ./verify.sh --resource-group "$RG" --location "$LOCATION"
```

```powershell
./verify.ps1 -ResourceGroup $RG -Location $LOCATION
```

Verify is read-only in Azure and removes its temporary local download. It checks
protection settings, private access and current v1 bytes. **It also passes on
initial setup**; it cannot prove that either recovery happened. Retain the two
manual checkpoints, including the expected 404.

- **403 during setup:** role propagation can take minutes. The hook stops after
  18 visible attempts, 10 seconds apart, with per-request timeouts. Review the
  errors and wait; rerun `bash ./after-deploy.sh ./.lab-state.json` or
  `./after-deploy.ps1 -StatePath ./.lab-state.json`. Never enable Shared Key.
- **Wrong version:** do not confuse blob `versionId` with deleted-container
  `version`. Select the known earlier blob version, download and inspect it first.
- **409 on undelete:** check whether a replacement container already exists or
  retention expired. Do not delete unknown data to free the name. For a clean
  reset, clean up this owned group and choose a new dedicated group.
- **Mid-exercise verify failure:** finish the restore; verify never uploads or
  undeletes for you. To repeat overwrite only, upload v1 manually and capture its
  newly created version ID first.
- **Broader organizational policy/network restrictions:** stop and ask the
  subscription administrator; do not weaken inherited controls.

## Safe cleanup

Confirm `$RG` is this lab's dedicated group. The wrappers require both ownership
tags and explicit confirmation; they never guess a group. Cleanup deletes the
account, versions and soft-deleted containers, so export anything wanted first.

```bash
bash ./cleanup.sh --resource-group "$RG" --location "$LOCATION" --yes
rm -f -- "$WORK/overwritten.txt" "$WORK/previous.txt" "$WORK/recovered.txt" "$WORK/container-restored.txt"
rmdir -- "$WORK"
```

```powershell
./cleanup.ps1 -ResourceGroup $RG -Location $LOCATION -Yes
Remove-Item -LiteralPath $WORK -Recurse -Force
```

## Authoritative references

- [Blob versioning](https://learn.microsoft.com/azure/storage/blobs/versioning-overview)
- [Container soft delete](https://learn.microsoft.com/azure/storage/blobs/soft-delete-container-overview)
- [Restore Container: OAuth and least-privileged permission](https://learn.microsoft.com/rest/api/storageservices/restore-container)

### Maintainer-only local regression suite

`python3 tests/test_local_contract.py` checks these five owned labs with a fake
Azure CLI for hooks, local fixture/probe tests, and **local Bicep compilation**
for security-property assertions. Python is an optional **authoring test**
dependency, not a Bash deployment/hook dependency. These tests never deploy or
contact resource APIs and must not be presented as live recovery validation.

</details>
