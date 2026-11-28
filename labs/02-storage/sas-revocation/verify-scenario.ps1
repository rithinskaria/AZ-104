#Requires -Version 7.3
[CmdletBinding()]
param([Parameter(Mandatory)][string]$StatePath)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 3.0
Import-Module (Join-Path $PSScriptRoot '../../../scripts/Az104.Common.psm1') -Force
$state = Read-LabState $StatePath
if ($state.labId -ne 'p07') { throw 'Expected p07 state.' }
$env:AZ104_SUBSCRIPTION_ID = $state.subscriptionId
Assert-LabOwnership -ResourceGroup $state.resourceGroup -LabId 'p07'
$account = Get-LabOutput $state 'storageAccountName'
$container = Get-LabOutput $state 'containerName'
$blob = Get-LabOutput $state 'blobName'
$settings = ((Invoke-Az storage account show --name $account --resource-group $state.resourceGroup --output json) -join "`n") | ConvertFrom-Json -AsHashtable
if ($settings.allowSharedKeyAccess -ne $true -or $settings.allowBlobPublicAccess -ne $false -or
    $settings.minimumTlsVersion -ne 'TLS1_2' -or $settings.publicNetworkAccess -ne 'Enabled' -or $settings.sku.name -ne 'Standard_LRS') {
    throw 'Storage differs from the documented service-SAS teaching exception.'
}
$access = ((Invoke-Az storage container-rm show --storage-account $account --resource-group $state.resourceGroup --name $container --query publicAccess --output tsv) -join '').Trim()
if ($access -and $access -ne 'None') { throw 'The lab container must be private.' }
$exists = ((Invoke-Az storage blob exists --account-name $account --container-name $container --name $blob --auth-mode login --timeout 15 --query exists --output tsv) -join '').Trim()
if ($exists -ne 'true') { throw 'Fixture missing; review and rerun the OAuth after-deploy hook.' }
Write-Host 'Private fixture prerequisites verified using OAuth. No SAS/key was obtained. Only your manual same-URL 200 -> 403 and denied PUT checkpoints prove issuance/revocation.'
