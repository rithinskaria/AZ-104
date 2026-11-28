# Route client traffic through a Linux NVA

**N05.** Send a VM's outgoing web traffic through another VM. A user-defined
route tells Azure which resource should receive the traffic next. Setup
creates two billable VMs: VM 1 forwards traffic, VM 2 is the client.

## Set up

Follow [setup and preview](../../../docs/getting-started.md#3-run-a-lab).
From the repository folder, enter `cd labs/04-networking/user-defined-routes`.
Replace `youralias` and use the line for your terminal.

| Your terminal | Setup command |
| --- | --- |
| Windows (PowerShell 7) | `./deploy.ps1 -ResourceGroup rg-az104-n05-youralias` |
| macOS/Linux | `./deploy.sh --resource-group rg-az104-n05-youralias` |

## Try it

1. Connect to VM 2 using its printed SSH command. Run this **inside VM 2**
   before and after the change. It shows the public address the request
   left Azure from:

   ```sh
   curl -4 --fail --max-time 20 https://api4.ipify.org
   ```

   At first, expect VM 2's own public IP.
2. In the portal, create a **Route table** named `rt-az104-udr` in the
   same group and region as the VMs. Add these routes **before** linking it:

   | Destination | Next hop |
   | --- | --- |
   | Your own current public IPv4 address with `/32` | **Internet**, to keep SSH replies direct |
   | `0.0.0.0/0` (everything else not matched by a more specific route) | **Virtual appliance**, VM 1's private IP (`10.50.1.4` by default) |

3. In the route table's **Subnets**, associate only `snet-a-client` in
   `vnet-az104-udr`. Do not associate `snet-b-nva`. Open VM 2's NIC
   **Effective routes** and check the new default route. Then repeat step 1.

## Check and clean up

VM 2's request should now show **VM 1's public IP**. The private next hop
changed; the destination website didn't. The packet-capture exercise
below is optional. Exit SSH and use
[guarded cleanup](../../../docs/getting-started.md#4-clean-up-when-you-finish).

<details>
<summary>Detailed instructions: packet capture, route commands and troubleshooting</summary>

KodeKloud AZ-104 follow-along lab `n05`.

**Scenario:** Two Ubuntu VMs; VM1 has forwarding/NAT/tcpdump, while learners create the UDR.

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
rg='rg-az104-n05-youralias'
./deploy.sh --resource-group "$rg"
./verify.sh --resource-group "$rg"
```

### Windows — PowerShell 7

```powershell
$rg = 'rg-az104-n05-youralias'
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
`~/.ssh/az104-n05`; never upload the private key to a VM.

Shared `az ... --resource-group "$rg"` commands below work in both shells after
the variable setup above. Blocks explicitly labelled `sh` run inside the Linux
VM or in a Linux/macOS terminal; PowerShell-only blocks are labelled separately.
Generic verification confirms the prerequisite deployment, not completion of
the manual learning tasks.

## Why both Azure and Linux forwarding?

A UDR changes the **next hop**, not the packet's destination IP. The packet still
targets the website, not VM1. Azure NIC IP forwarding permits transit packets;
Linux `net.ipv4.ip_forward=1` makes the guest actually forward them.
Without guest forwarding, VM1 can capture arriving packets but the website cannot load.

Source NAT on VM1 ensures website replies return through VM1. The Linux rules and
sysctl configuration persist across reboots. This is a teaching NVA, not a production firewall.
See [Microsoft's routing tutorial](https://learn.microsoft.com/azure/virtual-network/tutorial-create-route-table).

## 1. Show the baseline from VM2

Run **inside VM2**:

```sh
curl -4 --fail --max-time 20 https://api4.ipify.org; echo
curl -4 --http1.1 --fail --max-time 20 -I https://example.com/
```

The first command returns **VM2's public IP**. The second shows a website response.
No UDR exists yet, so web traffic does not traverse VM1.

## 2. Start a capture on VM1

Run **inside VM1**, and leave it running:

```sh
sudo -A tcpdump -i any -nn -s 0 -U -Z kodekloud -w /tmp/udr-demo.pcap 'tcp port 80 or tcp port 443'
```

`-Z kodekloud` makes the capture readable by the SSH user. The Azure lab user has
passwordless sudo. Generate a request on VM2 before routing changes: VM1 should
not see VM2's web traffic yet.

## 3. Create and associate the UDR yourself

In the portal create `rt-az104-udr` in the same region and resource group.
Add these routes **before associating the route table**:

| Route | Address prefix | Next hop type | Next hop IP |
| --- | --- | --- | --- |
| `keep-ssh-direct` | **Your current public IPv4/32** | Internet | None |
| `internet-via-vm1` | `0.0.0.0/0` | Virtual appliance | `10.50.1.4` |

Associate the table with **`snet-a-client` only**.
**Do not associate it with `snet-b-nva`**, which would route VM1 back to itself.

The `/32` exception is important: without it, replies to your public SSH session
on VM2 follow VM1's NAT path and can break direct SSH. It is routing, not an NSG
exception; both VMs' SSH rules remain restricted to your IP.
If your public IP changes, update both the SSH rules and this route.

Equivalent commands on your computer, in **Bash**:

```bash
my_ip=$(curl --fail --silent --show-error https://api4.ipify.org)
location=$(az group show --name "$rg" --query location --output tsv)
az network route-table create --resource-group "$rg" --name rt-az104-udr --location "$location" --output none
az network route-table route create --resource-group "$rg" --route-table-name rt-az104-udr --name keep-ssh-direct --address-prefix "$my_ip/32" --next-hop-type Internet --output none
az network route-table route create --resource-group "$rg" --route-table-name rt-az104-udr --name internet-via-vm1 --address-prefix 0.0.0.0/0 --next-hop-type VirtualAppliance --next-hop-ip-address 10.50.1.4 --output none
az network vnet subnet update --resource-group "$rg" --vnet-name vnet-az104-udr --name snet-a-client --route-table rt-az104-udr --output none
```

Equivalent commands on your computer, in **PowerShell**:

```powershell
$myIp = ([string](Invoke-RestMethod https://api4.ipify.org)).Trim()
$location = az group show --name "$rg" --query location --output tsv
az network route-table create --resource-group "$rg" --name rt-az104-udr --location $location --output none
az network route-table route create --resource-group "$rg" --route-table-name rt-az104-udr --name keep-ssh-direct --address-prefix "$myIp/32" --next-hop-type Internet --output none
az network route-table route create --resource-group "$rg" --route-table-name rt-az104-udr --name internet-via-vm1 --address-prefix 0.0.0.0/0 --next-hop-type VirtualAppliance --next-hop-ip-address 10.50.1.4 --output none
az network vnet subnet update --resource-group "$rg" --vnet-name vnet-az104-udr --name snet-a-client --route-table rt-az104-udr --output none
```

Open VM2's NIC `nic-vm-az104-udr-2` > **Effective routes**. The default route should
now use virtual appliance `10.50.1.4`. `ip route` inside Linux does not display
Azure's effective UDRs; the guest still sends packets to the Azure gateway.

## 4. Generate routed traffic, then inspect the PCAP

Repeat **inside VM2**:

```sh
curl -4 --fail --max-time 20 https://api4.ipify.org; echo
curl -4 --http1.1 --fail --max-time 20 -I https://example.com/
curl -4 --http1.1 --max-time 20 -I http://example.com/
```

The IP check should now return **VM1's public IP**. HTTPS should still work.
The HTTP request is useful for showing a readable request; it may return a redirect.

Stop `tcpdump` on VM1 with **Ctrl+C**. Copy the file to your computer:

```sh
scp -i ~/.ssh/az104-n05 kodekloud@<VM1_PUBLIC_IP>:/tmp/udr-demo.pcap ./udr-demo.pcap
```

Open `udr-demo.pcap` in **Wireshark**:

| Display filter | What to show |
| --- | --- |
| `ip.addr == 10.50.2.4` | VM2's original requests arriving at VM1 and replies returning to VM2 |
| `tcp.dstport == 443 && (ip.src == 10.50.2.4 || ip.src == 10.50.1.4)` | Forwarding before and after VM1's source NAT |
| `tls.handshake.type == 1` | TLS Client Hello; expand TLS and inspect server name |
| `http.request` | Readable HTTP request and Host header for the non-TLS example |

Find matching packets with the same destination/sequence numbers: one arrives with
source `10.50.2.4`, another leaves with source `10.50.1.4`. Both use VM1's single NIC.
Azure translates VM1's private source to its public IP **outside the guest**, so
do not expect to see VM1's public IP as the source in this guest capture.
HTTPS page contents stay encrypted; the PCAP demonstrates the path and TCP/TLS exchange.

## Reset, troubleshooting and cleanup

- To restore the baseline, set the route table on `snet-a-client` to **None**.
- If SSH to VM2 breaks, remove that association in the portal, then fix the `/32` route.
- If routed requests fail, check the NIC's effective routes and, on VM1:
  `sysctl net.ipv4.ip_forward`, `sudo -A iptables -t nat -S`, and
  `systemctl status az104-nva-forwarding --no-pager`.
- Do not redeploy during the demo: restoring the template's subnet configuration
  can detach the manually associated route table.
- The capture alone proves packet arrival; successful website responses and the
  changed egress public IP demonstrate working forwarding and NAT.

VMs, disks and public IPs incur charges:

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
