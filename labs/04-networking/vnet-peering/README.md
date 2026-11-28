# Connect two virtual networks with peering

KodeKloud AZ-104 follow-along lab `n04`.

**Scenario:** Two Ubuntu VMs in separate nonoverlapping VNets; no peering initially.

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
rg='rg-az104-n04-youralias'
./deploy.sh --resource-group "$rg"
./verify.sh --resource-group "$rg"
```

### Windows — PowerShell 7

```powershell
$rg = 'rg-az104-n04-youralias'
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
`~/.ssh/az104-n04`; never upload the private key to a VM.

Shared `az ... --resource-group "$rg"` commands below work in both shells after
the variable setup above. Blocks explicitly labelled `sh` run inside the Linux
VM or in a Linux/macOS terminal; PowerShell-only blocks are labelled separately.
Generic verification confirms the prerequisite deployment, not completion of
the manual learning tasks.

## Demonstrate peering

### 1. Before peering

SSH to **VM 1**, then try VM 2's **private** IP:

```sh
ping -c 4 -W 2 10.40.1.4
```

It should fail: the VNets are isolated. Both public SSH connections still work.
Do not ping the public IP; the demo is about private connectivity.

### 2. Create peering manually

In the portal, open `vnet-az104-peer-1` > **Peerings** > **+ Add**. Select
`vnet-az104-peer-2`, create a peering in both directions, and enable virtual
network access on both sides. No gateway transit or forwarded traffic is needed.
Verify both peering states are **Connected**.

Alternatively, run these two commands on your computer:

```powershell
az network vnet peering create --resource-group "$rg" --vnet-name vnet-az104-peer-1 --name peer-1-to-2 --remote-vnet vnet-az104-peer-2 --allow-vnet-access --output none
az network vnet peering create --resource-group "$rg" --vnet-name vnet-az104-peer-2 --name peer-2-to-1 --remote-vnet vnet-az104-peer-1 --allow-vnet-access --output none
```

### 3. After peering

From **VM 1**:

```sh
ping -c 4 -W 2 10.40.1.4
```

From **VM 2**:

```sh
ping -c 4 -W 2 10.30.1.4
```

Both should now succeed. Peering uses private IPs; public IPs are only for your
SSH access. Cross-VNet DNS resolution is a separate configuration.

To repeat the before-peering demo, delete both peerings manually or delete the lab
resource group and redeploy. The deployment script does not reset manual peering.

## Troubleshooting and cleanup

- Capacity or quota errors: choose another `-VmSize` or region.
- An existing lab resource group must be reused in its original region.
- Ping still fails after peering: check both peering states, virtual network access,
  and that you are pinging the other VM's private IP from inside the VM.
- SSH works only from your allowed public IP and uses the dedicated local private key.

VMs, disks and public IPs incur charges. Delete this lab when finished:

Use the guarded cleanup commands at the end of this guide.

This leaves the Private DNS lab and your local SSH keys untouched.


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
