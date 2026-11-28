# P08 — Safe App Service release and rollback

Try a new version on a staging slot before users see it. Setup publishes v1
to production and v2 to staging. This uses a **billable Standard S1 plan**;
the Free plan does not support slots.

## Set up

On macOS/Linux, make sure `zip` is available. Follow
[setup and preview](../../../docs/getting-started.md#3-run-a-lab), then
enter `cd labs/03-compute/app-service-slots` from the repository folder.
Replace `youralias` and use the line for your terminal.

| Your terminal | Setup command |
| --- | --- |
| Windows (PowerShell 7) | `./deploy.ps1 -ResourceGroup rg-az104-p08-youralias -AllowPaid` |
| macOS/Linux | `./deploy.sh --resource-group rg-az104-p08-youralias --allow-paid` |

## Try it

1. Open the two URLs printed by setup. Production should show **v1** and
   `production`; staging should show **v2** and `staging`. Wait for both
   pages to load before swapping.
2. In the portal, open the app in your lab group. Select **Deployment
   slots > Swap**. Set **Source** to `staging` and **Target** to `production`.
   Review the settings, then start the swap. Wait for it to complete.
3. Refresh the same URLs. Production should now show **v2** but still say
   `production`. The `LAB_SLOT` setting stays with its slot even when code
   moves.
4. Swap the same slots again. Production should return to **v1**, at the
   same URL.

## Check and clean up

You should see **v1 → v2 → v1** on one production URL. A swap is not a
database restore. The plan can keep billing even if you stop the app, so
use [guarded cleanup](../../../docs/getting-started.md#4-clean-up-when-you-finish).

<details>
<summary>Detailed instructions: CLI alternative, settings, verification and troubleshooting</summary>

## Scenario and objective

Publish a new course page into **staging**, warm it, swap it into production and
roll back—all without changing the production hostname. Prove that the
non-secret `LAB_SLOT` setting stays with its slot while code moves.
AZ-104 mapping: App Service plans, app configuration, deployment slots and swaps.
Allow 25–40 minutes.

Setup creates a **new Windows Standard S1 plan**, one app and a `staging` slot.
Its paired real-deployment hook uploads v1 to production and v2 to staging.
Tiny ASP.NET Framework **4.8 ASPX** pages need no SDK/build, database, custom domain,
secrets or package restore. App Service represents the Framework 4.x stack as
`netFrameworkVersion: v4.0`; `web.config` targets 4.8.
Warmup, swap and rollback are deliberately **not** automated by setup.

## Costs, permissions and prerequisites

- **Explicit paid acknowledgment required.** S1 runs continuously and is charged
  for the plan, even when requests stop or an app/slot is stopped. Both slots
  share the plan's one worker; no second plan is created. Delete the whole owned
  RG after the lab. **F1 has no slots and is never upgraded automatically.**
- Contributor on the learner RG (including app/slot deployment and swap actions);
  subscription `resourceGroups/write` for a new group. Microsoft.Web provider
  must be registered and S1 capacity/quota available. The app has a free
  system-assigned identity; no role assignments or service privileges are granted.
- Azure CLI **2.48.1+**, Bicep, interactive `az login`, and either Bash **3.2+
  with jq, curl and `zip`** or PowerShell **7.3+** with built-in
  `Compress-Archive`/HTTP cmdlets. On stock macOS `zip` is present; on Linux make
  it available before a real deployment. Bash never requires pwsh.
- Both app and SCM enforce TLS **1.2**, HTTPS-only sites, FTP disabled and
  **SCM + FTP basic publishing authentication disabled** on production **and**
  staging. `az webapp deploy` uses **Microsoft Entra** when SCM basic auth is
  disabled. Do not fetch publish profiles/credentials or enable basic auth.
- Public HTTPS access to these **non-secret teaching pages** is intentional.
  Staging is public too; a deployment slot is not an authorization boundary.
  This isolated short-lived exercise does not need paid WAF/private networking.
  [Deployment authentication reference](https://learn.microsoft.com/azure/app-service/deploy-authentication-types).

## Preview and deploy — choose ONE shell

Run from this lab directory, after selecting your subscription with Azure CLI.
Choose a **new learner-owned dedicated RG**. The app hostname is globally
unique via an RG-derived suffix, not a hardcoded DNS name.

**Bash (macOS or Linux)**

```bash
read -r -p 'Dedicated learner resource group (required): ' RG
: "${RG:?A dedicated resource group is required}"
LOCATION=eastus
bash ./deploy.sh --resource-group "$RG" --location "$LOCATION" --allow-paid --what-if
# Later, only when authorized to pay for S1:
bash ./deploy.sh --resource-group "$RG" --location "$LOCATION" --allow-paid
```

**PowerShell**

```powershell
$RG = Read-Host 'Dedicated learner resource group (required)'
if ([string]::IsNullOrWhiteSpace($RG)) { throw 'A dedicated resource group is required' }
$Location = 'eastus'
./deploy.ps1 -ResourceGroup $RG -Location $Location -AllowPaid -WhatIf
# Later, only when authorized to pay for S1:
./deploy.ps1 -ResourceGroup $RG -Location $Location -AllowPaid
```

**What-if never creates an RG, uploads code, creates a ZIP or runs hooks.**
The real hook packages just `default.aspx` and `web.config` at each ZIP's root
in a private temporary directory, deploys with Entra-authenticated
`az webapp deploy --type zip`, and removes temporary ZIPs in `trap`/`finally`,
including on failure. No archive or publishing credential belongs in Git.
Initial deployment/warmup can take several minutes.

## Runtime variable setup

**Bash**

```bash
SUB=$(jq -er '.subscriptionId' ./.lab-state.json)
RG=$(jq -er '.resourceGroup' ./.lab-state.json)
APP=$(jq -er '.outputs.appName.value' ./.lab-state.json)
PROD=$(jq -er '.outputs.productionUrl.value' ./.lab-state.json)
STAGING=$(jq -er '.outputs.stagingUrl.value' ./.lab-state.json)
azlab() { az "$@" --subscription "$SUB" --only-show-errors; }
```

**PowerShell**

```powershell
$s = Get-Content ./.lab-state.json -Raw | ConvertFrom-Json
$SUB = $s.subscriptionId; $RG = $s.resourceGroup; $APP = $s.outputs.appName.value
$PROD = $s.outputs.productionUrl.value; $STAGING = $s.outputs.stagingUrl.value
function azlab { & az @args --subscription $SUB --only-show-errors; if ($LASTEXITCODE -ne 0) { throw 'Azure CLI failed' } }
```

State contains non-secret runtime identifiers/hostnames and is ignored, not a
source file to commit. Use the actual output URLs, not a constructed hostname.

## Task 1 — Warm and inspect both slots

**Bash**

```bash
curl --fail --silent --show-error "$PROD"
curl --fail --silent --show-error "$STAGING"
bash ./verify.sh --resource-group "$RG"
```

**PowerShell**

```powershell
(Invoke-WebRequest -Uri $PROD -TimeoutSec 60).Content
(Invoke-WebRequest -Uri $STAGING -TimeoutSec 60).Content
./verify.ps1 -ResourceGroup $RG
```

Expected baseline:

| Endpoint | Release marker | Displayed `LAB_SLOT` |
| --- | --- | --- |
| Production output URL | `v1` | `production` |
| Staging output URL | `v2` | `staging` |

The page shows **only** the one non-secret setting and request hostname, never
the entire environment. Inspect **App → Configuration / Environment variables**
to see `LAB_SLOT` marked as a **Deployment slot setting**. Its sticky designation
is the app-level `slotConfigNames.appSettingNames` configuration, not a
special-case value in the page.

Expected restrictions: plain HTTP redirects to HTTPS (not a promise of HTTP
403), FTP is disabled, legacy TLS is rejected, and basic-auth publishing is
disabled on **both** slots. An app still using F1 is not this lab's baseline:
stop and consciously provision this separate paid plan instead of upgrading F1.

## Task 2 — Swap into production, same hostname

These commands are identical in **Bash and PowerShell** after the variable setup:

```text
azlab webapp deployment slot swap -g "$RG" -n "$APP" --slot staging --target-slot production --action swap -o none
azlab webapp show -g "$RG" -n "$APP" --query defaultHostName -o tsv
```

Repeat the two HTTP reads and matching native verifier from Task 1. Expected:

| Endpoint | Release marker | `LAB_SLOT` |
| --- | --- | --- |
| **Unchanged** `$PROD` URL | **`v2`** | **`production`** |
| `$STAGING` URL | `v1` | `staging` |

The same production URL now serves new code. A swap warms/restarts workers and
exchanges swappable content/configuration; it is not DNS cutover, a database
migration rollback, a transfer of the plan, or a guarantee of application-level
zero downtime. The fixed sticky label must not follow the code.
No autoswap is configured.

## Task 3 — Roll back

Run the **same swap command again** in either shell; staging currently contains
the old v1:

```text
azlab webapp deployment slot swap -g "$RG" -n "$APP" --slot staging --target-slot production --action swap -o none
```

Repeat Task 1's HTTP reads/verifier. Expected: production **v1/production**,
staging **v2/staging**, **same production hostname** throughout. Record all three
observations: baseline → swapped → rolled back. Merely seeing v1 at the end
does **not** prove that you swapped or rolled back.

## Verify, reset, troubleshoot and clean up

The paired verifier is read-only: it checks app/SCM TLS and FTP/basic-auth
policies, sticky setting designation, production hostname and both page bodies.
It distinguishes “baseline **or** rollback” from the swapped mapping; it never
claims unobserved swap history.

- If setup stopped after infrastructure creation, inspect deployment errors,
  permissions and SCM HTTPS accessibility. Confirm basic publishing remains
  disabled. Do **not** fall back to a publish profile.
- A ZIP must contain the files at its root, not an extra parent directory.
  `500`/default welcome page: inspect app deployment logs, Windows/Framework
  selection, ASPX and `web.config`; retry warmup after deployment completes.
- Slot-sticky check failed: restore the app-level `LAB_SLOT` designation and
  values (`production`/`staging`) before repeating swaps.
- **Reset content only:** deliberately rerun the matching preparation hook,
  which overwrites production with v1 and staging with v2. This is a real code
  upload, not a verifier or a what-if:

  ```bash
  bash ./after-deploy.sh ./.lab-state.json
  ```

  ```powershell
  ./after-deploy.ps1 -StatePath ./.lab-state.json
  ```

- Clean reset = delete the owned RG, then a later fresh deployment. Stopping an
  app, deleting only the slot or leaving an empty S1 plan **does not stop plan
  charges**.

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

Cleanup requires the exact ownership tags and explicit confirmation; it does
not delete another group's plan or an unrelated F1 app.

### Scoped scanner findings

Checkov **3.2.471 Bicep** originally reported 15 findings after TLS, HTTP/2,
FTP, and `/` health-check settings were made explicit. The free app
system-assigned identity fixes `CKV_AZURE_71` without granting any roles.
The other 14 have individually justified resource-local source annotations,
not a blanket scanner exclusion. Their exact scopes/reasons are:

| Resource / checks | Teaching boundary or scanner limitation |
| --- | --- |
| Plan `CKV_AZURE_225`; app + staging `CKV_AZURE_212` | This is one S1 worker, intentionally not zonal/multi-instance HA. S1 does not provide the requested zone-redundant production architecture; do not silently buy a larger plan/extra workers. |
| App + staging `CKV_AZURE_222` | Public HTTPS is required to warm, compare and verify the non-secret release pages; no private endpoint/paid network path is part of this lesson. |
| App `CKV_AZURE_16`, `CKV_AZURE_17` | Anonymous non-secret course pages deliberately need neither visitor Entra sign-in nor client certificates. This is separate from **Entra-authenticated deployment** and disabled basic publishing. |
| `stickySettings`: `CKV_AZURE_63`, `CKV_AZURE_80`, `CKV_AZURE_65`, `CKV_AZURE_222`, `CKV_AZURE_88`, `CKV_AZURE_66`, `CKV_AZURE_13` | The scanner treats **`sites/config` named `slotConfigNames`** as if it were the unrelated **`web` / `logs` config**. This child only accepts lists of sticky names. Runtime TLS/FTP/HTTP2/health are set on the app/slot; the stateless lesson does not require Azure Files, verbose error disclosure, tracing, visitor authentication or private access. |

Do not “fix” the last row by adding web-config properties to `slotConfigNames`,
enabling detailed errors, adding a database/storage dependency or removing
public access. These scoped findings are documented for review, not production
compliance claims. A narrower compiled-ARM scan reporting no failures does not
supersede the Bicep findings.

**Validation limit:** Bicep compilation, local shell/asset/fixture checks and
Azure what-if do not execute ASP.NET or perform a code deployment/swap. No live
App Service plan, upload, warmup, swap or rollback was run during authoring.
Runtime behavior remains unverified.

</details>
