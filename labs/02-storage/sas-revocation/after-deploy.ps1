#Requires -Version 7.3
[CmdletBinding()]
param([Parameter(Mandatory)][string]$StatePath)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 3.0
Import-Module (Join-Path $PSScriptRoot '../../../scripts/Az104.Common.psm1') -Force
$state = Read-LabState -Path $StatePath
if ($state.labId -ne 'p07') { throw 'Expected p07 state.' }
$env:AZ104_SUBSCRIPTION_ID = $state.subscriptionId
Assert-LabOwnership -ResourceGroup $state.resourceGroup -LabId 'p07'
$account = Get-LabOutput $state 'storageAccountName'
$container = Get-LabOutput $state 'containerName'
$blob = Get-LabOutput $state 'blobName'
for ($attempt = 1; $attempt -le 18; $attempt++) {
    Write-Host "OAuth fixture readiness attempt $attempt/18 (10-second retry interval)."
    try {
        $exists = ((Invoke-Az storage blob exists --account-name $account --container-name $container --name $blob --auth-mode login --timeout 15 --query exists --output tsv) -join '').Trim()
        if ($exists -eq 'true') {
            Write-Host 'Fixture already exists; no stored policy or credential was created.'
            return
        }
        if ($exists -eq 'false') {
            Invoke-Az storage blob upload --account-name $account --container-name $container --name $blob --file (Join-Path $PSScriptRoot 'samples/handoff.txt') --auth-mode login --overwrite false --no-progress --content-type text/plain --timeout 15 --output none | Out-Null
            Write-Host 'Uploaded fixture with OAuth. SAS issuance/revocation remains a learner task.'
            return
        }
        Write-Warning 'The existence check did not return true or false.'
    }
    catch { Write-Warning "Fixture access not ready: $($_.Exception.Message)" }
    if ($attempt -lt 18) { Start-Sleep -Seconds 10 }
}
throw 'OAuth upload remains unavailable. Review RBAC/errors and rerun this hook later. No key was retrieved and no SAS was generated.'
