# Public and internal Load Balancer

**N07.** Give users one address for three web servers, then see how the
Load Balancer chooses a backend. Four VMs, disks, public IPs and the Load
Balancer you create can all incur charges.

## Set up

Follow [setup and preview](../../../docs/getting-started.md#3-run-a-lab).
From the repository folder, enter `cd labs/04-networking/load-balancer`.
Replace `youralias` and use the line for your terminal.

| Your terminal | Setup command |
| --- | --- |
| Windows (PowerShell 7) | `./deploy.ps1 -ResourceGroup rg-az104-n07-youralias -AllowPaid` |
| macOS/Linux | `./deploy.sh --resource-group rg-az104-n07-youralias --allow-paid` |

## Try it

1. In the portal, create a **Standard**, **Public**, **Regional** Load
   Balancer in your lab group and the VMs' region. Add frontend
   `frontend-public` with a new Standard static IPv4 public IP. Choose
   zone redundancy when using the lab's default zonal backends.
2. Add a **NIC-based** backend pool `pool-web` in `vnet-az104-lb`.
   Select `ipconfig1` on each `nic-web-01`, `nic-web-02` and `nic-web-03`.
   Do not add the client VM. Add an **HTTP** health probe on port **80**
   with path `/healthz`.
3. Add a load-balancing rule for that frontend, pool and probe. Use
   **TCP 80 → 80**, **Session persistence: None**, **Floating IP: Disabled**,
   and **Outbound source NAT: Use outbound rules**.
4. Wait for healthy backends, then open the frontend public IP over HTTP.
   Add `/watch` to the URL to watch requests reach the servers.
   Change **Session persistence** to **Client IP**, compare, then restore **None**.

## Check and clean up

The frontend should serve the colored web pages. Client IP persistence
keeps new requests from that client on the same healthy server; **None**
does not promise round-robin. The internal Load Balancer, probe-failure and
outbound examples are under **Detailed instructions**. Use
[guarded cleanup](../../../docs/getting-started.md#4-clean-up-when-you-finish).

<details>
<summary>Detailed instructions: exact settings, health checks, session persistence and optional exercises</summary>

KodeKloud AZ-104 follow-along lab `n07`.

**Scenario:** Three private coloured web VMs and one public client; learners create the Load Balancer.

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
rg='rg-az104-n07-youralias'
./deploy.sh --resource-group "$rg" --allow-paid
./verify.sh --resource-group "$rg"
```

### Windows — PowerShell 7

```powershell
$rg = 'rg-az104-n07-youralias'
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
`~/.ssh/az104-n07`; never upload the private key to a VM.

Shared `az ... --resource-group "$rg"` commands below work in both shells after
the variable setup above. Blocks explicitly labelled `sh` run inside the Linux
VM or in a Linux/macOS terminal; PowerShell-only blocks are labelled separately.
Generic verification confirms the prerequisite deployment, not completion of
the manual learning tasks.

## Demo 1: create a public Standard Load Balancer

In the portal create a Load Balancer in the same region and resource group:

| Setting | Value |
| --- | --- |
| Name | `lb-az104-demo` |
| SKU / type / tier | Standard / Public / Regional |
| Frontend | `frontend-public`, new Standard static IPv4 public IP |
| Frontend availability | Zone-redundant when using the three zonal backends |
| Backend pool | `pool-web`, VNet `vnet-az104-lb` |
| Backend pool configuration | **NIC**, not IP-address based |
| Members | `nic-web-01`, `nic-web-02`, `nic-web-03`, each `ipconfig1` |
| Health probe | `probe-http`, HTTP, port `80`, path `/healthz` |
| Load-balancing rule | `rule-http`, TCP, frontend `80` -> backend `80` |
| Session persistence | None |
| Floating IP | Disabled |
| Outbound source NAT | **Use outbound rules**; keep implicit outbound SNAT disabled |

NIC-based pool membership matters for the outbound-rules demonstration. Explicitly
keep `disableOutboundSnat=true` on `rule-http` so the inbound rule does not give the
backends outbound connectivity before that part of the demo.

Wait for the probe status to become healthy. On your computer, open:

```text
http://<LB_PUBLIC_IP>/
http://<LB_PUBLIC_IP>/watch
```

The backend page shows course branding, server identity, colour, private IP, zone,
region and connection details. `/watch` tallies which backend answers each new
request and shows failures and recovery. `/api/whoami` returns the same facts as JSON.

**It is a flow hash, not round-robin.** Repeated answers from one backend, uneven
short runs or alternation from one client are normal. The website closes each
connection and disables caching, giving new requests a new flow to hash.
Azure Load Balancer is Layer 4; it does not add an `X-Forwarded-For` HTTP header.

## Demo 2: health probes and recovery

Leave `/watch` running. On your computer:

```sh
az vm run-command invoke --resource-group "$rg" --name web-02 --command-id RunShellScript --scripts "systemctl stop az104-lb-web" --output none
```

After probe convergence, new connections should use healthy backends. Restore it:

```sh
az vm run-command invoke --resource-group "$rg" --name web-02 --command-id RunShellScript --scripts "systemctl start az104-lb-web" --output none
```

The backend should begin answering again once probes succeed. Run Command uses
the VM agent; it needs neither a backend public IP nor an SSH key on the client.

## Demo 3: session persistence

Change `rule-http` from **None** to **Client IP**, then reset `/watch` and compare
new connections. The same client should remain on one healthy backend. Restore
**None** afterward. Existing flows and hash distribution can affect short tests;
use the live counters rather than expecting strict visual rotation.

## Demo 4: outbound rules

Open **Server tools** on a backend page and test its outbound public IP. Initially
the test should report no outbound connection.

On `lb-az104-demo`, add an outbound rule using `frontend-public`, `pool-web`,
protocol **All**, and an explicit allocation such as **1,024 ports per backend**.
Ensure `rule-http` still has outbound SNAT disabled so the outbound rule controls
SNAT. Test again: the server should report the Load Balancer frontend public IP.

See [Microsoft's outbound rules documentation](https://learn.microsoft.com/azure/load-balancer/outbound-rules).

## Optional: inbound NAT, internal LB and Floating IP

- **Inbound NAT:** add an SSH NAT rule for the backend pool, frontend port range
  `50001-50003`, backend port `22`. Inspect the mapping for the chosen VM, then from
  your computer use
  `ssh -i ~/.ssh/az104-n07 -p <ASSIGNED_PORT> kodekloud@<LB_PUBLIC_IP>`.
  The backend NSG still permits public SSH only from your allowed IP.
- **Internal Load Balancer:** create a separate Standard internal LB with private
  frontend `10.70.2.10` in `snet-web`, the same three backend NICs, and an HTTP
  probe/rule. From the client VM run `curl http://10.70.2.10/api/whoami`.
- **Floating IP:** the `az104-lb-floating-ip` helper is installed on every backend.
  Add the frontend IP to each backend's loopback interface before enabling Floating
  IP on its rule. For example, use Run Command with
  `az104-lb-floating-ip add <LB_PUBLIC_IP>` on each web VM.
  The page's **Destination IP** then shows the frontend IP. Remove the loopback
  address using `az104-lb-floating-ip remove <LB_PUBLIC_IP>` when reverting.

## Validation, troubleshooting and cleanup

Local webpage checks, from this folder:

```sh
python3 -B -m unittest discover -s infra -p 'test_app.py' -v
```

- SKU/zone/capacity errors: use an available `-VmSize`, `-Location` or `-NoZones`.
- Failed backend readiness: inspect `cloud-init status --long` and
  `journalctl -u az104-lb-web --no-pager` on that backend through Run Command.
- Public frontend does not respond: check pool membership, probe status, frontend
  and backend ports, and the HTTP/probe NSG rules.
- Outbound works too early: check for implicit SNAT on `rule-http` or an IP-based
  backend pool; this lab expects NIC-based membership and an explicit outbound rule.
- If your public IP changes, update the SSH rules on both NSGs.
- Changing `app.py` or cloud-init on an existing VM changes immutable `customData`.
  Delete this lab group and deploy again to rebuild the embedded webpages.
- Do not redeploy during the portal demo: template-owned NIC/subnet configuration
  may reset Load Balancer associations added manually. Restore the stopped service
  explicitly, or delete/redeploy for a clean starting state.

Four VMs, disks and a public IP incur charges after deployment. The Load Balancer
and public IPs you create during the demo also incur charges. Delete only this lab:

Use the guarded cleanup commands at the end of this guide.

Your local SSH key and the other course labs remain untouched.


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
