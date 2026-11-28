# Compare Service and Private Endpoints

**N06 · Guided terminal practice.** Download the same private blob over
two different network paths. You'll configure each path in the portal and
use a short check from the VM to see which path it takes.

## Set up

The VM, storage and private endpoint can incur charges. Setup needs
role-assignment permission for the VM and your signed-in user. Follow
[setup and preview](../../../docs/getting-started.md#3-run-a-lab).
From the repository folder, enter `cd labs/04-networking/service-private-endpoints`.
Replace `youralias` and use the line for your terminal.

| Your terminal | Setup command |
| --- | --- |
| Windows (PowerShell 7) | `./deploy.ps1 -ResourceGroup rg-az104-n06-youralias` |
| macOS/Linux | `./deploy.sh --resource-group rg-az104-n06-youralias` |

## Try it

1. Connect to the VM using setup's SSH command. In **Detailed instructions**,
   use step 1 with your storage account name to test DNS and download the
   image. The test should initially return `403`. Keep the VM session open;
   never copy or print the bearer token.
2. In the portal, open `vnet-az104-endpoints > Subnets > snet-demo`. Enable
   the **Microsoft.Storage** service endpoint. In the storage account's
   **Networking**, keep public access limited to selected networks and add
   that subnet. Repeat the test from the VM: `200`, still a public DNS address.
3. In the same account, create a **Private endpoint** for **blob** in that
   VNet and subnet. Integrate with `privatelink.blob.core.windows.net`.
   Wait for **Approved**, then disable the account's public network access.
   Use the DNS flush and repeat check in detailed step 3.

## Check and clean up

The same storage hostname should resolve to a private IP from the VM, and
the download should still return `200`. The service endpoint used the
public service address; the private endpoint uses a private address in your
VNet. Exit SSH and use
[guarded cleanup](../../../docs/getting-started.md#4-clean-up-when-you-finish).

<details>
<summary>Detailed instructions: VM checks, private DNS and troubleshooting</summary>

KodeKloud AZ-104 follow-along lab `n06`.

**Scenario:** One managed-identity VM, private Blob container and one CC0 image; endpoints remain learner tasks.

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
rg='rg-az104-n06-youralias'
./deploy.sh --resource-group "$rg"
./verify.sh --resource-group "$rg"
```

### Windows — PowerShell 7

```powershell
$rg = 'rg-az104-n06-youralias'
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
`~/.ssh/az104-n06`; never upload the private key to a VM.

Shared `az ... --resource-group "$rg"` commands below work in both shells after
the variable setup above. Blocks explicitly labelled `sh` run inside the Linux
VM or in a Linux/macOS terminal; PowerShell-only blocks are labelled separately.
Generic verification confirms the prerequisite deployment, not completion of
the manual learning tasks.

## 1. Baseline: VM cannot access the Storage public endpoint

Run **inside the VM**, replacing the account-name placeholder first:

```sh
ACCOUNT='<STORAGE_ACCOUNT_NAME>'
BLOB_URL="https://$ACCOUNT.blob.core.windows.net/images/golden-retriever.jpg"
TOKEN=$(curl --fail --silent --show-error --noproxy '*' -H Metadata:true 'http://169.254.169.254/metadata/identity/oauth2/token?api-version=2018-02-01&resource=https%3A%2F%2Fstorage.azure.com%2F' | python3 -c 'import json,sys; print(json.load(sys.stdin)["access_token"])')
resolvectl query "$ACCOUNT.blob.core.windows.net"
curl --fail --silent --show-error --max-time 30 -H "Authorization: Bearer $TOKEN" -H 'x-ms-version: 2023-11-03' "$BLOB_URL" -o golden-retriever.jpg -w 'HTTP %{http_code}\n'
```

Expected: DNS resolves publicly, but the download returns **HTTP 403**.
The VM has data-read permission, but its network is not yet allowed.
Your computer's IP is allowed for uploading; the VM has a different egress public IP.
Do not print/share the bearer token. Refresh it by rerunning the `TOKEN=...` command
if it expires between demonstrations.

## 2. Service Endpoint demo

1. In `vnet-az104-endpoints` > **Subnets** > `snet-demo`, add the
   **Microsoft.Storage** service endpoint.
2. In the Storage account's **Networking**, keep the public endpoint enabled with
   selected networks, and add `vnet-az104-endpoints` / `snet-demo` as an allowed network.
3. Keep your public IPv4 rule if you want to continue uploading from your computer.
4. Repeat the DNS query and authenticated download from inside the VM.

Expected: **HTTP 200**, and the file downloads. DNS still resolves the Storage
account's **public endpoint**, not a private `10.60.1.x` address.
Storage traffic uses the Azure backbone and a subnet identity; no private endpoint
NIC or private DNS zone is created.

Useful proof: inspect the VM NIC's **Effective routes** for Storage service endpoint
routes with next hop **VirtualNetworkServiceEndpoint**.

## 3. Private Endpoint demo

1. Create a **Private Endpoint** for the same Storage account in
   `vnet-az104-endpoints` / `snet-demo`.
2. Select target subresource **blob**. Integrate with private DNS using
   `privatelink.blob.core.windows.net`, linked to this VNet.
3. Verify the private endpoint connection is **Approved**.
4. Disable **public network access** on the Storage account. A Service Endpoint
   uses the public service endpoint, so it cannot bypass this setting.
5. In the VM, flush cached DNS, then repeat the same query and download:

   ```sh
   sudo -A resolvectl flush-caches
   resolvectl query "$ACCOUNT.blob.core.windows.net"
   curl --fail --silent --show-error --max-time 30 -H "Authorization: Bearer $TOKEN" -H 'x-ms-version: 2023-11-03' "$BLOB_URL" -o golden-retriever.jpg -w 'HTTP %{http_code}\n'
   ```

Expected: the normal Storage hostname resolves through a `privatelink` CNAME to a
**private IP**, such as `10.60.1.x`, and the download still returns **HTTP 200**.
The connection uses a private endpoint NIC; the public endpoint is no longer needed.
Keep using the normal `ACCOUNT.blob.core.windows.net` URL, not a raw private IP.
Your laptop is outside this VNet and should no longer download through the public endpoint.
SSH to the VM remains available from your allowed public IP.

You may remove the Service Endpoint and its Storage VNet rule to make the separation
clear; Private Endpoint traffic does not require either.
Use the same image and container throughout both demos.

## Troubleshooting and reset

- **403 before endpoints:** expected. **403 after a Service Endpoint:** verify both
  the subnet endpoint and the Storage VNet rule, public network access, and RBAC.
- **403 AuthorizationPermissionMismatch:** check the managed identity's Blob Data Reader
  assignment and allow RBAC time to propagate. A network endpoint does not fix missing RBAC.
- **401 / expired token:** refresh `TOKEN`; do not enable anonymous access as a workaround.
- **Private Endpoint still resolves publicly:** check private DNS zone, VNet link,
  DNS zone group, and Azure-provided DNS on the VNet.
- Do not redeploy during the demo: the template restores initial subnet and Storage
  firewall settings. For a clean repeat, delete and redeploy this resource group.
- If your public IP changes, update both the SSH rule and Storage IPv4 rule.

## Image source

`golden-retriever.jpg` is a resized copy of Tanner Vines' photograph,
[Golden Retriever, Birmingham, United States](https://commons.wikimedia.org/wiki/File:Golden_Retriever,_Birmingham,_United_States_(Unsplash).jpg),
published under [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/).
Only this one image is uploaded; no website or additional sample blobs are created.

## Cleanup

VMs, disks, public IPs and Storage incur charges. Private Endpoints you add also incur charges.

Use the guarded cleanup commands at the end of this guide.

This leaves the UDR lab and local SSH key untouched.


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
