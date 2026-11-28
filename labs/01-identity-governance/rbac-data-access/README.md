# KodeKloud AZ-104 | Reader is not Blob Data Reader

**P02 · Guided terminal practice.** A VM can see a storage account, but can
it read what's inside? Use the same VM identity before and after the change,
so you know exactly which permission made the difference.

## Set up

You need role-assignment permission in the lab group. The VM, disk, public IP
and storage are billable. Read [setup and preview](../../../docs/getting-started.md#3-run-a-lab),
then enter `cd labs/01-identity-governance/rbac-data-access` from the repository
folder. Replace `youralias` and use the line for your terminal.

| Your terminal | Setup command |
| --- | --- |
| Windows (PowerShell 7) | `./deploy.ps1 -ResourceGroup rg-az104-p02-youralias -AllowPaid` |
| macOS/Linux | `./deploy.sh --resource-group rg-az104-p02-youralias --allow-paid` |

## Try it

1. Open the VM's **Identity** page in the Azure portal. The VM has a
   system-assigned identity. In the lab group's **Access control (IAM)**,
   find its **Reader** assignment.
2. In **Detailed instructions**, follow steps 1 and 2 for your terminal.
   The provided probe tests access as the VM, not as your Azure sign-in.
   Expect `200` (allowed) for reading account settings, but `403` (denied)
   for reading or writing a blob. Do not sign in as yourself on the VM.
3. From the storage account's **Containers**, open the lab container and
   use **Access control (IAM) > Add role assignment**. Choose
   **Storage Blob Data Reader** and select the lab VM as a **Managed identity**.
   Confirm the scope is that container, not the account or subscription.
   Use step 3 below **instead** if you prefer the scoped command.
4. After the role has propagated, run the *after* probe from step 4 below.

## Check and clean up

Reading the blob should now succeed, but writing should still return `403`.
Do not grant write or broader access to get a pass. Use
[guarded cleanup](../../../docs/getting-started.md#4-clean-up-when-you-finish).

<details>
<summary>Detailed instructions: run both access probes and troubleshoot</summary>

**P02 · 25 minutes plus provisioning/RBAC propagation · low, paid VM cost**

> Rebuild validation is **local Bicep compilation and syntax/local tests only**.
> Real cloud deployment, IMDS and runtime access checks are **not tested**.
> Parent Azure what-if is a separate preview, never a deployment result.

## Scenario and objectives

An application VM can inspect a storage account but cannot read its private
blob. Keep the network constant and diagnose the **control plane versus data
plane** using the **same VM system identity**, not your own CLI login.

- Curriculum: **060** (RBAC), **190** (Blob Storage).
- AZ-104: manage Azure identities/governance; assign scoped roles; manage storage access.
- Initial state: VM identity has **Reader at this dedicated RG**, and **no Blob
  Data Reader from setup**. The operator separately has container-scoped Storage
  Blob Data Contributor solely to upload the tiny fixture.
- Finish: ARM GET **200** before and after; Blob GET **403 → 200** after a manual,
  container-scoped Blob Data Reader assignment; Blob PUT still **403**.

One Ubuntu 24.04 `Standard_B1s` VM, Standard LRS OS disk, Standard public IPv4,
VNet/NSG, and LRS Storage account incur charges. `--allow-paid` / `-AllowPaid` is
required for real deployment. No size/region/paid-service fallback is automatic.
Stop/deallocate reduces compute cost but **does not stop disk/IP/storage cost**.

Storage uses HTTPS/TLS 1.2, encryption, private Blob access, **no Shared Key**,
and intentionally open **authenticated public API** networking so RBAC is the
variable. SSH accepts only your public IPv4 **/32**; no password or wildcard SSH.
The VM's explicit public IP also provides outbound access; no NAT Gateway is needed.

## Prerequisites and deployment

Azure CLI/Bicep, OpenSSH `ssh`/`scp`/`ssh-keygen`, and either Bash 3.2+ with jq
or PowerShell 7.3+. Use an interactive `az login` user, Azure public cloud,
permission to create a new dedicated RG, Contributor within it, and
`roleAssignments/write` (for example RG Owner or RBAC Administrator).
Your public IPv4 is detected, or supply `--allowed-ssh-ip` / `-AllowedSshIp`
with one IPv4 **without** `/32`. Never use an existing workload identity.

Start at this lab root from the repository root. Deployment examples below are
for a later real-deployment authorization; this rebuild runs **no Azure creates**.

**Bash**

```bash
cd labs/01-identity-governance/rbac-data-access
read -r -p 'NEW dedicated resource group name: ' RG
[ -n "$RG" ] || exit 1
LOCATION=eastus
bash ./deploy.sh --resource-group "$RG" --location "$LOCATION" --what-if
# Later, only with real deployment authorization:
bash ./deploy.sh --resource-group "$RG" --location "$LOCATION" --allow-paid
```

**PowerShell**

```powershell
Set-Location labs/01-identity-governance/rbac-data-access
$RG = Read-Host 'NEW dedicated resource group name'
if ([string]::IsNullOrWhiteSpace($RG)) { throw 'Resource group is required.' }
$LOCATION = 'eastus'
./deploy.ps1 -ResourceGroup $RG -Location $LOCATION -WhatIf
# Later, only with real deployment authorization:
./deploy.ps1 -ResourceGroup $RG -Location $LOCATION -AllowPaid
```

What-if never creates a group or runs hooks. Real setup creates/uses a per-lab
SSH key at `~/.ssh/az104-p02`, supplies only declared common parameters, and
uploads `samples/message.txt` with **operator OAuth**, not the VM identity.
`vmSize` defaults to B1s; `infra/parameters.example.json` illustrates its ARM
parameter form (`--parameters` / `-ParametersFile`). Request explicit approval
before any costlier size change. Cloud-init installs only public Ubuntu
`curl`/`python3` prerequisites with bounded package acquisition retries.

## 1. Load runtime values and wait for the VM

**Bash**

```bash
RG=$(jq -er '.resourceGroup' .lab-state.json)
ACCOUNT=$(jq -er '.outputs.storageAccountName.value' .lab-state.json)
STORAGE_ID=$(jq -er '.outputs.storageAccountId.value' .lab-state.json)
CONTAINER=$(jq -er '.outputs.containerName.value' .lab-state.json)
CONTAINER_ID=$(jq -er '.outputs.containerResourceId.value' .lab-state.json)
BLOB=$(jq -er '.outputs.blobName.value' .lab-state.json)
HASH=$(jq -er '.outputs.fixtureSha256.value' .lab-state.json)
PRINCIPAL=$(jq -er '.outputs.vmPrincipalId.value' .lab-state.json)
SSH_TARGET=$(jq -er '.outputs.sshTarget.value' .lab-state.json)
az account set --subscription "$(jq -er '.subscriptionId' .lab-state.json)"
```

**PowerShell**

```powershell
$state = Get-Content .lab-state.json -Raw | ConvertFrom-Json
$RG = $state.resourceGroup
$ACCOUNT = $state.outputs.storageAccountName.value
$STORAGE_ID = $state.outputs.storageAccountId.value
$CONTAINER = $state.outputs.containerName.value
$CONTAINER_ID = $state.outputs.containerResourceId.value
$BLOB = $state.outputs.blobName.value
$HASH = $state.outputs.fixtureSha256.value
$PRINCIPAL = $state.outputs.vmPrincipalId.value
$SSH_TARGET = $state.outputs.sshTarget.value
az account set --subscription $state.subscriptionId
```

The following one-line commands work in **both host shells**. `timeout` here is
executed on the **Ubuntu VM**, not on the macOS host:

```text
ssh -i "$HOME/.ssh/az104-p02" "$SSH_TARGET" "timeout 300 sudo cloud-init status --wait"
scp -i "$HOME/.ssh/az104-p02" ./samples/probe-access.py "${SSH_TARGET}:probe-access.py"
```

Accept an SSH host key only for the expected new VM/public IP. Cloud-init should
complete successfully; do not mistake a successful ARM deployment for package
readiness. No Azure CLI or service-principal secret is installed in the VM.

## 2. Prove the initial 200 / 403

**Both shells**

```text
ssh -i "$HOME/.ssh/az104-p02" "$SSH_TARGET" "python3 probe-access.py --storage-account '$ACCOUNT' --storage-id '$STORAGE_ID' --container '$CONTAINER' --blob '$BLOB' --expected-sha256 '$HASH' --phase before"
```

Expected output:

```text
ARM storage-account GET: 200 (expected 200)
Blob GET: 403 (expected 403)
Blob PUT: 403 (expected 403)
Checkpoint 'before' passed using the VM system identity, not your CLI login.
```

The public sample obtains one IMDS token for `https://management.azure.com/`
and another for `https://storage.azure.com/`. Tokens remain in process memory;
no token, authorization header or token body is printed or saved. The IMDS
request bypasses proxies. You can inspect the complete source before copying it.
Do not use `az login` as yourself on the VM: that would change the experiment.

If ARM is initially 403, wait for the setup Reader assignment to propagate and
rerun the same bounded probe; do not add more roles. If Blob is already 200,
inspect unexpected inherited assignments before continuing.

## 3. Add exactly one data-plane role

Run on the **operator workstation**, not inside the VM. This is intentionally
manual. The readiness verifier and fixture hooks **never grant this role**.

**Bash**

```bash
DATA_ROLE_ID=$(az role assignment create --assignee-object-id "$PRINCIPAL" --assignee-principal-type ServicePrincipal --role 2a2b9908-6ea1-4ae2-8e65-a410df84e7d1 --scope "$CONTAINER_ID" --query id --output tsv --only-show-errors)
[ -n "$DATA_ROLE_ID" ] || exit 1
```

**PowerShell**

```powershell
$DATA_ROLE_ID = az role assignment create --assignee-object-id $PRINCIPAL --assignee-principal-type ServicePrincipal --role 2a2b9908-6ea1-4ae2-8e65-a410df84e7d1 --scope $CONTAINER_ID --query id --output tsv --only-show-errors
if ($LASTEXITCODE -ne 0 -or -not $DATA_ROLE_ID) { throw 'Role assignment did not succeed.' }
```

This built-in role is **Storage Blob Data Reader**. Do not assign Storage Blob
Data Contributor, ordinary Contributor, or an account/subscription-wide data
role to make the read succeed. No new Entra user or paid Entra license is needed.

## 4. Prove 200 / 200 / 403 with the same identity

**Both shells**

```text
ssh -i "$HOME/.ssh/az104-p02" "$SSH_TARGET" "python3 probe-access.py --storage-account '$ACCOUNT' --storage-id '$STORAGE_ID' --container '$CONTAINER' --blob '$BLOB' --expected-sha256 '$HASH' --phase after"
```

Allow several minutes for RBAC propagation; rerun the probe rather than
continuously polling or changing roles. Each run has request timeouts and
bounded IMDS retries. Expected:

- ARM GET **200**;
- Blob GET **200**, with the fixture SHA-256 matching `samples/checksums.json`;
- Blob PUT **403**, because read permission is not write permission.

The denied write targets only `write-probe.txt`, with `If-None-Match: *`, never
the fixture. If a mistaken broad role permits a 201, the probe fails visibly;
remove that mistaken grant and remove only the lab's tiny probe blob as operator.
An HTTP 404 is **not** evidence of RBAC success; verify the fixture name/path.

## Verify, troubleshoot and reset

```bash
bash ./verify.sh --resource-group "$RG" --location "$LOCATION"
```

```powershell
./verify.ps1 -ResourceGroup $RG -Location $LOCATION
```

Verify checks infrastructure, VM identity, initial ARM Reader and operator fixture
access. It performs **no role writes**, and neither proves nor repairs the learner
outcome. Keep both VM probe outputs. It can pass before or after your data grant.

- **Fixture upload 403:** setup tries 18 times with visible 10-second intervals
  and per-request timeouts. Wait/review errors, then rerun
  `bash ./after-deploy.sh ./.lab-state.json` or
  `./after-deploy.ps1 -StatePath ./.lab-state.json`. It preserves existing data
  and never obtains account keys.
- **SSH timeout:** check your current IPv4 against the /32 rule and VM running
  state. Change only this lab's source via reviewed redeployment; do not use `*`.
- **Token 400 / Blob 401:** inspect the sample audience and headers, clock and
  IMDS readiness. Token authentication failures are not the intended RBAC 403.
- **Blob GET still 403:** check the assignment's principal **object ID** and exact
  container scope, wait for propagation, and start a new probe process. Keep the
  Storage public endpoint unchanged; do not introduce firewall/private endpoints.
- **Public image/package or B1s availability failure:** stop, choose a supported
  region or request an explicit SKU decision. No paid fallback is attempted.
- **Reset only the lesson:** remove only your captured assignment using the
  command below, wait for propagation, then rerun phase `before`. Do not remove
  the initial RG Reader or the operator's fixture role.

```text
az role assignment delete --ids "$DATA_ROLE_ID" --only-show-errors
```

If you lost the ID, inspect the VM principal's assignments in the portal at this
container and remove exactly that Blob Data Reader assignment. Redeploying does
not remove manually added grants. For a fully fresh VM, clean up this dedicated
RG and choose a new RG; do not reuse an old system-identity principal.

## Safe cleanup

Confirm `$RG` is the dedicated p02 group. Both ownership tags must match.
Cleanup removes this group's VM, disk, public IP, networking, data and role
assignments; no subscription-wide resources are removed.

```bash
bash ./cleanup.sh --resource-group "$RG" --location "$LOCATION" --yes
```

```powershell
./cleanup.ps1 -ResourceGroup $RG -Location $LOCATION -Yes
```

The per-lab SSH key remains local; remove it only if you no longer need it and
after confirming it is not used elsewhere. Never commit state or private keys.

## Authoritative references

- [Authorize Blob access with Entra ID](https://learn.microsoft.com/azure/storage/blobs/authorize-access-azure-active-directory)
- [Managed identity token from a VM](https://learn.microsoft.com/entra/identity/managed-identities-azure-resources/how-to-use-vm-token)
- [Storage Blob Data Reader](https://learn.microsoft.com/azure/role-based-access-control/built-in-roles/storage#storage-blob-data-reader)

</details>
