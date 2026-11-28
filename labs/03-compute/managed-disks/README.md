# P04 — The data disk is full

**Guided terminal practice.** Give a VM's data disk more room and recover an
earlier file from a snapshot. Try this after the VM lesson. Setup creates
a billable Linux VM and a blank **8 GiB data disk**.

## Set up

Follow [setup and preview](../../../docs/getting-started.md#3-run-a-lab).
From the repository folder, enter `cd labs/03-compute/managed-disks`.
Replace `youralias` and use the line for your terminal.

| Your terminal | Setup command |
| --- | --- |
| Windows (PowerShell 7) | `./deploy.ps1 -ResourceGroup rg-az104-p04-youralias` |
| macOS/Linux | `./deploy.sh --resource-group rg-az104-p04-youralias` |

## Try it

1. In the portal, open your lab VM's **Disks** page. Identify the **OS disk**
   (where Linux runs) and the separate blank **data disk** at **LUN 0**
   (the disk's attachment number). Note the data disk's name and size.
2. Expand **Detailed instructions** and use **Runtime variable setup** and
   **Task 1** for your terminal. The supplied helper checks the blank disk's
   identity before it formats anything and writes version 1 of `course.txt`.
   If the inspection fails, stop. Never pick or format a device by guessing.
3. Use **Task 2** to take the snapshot **before** resizing to 16 GiB and
   writing version 2. In the portal, refresh the data disk's **Overview** to
   see its new size. Use **Task 3** to attach the snapshot's copy as a
   **different, read-only** recovery disk inside the VM.

## Check and clean up

The original disk should have version 2 at the new size. The recovery disk
should have version 1 with the same checksum recorded before the change.
Do not resize or attach disks a second time in the portal if you ran the
commands. Disks and the snapshot remain billable after the VM stops. Use
[guarded cleanup](../../../docs/getting-started.md#4-clean-up-when-you-finish).

<details>
<summary>Detailed instructions: safe guest disk checks, resize and snapshot recovery</summary>

## Scenario and objective

A course-content disk needs more space, but an earlier version of its file must
remain recoverable. Identify **the exact managed data disk**, preserve a snapshot,
grow it, and prove recovery on a **different disk** without overwriting the live
one. AZ-104 mapping: manage VMs, managed disks, disk expansion and snapshots.
Allow 35–50 minutes.

Setup creates an Ubuntu 24.04 VM, Standard public IP, isolated VNet/NSG, and one
**8-GiB Empty Standard LRS data disk at LUN 0**. It does **not** format the disk,
mount it, snapshot it or run the learner tasks. SSH is key-only as `kodekloud`
with sudo, **not direct root login**, and inbound TCP 22 is caller IPv4 `/32` only.

## Costs, permissions and prerequisites

- Metered, even though no higher-cost acknowledgment is required: B1s compute,
  OS/data disks, public IPv4, snapshot used storage and a second 8-GiB disk.
  Growing 8 → 16 GiB changes the disk billing tier; deallocation does not stop
  disk/IP charges. Review regional prices and delete the dedicated group today.
- Contributor on the dedicated lab RG; creating a new RG also needs subscription
  `resourceGroups/write`. Compute/Network providers must already be registered.
  No role assignments, enterprise add-ons or compliance claims.
- Azure CLI + Bicep, Bash **3.2+ with jq**, or PowerShell **7.3+**; OpenSSH client
  and keygen. Bash does not invoke PowerShell. Python 3, util-linux and e2fsprogs
  used by the guest helper are already in the Ubuntu image, not local dependencies.
- Sign in with `az login`, select the intended subscription, and use a **new,
  learner-chosen, dedicated RG**. Never share it with another lab or real data.

## Preview and deploy — choose ONE shell

Run from this lab directory. Preview and actual deployment use identical inputs;
only the preview switch changes. **What-if creates no RG and runs no hooks.**
The live command is for the learner's later authorized lab session; authoring
validation has not deployed this infrastructure.

**Bash (macOS or Linux)**

```bash
read -r -p 'Dedicated learner resource group (required): ' RG
: "${RG:?A dedicated resource group is required}"
LOCATION=eastus
IP=$(curl --fail --silent --show-error https://api4.ipify.org)
bash ./deploy.sh --resource-group "$RG" --location "$LOCATION" --allowed-ssh-ip "$IP" --what-if
# Only when ready to incur the documented lab costs:
bash ./deploy.sh --resource-group "$RG" --location "$LOCATION" --allowed-ssh-ip "$IP"
```

**PowerShell**

```powershell
$RG = Read-Host 'Dedicated learner resource group (required)'
if ([string]::IsNullOrWhiteSpace($RG)) { throw 'A dedicated resource group is required' }
$Location = 'eastus'
$IP = ([string](Invoke-RestMethod https://api4.ipify.org)).Trim()
./deploy.ps1 -ResourceGroup $RG -Location $Location -AllowedSshIp $IP -WhatIf
# Only when ready to incur the documented lab costs:
./deploy.ps1 -ResourceGroup $RG -Location $Location -AllowedSshIp $IP
```

A changed public IP requires updating the `/32` NSG rule; do not broaden it.
Do not redeploy the original 8-GiB template after expansion: it would request an
unsupported shrink and reset the desired attachment list. Reset with cleanup.

## Runtime variable setup

State is generated/ignored runtime data, not a sample to commit. Keys stay in
`~/.ssh/az104-p04`. All `azlab` commands below pin the deployment subscription.

**Bash**

```bash
STATE=./.lab-state.json
SUB=$(jq -er '.subscriptionId' "$STATE")
RG=$(jq -er '.resourceGroup' "$STATE")
LOCATION=$(jq -er '.location' "$STATE")
VM=$(jq -er '.outputs.vmName.value' "$STATE")
TARGET=$(jq -er '.outputs.sshTarget.value' "$STATE")
DISK=$(jq -er '.outputs.dataDiskName.value' "$STATE")
DISK_ID=$(jq -er '.outputs.dataDiskId.value' "$STATE")
SNAP=$(jq -er '.outputs.snapshotName.value' "$STATE")
REC=$(jq -er '.outputs.recoveredDiskName.value' "$STATE")
KEY="$HOME/.ssh/az104-p04"
azlab() { az "$@" --subscription "$SUB" --only-show-errors; }
```

**PowerShell**

```powershell
$s = Get-Content ./.lab-state.json -Raw | ConvertFrom-Json
$SUB = $s.subscriptionId; $RG = $s.resourceGroup; $Location = $s.location
$VM = $s.outputs.vmName.value; $TARGET = $s.outputs.sshTarget.value
$DISK = $s.outputs.dataDiskName.value; $DISK_ID = $s.outputs.dataDiskId.value
$SNAP = $s.outputs.snapshotName.value; $REC = $s.outputs.recoveredDiskName.value
$KEY = Join-Path $HOME '.ssh/az104-p04'
function azlab { & az @args --subscription $SUB --only-show-errors; if ($LASTEXITCODE -ne 0) { throw 'Azure CLI failed' } }
```

## Task 1 — Prove identity before explicitly formatting

This CLI command is identical in **both shells**. Confirm the OS disk is separate,
and that `$DISK` is the 8-GiB **data** disk at LUN 0:

```text
azlab vm show -g "$RG" -n "$VM" --query "storageProfile.{os:osDisk.name,data:dataDisks[].{name:name,lun:lun,size:diskSizeGb,id:managedDisk.id}}" -o json
```

**Bash**

```bash
ssh -i "$KEY" "$TARGET" "sudo python3 - inspect 0 $DISK" < ./samples/data-disk.py
# Review the mapping. Only this explicitly confirmed operation may format:
ssh -i "$KEY" "$TARGET" "sudo python3 - initialize 0 $DISK --confirm-format-blank-lun0" < ./samples/data-disk.py
```

**PowerShell**

```powershell
Get-Content ./samples/data-disk.py -Raw | ssh -i $KEY $TARGET "sudo python3 - inspect 0 $DISK"
if ($LASTEXITCODE -ne 0) { throw 'Disk inspection blocked; STOP' }
Get-Content ./samples/data-disk.py -Raw | ssh -i $KEY $TARGET "sudo python3 - initialize 0 $DISK --confirm-format-blank-lun0"
if ($LASTEXITCODE -ne 0) { throw 'Initialization blocked; STOP' }
```

The helper matches the expected ARM name and LUN against IMDS, resolves
`/dev/disk/azure/scsi1/lun0` with Python's realpath/readlink equivalent, and prints
`lsblk` including HCTL. It refuses OS/resource/temp disks, mounted descendants,
swap, holders, partitions, pre-existing signatures, a non-8-GiB device, or a disk
not originally `Empty`. **There is no guessed `/dev/sdc`.** Missing SCSI aliases
(including an NVMe-only size override) are **BLOCKED**, not guessed around.

Initialization writes `course.txt` v1, records its SHA-256 and filesystem UUID on
the **OS disk**, syncs, then **unmounts** the data filesystem. Expected denial:
initializing again, or formatting a recovery disk, must fail without a `mkfs`.
Do not try to bypass a refusal. No `/etc/fstab` entry is added.

## Task 2 — Snapshot first, then grow and change the live file

With the source filesystem still unmounted, create the snapshot. **Bash**:

```bash
SNAP_ID=$(azlab snapshot create -g "$RG" -n "$SNAP" --location "$LOCATION" --source "$DISK_ID" --sku Standard_LRS --tags az104-managed=learning-labs az104-lab=p04 --query id -o tsv)
azlab disk update --ids "$DISK_ID" --size-gb 16 -o none
ssh -i "$KEY" "$TARGET" "sudo python3 - grow 0 $DISK" < ./samples/data-disk.py
```

**PowerShell**

```powershell
$SNAP_ID = azlab snapshot create -g $RG -n $SNAP --location $Location --source $DISK_ID --sku Standard_LRS --tags az104-managed=learning-labs az104-lab=p04 --query id -o tsv
azlab disk update --ids $DISK_ID --size-gb 16 -o none
Get-Content ./samples/data-disk.py -Raw | ssh -i $KEY $TARGET "sudo python3 - grow 0 $DISK"
if ($LASTEXITCODE -ne 0) { throw 'Growth blocked; STOP' }
```

The helper rescans the **discovered** SCSI device, demands exactly 16 GiB, mounts
the original ext4 filesystem, grows it online with `resize2fs`, and writes v2.
Expected: `df -hT` has roughly 16 GiB of capacity and the file differs from the v1
checksum. Actual usable capacity is less than the provisioned disk size.

**Resize constraints:** online growth is for supported **data** disks/VM SKUs
with a current Azure API/CLI, not OS disks or shrinking. This 8 → 16-GiB Standard
LRS exercise stays below 4 TiB. Crossing from ≤4 TiB to >4 TiB on Standard
HDD/SSD/Premium SSD requires deallocation **and detachment** first. Ultra/Premium
SSD v2 have additional background-copy/controller constraints and are not used.
If online resize is unsupported, leave the original filesystem unmounted,
`azlab vm deallocate -g "$RG" -n "$VM"`, resize, then
`azlab vm start -g "$RG" -n "$VM"` before the helper. `vm stop` is not deallocation.
Guest size discovery may take up to 10 minutes; wait/rescan or use that offline
path. For partitioned disks/LVM/XFS, stop: their additional steps are not this
whole-disk ext4 exercise. See [Linux disk expansion](https://learn.microsoft.com/azure/virtual-machines/linux/expand-disks).

## Task 3 — Recover to a DIFFERENT disk at the next free LUN

**Bash**

```bash
REC_ID=$(azlab disk create -g "$RG" -n "$REC" --location "$LOCATION" --source "$SNAP_ID" --sku Standard_LRS --tags az104-managed=learning-labs az104-lab=p04 --query id -o tsv)
USED=$(azlab vm show -g "$RG" -n "$VM" --query 'storageProfile.dataDisks[].lun' -o json)
LUN=$(jq -nr --argjson used "$USED" 'first(range(1;64) | select(. as $n | $used | index($n) | not)) // error("No free nonzero LUN")')
azlab vm disk attach -g "$RG" --vm-name "$VM" --name "$REC_ID" --lun "$LUN" --caching None -o none
ssh -i "$KEY" "$TARGET" "sudo python3 - recover $LUN $REC" < ./samples/data-disk.py
```

**PowerShell**

```powershell
$REC_ID = azlab disk create -g $RG -n $REC --location $Location --source $SNAP_ID --sku Standard_LRS --tags az104-managed=learning-labs az104-lab=p04 --query id -o tsv
$USED = (azlab vm show -g $RG -n $VM --query 'storageProfile.dataDisks[].lun' -o json) | ConvertFrom-Json
$LUN = 1..63 | Where-Object { $_ -notin $USED } | Select-Object -First 1
if ($null -eq $LUN) { throw 'No free nonzero LUN' }
azlab vm disk attach -g $RG --vm-name $VM --name $REC_ID --lun $LUN --caching None -o none
Get-Content ./samples/data-disk.py -Raw | ssh -i $KEY $TARGET "sudo python3 - recover $LUN $REC"
if ($LASTEXITCODE -ne 0) { throw 'Recovery verification failed' }
```

Expected next free LUN is 1 in an untouched lab. Wait for IMDS/udev after attaching
if the helper initially blocks. The clone has the **same ext4 UUID** as the
snapshot source. The helper confirms a different managed disk/device, sets the
clone block device read-only and mounts the verified **device path** with
`ro,noload` at `/srv/az104-recovered`. It never uses ambiguous `UUID=` mounting,
changes UUIDs, repairs or formats the clone. Source snapshot unmounting avoided
pending journal transactions. **Never run mkfs on the recovery disk.**

Success requires **both**: recovered v1 SHA-256 equals the OS-held baseline, and
the original disk still independently contains v2. A snapshot is point-in-time
disk storage, **not vaulted Azure Backup**, a retention policy, scheduled backup,
multi-disk application-consistency guarantee, or a restore of the whole VM.

## Verify, reset, troubleshoot and clean up

Read-only verification checks control-plane lineage/attachment/growth and, only
when those exist, runs the guest helper's **read-only `verify` action** over SSH:

```bash
bash ./verify.sh --resource-group "$RG" --location "$LOCATION"
```

```powershell
./verify.ps1 -ResourceGroup $RG -Location $Location
```

Before tasks it reports **PENDING**, not successful recovery. A present but
incorrect/incomplete recovery fails. SSH uses first-use `accept-new`; after a
fresh rebuild, remove only the old host entry with `ssh-keygen -R` after checking
the new VM/IP, never disable host-key checking globally. For a refusal, inspect
`lsblk`, IMDS LUN/name, `findmnt` and `wipefs --no-act`; never weaken the guards.
After a guest reboot mounts are intentionally not persistent; reset the lab
instead of reinitializing an existing filesystem.

Close file users and, if mounted, unmount `/srv/az104-recovered` and
`/srv/az104-data` in the guest before optional disk detachment. Delete the
**whole owned RG**, which also removes detached disks and snapshots; deleting
only the VM leaves the `Detach` data disk billable. Reset = cleanup then a fresh
deployment, not disk shrinking.

**Bash**

```bash
bash ./cleanup.sh --resource-group "$RG" --what-if
bash ./cleanup.sh --resource-group "$RG" --yes
```

**PowerShell**

```powershell
./cleanup.ps1 -ResourceGroup $RG -WhatIf
./cleanup.ps1 -ResourceGroup $RG -Yes
```

The wrappers require matching ownership tags and explicit deletion confirmation.
Keep/delete the local lab key consciously; never commit it or runtime state.

**Validation limit:** Bicep compilation, shell parsing and offline safety tests
are local checks. Azure what-if is only a preview, not a guest/filesystem test.
No live deployment, format, resize, snapshot or recovery was run during authoring;
runtime behavior remains unverified.

</details>
