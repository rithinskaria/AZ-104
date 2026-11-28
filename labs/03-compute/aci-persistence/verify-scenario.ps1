#Requires -Version 7.3
[CmdletBinding()]
param([Parameter(Mandatory)][string]$StatePath)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 3.0
Import-Module (Join-Path $PSScriptRoot '../../../scripts/Az104.Common.psm1') -Force
$state = Read-LabState $StatePath
if ($state.labId -ne 'p10') { throw 'Expected p10 state.' }
$env:AZ104_SUBSCRIPTION_ID = $state.subscriptionId
Assert-LabOwnership -ResourceGroup $state.resourceGroup -LabId 'p10'
$account = Get-LabOutput $state 'storageAccountName'
$settings = ((Invoke-Az storage account show --name $account --resource-group $state.resourceGroup --query '{sharedKey:allowSharedKeyAccess,anonymous:allowBlobPublicAccess,tls:minimumTlsVersion,sku:sku.name}' --output json) -join "`n") | ConvertFrom-Json -AsHashtable
if ($settings.sharedKey -ne $true -or $settings.anonymous -ne $false -or $settings.tls -ne 'TLS1_2' -or $settings.sku -ne 'Standard_LRS') {
    throw 'Storage differs from the Azure Files mount teaching exception.'
}
$shareName = Get-LabOutput $state 'fileShareName'
$share = ((Invoke-Az storage share-rm show --resource-group $state.resourceGroup --storage-account $account --name $shareName --query '{protocol:enabledProtocols,quota:shareQuota}' --output json) -join "`n") | ConvertFrom-Json -AsHashtable
if ($share.protocol -ne 'SMB' -or $share.quota -lt 1 -or $share.quota -gt 5) { throw 'The bounded SMB share is not ready.' }
$groupName = Get-LabOutput $state 'containerGroupName'
$machine = ((Invoke-Az container show --resource-group $state.resourceGroup --name $groupName --query '{state:provisioningState,runtime:instanceView.state,os:osType,root:containers[0].securityContext.runAsUser,mount:containers[0].volumeMounts[0].mountPath}' --output json) -join "`n") | ConvertFrom-Json -AsHashtable
if ($machine.state -ne 'Succeeded' -or $machine.runtime -ne 'Running' -or $machine.os -ne 'Linux' -or $machine.root -ne 0 -or $machine.mount -ne (Get-LabOutput $state 'mountPath')) {
    throw 'ACI/root/mount prerequisites are not ready. Inspect non-secret state/events; do not change SKU automatically.'
}
Write-Host 'ACI/share prerequisites verified without retrieving a key. This does NOT prove persistence or inspect learner files. Run the interactive checksum check and compare your pre-deletion outside record.'
