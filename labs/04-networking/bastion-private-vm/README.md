# P06 — Administration without a workload public IP

Connect to a Linux VM from your browser without giving the VM a public IP.
Setup creates a private VM and **Bastion Developer**. The Developer tier is
free in supported regions; the VM and disk are not.

## Set up

Use the default region **East US 2** for this lab. Do not select **East US**
or upgrade to a paid Bastion tier if it is unavailable. Follow
[setup and preview](../../../docs/getting-started.md#3-run-a-lab).
From the repository folder, enter `cd labs/04-networking/bastion-private-vm`.
Replace `youralias` and use the line for your terminal.

| Your terminal | Setup command |
| --- | --- |
| Windows (PowerShell 7) | `./deploy.ps1 -ResourceGroup rg-az104-p06-youralias` |
| macOS/Linux | `./deploy.sh --resource-group rg-az104-p06-youralias` |

## Try it

1. Open the VM in your lab group in the portal. In **Networking**, confirm
   that its NIC has a private address and no public IP. Check that the
   Bastion resource's tier is **Developer**.
2. In the VM, open **Connect > Bastion**. Use the existing Bastion; do not
   click a prompt to deploy or upgrade it. Choose **SSH**, port **22**,
   username `kodekloud`, and **SSH private key from local file**.
   Select `~/.ssh/az104-p06` from your home folder, **not** the `.pub` file.
   Use this key only in the trusted Azure portal and never share its contents.
3. Select **Connect**. In the browser's Linux terminal type `whoami`.
   It should return `kodekloud`.

## Check and clean up

You have a Linux session even though the VM has no public SSH endpoint.
Disconnect and use
[guarded cleanup](../../../docs/getting-started.md#4-clean-up-when-you-finish).

<details>
<summary>Detailed instructions: region restrictions, network checks and connection troubleshooting</summary>

## Scenario and objective

Administer a course VM through the Azure portal while its NIC has **no public IP**.
Prove the resource boundary and successfully log in through **free Bastion
Developer**, without adding Internet SSH or upgrading Bastion. AZ-104 mapping:
secure VM access, Azure Bastion, NICs and NSGs. Allow 20–30 minutes.

Setup: isolated unpeered VNet, private Ubuntu 24.04 B1s, key-based SSH, no NAT,
no package downloads and **Developer** Bastion. The ARM resource uses
`sku.name: Developer` and `properties.virtualNetwork`, **not** paid-SKU
`ipConfigurations`, a public IP or an `AzureBastionSubnet`.

## Region gate — read before any deployment

**`eastus` is NOT in the published Developer region list.** This lab declares
**`defaultLocation: "eastus2"`** and **`validationLocation: "eastus2"`** in
`lab.json`; its template defaults there too. The shared engines and preview
runner use this lab default when no location is explicitly supplied. Other labs
still fall back to `eastus`. An explicit `--location` / `-Location` takes
precedence, but unsupported locations remain blocked by the template guard.

This lab intentionally supports a vetted **subset** of the documented regions:
`eastus2`, `westus`, `northeurope`, `westeurope`, `australiaeast`.
The template's allowed-values constraint and paired preflight helpers reject
other values as **BLOCKED**. Availability remains subject to your subscription,
quota/policy and current service support. A failed what-if/deployment or portal
connection is a blocker to investigate, **never permission to deploy Basic,
Standard, Premium or a paid fallback**.

Sources checked for this implementation:
[SKU comparison / regions](https://learn.microsoft.com/azure/bastion/bastion-sku-comparison#regional-availability),
[Developer deployment](https://learn.microsoft.com/azure/bastion/quickstart-host-portal#deploy-bastion),
[ARM schema](https://learn.microsoft.com/azure/templates/microsoft.network/2024-05-01/bastionhosts).
Do not infer Developer availability from the generic Bastion regional list.

## Costs, permissions and prerequisites

- **Bastion Developer has no hourly charge**; the B1s VM and OS disk still cost
  money. No paid Bastion resource, public IP, NAT Gateway or monitoring add-on is
  created. Delete the dedicated RG promptly. This is a dev/test exercise.
- Contributor on the learner RG, plus subscription `resourceGroups/write` if
  creating a group. Compute/Network providers must already be registered.
  Portal access needs Reader on VM, NIC and Bastion resources and the private
  key for the VM; Contributor used for setup covers the resource reads.
- Azure CLI + Bicep, keygen, and either Bash **3.2+ with jq** or PowerShell
  **7.3+**. A modern browser must reach the Azure portal/Bastion over HTTPS.
  Bash requires no PowerShell or GNU-only local utilities.
- **Developer supports one portal VM connection at a time in the same VNet**:
  no peered-VNet access, native-client SSH/tunneling or concurrent sessions.
  A VM reached privately is **not** a Premium **private-only Bastion deployment**.
  The Developer browser service remains a public Azure service even though this
  lab creates no customer public-IP resource.

## Network boundary

The workload NSG permits TCP 22 only from the **VirtualNetwork** service tag,
then denies other inbound traffic. Developer has no customer Bastion subnet to
use as a source CIDR and no documented dedicated Developer-only NSG service tag.
`VirtualNetwork` is a broader trust boundary than “Bastion exclusively”: keep
this lab single-purpose and **unpeered**, and do not place untrusted workloads
in it. The Developer resource's **browser-source ACL** is separately restricted
to the learner's current public `/32`; that ACL is **not** the VM SSH source.
Do not substitute the laptop's public IP as the VM-side source.

There is no public IP on the VM, no Internet route into its private address, and
no Internet SSH rule. Default outbound access is disabled; Internet egress is
denied. Azure platform metadata/agent functions are not package-download egress.
See [Bastion NSG guidance](https://learn.microsoft.com/azure/bastion/bastion-nsg)
for the distinct dedicated-SKU subnet design—do not copy that subnet recipe
into the Developer resource.

## Preflight, preview and deploy — choose ONE shell

Run from this lab directory after `az login` and selecting your subscription.
Choose a **new learner-owned dedicated RG**. Preflight reads provider registration
only; it does not register providers or certify subscription-specific SKU access.

**Bash (macOS or Linux)**

```bash
read -r -p 'Dedicated learner resource group (required): ' RG
: "${RG:?A dedicated resource group is required}"
LOCATION=$(jq -er '.defaultLocation' ./lab.json)
IP=$(curl --fail --silent --show-error https://api4.ipify.org)
bash ./samples/preflight.sh "$LOCATION"
bash ./deploy.sh --resource-group "$RG" --allowed-ssh-ip "$IP" --what-if
# Later, only when authorized to incur VM/disk costs:
bash ./deploy.sh --resource-group "$RG" --allowed-ssh-ip "$IP"
```

**PowerShell**

```powershell
$RG = Read-Host 'Dedicated learner resource group (required)'
if ([string]::IsNullOrWhiteSpace($RG)) { throw 'A dedicated resource group is required' }
$Location = (Get-Content ./lab.json -Raw | ConvertFrom-Json).defaultLocation
$IP = ([string](Invoke-RestMethod https://api4.ipify.org)).Trim()
./samples/preflight.ps1 -Location $Location
./deploy.ps1 -ResourceGroup $RG -AllowedSshIp $IP -WhatIf
# Later, only when authorized to incur VM/disk costs:
./deploy.ps1 -ResourceGroup $RG -AllowedSshIp $IP
```

The common option is called `AllowedSshIp` for all labs; **here it configures
only the Developer browser-source ACL** via the `allowedSourceIp` parameter.
What-if never creates an RG, establishes a session or runs hooks. Preview the
same inputs you intend to use; there is no `--allow-paid` switch needed for
Developer, and passing one cannot change the template's fixed SKU.
The deployment examples intentionally omit location to exercise the metadata's
`eastus2` default. To choose another allowed region, use the same explicit
location in preflight, preview and deployment; never force `eastus`.

## Task 1 — Inspect the private boundary (both shells)

**Bash**

```bash
SUB=$(jq -er '.subscriptionId' ./.lab-state.json)
RG=$(jq -er '.resourceGroup' ./.lab-state.json)
VM=$(jq -er '.outputs.vmName.value' ./.lab-state.json)
NIC_ID=$(jq -er '.outputs.nicId.value' ./.lab-state.json)
BASTION=$(jq -er '.outputs.bastionName.value' ./.lab-state.json)
KEY="$HOME/.ssh/az104-p06"
azlab() { az "$@" --subscription "$SUB" --only-show-errors; }
```

**PowerShell**

```powershell
$s = Get-Content ./.lab-state.json -Raw | ConvertFrom-Json
$SUB = $s.subscriptionId; $RG = $s.resourceGroup; $VM = $s.outputs.vmName.value
$NIC_ID = $s.outputs.nicId.value; $BASTION = $s.outputs.bastionName.value
$KEY = Join-Path $HOME '.ssh/az104-p06'
function azlab { & az @args --subscription $SUB --only-show-errors; if ($LASTEXITCODE -ne 0) { throw 'Azure CLI failed' } }
```

These commands are identical in **Bash and PowerShell**:

```text
azlab network nic show --ids "$NIC_ID" --query "ipConfigurations[].{private:privateIpAddress,public:publicIpAddress.id}" -o json
azlab network public-ip list -g "$RG" --query "length(@)" -o tsv
azlab network bastion show -g "$RG" -n "$BASTION" --query "{sku:sku.name,vnet:virtualNetwork.id,acl:networkAcls.ipRules}" -o json
```

Expected: private NIC address, `public: null`, **0** public IP resources,
`Developer` and a single browser-source `/32`. Any paid SKU or unexpected public
IP is a failed baseline—not a successful workaround.

## Task 2 — Portal private-key login (shell-neutral)

1. In the **same subscription and RG**, open the VM → **Connect → Bastion**.
   The existing resource must show **Developer**. Do **not** click a “Deploy
   Bastion” default/Standard offer or upgrade. Stop if only a paid option appears.
2. Select **SSH**, port **22**, username **`kodekloud`**, authentication
   **SSH private key from local file** (or the portal's equivalent private-key
   upload/paste option). Choose `$KEY`, **not** `$KEY.pub`.
   The matching public key was placed on the VM by Bicep.
3. This is a secret private key: use only the trusted Azure portal, never put
   its content in course files, screenshots, Git, chat, logs or template outputs.
   No password or publishing credential is needed.
4. Connect and run the following **inside the browser's Linux terminal**, no
   packages or outbound Internet needed:

   ```sh
   whoami
   hostname
   ip -brief -4 address
   ```

Expected: `kodekloud`, the lab VM hostname and a private `10.66.0.x` address.
Record the visible VM/session identity without copying credentials. Disconnect
the session when done; Developer allows only one at a time.

**Expected denial/absence:** there is no public SSH target to print or connect
to from a laptop. A private VM address is not publicly routable. This guide
intentionally supplies **no public SSH command** and does not suggest unsupported
`az network bastion ssh`/tunnel features for Developer.

## Verify, reset, troubleshoot and clean up

**Bash**

```bash
bash ./verify.sh --resource-group "$RG"
```

**PowerShell**

```powershell
./verify.ps1 -ResourceGroup $RG
```

The paired hook reads SKU/VNet/ACL, NICs/public IPs and workload NSG rules.
It explicitly leaves interactive portal-login proof **manual/PENDING**.
Infrastructure success is not a tested guest session.

- Unsupported region: **BLOCKED**. Use an allowed documented Developer region;
  start with `eastus2`. Registration, subscription restrictions or regional SKU
  capacity errors need administrator/service investigation. Never silently pay.
- ACL failure after ISP/VPN change: obtain the new caller IPv4 and update the
  Developer `/32` ACL; never widen SSH or use `0.0.0.0/0`.
- Session failure: close other Developer sessions, check VM power state/SSH key
  and username, NSG rule and same-VNet placement. Do not add a PIP/NAT.
- If service behavior no longer matches the documented lab path, report
  **BLOCKED/runtime unverified**; do not guess a source CIDR or substitute a
  premium/private-only SKU. A clean reset is delete/recreate the dedicated RG.

**Bash**

```bash
bash ./cleanup.sh --resource-group "$RG" --what-if
bash ./cleanup.sh --resource-group "$RG" --yes
```

**PowerShell**

```powershell
./cleanup.ps1 -ResourceGroup $RG -WhatIf
./cleanup.ps1 -ResourceGroup $RG -Yes
```

Ownership tags and explicit confirmation protect other groups. Deallocation is
not deletion of disks. Runtime state and keys must not be committed.

**Validation limit:** Bicep/shell/local-fixture checks and any Azure what-if are
not a live deployment or session test. No live VM/Bastion was created or portal
connection tested during authoring. Runtime connectivity remains unverified.

</details>
