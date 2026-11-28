# KodeKloud AZ-104 | Containers disappear; shared files remain

**P10 · Guided terminal practice.** Replace a container and check which
files survive. Setup mounts an Azure Files share on one Linux container.
Both the container's runtime and the storage can incur charges.

## Set up

Follow [setup and preview](../../../docs/getting-started.md#3-run-a-lab).
From the repository folder, enter `cd labs/03-compute/aci-persistence`.
Replace `youralias` and use the line for your terminal.

| Your terminal | Setup command |
| --- | --- |
| Windows (PowerShell 7) | `./deploy.ps1 -ResourceGroup rg-az104-p10-youralias -AllowPaid` |
| macOS/Linux | `./deploy.sh --resource-group rg-az104-p10-youralias --allow-paid` |

## Try it

1. Wait until the container is **Running**. From your normal terminal,
   open its shell. Use your setup group name and `containerGroupName` from
   the output in place of `YOUR_LAB_GROUP` and `YOUR_CONTAINER_GROUP`:

   ```sh
   az container exec -g YOUR_LAB_GROUP -n YOUR_CONTAINER_GROUP --exec-command /bin/sh
   ```

2. **Inside the container**, put a short, unique practice message in the
   share and a second file in temporary storage. Replace the sample phrase
   with one you can recognize; don't use personal data.

   ```sh
   set -C
   printf '%s\n' 'my unique course note' > /mnt/az104-data/proof.txt
   printf '%s\n' 'not on the share' > /tmp/ephemeral.txt
   sha256sum /mnt/az104-data/proof.txt
   ```

   Note the checksum outside the container. If the file already exists,
   stop rather than overwriting evidence. Type `exit`.
3. In the portal, delete **only the container group**. Make sure its Azure
   file share still exists. Do not run cleanup. Rerun the same setup
   command with the **same** group and other inputs to recreate the
   container on that share.
4. Reconnect as in step 1. Run the same `sha256sum` check, and check
   `ls /tmp/ephemeral.txt` inside the new container. Do not write either
   file again.

## Check and clean up

The shared file should have the same checksum and the temporary file
should be missing. `welcome.txt` alone is not proof: setup can recreate it.
Exit the container and use
[guarded cleanup](../../../docs/getting-started.md#4-clean-up-when-you-finish)
only after your check.

<details>
<summary>Detailed instructions: mount requirements, alternative UUID proof and troubleshooting</summary>

**P10 · 20–25 minutes plus provisioning · low, paid ACI/Storage cost**

> Rebuild validation is **local Bicep compilation and syntax/local tests only**.
> Real deployment, CIFS mounting and recreation/persistence are **not tested**.
> Parent Azure what-if is a separate preview, not proof of working persistence.

## Scenario and objectives

A container's writable layer is disposable. Write a **unique learner-created**
file on Azure Files, record its checksum outside ACI, delete **only the container
group**, and recreate that group against the **same share**.

- Curriculum: **200** (Azure Files), **250** (Azure Container Instances).
- AZ-104: deploy/manage ACI and container storage; manage Azure Files.
- One Linux ACI group: public Docker Official Image
  `docker.io/library/python:3.13-alpine`, **1 vCPU / 1 GiB**, no registry credential,
  no listener, no public IP/DNS endpoint.
- One StorageV2 **Standard LRS** account and **1 GiB-quota SMB** share. This is
  pay-as-you-go standard storage, not a premium provisioned share.
- Mount: `/mnt/az104-data`, not an image-content directory. Startup seeds only
  `welcome.txt` **if absent**. It never creates or overwrites learner `proof.*`
  files. A re-seeded static welcome file is **not persistence evidence**.

### Explicit, proportionate teaching exceptions

ACI Azure Files mounting requires a **root-running Linux container**, supports
**CIFS**, and uses a **storage account key** rather than managed-identity OAuth.
Only this mount lesson (and the separate stored-policy service-SAS lesson)
intentionally enables Storage Shared Key. The root process is not privileged
and cannot elevate privileges.

The template resolves `listKeys()` **only into the protected ACI
`azureFile.storageAccountKey` property**. There is no secret parameter, output,
fixture hook, local YAML export or state value. Do not copy deployment/resource
bodies into files, print keys, enable debug tracing or export ACI YAML: keep the
key out of logs/source. Use a dedicated account; do not rotate its key during
the mount/recreation exercise.

Storage uses HTTPS/TLS 1.2 and platform-managed encryption; anonymous Blob access
is disabled. Public Storage networking is intentional for the managed ACI CIFS
mount. No private endpoint, Key Vault, premium SKU or customer-managed key is
required for this bounded lab.

ACI compute is billed while running; Storage/transactions/snapshots remain
billable after deleting the group. A share quota is **not a spending cap**.
Real deployment requires `--allow-paid` / `-AllowPaid`. There is no paid fallback
for an unsupported region, quota failure or image-pull failure.

## Prerequisites and deployment

Azure CLI/Bicep, and either Bash 3.2+ with jq/curl or PowerShell 7.3+.
Use Azure public cloud, permission to create a dedicated RG, and Contributor
within that group including Storage `listKeys`, share management, and ACI
create/delete/exec. No Entra role or data-plane role assignment is needed.
Verify ACI Linux availability/quota and public image access in your chosen region.

Start from the repository root. Choose a **new learner-owned group**, never an
existing workload group. Real deployment examples below are for a later explicit
authorization; this rebuild performs **no Azure creates**.

**Bash**

```bash
cd labs/03-compute/aci-persistence
read -r -p 'NEW dedicated resource group name: ' RG
[ -n "$RG" ] || exit 1
LOCATION=eastus
bash ./deploy.sh --resource-group "$RG" --location "$LOCATION" --what-if
# Later, only when real deployment is authorized:
bash ./deploy.sh --resource-group "$RG" --location "$LOCATION" --allow-paid
```

**PowerShell**

```powershell
Set-Location labs/03-compute/aci-persistence
$RG = Read-Host 'NEW dedicated resource group name'
if ([string]::IsNullOrWhiteSpace($RG)) { throw 'Resource group is required.' }
$LOCATION = 'eastus'
./deploy.ps1 -ResourceGroup $RG -Location $LOCATION -WhatIf
# Later, only when real deployment is authorized:
./deploy.ps1 -ResourceGroup $RG -Location $LOCATION -AllowPaid
```

What-if never creates a group or runs hooks. Common declared parameters are
`location`, `namePrefix`, `labId`, and ownership `tags`. `containerImage` defaults
to the public Python image; a replacement must remain Linux, root-compatible
and include `python3`. `shareQuotaGiB` is bounded 1–5;
`infra/parameters.example.json` shows its ARM parameter format (`--parameters` /
`-ParametersFile`). Keep **exactly the same group, region and parameters** for
recreation. Startup script source is `samples/start.py`.

## 1. Inspect non-secret outputs and readiness

**Bash**

```bash
RG=$(jq -er '.resourceGroup' .lab-state.json)
ACCOUNT=$(jq -er '.outputs.storageAccountName.value' .lab-state.json)
SHARE=$(jq -er '.outputs.fileShareName.value' .lab-state.json)
GROUP=$(jq -er '.outputs.containerGroupName.value' .lab-state.json)
CONTAINER=$(jq -er '.outputs.containerName.value' .lab-state.json)
az account set --subscription "$(jq -er '.subscriptionId' .lab-state.json)"
FILE_ENDPOINT=$(az storage account show --name "$ACCOUNT" --resource-group "$RG" --query primaryEndpoints.file --output tsv --only-show-errors)
FILE_URL="${FILE_ENDPOINT}${SHARE}?restype=share"
```

**PowerShell**

```powershell
$state = Get-Content .lab-state.json -Raw | ConvertFrom-Json
$RG = $state.resourceGroup
$ACCOUNT = $state.outputs.storageAccountName.value
$SHARE = $state.outputs.fileShareName.value
$GROUP = $state.outputs.containerGroupName.value
$CONTAINER = $state.outputs.containerName.value
az account set --subscription $state.subscriptionId
$FILE_ENDPOINT = az storage account show --name $ACCOUNT --resource-group $RG --query primaryEndpoints.file --output tsv --only-show-errors
$FILE_URL = "${FILE_ENDPOINT}${SHARE}?restype=share"
```

**Both host shells — only selected non-secret properties:**

```text
az container show --resource-group "$RG" --name "$GROUP" --query "{provisioning:provisioningState,runtime:instanceView.state,mount:containers[0].volumeMounts[0].mountPath,root:containers[0].securityContext.runAsUser}" --output json
az storage share-rm show --resource-group "$RG" --storage-account "$ACCOUNT" --name "$SHARE" --query "{name:name,quota:shareQuota,protocol:enabledProtocols}" --output json
```

Expected: `Succeeded`, `Running`, `/mnt/az104-data`, root `0`, quota `1`, SMB.
Wait for startup, then demonstrate that an account key mount is **not** anonymous
API access. A request to the share without credentials is denied:

```bash
# Bash: expected HTTP 403, never 200
curl --silent --show-error --max-time 15 --output /dev/null --write-out 'Anonymous Files REST: HTTP %{http_code}\n' --header 'x-ms-version: 2023-11-03' "$FILE_URL"
```

```powershell
# PowerShell: expected 403, never 200
(Invoke-WebRequest -Uri $FILE_URL -Headers @{ 'x-ms-version' = '2023-11-03' } -SkipHttpErrorCheck -TimeoutSec 15).StatusCode
```

Do not grant public access or obtain/print a key to "fix" this expected denial.

## 2. Create unique proof, not another copy of the bootstrap

From **either host shell**, open the ACI shell interactively:

```text
az container exec --resource-group "$RG" --name "$GROUP" --container-name "$CONTAINER" --exec-command /bin/sh
```

ACI exec launches one process; **do not** pass a chain of arguments such as
`sh -c "..."` to `--exec-command`. At the new Linux container prompt, start:

```sh
python3
```

At the Python `>>>` prompt, paste these individual lines. They correspond to
the public `samples/create-proof.py` asset; no local tooling is installed.

```python
from pathlib import Path; import hashlib, uuid
root = Path("/mnt/az104-data"); proof = root / "proof.txt"
assert not proof.exists(), "Use existing evidence; do not overwrite a previous proof."
content = ("KodeKloud AZ-104 learner proof: " + str(uuid.uuid4()) + "\n").encode("utf-8")
proof.write_bytes(content)
digest = hashlib.sha256(content).hexdigest()
(root / "proof.sha256").write_text(digest + "\n", encoding="ascii")
Path("/tmp/ephemeral.txt").write_text("Only in this container writable layer.\n", encoding="utf-8")
print(content.decode("utf-8"), end=""); print("SHA-256:", digest)
exit()
```

Record the **UUID text and SHA-256 outside the container group**, for example in
your own exercise notes. They are non-secret. Confirm `/tmp/ephemeral.txt`
exists now. Exit the container shell with `exit` to return to the host.
If the assertion fails, stop and inspect your earlier proof rather than blindly
executing the subsequent write lines.

## 3. Delete ONLY the container group

**Both host shells**

```text
az container delete --resource-group "$RG" --name "$GROUP" --yes --output none --only-show-errors
az container show --resource-group "$RG" --name "$GROUP" --query name --output tsv --only-show-errors
az storage share-rm show --resource-group "$RG" --storage-account "$ACCOUNT" --name "$SHARE" --query name --output tsv --only-show-errors
```

Expected: container show fails with **ResourceNotFound**, while share show
still succeeds. Do not run `cleanup`, `az group delete`, Storage account delete,
or share delete here. Deleting the share removes the point of this exercise.
Do not claim persistence merely because the share resource still exists.

## 4. Recreate against the SAME share

Use the **same** resource group, location, name prefix and any original parameter
file. The template's deterministic names and incremental deployment preserve
the account/share and their contents. Review what-if; there must be no share or
account deletion. Startup never recreates your unique `proof.txt`.

```bash
# Bash
bash ./deploy.sh --resource-group "$RG" --location "$LOCATION" --what-if
bash ./deploy.sh --resource-group "$RG" --location "$LOCATION" --allow-paid
```

```powershell
# PowerShell
./deploy.ps1 -ResourceGroup $RG -Location $LOCATION -WhatIf
./deploy.ps1 -ResourceGroup $RG -Location $LOCATION -AllowPaid
```

If you originally supplied `--parameters` / `-ParametersFile`, supply the
**same file to both commands**. No runtime credential file is needed.

Once Running, open `/bin/sh` again using the exec command in step 2 and start
`python3`. Now paste **only this read-only check** (source: `samples/check-proof.py`):

```python
from pathlib import Path; import hashlib
root = Path("/mnt/az104-data"); content = (root / "proof.txt").read_bytes()
expected = (root / "proof.sha256").read_text(encoding="ascii").strip()
actual = hashlib.sha256(content).hexdigest()
assert actual == expected, "FAIL: checksum mismatch"
print(content.decode("utf-8"), end=""); print("SHA-256:", actual)
print("Ephemeral file exists:", Path("/tmp/ephemeral.txt").exists())
exit()
```

Expected: **the same UUID and SHA-256 as your outside pre-deletion record**,
and `Ephemeral file exists: False`. A deliberate attempt to read that old
ephemeral file now raises `FileNotFoundError`; that is expected, not a Files
mount failure. Exit the shell.

The stored checksum alone is insufficient if both proof and checksum were
rewritten. The outside record, missing ephemeral file, ResourceNotFound
checkpoint, and fact that bootstrap never creates `proof.*` make the result
meaningful. If proof is missing, **do not run create-proof again and call it a
pass**; inspect whether a new/different share was mounted.

## Optional: share snapshot

Only in a later authorized live run, take a share snapshot before editing the
proof (portal, or the management-plane command below in either shell):

```text
az storage share-rm snapshot --resource-group "$RG" --storage-account "$ACCOUNT" --name "$SHARE" --query snapshotTime --output tsv --only-show-errors
```

This CLI command is preview in some CLI versions; omit the optional task if it
is unavailable. Record the snapshot timestamp, edit only your proof file, browse
that snapshot in the portal and copy the earlier file back, then compare the
outside hash. Snapshots incur retained-data charges; they are not created by
setup, and are not the mechanism used in the group-recreation task.

## Verify, troubleshoot and reset

```bash
bash ./verify.sh --resource-group "$RG" --location "$LOCATION"
```

```powershell
./verify.ps1 -ResourceGroup $RG -Location $LOCATION
```

Verify selects only non-secret infrastructure properties: Storage settings,
SMB/quota, Linux/root/mount and Running state. It retrieves **no key**, writes
no proof and does not attest to deletion history or file persistence. The
interactive checksum comparison remains the learner finish line.

- **Group pending/failed:** query only `instanceView.events` and
  `containers[0].instanceView.events`; check region/quota and public image
  availability. Stop rather than selecting a costlier SKU or private registry.
- **Mount failure:** check share name, Standard LRS/SMB, root UID 0, Shared Key
  enabled, and permitted Storage/CIFS connectivity. Do not replace the image
  with an unprivileged web image or mount over its existing content.
- **Root property unsupported in your service region/API:** stop and report
  the provider error; do not add privileged mode or paid resources.
- **Old key rotated externally:** review and redeploy this lab to resolve the
  current key directly into the protected mount property; never paste it into
  a parameter file. Do not change any shared account.
- **Proof missing after recreation:** check identical group/parameters/account/
  share first. The bootstrap's welcome file can be recreated and is not proof.
- **Reset:** back up any wanted lab data. Within the container remove only
  `proof.txt`, `proof.sha256` and `/tmp/ephemeral.txt`, then intentionally restart
  from step 2. Do not delete the share to reset one tiny proof file.

## Safe cleanup — ONLY after the persistence checkpoint

Confirm `$RG` is this lab's dedicated owned group. Only now delete the whole lab,
including account/share, optional snapshots and ACI. Both wrappers require exact
ownership tags and explicit confirmation. Export wanted files first.

```bash
bash ./cleanup.sh --resource-group "$RG" --location "$LOCATION" --yes
```

```powershell
./cleanup.ps1 -ResourceGroup $RG -Location $LOCATION -Yes
```

Storage soft-delete retention is not a reason to retain or reuse a course group.
Never delete unrelated shares or groups, and never commit runtime state/keys.

## Authoritative references

- [ACI Azure Files: Linux/root/CIFS requirements and mount behavior](https://learn.microsoft.com/azure/container-instances/container-instances-volume-azure-files)
- [ACI exec single-process restrictions](https://learn.microsoft.com/azure/container-instances/container-instances-exec)
- [Azure Files share snapshots](https://learn.microsoft.com/azure/storage/files/storage-snapshots-files)

</details>
