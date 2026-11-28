# KodeKloud AZ-104 | Temporary access that can be revoked

**P07 · Guided terminal practice.** Give someone temporary, read-only access
to one file, then revoke access before it expires. A shared access signature
(SAS) is a secret, not a public sharing link.

## Set up

Storage and requests can cost money. You need role-assignment permission for
setup and permission to list keys for this dedicated lab account. Read
[setup and preview](../../../docs/getting-started.md#3-run-a-lab), then enter
`cd labs/02-storage/sas-revocation` from the repository folder. Replace
`youralias` and use the line for your terminal.

| Your terminal | Setup command |
| --- | --- |
| Windows (PowerShell 7) | `./deploy.ps1 -ResourceGroup rg-az104-p07-youralias` |
| macOS/Linux | `./deploy.sh --resource-group rg-az104-p07-youralias` |

## Try it

1. In the Azure portal, find your lab storage account and its `handoff`
   container. Confirm the container is private.
2. Use **Detailed instructions** steps 1–3 for your terminal to create
   a read-only stored policy and sign a service SAS for `handoff.txt`.
   The commands keep the key and SAS out of the visible output. Do not
   paste either into the browser, GitHub, screenshots or chat.
3. Use steps 4–5 to test the link, delete the policy, then test the **same**
   link again. Give policy changes time to take effect; don't generate a new
   link or reuse the deleted policy name.

## Check and clean up

Before revocation, read returns `200` and write returns `403`. After revocation,
read also returns `403`. Follow **Safe cleanup** below to clear temporary
credentials and delete the lab group.

<details>
<summary>Detailed instructions: create, test and revoke the SAS without printing it</summary>

**P07 · 20 minutes plus propagation · very-low, not zero, Storage cost**

> Rebuild validation is **local Bicep compilation and syntax/local tests only**.
> Real deployment, SAS signing and runtime revocation are **not tested**.
> Parent Azure what-if is a separate preview, not a runtime test.

## Scenario and objectives

Hand off one private blob for read-only access, then revoke the **same URL**
before its short lifetime ends.

- Curriculum: **190**, Blob Storage and shared access signatures.
- AZ-104: configure storage access; shared access signatures and stored access policies.
- Setup: one StorageV2 **Standard LRS** account, private container and tiny
  `handoff.txt` fixture uploaded using operator **OAuth**.
- Learner task: one **service SAS**, signed with an account key, bound to one
  **stored access policy**. Read **200**, write **403**, then the original read
  URL **403** after deleting that policy.

**Intentional security exception:** `allowSharedKeyAccess=true` is required for
this lesson. Stored policies do **not** apply to a user-delegation SAS or account
SAS. Do not substitute either. Other ordinary Blob labs disable Shared Key;
the separate ACI Files lab also documents its own key-mount exception.
Anonymous Blob access stays disabled, the container stays private, HTTPS/TLS 1.2
and platform-managed encryption stay enabled. Public network access is
intentional authenticated/SAS API access, not an anonymous container.

The account/transactions cost money; there is no VM, premium SKU, private
endpoint, Key Vault or customer-managed key. Use **one policy**, never more than
the service limit of **five per container**. No SAS/key is an ARM output,
fixture-hook output, state value, parameter file or source asset.

## Prerequisites and deployment

Azure CLI/Bicep, and either Bash 3.2+ with jq/curl or PowerShell 7.3+.
Use an interactive `az login` user in Azure public cloud, permission to create a
dedicated RG, Contributor within it (including **storage account listKeys** for
the later manual signing task), and `roleAssignments/write` for the operator's
container-scoped Storage Blob Data Contributor role.

Use an isolated, trusted terminal. **Disable shell tracing/debugging and
PowerShell transcription before credentials are obtained.** Do not print
variables, use `--debug`, paste a SAS into a browser/history, record screenshots
of credentials, export credentials to files, or commit state/secrets.
Environment variables are temporary credentials, not a secure long-term store.
See [getting started](../../../docs/getting-started.md).

Start from the repository root and choose a **new learner-owned group**.
Real deployment examples are for later authorization only.

**Bash**

```bash
cd labs/02-storage/sas-revocation
read -r -p 'NEW dedicated resource group name: ' RG
[ -n "$RG" ] || exit 1
LOCATION=eastus
bash ./deploy.sh --resource-group "$RG" --location "$LOCATION" --what-if
# Later, only when real deployment is authorized:
bash ./deploy.sh --resource-group "$RG" --location "$LOCATION"
```

**PowerShell**

```powershell
Set-Location labs/02-storage/sas-revocation
$RG = Read-Host 'NEW dedicated resource group name'
if ([string]::IsNullOrWhiteSpace($RG)) { throw 'Resource group is required.' }
$LOCATION = 'eastus'
./deploy.ps1 -ResourceGroup $RG -Location $LOCATION -WhatIf
# Later, only when real deployment is authorized:
./deploy.ps1 -ResourceGroup $RG -Location $LOCATION
```

What-if never creates a group, runs hooks, obtains a key or issues a SAS. The
template declares `location`, `namePrefix`, `labId`, ownership `tags`, and the
operator object ID. `infra/parameters.example.json` illustrates a non-secret
name-prefix override (`--parameters` / `-ParametersFile`); keep the same value
for repeats. Hooks only upload an absent fixture with OAuth and bounded retries.

## 1. Load your non-secret runtime values

**Bash**

```bash
set +x
RG=$(jq -er '.resourceGroup' .lab-state.json)
ACCOUNT=$(jq -er '.outputs.storageAccountName.value' .lab-state.json)
CONTAINER=$(jq -er '.outputs.containerName.value' .lab-state.json)
BLOB=$(jq -er '.outputs.blobName.value' .lab-state.json)
ENDPOINT=$(jq -er '.outputs.blobEndpoint.value' .lab-state.json)
BLOB_URL="${ENDPOINT}${CONTAINER}/${BLOB}"
az account set --subscription "$(jq -er '.subscriptionId' .lab-state.json)"
```

**PowerShell**

```powershell
Set-PSDebug -Off
$state = Get-Content .lab-state.json -Raw | ConvertFrom-Json
$RG = $state.resourceGroup
$ACCOUNT = $state.outputs.storageAccountName.value
$CONTAINER = $state.outputs.containerName.value
$BLOB = $state.outputs.blobName.value
$ENDPOINT = $state.outputs.blobEndpoint.value
$BLOB_URL = "${ENDPOINT}${CONTAINER}/${BLOB}"
az account set --subscription $state.subscriptionId
```

Do not add an account key or SAS to `.lab-state.json`. Close other tools that
capture terminal/HTTP requests before the following manual task.

## 2. Obtain a runtime key and create one short-lived policy

The key is captured **only into the process environment**, never printed. Clear
unrelated connection-string/SAS environment settings in this dedicated terminal
to avoid unintentionally authenticating against another account.

**Bash — stock macOS and Linux (jq handles UTC arithmetic, not GNU `date -d`)**

```bash
unset AZURE_STORAGE_CONNECTION_STRING AZURE_STORAGE_SAS_TOKEN
AZURE_STORAGE_KEY=$(az storage account keys list --account-name "$ACCOUNT" --resource-group "$RG" --query '[0].value' --output tsv --only-show-errors) || exit 1
[ -n "$AZURE_STORAGE_KEY" ] || exit 1
export AZURE_STORAGE_KEY
POLICY_COUNT=$(az storage container policy list --account-name "$ACCOUNT" --container-name "$CONTAINER" --auth-mode key --query 'length(@)' --output tsv --only-show-errors) || exit 1
if [ "$POLICY_COUNT" -ge 5 ]; then printf 'STOP: remove only a previous lab policy before continuing.\n'; unset AZURE_STORAGE_KEY; exit 1; fi
POLICY="read-$(date -u +%Y%m%d%H%M%S)"
START=$(jq -nr 'now - 300 | strftime("%Y-%m-%dT%H:%M:%SZ")')
EXPIRY=$(jq -nr 'now + 1800 | strftime("%Y-%m-%dT%H:%M:%SZ")')
az storage container policy create --account-name "$ACCOUNT" --container-name "$CONTAINER" --name "$POLICY" --permissions r --start "$START" --expiry "$EXPIRY" --auth-mode key --output none --only-show-errors
```

**PowerShell**

```powershell
Remove-Item Env:AZURE_STORAGE_CONNECTION_STRING, Env:AZURE_STORAGE_SAS_TOKEN -ErrorAction SilentlyContinue
$env:AZURE_STORAGE_KEY = (az storage account keys list --account-name $ACCOUNT --resource-group $RG --query '[0].value' --output tsv --only-show-errors) -join ''
if ($LASTEXITCODE -ne 0 -or -not $env:AZURE_STORAGE_KEY) { throw 'Could not obtain runtime signing key.' }
$POLICY_COUNT = az storage container policy list --account-name $ACCOUNT --container-name $CONTAINER --auth-mode key --query 'length(@)' --output tsv --only-show-errors
if ($LASTEXITCODE -ne 0) { throw 'Could not inspect stored policies.' }
if ([int]$POLICY_COUNT -ge 5) { Remove-Item Env:AZURE_STORAGE_KEY; throw 'STOP: remove only a previous lab policy.' }
$POLICY = 'read-' + [DateTime]::UtcNow.ToString('yyyyMMddHHmmss')
$START = [DateTime]::UtcNow.AddMinutes(-5).ToString("yyyy-MM-dd'T'HH:mm:ss'Z'")
$EXPIRY = [DateTime]::UtcNow.AddMinutes(30).ToString("yyyy-MM-dd'T'HH:mm:ss'Z'")
az storage container policy create --account-name $ACCOUNT --container-name $CONTAINER --name $POLICY --permissions r --start $START --expiry $EXPIRY --auth-mode key --output none --only-show-errors
if ($LASTEXITCODE -ne 0) { throw 'Policy creation failed.' }
```

Expected: policy creation succeeds without printing a key or SAS. The start is
backdated five minutes for clock skew; expiry is about 30 minutes from now.
Use a fresh policy name for each run. **Reusing a revoked identifier can make
previously issued URLs valid again** while their conditions permit access.

## 3. Sign a blob service SAS bound to that policy

Do not add `--as-user`, `--permissions`, `--start` or `--expiry` to the signing
command: the stored policy owns the permissions/time window. Do not generate an
account SAS. These assignments capture output without printing it.

**Bash**

```bash
SAS=$(az storage blob generate-sas --account-name "$ACCOUNT" --container-name "$CONTAINER" --name "$BLOB" --policy-name "$POLICY" --https-only --auth-mode key --output tsv --only-show-errors) || exit 1
[ -n "$SAS" ] || exit 1
SAS_URL="${BLOB_URL}?${SAS}"
unset SAS
```

**PowerShell**

```powershell
$SAS = (az storage blob generate-sas --account-name $ACCOUNT --container-name $CONTAINER --name $BLOB --policy-name $POLICY --https-only --auth-mode key --output tsv --only-show-errors) -join ''
if ($LASTEXITCODE -ne 0 -or -not $SAS) { throw 'Service SAS generation failed.' }
$SAS_URL = "${BLOB_URL}?${SAS}"
Remove-Variable SAS
```

`SAS_URL` is a bearer credential. Do not echo it or pass it as a literal in a
saved command. The source commands contain variable references, not credentials.
Any local process with sufficient access could still inspect process arguments;
use only this isolated lab account, a short lifetime and a trusted workstation.

## 4. Prove read 200 and write 403

A stored policy change may take **up to 30 seconds** to become effective.
The bounded loops below allow 35 seconds between first/last attempts, plus HTTP
request timeouts. They print **only status codes**, not the URL or headers.

**Bash**

```bash
attempt=1
while [ "$attempt" -le 8 ]; do
  READ_STATUS=$(curl --silent --show-error --max-time 15 --output /dev/null --write-out '%{http_code}' "$SAS_URL")
  printf 'Read attempt %s/8: HTTP %s\n' "$attempt" "$READ_STATUS"
  [ "$READ_STATUS" = 200 ] && break
  [ "$attempt" -eq 8 ] || sleep 5
  attempt=$((attempt + 1))
done
[ "$READ_STATUS" = 200 ] || { printf 'STOP: no successful baseline; do not claim revocation.\n'; exit 1; }
WRITE_STATUS=$(curl --silent --show-error --max-time 15 --output /dev/null --write-out '%{http_code}' --request PUT --header 'x-ms-blob-type: BlockBlob' --header 'If-None-Match: *' --data-binary '@samples/handoff.txt' "$SAS_URL")
printf 'Write: HTTP %s (expected 403)\n' "$WRITE_STATUS"
[ "$WRITE_STATUS" = 403 ] || { printf 'STOP: unexpected write permissions/result.\n'; exit 1; }
```

**PowerShell**

```powershell
$READ_STATUS = 0
for ($attempt = 1; $attempt -le 8; $attempt++) {
    $READ_STATUS = (Invoke-WebRequest -Uri $SAS_URL -Method Get -SkipHttpErrorCheck -TimeoutSec 15).StatusCode
    Write-Host "Read attempt $attempt/8: HTTP $READ_STATUS"
    if ($READ_STATUS -eq 200) { break }
    if ($attempt -lt 8) { Start-Sleep -Seconds 5 }
}
if ($READ_STATUS -ne 200) { throw 'STOP: no successful baseline; do not claim revocation.' }
$headers = @{ 'x-ms-blob-type' = 'BlockBlob'; 'If-None-Match' = '*' }
$WRITE_STATUS = (Invoke-WebRequest -Uri $SAS_URL -Method Put -Headers $headers -InFile ./samples/handoff.txt -SkipHttpErrorCheck -TimeoutSec 15).StatusCode
Write-Host "Write: HTTP $WRITE_STATUS (expected 403)"
if ($WRITE_STATUS -ne 403) { throw 'STOP: unexpected write permissions/result.' }
```

The conditional PUT never overwrites the fixture even if a mistaken broad SAS
was created; **412 is not a passing denial** because it can indicate write was
authorized but the condition failed. Expected authorization failure is **403**.

## 5. Revoke the policy, then retry the SAME URL

Finish before the policy's scheduled expiry; an already expired URL cannot
demonstrate revocation. Do not regenerate the SAS or change `$SAS_URL`.

**Both shells**

```text
az storage container policy delete --account-name "$ACCOUNT" --container-name "$CONTAINER" --name "$POLICY" --auth-mode key --output none --only-show-errors
```

**Bash**

```bash
unset AZURE_STORAGE_KEY
attempt=1
while [ "$attempt" -le 8 ]; do
  REVOKED_STATUS=$(curl --silent --show-error --max-time 15 --output /dev/null --write-out '%{http_code}' "$SAS_URL")
  printf 'Same-URL revoke attempt %s/8: HTTP %s\n' "$attempt" "$REVOKED_STATUS"
  [ "$REVOKED_STATUS" = 403 ] && break
  [ "$attempt" -eq 8 ] || sleep 5
  attempt=$((attempt + 1))
done
[ "$REVOKED_STATUS" = 403 ] || { printf 'Revocation NOT confirmed; investigate without printing credentials.\n'; exit 1; }
unset SAS_URL AZURE_STORAGE_KEY
```

**PowerShell**

```powershell
if ($LASTEXITCODE -ne 0) { throw 'Policy deletion did not succeed.' }
Remove-Item Env:AZURE_STORAGE_KEY -ErrorAction SilentlyContinue
$REVOKED_STATUS = 0
for ($attempt = 1; $attempt -le 8; $attempt++) {
    $REVOKED_STATUS = (Invoke-WebRequest -Uri $SAS_URL -Method Get -SkipHttpErrorCheck -TimeoutSec 15).StatusCode
    Write-Host "Same-URL revoke attempt $attempt/8: HTTP $REVOKED_STATUS"
    if ($REVOKED_STATUS -eq 403) { break }
    if ($attempt -lt 8) { Start-Sleep -Seconds 5 }
}
if ($REVOKED_STATUS -ne 403) { throw 'Revocation NOT confirmed; investigate without printing credentials.' }
Remove-Variable SAS_URL -ErrorAction SilentlyContinue
```

Success evidence is the ordered **same-URL read 200 → denied write 403 → revoked
read 403**, before scheduled expiry. Do not rotate the entire account key for
this demonstration: that would affect unrelated signatures rather than showing
stored-policy revocation.

## Verify, troubleshoot and reset

```bash
bash ./verify.sh --resource-group "$RG" --location "$LOCATION"
```

```powershell
./verify.ps1 -ResourceGroup $RG -Location $LOCATION
```

Verify checks only the private fixture, Storage settings and OAuth access.
It **never obtains keys, generates SAS or changes stored policies**; therefore it
cannot attest to the manual same-URL revocation result. Retain status codes only.

- **Fixture OAuth 403:** setup stops after 18 visible attempts, 10 seconds apart
  with request timeouts. Wait/review errors, then rerun
  `bash ./after-deploy.sh ./.lab-state.json` or
  `./after-deploy.ps1 -StatePath ./.lab-state.json`. It does not retrieve a key.
- **SAS immediately 403:** allow policy propagation, check HTTPS, clock/time
  window and policy identifier. A user-delegation/account SAS is the wrong type.
- **403 after a long pause:** recreate a *new* short-lived policy and repeat the
  entire baseline. Expiry is not proof of revocation.
- **More than five policies:** list policies with the runtime key captured in a
  variable, and delete **only a previous policy from this lab**. Never clear all
  policies in a shared container. This lab uses a dedicated container.
- **Interrupted/error path:** immediately clear `AZURE_STORAGE_KEY`, `SAS` and
  `SAS_URL` in the active shell; close the dedicated terminal. A deleted/expired
  policy can be left alone until owned-group cleanup. Never paste secrets into
  troubleshooting logs. If a key really leaked, follow your incident process.
- **Reset:** do not reuse a revoked identifier. Start step 2 with a fresh name
  and time window; deployment does not create/remove stored policies.

## Safe cleanup

Clear credentials even if the exercise failed, confirm `$RG` is this lab's
dedicated group, then use the ownership-checked wrapper:

```bash
unset AZURE_STORAGE_KEY SAS SAS_URL
bash ./cleanup.sh --resource-group "$RG" --location "$LOCATION" --yes
```

```powershell
Remove-Item Env:AZURE_STORAGE_KEY -ErrorAction SilentlyContinue
Remove-Variable SAS, SAS_URL -ErrorAction SilentlyContinue
./cleanup.ps1 -ResourceGroup $RG -Location $LOCATION -Yes
```

Only this group's account/container/policies/role assignments are removed.
Never commit runtime credentials, terminal captures, state or generated URLs.

## Authoritative references

- [Stored policies: five-policy limit, supported SAS types, 30-second propagation and revocation](https://learn.microsoft.com/rest/api/storageservices/define-stored-access-policy)
- [Create a service SAS](https://learn.microsoft.com/rest/api/storageservices/create-service-sas)
- [Effect of disabling Shared Key on SAS](https://learn.microsoft.com/azure/storage/common/shared-key-authorization-prevent)

</details>
