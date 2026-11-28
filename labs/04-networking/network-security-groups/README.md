# Network Security Group rules and priority

**N01 · First networking lab.** Make a web page go from blocked to reachable
and back. An NSG is a set of allow and deny rules for network traffic. Setup
starts one billable VM, disk and public IP; you add the rules yourself.

## Set up

Follow [setup and preview](../../../docs/getting-started.md#3-run-a-lab).
From the repository folder, enter `cd labs/04-networking/network-security-groups`.
Replace `youralias` and use the line for your terminal.

| Your terminal | Setup command |
| --- | --- |
| Windows (PowerShell 7) | `./deploy.ps1 -ResourceGroup rg-az104-n01-youralias` |
| macOS/Linux | `./deploy.sh --resource-group rg-az104-n01-youralias` |

## Try it

1. Open the website URL printed by setup. It should not load yet. The running
   VM has a Standard public IP, but no rule allows inbound web traffic.
2. In the portal, search for **Network security groups**. Create
   `nsg-az104-demo` in the same group and region as the VM. In that NSG,
   open **Network interfaces > Associate** and choose the VM's NIC.
3. Under **Inbound security rules**, add `Allow-HTTP`: source **Internet**
   (service tag), any source port, destination **Any**, **TCP** destination
   port **80**, **Allow**, priority **200**. Open the website again.
4. Add `Deny-HTTP` with the same traffic settings, **Deny** and priority
   **100**. Test a new connection. If the browser reuses a page or
   connection, use the short `curl` check under **Detailed instructions**.

## Check and clean up

The page should load with **Allow-HTTP** and stop loading after **Deny-HTTP**
is added. Priority 100 is checked before 200: the lower number wins when
both rules match. Use
[guarded cleanup](../../../docs/getting-started.md#4-clean-up-when-you-finish).

<details>
<summary>Detailed instructions: CLI alternative, effective rules and troubleshooting</summary>

KodeKloud AZ-104 follow-along lab `n01`.

**Scenario:** One Ubuntu nginx VM, initially without an NSG.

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
rg='rg-az104-n01-youralias'
./deploy.sh --resource-group "$rg"
./verify.sh --resource-group "$rg"
```

### Windows — PowerShell 7

```powershell
$rg = 'rg-az104-n01-youralias'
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
`~/.ssh/az104-n01`; never upload the private key to a VM.

Shared `az ... --resource-group "$rg"` commands below work in both shells after
the variable setup above. Blocks explicitly labelled `sh` run inside the Linux
VM or in a Linux/macOS terminal; PowerShell-only blocks are labelled separately.
Generic verification confirms the prerequisite deployment, not completion of
the manual learning tasks.

## Demo

Commands work as-is in PowerShell, bash and zsh. Every step can also be done in the portal.

**Use `curl` to show that traffic is blocked.** NSG rule changes apply only to new connections, and a browser can keep an earlier connection open, so a page you already loaded may keep working after you add the deny rule. `curl -m 5 http://<public-ip>` (macOS) or `curl.exe -m 5 http://<public-ip>` (Windows) opens a new connection every time. A browser is fine for showing that the site loads.

**1. Show the starting point.** There is no NSG, yet the site is not reachable.

```
az network nsg list --resource-group "$rg" --output table
az network public-ip show --resource-group "$rg" --name pip-vm-az104-nsg --query ipAddress --output tsv
```

Open `http://<public-ip>` in a browser. It does not load and times out. nginx is running; the traffic never reaches it. A **Standard** public IP is secure by default: it accepts inbound traffic only when an NSG allows it. (Basic public IPs, which were open by default, were retired in September 2025.)

**2. Create the NSG.** Portal: **Network security groups** > **+ Create**, resource group `"$rg"`, name `nsg-az104-demo`, the same region as the VM, then **Review + create** > **Create**.

```
az network nsg create --resource-group "$rg" --name nsg-az104-demo
az network nsg rule list --resource-group "$rg" --nsg-name nsg-az104-demo --include-default --output table
```

Point out the default rules: inbound `AllowVnetInBound` (65000), `AllowAzureLoadBalancerInBound` (65001) and `DenyAllInBound` (65500). Nothing allows the Internet.

**3. Attach it to the VM's NIC.** An NSG attaches to a NIC or a subnet, not to the VM itself. Portal: **Network interfaces** > `nic-vm-az104-nsg` > **Network security group** (left menu), select `nsg-az104-demo` and save.

```
az network nic update --resource-group "$rg" --name nic-vm-az104-nsg --network-security-group nsg-az104-demo
```

Browse again: **still blocked**. Attaching only applies the default rules.

**4. Allow HTTP.** Portal: `nsg-az104-demo` > **Inbound security rules** > **+ Add**, then set **Source** = **Service Tag**, **Source service tag** = **Internet**, **Source port ranges** = `*`, **Destination** = **Any**, **Service** = **Custom**, **Destination port ranges** = `80`, **Protocol** = **TCP**, **Action** = **Allow**, **Priority** = `200`, **Name** = `Allow-HTTP`, and select **Add**.

```
az network nsg rule create --resource-group "$rg" --nsg-name nsg-az104-demo --name Allow-HTTP --priority 200 --direction Inbound --access Allow --protocol Tcp --source-address-prefixes Internet --source-port-ranges '*' --destination-address-prefixes '*' --destination-port-ranges 80
```

Browse again: the website loads and shows `vm-az104-nsg`.

**5. Show that priority decides.** Add a deny rule with a lower number, which is evaluated first. Custom priorities run from 100 to 4096.

```
az network nsg rule create --resource-group "$rg" --nsg-name nsg-az104-demo --name Deny-HTTP --priority 100 --direction Inbound --access Deny --protocol Tcp --source-address-prefixes Internet --source-port-ranges '*' --destination-address-prefixes '*' --destination-port-ranges 80
```

Test again with `curl`: blocked. (A browser tab you loaded earlier may still work, see the tip above.) Then remove the rule and the site returns:

```
az network nsg rule delete --resource-group "$rg" --nsg-name nsg-az104-demo --name Deny-HTTP
```

**6. Show what is really applied.** Portal: **Network interfaces** > `nic-vm-az104-nsg` > **Help** > **Effective security rules**. The page lists rules while the NIC is attached to a running VM and an NSG applies.

```
az network nic list-effective-nsg --resource-group "$rg" --name nic-vm-az104-nsg --query "value[].{association:association,rules:effectiveSecurityRules[].{name:name,priority:priority,access:access,direction:direction,port:destinationPortRange}}"
```

### Teaching points

- Rules are checked from the lowest priority number up; the first match wins, and the default rules come last.
- NSGs are stateful: replies to allowed traffic need no rule. Rule changes apply only to new connections, so an already open connection can survive a change. Test with a new connection.
- An NSG can be on the NIC, the subnet or both. Inbound traffic is checked by the subnet's NSG first and then by the NIC's NSG, so it has to pass both. Microsoft recommends using only one level, as this demo does.

## Repeat the demo

To return to the starting state, rerun the same platform-specific deployment
command from this guide with your chosen resource group. This intentionally
removes the manual NSG association while keeping the assigned public IP.
Completion time varies. Then delete the NSG you created, which is no longer in use:

```
az network nsg delete --resource-group "$rg" --name nsg-az104-demo
```

## Troubleshooting

Check the post-deployment configuration without any network rule. The first command shows the result, the second what the setup script printed and the third what it reported on the error stream (apt writes its retry messages there even when the setup succeeds). The last one asks the VM whether nginx is active:

```
az vm run-command show --resource-group "$rg" --vm-name vm-az104-nsg --name configure-web --instance-view --query "instanceView.{state:executionState,exitCode:exitCode}"
az vm run-command show --resource-group "$rg" --vm-name vm-az104-nsg --name configure-web --instance-view --query "instanceView.output" --output tsv
az vm run-command show --resource-group "$rg" --vm-name vm-az104-nsg --name configure-web --instance-view --query "instanceView.error" --output tsv
az vm run-command invoke --resource-group "$rg" --name vm-az104-nsg --command-id RunShellScript --scripts "systemctl is-active nginx"
```

- `SkuNotAvailable`, quota or capacity errors: run again with another `-VmSize` (for example `Standard_B2s`). To use another region, delete the lab first (see Cleanup) and run again with `-Location`.
- Errors that mention Bicep (`BCP...`): run `az upgrade` and `az bicep upgrade`, then try again.
- The setup reports "nginx could not be installed" or "the package index could not be refreshed": the Ubuntu package mirror was not healthy. The setup retries and falls back to older nginx builds; wait, then rerun the same deployment command with your resource group.
- "running scripts is disabled" on Windows: see the per-process execution-policy guidance in [troubleshooting](../../../docs/troubleshooting.md).
- The script says the folder path contains `&`, `^` or `%`: move the folder to a simple path such as `C:\labs\nsg`. The Azure CLI on Windows cannot receive such a path correctly.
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
