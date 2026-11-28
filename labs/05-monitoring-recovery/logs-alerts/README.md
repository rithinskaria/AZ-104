# P09 — From a guest event to an actionable alert

See a practice message travel from a Linux VM to Azure Monitor Logs.
Then watch a **separate CPU metric alert** fire and resolve. Setup creates
a VM, log collection and a disabled alert with no notification recipients.
The VM, logs and enabled alert can incur charges.

## Set up

Follow [setup and preview](../../../docs/getting-started.md#3-run-a-lab).
From the repository folder, enter `cd labs/05-monitoring-recovery/logs-alerts`.
Replace `youralias` and use the line for your terminal. Keep the default VM
size; smaller VMs can run out of memory with the monitoring agent.

| Your terminal | Setup command |
| --- | --- |
| Windows (PowerShell 7) | `./deploy.ps1 -ResourceGroup rg-az104-p09-youralias -AllowPaid` |
| macOS/Linux | `./deploy.sh --resource-group rg-az104-p09-youralias --allow-paid` |

## Try it

1. In the portal, open this lab's **Log Analytics workspace > Logs**.
   Use KQL mode to run [heartbeat.kql](samples/heartbeat.kql). A
   **Heartbeat** row means the VM's agent is sending data. Give a new
   agent and workspace 10–15 minutes before troubleshooting.
2. Connect with the printed SSH command. At the **VM's** prompt, send
   one test message and keep the session open:

   ```sh
   logger -p local0.warning -t AZ104P09 'az104-p09-checkpoint: course-save failed in the demo'
   ```

   In the workspace's Logs, run [course-event.kql](samples/course-event.kql).
   Look for your VM and that message. KQL is the query language used to
   read and filter log records.
3. For the alert lesson, open **Monitor > Alerts > Alert rules**. Filter to
   the lab group, select the prepared CPU rule and enable it. Leave its
   action group without recipients. At the **VM's** prompt, start the
   bounded test load:

   ```sh
   sudo systemd-run --unit=az104-p09-cpu --collect --property=RuntimeMaxSec=480 /usr/bin/python3 -c 'while True: pass'
   ```

   This uses one CPU and stops after eight minutes. Watch **Monitor >
   Alerts** for **Fired**, then **Resolved** after load ends and CPU falls.
   Allow about 10–20 minutes for the evaluations.

## Check and clean up

Your log row proves log collection. The CPU alert's state proves metric
alerting, not log alerting. No email should arrive with an empty action
group. Exit SSH. If you tried optional maintenance suppression below,
remove its lab-only rule. Then use
[guarded cleanup](../../../docs/getting-started.md#4-clean-up-when-you-finish).

<details>
<summary>Detailed instructions: test a filtered event, CLI checks and optional alert suppression</summary>

## Scenario and objective

A course VM reports a guest error. Prove that it reached Logs, distinguish guest
collection from platform metrics, enable a CPU alert, observe **Fired → Resolved**
and explain maintenance notification suppression.
AZ-104 mapping: Azure Monitor Agent (AMA), Log Analytics/KQL, DCRs, metric alerts,
action groups and alert processing rules. Allow 40–60 minutes for ingestion and
metric windows.

Setup: Ubuntu 24.04 **B1ms (2 GiB RAM)** with a system-assigned identity, Standard
public IP for explicit outbound/learner `/32` SSH, narrow NSG, AMA Linux extension,
**PerGB2018 / 30-day / 0.1-GB daily-cap** workspace, local0 warning-and-above Syslog
DCR and VM association, **disabled** CPU metric alert and an action group with
**zero recipients**. No teaching event, CPU load or notification is auto-run.

## Costs, permissions and prerequisites

- **Paid acknowledgment required**: VM, OS disk, IPv4, log ingestion/retention
  where applicable and enabled metric-alert time series/notification channels
  can cost money. A daily cap is **best effort**, can overshoot, and is **NOT a
  guaranteed spending limit**, budget or subscription cap. Delete the RG today.
- Contributor on a dedicated learner RG plus subscription `resourceGroups/write`
  if new; registered Compute, Network, OperationalInsights and Insights providers.
  Log Analytics read/query and alert-write permissions are needed (covered by
  Contributor here). Optional alert processing rules need AlertsManagement
  provider/permissions. No automatic provider registration or role assignment.
- Azure CLI + Bicep, OpenSSH/keygen, and either Bash **3.2+ with jq and curl**
  or PowerShell **7.3+**. No Az PowerShell module or pwsh dependency for Bash.
  The verifier uses core `az rest` for KQL, **not an extra CLI query extension**.
  Query API examples target **Azure public cloud**.
- AMA needs its supported Ubuntu image, system identity, disk/cache space and
  memory. Do **not** override to a 1-GiB VM; B1ms provides 2 GiB, and the normal
  image OS disk has space for extension/cache requirements.
  Python and rsyslog come from the image; no broad package-install script is run.
- Public SSH is key-only `kodekloud` + sudo from **one caller IPv4 `/32`** only,
  not root login or Internet-wide SSH. The Standard PIP is an **explicit outbound
  method**, with subnet default outbound disabled. NSG HTTPS egress is limited to
  `AzureMonitor`, `AzureResourceManager`, `AzureActiveDirectory`, `Storage`;
  other outbound traffic is denied. These support AMA/control, identity and
  extension artifacts; no paid NAT/Firewall/private-link add-on is needed.
  [AMA network requirements](https://learn.microsoft.com/azure/azure-monitor/agents/azure-monitor-agent-network-configuration).

## Preview and deploy — choose ONE shell

Run from this lab directory, sign in with `az login`, select your subscription,
and choose a **new learner-owned dedicated RG**.

**Bash (macOS or Linux)**

```bash
read -r -p 'Dedicated learner resource group (required): ' RG
: "${RG:?A dedicated resource group is required}"
LOCATION=eastus
IP=$(curl --fail --silent --show-error https://api4.ipify.org)
bash ./deploy.sh --resource-group "$RG" --location "$LOCATION" --allowed-ssh-ip "$IP" --allow-paid --what-if
# Later, only when authorized to incur these costs:
bash ./deploy.sh --resource-group "$RG" --location "$LOCATION" --allowed-ssh-ip "$IP" --allow-paid
```

**PowerShell**

```powershell
$RG = Read-Host 'Dedicated learner resource group (required)'
if ([string]::IsNullOrWhiteSpace($RG)) { throw 'A dedicated resource group is required' }
$Location = 'eastus'
$IP = ([string](Invoke-RestMethod https://api4.ipify.org)).Trim()
./deploy.ps1 -ResourceGroup $RG -Location $Location -AllowedSshIp $IP -AllowPaid -WhatIf
# Later, only when authorized to incur these costs:
./deploy.ps1 -ResourceGroup $RG -Location $Location -AllowedSshIp $IP -AllowPaid
```

What-if creates **no RG**, runs **no hooks/workloads**, sends no event or
notification and does not install AMA. Real deployment installs/configures AMA
but does not perform learner tasks. `enableCpuAlert` defaults to **false**;
`samples/cpu-alert-enabled.parameters.json` is an explicit opt-in alternative,
not needed for the manual-first path below.

## Runtime variable setup

**Bash**

```bash
SUB=$(jq -er '.subscriptionId' ./.lab-state.json)
RG=$(jq -er '.resourceGroup' ./.lab-state.json)
VM=$(jq -er '.outputs.vmName.value' ./.lab-state.json)
VM_ID=$(jq -er '.outputs.vmId.value' ./.lab-state.json)
TARGET=$(jq -er '.outputs.sshTarget.value' ./.lab-state.json)
WORKSPACE=$(jq -er '.outputs.workspaceCustomerId.value' ./.lab-state.json)
ALERT=$(jq -er '.outputs.cpuAlertName.value' ./.lab-state.json)
KEY="$HOME/.ssh/az104-p09"
azlab() { az "$@" --subscription "$SUB" --only-show-errors; }
```

**PowerShell**

```powershell
$s = Get-Content ./.lab-state.json -Raw | ConvertFrom-Json
$SUB = $s.subscriptionId; $RG = $s.resourceGroup; $VM = $s.outputs.vmName.value
$VM_ID = $s.outputs.vmId.value; $TARGET = $s.outputs.sshTarget.value
$WORKSPACE = $s.outputs.workspaceCustomerId.value; $ALERT = $s.outputs.cpuAlertName.value
$KEY = Join-Path $HOME '.ssh/az104-p09'
function azlab { & az @args --subscription $SUB --only-show-errors; if ($LASTEXITCODE -ne 0) { throw 'Azure CLI failed' } }
```

Runtime identifiers/state and private keys must not be committed. No workspace
shared key, tenant ID, email, phone number or webhook is in the source/outputs.

## Task 1 — Verify Heartbeat, then emit a REAL guest event

Allow **10–15 minutes** for extension provisioning, DCR download and first
ingestion. This command works identically in **both shells**:

```text
azlab vm extension show -g "$RG" --vm-name "$VM" -n AzureMonitorLinuxAgent --query "{state:provisioningState,type:typePropertiesType}" -o json
```

The extension should be `Succeeded`. That alone is **not proof of ingestion**.
The DCR collects only `Microsoft-Syslog`, facility `local0`, severities Warning,
Error, Critical, Alert, Emergency. There is **no** broad Perf/InsightsMetrics,
auth log, file tail or “collect everything” source. **Heartbeat is automatic**
for AMA with a Log Analytics destination; it is **not** an invented
`Microsoft-Heartbeat` DCR data source/stream.

Generate one real event and one negative control:

**Bash**

```bash
ssh -i "$KEY" "$TARGET" "logger -p local0.warning -t AZ104P09 'az104-p09-checkpoint: course-save failed in the demo'"
ssh -i "$KEY" "$TARGET" "logger -p local1.warning -t AZ104P09 'az104-p09-negative-control-not-collected'"
```

**PowerShell**

```powershell
ssh -i $KEY $TARGET "logger -p local0.warning -t AZ104P09 'az104-p09-checkpoint: course-save failed in the demo'"
if ($LASTEXITCODE -ne 0) { throw 'Logger event failed' }
ssh -i $KEY $TARGET "logger -p local1.warning -t AZ104P09 'az104-p09-negative-control-not-collected'"
if ($LASTEXITCODE -ne 0) { throw 'Negative-control event failed' }
```

Only the local0 event should be collected. Do not put personal/customer content
in messages. The `local1` exclusion is a **collection filter**, not an NSG denial.

## Task 2 — Query KQL (both shells)

In the portal open **this workspace → Logs** and run `samples/heartbeat.kql`,
`samples/course-event.kql` and, optionally, `samples/ingestion.kql`.
Expected: recent `Category == "Azure Monitor Agent"` Heartbeat and the tagged
`local0` warning for this VM. Workspace and DCR are in the same region.
After the positive event arrives, this negative-control query should return 0:

```kusto
Syslog
| where TimeGenerated > ago(30m)
| where SyslogMessage contains "az104-p09-negative-control-not-collected"
| count
```

For a native CLI query without extra extensions, **Bash**:

```bash
QUERY_BODY=$(jq -cn --arg query "$(cat ./samples/course-event.kql)" '{query:$query,timespan:"PT30M"}')
azlab rest --method post --url "https://api.loganalytics.azure.com/v1/workspaces/$WORKSPACE/query" --resource https://api.loganalytics.io --body "$QUERY_BODY" -o json
bash ./verify.sh --resource-group "$RG"
```

**PowerShell**

```powershell
$QUERY_BODY = @{ query = (Get-Content ./samples/course-event.kql -Raw); timespan = 'PT30M' } | ConvertTo-Json -Compress
$queryFile = New-TemporaryFile
try {
    [System.IO.File]::WriteAllText($queryFile.FullName, $QUERY_BODY)
    azlab rest --method post --url "https://api.loganalytics.azure.com/v1/workspaces/$WORKSPACE/query" --resource https://api.loganalytics.io --body "@$($queryFile.FullName)" -o json
} finally {
    Remove-Item -LiteralPath $queryFile.FullName -Force
}
./verify.ps1 -ResourceGroup $RG
```

A **POST to the Logs query API is a read**, not an Azure configuration change.
PowerShell uses a temporary `@file` to avoid Windows `az.cmd` JSON quoting
differences and removes it in `finally`.
The paired verifier scopes counts to the VM resource ID and last 30 minutes,
checks identity/extension/DCR/association/cap, and distinguishes **PENDING**
from guest-ingestion evidence. Query errors fail verification; they are not
silently treated as zero/success. A new workspace may not have tables yet.
The verifier's empty-table union handles that without fabricating records.

## Task 3 — Enable the CPU rule and observe Fired → Resolved

First inspect the **empty** action group in the portal. All recipient types,
including subscription-role recipients, default to none. No notification should
arrive by default. If desired, manually add **your own** email in the portal and
validate it; never put it in tracked parameter files. Do not add a real webhook,
phone number or customer distribution list.

Enable the rule (**identical in Bash and PowerShell**):

```text
azlab monitor metrics alert update -g "$RG" -n "$ALERT" --enabled true -o none
```

Start the bounded load, **Bash**:

```bash
ssh -i "$KEY" "$TARGET" 'sudo bash -s' < ./samples/start-cpu.sh
```

**PowerShell**

```powershell
Get-Content ./samples/start-cpu.sh -Raw | ssh -i $KEY $TARGET 'sudo bash -s'
if ($LASTEXITCODE -ne 0) { throw 'CPU unit did not start' }
```

This manually starts only `az104-p09-cpu`; systemd automatically stops it after
**eight minutes**, even if SSH disconnects. No package install or permanent
service is used. It consumes one vCPU; B1ms is burstable, so watch CPU credits.
For a multi-vCPU size override, one busy thread may not reach 70% overall CPU.

In either shell:

```text
azlab monitor metrics list --resource "$VM_ID" --metric "Percentage CPU" --interval PT1M --aggregation Average --offset 30m --query "value[0].timeseries[].data[].{time:timeStamp,cpu:average}" -o table
```

The **platform** `Percentage CPU` metric is independent of AMA/Syslog; it does
not require collecting broad guest performance counters. The alert evaluates
each **1 minute**, fires for **5-minute average >70%**, severity 3, and has
`autoMitigate=true`. In **Monitor → Alerts**, filter to this VM/rule and record
**Fired**. After load ends and the evaluation window clears, wait for
**Resolved** (stateful metric alerts require several healthy evaluations).
Allow roughly **10–20 minutes** including metric/notification latency.

Alert **monitor condition** Fired/Resolved is different from the user-managed
New/Acknowledged/Closed state; clicking “Closed” does not resolve high CPU.
An empty action group still allows a visible alert but sends nothing. A sent
email is not proof of log ingestion, and KQL records are not proof of firing.

## Optional Task 4 — Maintenance suppression (shell-neutral portal steps)

After observing an unsuppressed firing, let the rule resolve. In **Monitor →
Alerts → Alert processing rules**, create a rule in **this owned RG**, scope it
to **only this VM**, choose **Suppress notifications / Remove all action groups**
and set a **one-off UTC window ending in about 30 minutes**. Review the displayed
timezone/start/end, rather than relying on platform-specific local `date` flags.

With the same optional recipient and CPU rule, repeat a bounded CPU spike during
the active window. Expected: the rule still evaluates, alerts still show
**Fired/Resolved**, but action-group delivery is suppressed. With zero recipients
there is no before/after notification to prove—inspect the processing-rule
match/history and state this evidence limit. Suppression does **not** stop
collection/ingestion charges, CPU computation, alert evaluation or resolve alerts.
Disable/delete the processing rule at the end; never scope it subscription-wide.
This optional portal exercise needs no extra local modules/extensions.

## Verify, reset, troubleshoot and clean up

- Run the native verifier from Task 2 again. It proves prerequisites and, when
  present, guest ingestion. **Fired/Resolved and suppression/delivery history
  remain explicit learner observations**, not an inferred pass.
- Missing logs: inspect `systemctl status azuremonitoragent rsyslog`,
  `/etc/opt/microsoft/azuremonitoragent/config-cache/configchunks/`,
  `/var/log/azure/Microsoft.Azure.Monitor.AzureMonitorLinuxAgent/` and
  `/var/opt/microsoft/azuremonitoragent/log/`. Use `--no-pager`/bounded tails.
  Verify same-region workspace/DCR, association, identity and allowed outbound
  HTTPS/DNS. Do not open Internet SSH, collect every facility or silently add
  paid networking. A successful extension alone is insufficient.
- No firing: check enabled flag, VM scope, threshold/window, CPU/credit metrics
  and whether a previous alert is still active. Wait for resolve before retrigger.
- Stop load early (both shells; an already collected unit can report not found):

  ```text
  ssh -i "$KEY" "$TARGET" "sudo systemctl stop az104-p09-cpu"
  ```

- Reset: stop load, disable/delete optional suppression and remove optional
  recipients, then disable the CPU rule:

  ```text
  azlab monitor metrics alert update -g "$RG" -n "$ALERT" --enabled false -o none
  ```

  Historical rows/alerts do not vanish on reset; use fresh time windows.
  A full clean reset is delete/recreate the dedicated RG.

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

Cleanup checks ownership tags and explicit confirmation, deletes the VM, alert,
action group, workspace and lab-scoped processing rule together. Workspace soft
deletion/recovery semantics are not instant erasure of historical logs. Do not
leave unrelated/scope-wide rules outside the group; this guide creates none.

**Validation limit:** Bicep compilation, shell/fixture checks and Azure what-if
cannot test AMA installation, ingestion latency, CPU firing, notifications or
suppression. None of those live operations ran during authoring; runtime remains
unverified. Preview never starts a workload or sends a notification.

</details>
