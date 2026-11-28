# Private DNS resolution

**N03.** Give an internal service a name that a VM in your virtual network
can resolve. Setup creates one billable VM, disk and public IP.

## Set up

Follow [setup and preview](../../../docs/getting-started.md#3-run-a-lab).
From the repository folder, enter `cd labs/04-networking/private-dns`.
Replace `youralias` and use the line for your terminal.

| Your terminal | Setup command |
| --- | --- |
| Windows (PowerShell 7) | `./deploy.ps1 -ResourceGroup rg-az104-n03-youralias` |
| macOS/Linux | `./deploy.sh --resource-group rg-az104-n03-youralias` |

## Try it

1. In the portal, search for **Private DNS zones**. Create `lab.internal` in
   your lab group. Open **Virtual network links** and link it to
   `vnet-az104-private-dns`. Leave auto-registration off for this test.
2. Add an **A** record named `app` with the VM's **private** IP as its value.
   Use the IP printed by setup, not the public one.
3. Paste the setup's `ssh` connection command into your own terminal. When
   the VM prompt opens, run this one check **inside the VM**:

   ```sh
   resolvectl query app.lab.internal
   ```

## Check and clean up

The name should resolve to the private IP you put in the record. Your laptop
is not connected to the private DNS zone, so test from the VM. Type `exit`,
then use [guarded cleanup](../../../docs/getting-started.md#4-clean-up-when-you-finish).

<details>
<summary>Detailed instructions: connection help and optional auto-registration</summary>

KodeKloud AZ-104 follow-along lab `n03`.

**Scenario:** One Ubuntu VM and VNet; learners create and link the Private DNS zone.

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
rg='rg-az104-n03-youralias'
./deploy.sh --resource-group "$rg"
./verify.sh --resource-group "$rg"
```

### Windows — PowerShell 7

```powershell
$rg = 'rg-az104-n03-youralias'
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
`~/.ssh/az104-n03`; never upload the private key to a VM.

Shared `az ... --resource-group "$rg"` commands below work in both shells after
the variable setup above. Blocks explicitly labelled `sh` run inside the Linux
VM or in a Linux/macOS terminal; PowerShell-only blocks are labelled separately.
Generic verification confirms the prerequisite deployment, not completion of
the manual learning tasks.

## Private DNS demo

1. Connect using the SSH command printed by the script.
2. In the Azure portal, create a **Private DNS zone**, for example `lab.internal`.
3. Add a **Virtual network link** to `vnet-az104-private-dns`.
4. Add an **A record** named `app` pointing to `10.20.1.4`.
5. From inside the Ubuntu VM, run:

   ```sh
   resolvectl query app.lab.internal
   ```

   It should return `10.20.1.4`. Run the query inside the VM: your laptop is not
   using the VNet's private DNS resolution.

For an auto-registration demo, enable auto-registration on the VNet link and query
`vm-az104-dns.lab.internal` instead. No DNS server change or VM restart is needed.
Redeploying uses incremental mode and does not delete the zone you created manually.

## Cleanup

VMs, disks and public IPs incur charges. Delete the lab when finished:

Use the guarded cleanup commands at the end of this guide.

This also deletes any zone you created in that resource group. The local SSH key remains.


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
