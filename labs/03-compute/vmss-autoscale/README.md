# P05 — A website grows from one instance to two

**Guided terminal practice for autoscale.** Start by scaling a website
manually, then let Azure add capacity automatically. The scale set's VMs,
disks, public IP and Load Balancer are billable.

## Set up

Follow [setup and preview](../../../docs/getting-started.md#3-run-a-lab).
From the repository folder, enter `cd labs/03-compute/vmss-autoscale`.
Replace `youralias` and use the line for your terminal.

| Your terminal | Setup command |
| --- | --- |
| Windows (PowerShell 7) | `./deploy.ps1 -ResourceGroup rg-az104-p05-youralias -AllowPaid` |
| macOS/Linux | `./deploy.sh --resource-group rg-az104-p05-youralias --allow-paid` |

## Try it

1. Open the website URL printed by setup. It shows the name of the VM that
   answered. In the portal, open your **Virtual machine scale set >
   Instances** and confirm there is one instance.
2. On the scale set's **Scaling** page, use manual scale to set the
   count to **2**. Wait for two healthy instances, then use the site or the
   verifier in the detailed instructions to look for two different names.
   The names won't necessarily alternate with every refresh.
3. Set the manual count back to **1**. To try automatic scaling, open
   **Detailed instructions**. Use **Runtime variable setup**, then **Task
   2** to enable the prepared CPU rule and start the time-limited load.
   Keep the range at **1–2** and leave public SSH closed.

## Check and clean up

Two healthy instances prove manual scale-out. For autoscale, also look for
the **automatic scale-out** event in the setting's **Run history**; two
instances alone don't prove that Azure changed the count. Allow time for
metrics and cooldown before looking for scale-in. Use
[guarded cleanup](../../../docs/getting-started.md#4-clean-up-when-you-finish).

<details>
<summary>Detailed instructions: test the backends, generate bounded load and prove autoscale</summary>

## Scenario and objective

A public course home page has one server. Establish a manual two-instance
baseline behind a health-probed load balancer, return to one, then let CPU
autoscale make the same bounded change. AZ-104 mapping: VM Scale Sets, scaling,
Standard Load Balancer rules/probes and outbound connectivity. Allow 40–60 minutes
including metric windows and scale-in cooldown.

Setup: Ubuntu 24.04 **Uniform VMSS**, one B1s, no overprovisioning, manual upgrade
policy, Standard public LB/IP, HTTP `/healthz` probe, explicit outbound rule, and
**disabled** CPU autoscale with minimum **1**, maximum **2**, default **1**.
Cloud-init runs a Python **standard-library-only** web service; no apt/pip or
internet package install. Each response identifies its actual guest hostname.

## Costs, permissions and prerequisites

- **Paid acknowledgment required**: one or two VMs, their OS disks, Standard LB,
  public IPv4 and network transfer are metered. Autoscale is bounded, not free.
  Leave it running only for the exercise and delete the dedicated group.
- Contributor on a dedicated RG plus subscription `resourceGroups/write` if
  creating a group; registered Compute, Network and Insights providers; quota for
  **two** chosen VMs. Run Command requires VMSS run-command permission (included
  in Contributor). No role assignments are created.
- Azure CLI + Bicep; Bash **3.2+**, jq and curl, **or** PowerShell **7.3+**.
  OpenSSH keygen creates the lab key, but there is **no public management
  endpoint**, per-instance public IP or LB SSH NAT rule. Bash never requires pwsh.
- The short-lived demo deliberately permits **public HTTP port 80**, non-secret
  data only. NSG permits HTTP and AzureLoadBalancer probes, denies other inbound
  traffic including SSH, and permits HTTPS egress. Standard LB's explicit
  outbound rule is the egress method; subnet default outbound access is disabled.
  This is not a production availability/TLS architecture.

## Preview and deploy — choose ONE shell

From this lab directory, sign in with `az login` and select your subscription.
Choose a **new learner-owned dedicated RG**, not another lab's group.

**Bash (macOS or Linux)**

```bash
read -r -p 'Dedicated learner resource group (required): ' RG
: "${RG:?A dedicated resource group is required}"
LOCATION=eastus
bash ./deploy.sh --resource-group "$RG" --location "$LOCATION" --allow-paid --what-if
# Later, only when authorized to incur these costs:
bash ./deploy.sh --resource-group "$RG" --location "$LOCATION" --allow-paid
```

**PowerShell**

```powershell
$RG = Read-Host 'Dedicated learner resource group (required)'
if ([string]::IsNullOrWhiteSpace($RG)) { throw 'A dedicated resource group is required' }
$Location = 'eastus'
./deploy.ps1 -ResourceGroup $RG -Location $Location -AllowPaid -WhatIf
# Later, only when authorized to incur these costs:
./deploy.ps1 -ResourceGroup $RG -Location $Location -AllowPaid
```

What-if does not create the RG, execute cloud-init/hooks, scale a VMSS or start a
workload. Actual setup starts only the web service. Allow 2–5 minutes after VM
provisioning for cloud-init/probe convergence.

Inputs beyond the common parameters: `instanceCount` (1–2, default 1),
`enableAutoscale` (default false) and explicit `vmSize`. The optional
`samples/autoscale-enabled.parameters.json` is an alternative initial deployment
configuration, **not** needed for this manual-first exercise. Never pass it until
you understand the rules. No SKU fallback or size upgrade is automatic.

## Runtime variable setup

**Bash**

```bash
SUB=$(jq -er '.subscriptionId' ./.lab-state.json)
RG=$(jq -er '.resourceGroup' ./.lab-state.json)
VMSS=$(jq -er '.outputs.vmssName.value' ./.lab-state.json)
VMSS_ID=$(jq -er '.outputs.vmssId.value' ./.lab-state.json)
AUTO=$(jq -er '.outputs.autoscaleName.value' ./.lab-state.json)
URL=$(jq -er '.outputs.webUrl.value' ./.lab-state.json)
azlab() { az "$@" --subscription "$SUB" --only-show-errors; }
```

**PowerShell**

```powershell
$s = Get-Content ./.lab-state.json -Raw | ConvertFrom-Json
$SUB = $s.subscriptionId; $RG = $s.resourceGroup
$VMSS = $s.outputs.vmssName.value; $VMSS_ID = $s.outputs.vmssId.value
$AUTO = $s.outputs.autoscaleName.value; $URL = $s.outputs.webUrl.value
function azlab { & az @args --subscription $SUB --only-show-errors; if ($LASTEXITCODE -ne 0) { throw 'Azure CLI failed' } }
```

The `azlab` commands in the following neutral blocks are **identical in Bash and
PowerShell** after this setup. No PowerShell is invoked by Bash.

## Task 1 — One instance, then manual scale to two

Check disabled autoscale and a single healthy/provisioned instance:

```text
azlab monitor autoscale show -g "$RG" -n "$AUTO" --query "{enabled:enabled,bounds:profiles[0].capacity}" -o json
azlab vmss list-instances -g "$RG" -n "$VMSS" --query "[].{id:instanceId,host:osProfile.computerName,state:provisioningState}" -o table
```

Run the matching native verifier; it checks HTTP response identity, LB/probe/
explicit outbound configuration, capacity and autoscale bounds:

```bash
bash ./verify.sh --resource-group "$RG"
```

```powershell
./verify.ps1 -ResourceGroup $RG
```

Now manually scale out (**both shells**):

```text
azlab vmss scale -g "$RG" -n "$VMSS" --new-capacity 2 -o none
azlab vmss list-instances -g "$RG" -n "$VMSS" --query "[].{id:instanceId,host:osProfile.computerName,state:provisioningState}" -o table
```

Wait until exactly two instances are `Succeeded`, then rerun the native verifier.
It samples up to 24 separate HTTP connections and checks each identity against
the current VMSS instance computer names. Expected: **two distinct hostnames**.
If only one is sampled, it reports distribution evidence **PENDING**, not a
pass. Check backend probe health and retry. A single client can hash repeatedly
to one backend: default LB distribution uses a **five-tuple flow hash**, **not
round robin**, equal request counts, session replication or guaranteed alternation.
Do not assert distribution from one request.

Expected denial: no direct public SSH path exists. Do not open SSH or add public
NAT to run the task. Bicep `instanceCount=0` or `3` is invalid, and autoscale
cannot leave 1–2. These are template/profile bounds, **not an Azure Policy**
preventing an operator from manually changing capacity outside the lab commands.

## Task 2 — Return to one, then enable CPU autoscale

**Both shells**:

```text
azlab vmss scale -g "$RG" -n "$VMSS" --new-capacity 1 -o none
azlab vmss list-instances -g "$RG" -n "$VMSS" --query "[].{id:instanceId,state:provisioningState}" -o table
azlab monitor autoscale update -g "$RG" -n "$AUTO" --enabled true -o none
```

Wait for one `Succeeded` instance **before** starting load. In **Bash**:

```bash
INSTANCE=$(azlab vmss list-instances -g "$RG" -n "$VMSS" --query '[0].instanceId' -o tsv)
LOAD_SCRIPT=$(cat ./samples/start-cpu.sh)
azlab vmss run-command invoke -g "$RG" -n "$VMSS" --instance-id "$INSTANCE" --command-id RunShellScript --scripts "$LOAD_SCRIPT" -o none
```

In **PowerShell**:

```powershell
$INSTANCE = azlab vmss list-instances -g $RG -n $VMSS --query '[0].instanceId' -o tsv
$LOAD_SCRIPT = Get-Content ./samples/start-cpu.sh -Raw
azlab vmss run-command invoke -g $RG -n $VMSS --instance-id $INSTANCE --command-id RunShellScript --scripts $LOAD_SCRIPT -o none
```

Run Command starts only the named `az104-p05-cpu` systemd unit. Python spins one
CPU; systemd **stops it after ten minutes even if the caller disconnects**.
No stress package is downloaded, and there is no public load-generation endpoint.
This learner action is a real guest write; it is never part of what-if/verification.

Rules: scale out by 1 when **average Percentage CPU >60% for 5 minutes**; scale
in by 1 when **<20% for 5 minutes**; **5-minute cooldown** after a scale action.
Metrics arrive with delay, provisioning/cloud-init takes time, and scale-in has
anti-flapping checks. Budget roughly **10–20 minutes**, not an instant transition.
The average may fall after adding a second instance; maximum stays 2.

Inspect metrics and capacity (**both shells**):

```text
azlab monitor metrics list --resource "$VMSS_ID" --metric "Percentage CPU" --interval PT1M --aggregation Average --offset 30m --query "value[0].timeseries[].data[].{time:timeStamp,cpu:average}" -o table
azlab vmss show -g "$RG" -n "$VMSS" --query sku.capacity -o tsv
```

In the portal open the VMSS's **Scaling / autoscale setting → Run history**.
Record the metric-triggered scale-out operation and later scale-in operation
with their timestamps. Two VMs or `enabled=true` alone do **not** prove autoscale.
Rerun the native verifier at capacity 2 to capture two live web identities.

## Verify, reset, troubleshoot and clean up

- After load expires, watch CPU fall and capacity eventually return to **1**.
  If needed, stop the one unit early on the recorded instance ID (if still present),
  identical in both shells:

  ```text
  azlab vmss run-command invoke -g "$RG" -n "$VMSS" --instance-id "$INSTANCE" --command-id RunShellScript --scripts "systemctl stop az104-p05-cpu" -o none
  ```

- For a repeatable reset, disable autoscale first, then manually return to 1:

  ```text
  azlab monitor autoscale update -g "$RG" -n "$AUTO" --enabled false -o none
  azlab vmss scale -g "$RG" -n "$VMSS" --new-capacity 1 -o none
  ```

- B1s is burstable: exhausted CPU credits can keep the signal below the threshold.
  Inspect credits, metrics and autoscale Run history rather than repeatedly
  starting loads or increasing bounds. A larger SKU is a conscious extra-cost
  `--vm-size` / `-VmSize` choice, never an automatic fallback.
- HTTP timeout: allow cloud-init, inspect boot diagnostics and, via Run Command,
  `cloud-init status --long`, `systemctl status az104-web` and
  `journalctl -u az104-web --no-pager -n 30`. Probe `/healthz`, backend membership
  and NSG port 80 must agree. Do not install a different web server as a workaround.
- Manual upgrade policy means model changes are not pushed to existing instances
  automatically; this exercise changes capacity, not the image/model.
  The verifier does not infer a past scale event from current capacity.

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

Cleanup requires matching ownership tags and deletes only the named owned group.
It removes the LB/IP and disks as well as VMs; scale-to-one is **not cleanup**.
Never commit runtime state/keys.

### Local authoring checks and scoped scanner findings

From this lab, `python3 -B -m unittest discover -s tests -v` runs the **five
owned labs'** offline contract tests: both native hook pairs and wrapper previews,
paid gates, P06 region denial, ZIP contents/temporary cleanup, positive/negative
verifier fixtures, and the real stdlib web handler on an ephemeral localhost port.
All Azure/SSH hook calls are rejecting local stubs, **not live scenario proof**.
P04 additionally has `tests/test_disk_safety.py` for non-destructive disk guards.
The repository test runner discovers both lab-local `tests/` directories.
Windows skips only Bash subtests and uses native `.cmd` → Python executable
stubs for the independent PowerShell checks; no Bash installation is required.

Checkov **3.2.471 Bicep** identifies these two production-oriented requirements
on this VMSS. Each has one resource-local source annotation with the reason
below; there is no blanket scanner exclusion or silently enabled feature:

| Finding | Deliberate teaching boundary / residual limitation |
| --- | --- |
| `CKV_AZURE_95` automatic OS image upgrades | Manual upgrade policy avoids reimaging during the capacity/CPU exercise; delete this short-lived lab rather than operate it as an unattended production fleet. |
| `CKV_AZURE_97` encryption at host | Managed OS disks have platform encryption at rest. Host encryption needs supported SKU/feature prerequisites that this B1s lab does not assume or register automatically; no secrets/workload data are hosted here. |

These are precisely scoped, documented exceptions, **not claims of production
compliance**. A compiled-ARM scanner's narrower expression/module coverage does
not override Bicep findings or audit the parent-owned shared VM module.

**Validation limit:** templates compile and scripts are locally syntax/fixture
tested; Azure what-if is only a preview. No live VMSS, cloud-init, HTTP delivery,
CPU workload or autoscale event was tested during authoring. Runtime is unverified.

</details>
