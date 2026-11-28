# Application Security Group membership

**N02.** Change which web servers are reachable without editing their rule.
An application security group (ASG) gives the rule a named set of servers
instead of a list of IP addresses. This lab runs three billable VMs.

## Set up

Follow [setup and preview](../../../docs/getting-started.md#3-run-a-lab).
From the repository folder, enter `cd labs/04-networking/application-security-groups`.
Replace `youralias` and use the line for your terminal.

| Your terminal | Setup command |
| --- | --- |
| Windows (PowerShell 7) | `./deploy.ps1 -ResourceGroup rg-az104-n02-youralias -AllowPaid` |
| macOS/Linux | `./deploy.sh --resource-group rg-az104-n02-youralias --allow-paid` |

## Try it

1. Try the three website URLs from setup. All should be blocked. In the
   portal, create `asg-az104-web` and `asg-az104-isolated` under
   **Application security groups**, in the VMs' resource group and region.
2. On each VM, open **Networking > Application security groups**. Put
   servers 01 and 02 in the web group and server 03 in the isolated group.
   The websites should still be blocked: membership alone is not a rule.
3. On `nsg-az104-asg`, add an **Inbound security rule**. Use **Internet**
   as the source service tag, any source port, and `asg-az104-web` as the
   destination ASG. Allow **TCP 80** at priority **100**. Only 01 and 02
   should now load from your browser.
4. Move 03 to the web group without changing the NSG rule. Test its URL again.

## Check and clean up

Server 03 should become reachable after joining the web group. Moving it back
blocks new public web connections again. Use the `curl` check below if the
browser reuses an open connection. This does not isolate the server from
other VMs inside the VNet. Use
[guarded cleanup](../../../docs/getting-started.md#4-clean-up-when-you-finish).

<details>
<summary>Detailed instructions: exact rule settings, CLI alternative and troubleshooting</summary>

KodeKloud AZ-104 follow-along lab `n02`.

**Scenario:** Three Ubuntu nginx VMs with a default-rule subnet NSG; learners create ASGs.

**Cost:** moderate; VMs, disks, public IPs, Storage and gateways are billed while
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
rg='rg-az104-n02-youralias'
./deploy.sh --resource-group "$rg" --allow-paid
./verify.sh --resource-group "$rg"
```

### Windows — PowerShell 7

```powershell
$rg = 'rg-az104-n02-youralias'
./deploy.ps1 -ResourceGroup $rg -AllowPaid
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
`~/.ssh/az104-n02`; never upload the private key to a VM.

Shared `az ... --resource-group "$rg"` commands below work in both shells after
the variable setup above. Blocks explicitly labelled `sh` run inside the Linux
VM or in a Linux/macOS terminal; PowerShell-only blocks are labelled separately.
Generic verification confirms the prerequisite deployment, not completion of
the manual learning tasks.

## Demo

Commands work as-is in PowerShell, bash and zsh. Every step can also be done in the portal. Open each public IP in its own browser tab to show that it loads; the pages show the server name.

**Use `curl` to show that a server is blocked.** NSG rule changes apply only to new connections, and a browser can keep an earlier connection open, so a page you already loaded may keep working after you move a server out of the group. `curl -m 5 http://<public-ip>` (macOS) or `curl.exe -m 5 http://<public-ip>` (Windows) opens a new connection every time.

**1. Show the starting point.** The NSG is on the subnet and has only default rules.

```
az network nsg rule list --resource-group "$rg" --nsg-name nsg-az104-asg --include-default --output table
az network public-ip list --resource-group "$rg" --query "[].{name:name,ip:ipAddress}" --output table
```

Portal: `nsg-az104-asg` > **Subnets** lists `snet-web`. Open all three sites: none loads. nginx runs on every VM, but no rule allows the Internet in, and a **Standard** public IP accepts nothing that an NSG does not allow.

**2. Create two application security groups.** Portal: **Application security groups** > **+ Create**, resource group `"$rg"`, a name, the same region as the VMs, then **Review + create** > **Create**.

```
az network asg create --resource-group "$rg" --name asg-az104-web
az network asg create --resource-group "$rg" --name asg-az104-isolated
```

An ASG is a named group of network interfaces that NSG rules can refer to. It does not filter traffic by itself and is not attached to the subnet.

**3. Put the VMs in the groups.** Servers 01 and 02 go to `asg-az104-web`, server 03 to `asg-az104-isolated`. Membership is set on the NIC's IP configuration. Portal: open the VM, select **Networking**, then on the **Application security groups** tab select **Configure the application security groups** (some Microsoft guides call it **Add application security groups**), choose the group and select **Save**.

```
az network nic ip-config update --resource-group "$rg" --nic-name nic-vm-az104-asg-01 --name ipconfig1 --application-security-groups asg-az104-web
az network nic ip-config update --resource-group "$rg" --nic-name nic-vm-az104-asg-02 --name ipconfig1 --application-security-groups asg-az104-web
az network nic ip-config update --resource-group "$rg" --nic-name nic-vm-az104-asg-03 --name ipconfig1 --application-security-groups asg-az104-isolated
az network nic show --resource-group "$rg" --name nic-vm-az104-asg-03 --query "ipConfigurations[0].applicationSecurityGroups[].id" --output tsv
```

Browse all three again: **still blocked**. Membership alone allows nothing.

**4. Add one rule that targets the group.** Portal: `nsg-az104-asg` > **Inbound security rules** > **+ Add**, then set **Source** = **Service Tag**, **Source service tag** = **Internet**, **Source port ranges** = `*`, **Destination** = **Application security group**, **Destination application security group** = `asg-az104-web`, **Service** = **Custom**, **Destination port ranges** = `80`, **Protocol** = **TCP**, **Action** = **Allow**, **Priority** = `100`, **Name** = `Allow-HTTP-To-Web-ASG`, and select **Add**.

```
az network nsg rule create --resource-group "$rg" --nsg-name nsg-az104-asg --name Allow-HTTP-To-Web-ASG --priority 100 --direction Inbound --access Allow --protocol Tcp --source-address-prefixes Internet --source-port-ranges '*' --destination-asgs asg-az104-web --destination-port-ranges 80
```

Servers 01 and 02 now load. Server 03 is still blocked: it is in a different group.

**5. Change membership, not the rule.** Move server 03 into the web group. The NSG is not touched. Portal: open the VM's **Application security groups** tab again, deselect `asg-az104-isolated`, select `asg-az104-web` and **Save**. The command below replaces the NIC's group list, so it does the same in one step.

```
az network nic ip-config update --resource-group "$rg" --nic-name nic-vm-az104-asg-03 --name ipconfig1 --application-security-groups asg-az104-web
```

All three sites load. Move it back and server 03 is blocked again (check with `curl`):

```
az network nic ip-config update --resource-group "$rg" --nic-name nic-vm-az104-asg-03 --name ipconfig1 --application-security-groups asg-az104-isolated
```

| Step | Server 01 | Server 02 | Server 03 |
| --- | --- | --- | --- |
| Start / ASG membership only | blocked | blocked | blocked |
| Rule for `asg-az104-web` | loads | loads | blocked |
| 03 moved into `asg-az104-web` | loads | loads | loads |
| 03 moved back to `asg-az104-isolated` | loads | loads | blocked |

### Teaching points

- ASGs let a rule say "Internet to the web servers on port 80" without listing IP addresses. A new server joins by being added to the group; the rule stays the same.
- Visitors use the public IP, but inbound traffic is checked by the NSG after Azure translates the public IP to the VM's private IP. That is why a rule can target an ASG, which groups network interfaces. The source here is the **Internet** service tag because the visitors come from the internet.
- All network interfaces in an ASG must be in the same virtual network. If a rule uses ASGs as both source and destination, the interfaces in both groups must be in the same virtual network too.
- `asg-az104-isolated` is only a name. This demo tests access from the internet; servers in the same virtual network can still reach each other because the default `AllowVnetInBound` rule allows it. Restricting that traffic takes more rules.
- The subnet NSG applies to every NIC in the subnet. Inbound traffic is checked by the subnet's NSG first and then by a NIC-level NSG if there is one. Rule changes apply only to new connections, so test with a new connection.

## Repeat the demo

To return to the starting state, rerun the same platform-specific deployment
command from this guide with your resource group and paid-lab acknowledgment.
It intentionally removes the manual rule and ASG memberships while keeping the
assigned public IPs. Completion time varies. Then delete the two ASGs you created:

```
az network asg delete --resource-group "$rg" --name asg-az104-web
az network asg delete --resource-group "$rg" --name asg-az104-isolated
```

## Troubleshooting

Check the post-deployment configuration without any network rule. The first command shows the result, the second what the setup script printed and the third what it reported on the error stream (apt writes its retry messages there even when the setup succeeds). Use another VM name to check another server. The last one asks the VM whether nginx is active:

```
az vm run-command show --resource-group "$rg" --vm-name vm-az104-asg-03 --name configure-web --instance-view --query "instanceView.{state:executionState,exitCode:exitCode}"
az vm run-command show --resource-group "$rg" --vm-name vm-az104-asg-03 --name configure-web --instance-view --query "instanceView.output" --output tsv
az vm run-command show --resource-group "$rg" --vm-name vm-az104-asg-03 --name configure-web --instance-view --query "instanceView.error" --output tsv
az vm run-command invoke --resource-group "$rg" --name vm-az104-asg-03 --command-id RunShellScript --scripts "systemctl is-active nginx"
```

- A selected server is blocked: check the NIC membership (step 3), that the rule's destination is the web ASG, and that `nsg-az104-asg` is still on the subnet.
- `SkuNotAvailable`, quota or capacity errors: run again with another `-VmSize` (for example `Standard_B2s`). Three `Standard_B1s` VMs need 3 vCPUs of quota and three `Standard_B2s` VMs need 6. To use another region, delete the lab first (see Cleanup) and run again with `-Location`.
- Errors that mention Bicep (`BCP...`): run `az upgrade` and `az bicep upgrade`, then try again.
- The setup reports "nginx could not be installed" or "the package index could not be refreshed": the Ubuntu package mirror was not healthy. The setup retries and falls back to older nginx builds; wait, then rerun the same deployment command with your resource group.
- "running scripts is disabled" on Windows: see the per-process execution-policy guidance in [troubleshooting](../../../docs/troubleshooting.md).
- The script says the folder path contains `&`, `^` or `%`: move the folder to a simple path such as `C:\labs\asg`. The Azure CLI on Windows cannot receive such a path correctly.
- `az` not found: install the [Azure CLI](https://learn.microsoft.com/cli/azure/install-azure-cli), then open a new terminal.

## Cleanup

Virtual machines and public IPs are billed until deleted. This removes everything the demo created:

Use the guarded cleanup commands at the end of this guide.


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
