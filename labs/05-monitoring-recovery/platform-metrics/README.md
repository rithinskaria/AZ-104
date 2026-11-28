# Monitor a low-cost VM and Free App Service

**M02 · First monitoring lab.** See the difference between a metric (a
number measured over time) and an Activity Log entry (a change made in Azure).
Setup creates a small billable VM and a Free F1 App Service app.

## Set up

Follow [setup and preview](../../../docs/getting-started.md#3-run-a-lab).
From the repository folder, enter `cd labs/05-monitoring-recovery/platform-metrics`.
Replace `youralias` and use the line for your terminal.

| Your terminal | Setup command |
| --- | --- |
| Windows (PowerShell 7) | `./deploy.ps1 -ResourceGroup rg-az104-m02-youralias` |
| macOS/Linux | `./deploy.sh --resource-group rg-az104-m02-youralias` |

## Try it

1. In the portal, open your lab VM. Under **Monitoring > Metrics**,
   select **Percentage CPU** and a time range that includes the deployment.
   This is a platform metric; you do not need to install an agent.
2. Visit the App Service URL printed by setup a few times. On the app's
   **Metrics** page, select **Requests** and **Sum**. Allow a few minutes
   for new points to appear.
3. Go back to your resource group and open **Activity log**. Find a
   successful create or update from your deployment. Look at its time
   and operation name. A website request by itself is not a management
   operation in this log.

## Check and clean up

You should see a graph of requests and a separate event for the deployment.
Keep this VM for platform metrics only; its default size is too small for
guest log collection. For that, use [P09](../logs-alerts/README.md) later.
Use [guarded cleanup](../../../docs/getting-started.md#4-clean-up-when-you-finish).

<details>
<summary>Detailed instructions: optional CPU spike, guest-agent limits and troubleshooting</summary>

KodeKloud AZ-104 follow-along lab `m02`.

**Scenario:** Lowest-cost B1ls Ubuntu Minimal VM plus a Windows Free F1 App Service.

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

**AMA needs more headroom:** the 512-MB default is only for platform metrics.
Adding AMA can exhaust memory and make the Azure guest agent **Not Ready**.
For guest monitoring, use [P09](../logs-alerts/README.md), or explicitly add
`--vm-size Standard_B2s` / `-VmSize Standard_B2s` (2 vCPU / 4 GiB, higher cost).
Keep that override on redeployment to avoid shrinking an existing AMA VM.
If configuring Syslog manually on Ubuntu Minimal, install `rsyslog` before AMA.

### Linux/macOS — Bash

```bash
rg='rg-az104-m02-youralias'
./deploy.sh --resource-group "$rg"
./verify.sh --resource-group "$rg"
```

### Windows — PowerShell 7

```powershell
$rg = 'rg-az104-m02-youralias'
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
`~/.ssh/az104-m02`; never upload the private key to a VM.

Shared `az ... --resource-group "$rg"` commands below work in both shells after
the variable setup above. Blocks explicitly labelled `sh` run inside the Linux
VM or in a Linux/macOS terminal; PowerShell-only blocks are labelled separately.
Generic verification confirms the prerequisite deployment, not completion of
the manual learning tasks.

## Monitor demo

1. Open the VM in Azure Monitor **Metrics** and choose **Percentage CPU**.
2. Connect using the printed SSH command. To generate a short CPU spike, run:

   ```sh
   timeout 90s sh -c 'yes > /dev/null'
   ```

3. Open the App Service URL repeatedly, then inspect **Requests** and other
   metrics offered by that Free-plan resource. Allow time for metrics to appear.
4. Inspect **Activity log** for the deployment and resource operations.
5. Configure metric alerts and an action group during your demo if needed.

Log ingestion, alerts and notification channels can incur charges. Review those
costs before enabling them; the infrastructure deployment does not enable them.

## Cleanup

Use the guarded cleanup commands at the end of this guide.

The local SSH key and all other course labs remain untouched.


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
