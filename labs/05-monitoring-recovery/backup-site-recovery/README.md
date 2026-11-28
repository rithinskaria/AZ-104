# Protect, restore and replicate a learner portal

**M01 · Guided terminal practice for file recovery.** Back up a website
before changing it and recover its earlier content. Use the same VM later
to practice replication for disaster recovery. The VM, backups and any
replicated or restored resources can incur charges.

## Set up

Follow [setup and preview](../../../docs/getting-started.md#3-run-a-lab).
From the repository folder, enter `cd labs/05-monitoring-recovery/backup-site-recovery`.
Replace `youralias` and use the line for your terminal.

| Your terminal | Setup command |
| --- | --- |
| Windows (PowerShell 7) | `./deploy.ps1 -ResourceGroup rg-az104-m01-youralias` |
| macOS/Linux | `./deploy.sh --resource-group rg-az104-m01-youralias` |

## Try it

1. Open the website URL from setup and note **Version 1**. In the portal,
   open the VM's **Backup** page. Enable backup with a **Recovery Services
   vault in the VM's region** and a supported **Enhanced** policy. Select
   **Backup now** and wait for a successful job and a recovery point.
2. In **Detailed instructions > Demo 1**, use the short command on the
   source VM to change the message to **Version 2**. Refresh the site.
   Use **File Recovery** with the earlier recovery point and recover only
   `demo-message.txt`. The detailed guide also covers restoring to a new VM.
3. For the Site Recovery lesson, check the exact kernel and Mobility Service
   compatibility in **Demo 2** before enabling replication. In the portal,
   enable replication to the chosen recovery region and wait for healthy
   initial replication. If you try recovery, use **Test failover** into an
   isolated VNet and keep the source running; do not choose **Failover**.

## Check and clean up

The recovered message should be **Version 1** without rerunning setup.
Healthy replication is separate evidence; a test failover is needed to show
the app starts in the recovery region. Finish **File Recovery** unmounting,
clean up any test failover, stop backup and handle retained recovery points,
and disable replication for **your lab only**. See the cleanup notes below
for target-region resources or vaults before using
[guarded cleanup](../../../docs/getting-started.md#4-clean-up-when-you-finish).

<details>
<summary>Detailed instructions: restore a file or VM, test failover and clean up protection</summary>

KodeKloud AZ-104 follow-along lab `m01`.

**Scenario:** One Ubuntu nginx learner portal with an ASR-compatible trial-booted kernel; learners configure protection.

**Cost:** low; VMs, disks, public IPs, Storage and gateways are billed while
present. Only an explicitly Free SKU is free. Read [cost and cleanup guidance](../../../docs/costs-and-cleanup.md).
**Validation:** see the [validation matrix](../../../docs/validation.md); local
builds/what-if are not a claim of live scenario testing.

## Before you start

Read [getting started](../../../docs/getting-started.md). Choose a dedicated,
unique resource group. Keep the same terminal open: learner commands use `$rg`.
The common scripts refuse to reuse/delete a group without matching ownership tags.
Resource names and private IPs inside this group are intentional lab topology,
not addresses from someone else's deployment.

### Linux/macOS — Bash

```bash
rg='rg-az104-m01-youralias'
./deploy.sh --resource-group "$rg"
./verify.sh --resource-group "$rg"
```

### Windows — PowerShell 7

```powershell
$rg = 'rg-az104-m01-youralias'
./deploy.ps1 -ResourceGroup $rg
./verify.ps1 -ResourceGroup $rg
```

Replace `youralias` with your own identifier. For another region, add
`--location REGION` / `-Location REGION`. To preview without creating even the
resource group, add `--what-if` / `-WhatIf`. Additional declared Bicep parameters
can be supplied with `--parameters FILE` / `-ParametersFile FILE`; see
[parameter files](../../../docs/getting-started.md#extra-parameters).

## Your connection details

Setup prints actual resource names, private/public IPs, URLs and SSH commands.
Use those values, never a recorded public IP. Run `verify.sh` / `verify.ps1`
with your resource group to retrieve the deployment outputs again.

Where `<VM_PUBLIC_IP>`, `<CLIENT_PUBLIC_IP>`, `<VM1_PUBLIC_IP>`,
`<VM2_PUBLIC_IP>` or `<STORAGE_ACCOUNT_NAME>` appears, replace it with **your**
printed value before running the command. SSH keys are stored in
`~/.ssh/az104-m01`; never upload the private key to a VM.

Shared `az ... --resource-group "$rg"` commands below work in both shells after
the variable setup above. Blocks explicitly labelled `sh` run inside the Linux
VM or in a Linux/macOS terminal; PowerShell-only blocks are labelled separately.
Generic verification confirms the prerequisite deployment, not completion of
the manual learning tasks.

## The recoverable workload

The site and its checkpoint message are on the **managed OS disk**:

```text
/var/www/html/index.html
/var/www/html/demo-message.txt
```

The default message is `Version 1 - Welcome back, learners!`.
After changing or restoring it, click **Refresh details** on the page. Responses
are not cached. Missing files and failed instance-detail requests are shown as
errors, not as a successful recovery.

The region and VM identity come from Azure Instance Metadata Service, regenerated
at every boot by `az104-recovery-metadata.service`. After a restored or failed-over
VM boots, these identify the **current** Azure VM, rather than a hard-coded source
region. The saved checkpoint message is not regenerated on boot.

## Demo 1: Backup and restore

1. In Azure, enable VM backup using a **Recovery Services vault in the VM's region**.
   For this Trusted Launch VM, use a supported **Enhanced** backup policy.
2. Run **Backup now**, wait for the backup job to complete, and confirm a recovery
   point exists before changing anything.
3. SSH to the source VM and change only the checkpoint message:

   ```sh
   printf 'Version 2 - This change happened after the backup.\n' | sudo -A tee /var/www/html/demo-message.txt
   ```

4. Click **Refresh details** in the browser to show Version 2.
5. Demonstrate either:
   - **File Recovery:** mount the recovery point following the portal instructions,
     locate the backed-up `var/www/html/demo-message.txt`, and copy it over the live
     file with `sudo -A cp <mounted-backup-path>/var/www/html/demo-message.txt /var/www/html/demo-message.txt`.
     Unmount the recovery disks using the portal's File Recovery workflow afterward.
   - **Restore VM:** restore to a **new VM** so the source remains available.
     Configure the restored VM's own NSG/public IP and use its new website URL.
6. Click **Refresh details**, or open the restored VM's page: Version 1 should return.
   Do not rerun deployment to simulate a restore; that is not evidence of backup recovery.

For a full-VM restore, the service is enabled on disk and starts automatically.
Restore workflows and restrictions depend on the vault/policy and VM security type;
follow the portal's supported restore options.

## Demo 2: Azure Site Recovery

### Before enabling replication

- This lab selects **`6.8.0-1070-azure`**, listed for **Mobility Service
  `9.68.7978.1`**. Do not select a kernel from a newer agent's support list unless
  Azure will actually install that newer agent. For example, the original
  `7.0.0-1020-azure` image kernel failed with agent `9.68.7978.1`, even though a
  later agent's list included it. Changing VM size does not fix a kernel mismatch.
- The default size has two active vCPUs and 4 GB RAM. Keep **at least two active
  vCPUs** when overriding the size.
- Ubuntu 24.04 and newly created Linux Trusted Launch VMs are supported for
  Azure-to-Azure recovery, but the **exact running kernel** must be supported by
  the current Mobility service. The deployment verifies the running version; you can also
  run it over SSH. Check [the ASR support matrix](https://learn.microsoft.com/azure/site-recovery/azure-to-azure-support-matrix),
  [the maintained supported-kernel list](https://github.com/Azure/Azure-SiteRecovery/tree/main/MobilityAgent/AzureToAzure/SupportedKernels)
  and [Trusted Launch requirements](https://learn.microsoft.com/azure/site-recovery/concepts-trusted-vm).
  A supported Ubuntu release alone does **not** guarantee the newest image kernel
  is supported. Resolve any unsupported-kernel warning before recording the demo.
- Use a supported target region with enough VM quota, and keep source/recovery
  networking separate. Check ASR's outbound endpoint requirements before applying
  any later firewall restrictions.

### Kernel compatibility

The setup hook stages the selected signed Ubuntu kernel, performs one trial
reboot if needed, and only persists the selection after verifying the running
version. No VM recreation, backup removal or ASR job reset occurs automatically.
Keep the exact kernel and deployed Mobility Service version compatible; see
[ASR troubleshooting](../../../docs/troubleshooting.md#asr-kernel-compatibility).
Use the portal to retry an existing failed enable job after resolving its cause.
Do not run infrastructure deployment again just to recover a missing file.

### Demonstrate recovery

1. Enable replication on the **source** VM, select a target region, and create/select
   the recovery vault, cache Storage and target network in the portal.
2. Wait for initial replication to finish and replication health to become healthy.
3. Change the checkpoint message, then wait for a **new recovery point containing
   that change**. Note which point you will use.

   ```sh
   printf 'Version 3 - Ready to recover in another region.\n' | sudo -A tee /var/www/html/demo-message.txt
   ```

4. Run **Test failover** into an **isolated test VNet**. Keep the source VM running.
5. To browse the test VM, create/attach a public IP **in the target region** and
   verify its target NSG allows public HTTP 80 and SSH only from your IP. Alternatively,
   access it over a private connection. The source public IP is not copied across regions.
6. Open the recovered VM's URL. Compare its checkpoint message and displayed
   **Azure region/VM identity** with the source. Refresh after boot completes.
7. Finish with **Cleanup test failover**. For a real failover/failback demo, follow
   the ASR workflow, including commit and reprotect; do not treat test failover as
   a production cutover.

## Troubleshooting and cleanup

Local regression checks (no Azure resources are changed):

```powershell
python3 -B -m unittest discover -s ../../../tests -v
```

- Do not redeploy during Backup/ASR demos. The guest setup can restore a missing
  demo file and replace the landing page; it is not a recovery operation.
- The setup preserves an existing checkpoint message on a normal repeat deployment.
- Website not responding: check the VM is running, the NSG's HTTP rule and
  `systemctl status nginx --no-pager`.
- Instance details unavailable: check
  `systemctl status az104-recovery-metadata --no-pager`, then run
  `sudo -A systemctl restart az104-recovery-metadata` and refresh the page.
- If your public IP changes, update the SSH rule manually. Do not redeploy a
  protected VM just to update SSH.
- A failed public HTTP check means deployment may have succeeded but your local
  network/proxy blocks HTTP; inspect the Azure deployment and guest service.
- VM, disk, public IP, backup storage and ASR replication incur charges once used.

Before deleting a protected lab, **stop backup and handle its retained recovery
points**, disable ASR replication, and clean up test-failover resources according
to your retention requirements. Do not disable vault safeguards just for cleanup.
Once protection is handled, delete the source lab:

Use the guarded cleanup commands at the end of this guide.

Vaults, recovery data and target-region resources created elsewhere require
separate cleanup. Your local SSH key remains.


## Guarded cleanup

Review the group name and any protection/retention steps above first. These
commands only delete a group carrying this lab's matching ownership tags.

```bash
./cleanup.sh --resource-group "$rg" --yes
```

```powershell
./cleanup.ps1 -ResourceGroup $rg -Yes
```

For a deletion preview, add `--what-if` / `-WhatIf`; it never deletes resources.
Local keys remain. Never remove retention safeguards or another student's group
just to make cleanup succeed.

</details>
