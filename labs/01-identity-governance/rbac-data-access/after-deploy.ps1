#Requires -Version 7.3
[CmdletBinding()]
param([Parameter(Mandatory)][string]$StatePath)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 3.0
Import-Module (Join-Path $PSScriptRoot '../../../scripts/Az104.Common.psm1') -Force
$state = Read-LabState -Path $StatePath
if ($state.labId -ne 'p02') { throw 'Expected p02 state.' }
$env:AZ104_SUBSCRIPTION_ID = $state.subscriptionId
Assert-LabOwnership -ResourceGroup $state.resourceGroup -LabId 'p02'
$account = Get-LabOutput $state 'storageAccountName'
$container = Get-LabOutput $state 'containerName'
$blob = Get-LabOutput $state 'blobName'
for ($attempt = 1; $attempt -le 18; $attempt++) {
    Write-Host "Operator OAuth fixture readiness attempt $attempt/18 (10-second retry interval)."
    try {
        $exists = ((Invoke-Az storage blob exists --account-name $account --container-name $container --name $blob --auth-mode login --timeout 15 --query exists --output tsv) -join '').Trim()
        if ($exists -eq 'true') {
            Write-Host 'Fixture exists; no learner role or data was changed.'
            return
        }
        if ($exists -eq 'false') {
            Invoke-Az storage blob upload --account-name $account --container-name $container --name $blob --file (Join-Path $PSScriptRoot 'samples/message.txt') --auth-mode login --overwrite false --no-progress --content-type text/plain --timeout 15 --output none | Out-Null
            Write-Host 'Operator uploaded the fixture. The VM still has no Blob Data Reader grant from setup.'
            return
        }
        Write-Warning 'The existence check did not return true or false.'
    }
    catch { Write-Warning "Fixture access not ready: $($_.Exception.Message)" }
    if ($attempt -lt 18) { Start-Sleep -Seconds 10 }
}
throw 'Operator OAuth upload remains unavailable. Review RBAC/errors and rerun this hook later. No VM data role or key fallback was added.'
