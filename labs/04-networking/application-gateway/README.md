# Application Gateway path routing

**N08 · Course extension.** Use one website address to serve three
applications. The gateway chooses a backend pool by the URL path, such as
`/green/`. The seven VMs and the gateway you create are billable.

## Set up

Follow [setup and preview](../../../docs/getting-started.md#3-run-a-lab).
From the repository folder, enter `cd labs/04-networking/application-gateway`.
Replace `youralias` and use the line for your terminal.

| Your terminal | Setup command |
| --- | --- |
| Windows (PowerShell 7) | `./deploy.ps1 -ResourceGroup rg-az104-n08-youralias -AllowPaid` |
| macOS/Linux | `./deploy.sh --resource-group rg-az104-n08-youralias --allow-paid` |

## Try it

1. In the portal, create a **Standard_v2 Application Gateway** in your lab
   group and the VMs' region. Use the empty `snet-appgw` subnet in
   `vnet-az104-appgw`, a public Standard static IPv4 frontend and a basic
   **HTTP port 80** listener.
2. From the setup outputs, use the two red private IPs for `pool-red`,
   the two green IPs for `pool-green` and the two blue IPs for `pool-blue`.
   Use backend **HTTP port 80** without host or path overrides. Attach an
   HTTP health probe (host `127.0.0.1`, port 80, path `/healthz`).
3. Add a path-based rule with `pool-red` as the default. Map `/red` and
   `/red/*` to red, `/green` and `/green/*` to green, and `/blue` and
   `/blue/*` to blue. Use priority **100** if free. The exact wizard values
   are also under **Detailed instructions**.
4. Wait for **Backend health** to show healthy servers. Open the frontend
   public IP over HTTP and try `/red/`, `/green/` and `/blue/`.

## Check and clean up

Each path should show its matching color and the original **Path as received**.
If only the bare path fails, check that both `/color` and `/color/*` are
configured. This lab uses HTTP only, not a production TLS design. Use
[guarded cleanup](../../../docs/getting-started.md#4-clean-up-when-you-finish).

<details>
<summary>Detailed instructions: gateway settings, probes, optional header rewrite and troubleshooting</summary>

KodeKloud AZ-104 follow-along lab `n08`.

**Scenario:** Six private web VMs in three pools, one public client and an empty gateway subnet.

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
rg='rg-az104-n08-youralias'
./deploy.sh --resource-group "$rg" --allow-paid
./verify.sh --resource-group "$rg"
```

### Windows — PowerShell 7

```powershell
$rg = 'rg-az104-n08-youralias'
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
`~/.ssh/az104-n08`; never upload the private key to a VM.

Shared `az ... --resource-group "$rg"` commands below work in both shells after
the variable setup above. Blocks explicitly labelled `sh` run inside the Linux
VM or in a Linux/macOS terminal; PowerShell-only blocks are labelled separately.
Generic verification confirms the prerequisite deployment, not completion of
the manual learning tasks.

## Demo 1: create Application Gateway and path-based routing

In the portal create Application Gateway in the same region and resource group:

| Setting | Value |
| --- | --- |
| Name / tier | `appgw-az104-demo` / Standard_v2 |
| VNet / gateway subnet | `vnet-az104-appgw` / `snet-appgw` |
| Frontend | Public; new Standard static IPv4 public IP |
| Backend pool `pool-red` | `10.80.1.4`, `10.80.1.5` |
| Backend pool `pool-green` | `10.80.1.6`, `10.80.1.7` |
| Backend pool `pool-blue` | `10.80.1.8`, `10.80.1.9` |
| Backend setting | `http-80`, HTTP, port 80; cookie affinity disabled |
| Backend hostname/path override | None; preserve the incoming host and path |
| HTTP listener | Basic listener, public frontend, port 80 |
| Custom health probe | HTTP, port 80, host `127.0.0.1`, path `/healthz`; attach to `http-80` |
| Routing rule | Path-based; default backend `pool-red` with `http-80` |

Add these path mappings to the same rule:

| Paths | Backend pool |
| --- | --- |
| `/red`, `/red/*` | `pool-red` |
| `/green`, `/green/*` | `pool-green` |
| `/blue`, `/blue/*` | `pool-blue` |

Use an unused routing-rule priority, such as `100`. Keep the gateway subnet
dedicated; no VMs belong there. If adding a gateway-subnet NSG later, account for
Application Gateway's required management and health traffic.

After provisioning, verify **Backend health** shows six healthy servers. Browse:

```text
http://<APPGW_PUBLIC_IP>/red/
http://<APPGW_PUBLIC_IP>/green/
http://<APPGW_PUBLIC_IP>/blue/
http://<APPGW_PUBLIC_IP>/red/watch
```

The page shows the pool, backend, zone, private IP, **Path as received** and HTTP
headers. The live view keeps its requests inside the selected pool.
If a green path is incorrectly routed to red servers, the branded **404 explains
that the routing rule selected the wrong pool**.

Unlike the previous Layer-4 Load Balancer lab, Application Gateway is a Layer-7
proxy. The TCP peer is a gateway address, and `X-Forwarded-For` identifies the
original client, unless hidden using `-HideClient`.

## Demo 2: health probes and recovery

Leave `/red/watch` open. On your computer:

```sh
az vm run-command invoke --resource-group "$rg" --name red-02 --command-id RunShellScript --scripts "systemctl stop az104-appgw-web" --output none
```

Watch **Backend health** and the live view converge on the remaining red backend.
Restore the service:

```sh
az vm run-command invoke --resource-group "$rg" --name red-02 --command-id RunShellScript --scripts "systemctl start az104-appgw-web" --output none
```

Other pools remain unaffected. Stopping both servers in a pool should cause its
requests to fail rather than being sent to a different colour pool.

## Demo 3: request-header rewrite

Create a rewrite set that adds request header **`X-Course: KodeKloud-AZ104`**.
Associate it with the routing rule/path rules being tested. Open **All request
headers** on a backend page, or inspect `/red/api/whoami`, to see the added header.
The app also shows the original path, so you can demonstrate path overrides or
rewrites separately without confusing them with pool selection.

## Validation, troubleshooting and cleanup

Local webpage checks, from this folder:

```sh
python3 -B -m unittest discover -s infra -p 'test_app.py' -v
```

- Backend unhealthy: check HTTP port 80, the `/healthz` probe and its backend
  setting association, backend IPs, and gateway-subnet access in the web NSG.
- Wrong colour / routing 404: check path patterns, rule priority and the selected
  backend pool; keep cookie affinity off for the initial live-view demonstration.
- Inspect `cloud-init status --long` and
  `journalctl -u az104-appgw-web --no-pager` on a failed backend through Run Command.
- Lost SSH after a public-IP change: update the IP rule on both NSGs.
- Changing the embedded app changes immutable VM `customData`. Delete this lab
  group and redeploy to rebuild the pages. Do not redeploy during the portal demo:
  restoring template-owned subnet configuration may conflict with your gateway.

Seven VMs, disks and a public IP incur charges when you deploy the prerequisites.
Application Gateway and its public IP incur additional charges when you create
them. Delete only this lab when finished:

Use the guarded cleanup commands at the end of this guide.

Local SSH and certificate files, and the previous course labs, remain untouched.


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
