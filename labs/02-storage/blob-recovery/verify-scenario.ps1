#Requires -Version 7.3
[CmdletBinding()]
param([Parameter(Mandatory)][string]$StatePath)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 3.0
Import-Module (Join-Path $PSScriptRoot '../../../scripts/Az104.Common.psm1') -Force
$state = Read-LabState $StatePath
if ($state.labId -ne 'p01') { throw 'Expected p01 state.' }
$env:AZ104_SUBSCRIPTION_ID = $state.subscriptionId
Assert-LabOwnership -ResourceGroup $state.resourceGroup -LabId 'p01'
$account = Get-LabOutput $state 'storageAccountName'
$container = Get-LabOutput $state 'containerName'
$blob = Get-LabOutput $state 'blobName'
$settings = ((Invoke-Az storage account show --name $account --resource-group $state.resourceGroup --output json) -join "`n") | ConvertFrom-Json -AsHashtable
if ($settings.allowSharedKeyAccess -ne $false -or $settings.allowBlobPublicAccess -ne $false -or
    $settings.minimumTlsVersion -ne 'TLS1_2' -or $settings.publicNetworkAccess -ne 'Enabled' -or
    $settings.sku.name -ne 'Standard_LRS' -or ($settings['enableHttpsTrafficOnly'] -ne $true -and $settings['supportsHttpsTrafficOnly'] -ne $true)) {
    throw 'Storage prerequisites differ from the documented baseline.'
}
$protection = ((Invoke-Az storage account blob-service-properties show --account-name $account --resource-group $state.resourceGroup --output json) -join "`n") | ConvertFrom-Json -AsHashtable
if ($protection.isVersioningEnabled -ne $true -or $protection.containerDeleteRetentionPolicy.enabled -ne $true -or $protection.containerDeleteRetentionPolicy.days -lt 7) {
    throw 'Blob versioning/container soft delete is not ready.'
}
$access = ((Invoke-Az storage container-rm show --storage-account $account --resource-group $state.resourceGroup --name $container --query publicAccess --output tsv) -join '').Trim()
if ($access -and $access -ne 'None') { throw 'The lab container must be private.' }
$temporary = Join-Path ([System.IO.Path]::GetTempPath()) "az104-p01-$([guid]::NewGuid().ToString('N'))"
New-Item -ItemType Directory -Path $temporary | Out-Null
$download = Join-Path $temporary 'current.txt'
try {
    Invoke-Az storage blob download --account-name $account --container-name $container --name $blob --auth-mode login --file $download --no-progress --timeout 30 --output none | Out-Null
    if ((Get-FileHash -LiteralPath $download -Algorithm SHA256).Hash -ne (Get-FileHash -LiteralPath (Join-Path $PSScriptRoot 'samples/v1.txt') -Algorithm SHA256).Hash) {
        throw 'Current content is not v1. This is expected mid-exercise; finish the version/container restore, then verify again.'
    }
}
finally {
    if (Test-Path -LiteralPath $download) { Remove-Item -LiteralPath $download -Force }
    Remove-Item -LiteralPath $temporary -Force
}
Write-Host 'Prerequisites and current v1 bytes verified. This also passes on initial setup: it does NOT prove that you performed either recovery. Keep the manual version/deleted-container checkpoints.'
