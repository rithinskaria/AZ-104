#Requires -Version 7.3
[CmdletBinding()]
param([Parameter(Mandatory)][string]$StatePath)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 3.0
Import-Module (Join-Path $PSScriptRoot '../../../scripts/Az104.Common.psm1') -Force
$state = Read-LabState $StatePath
if ($state.labId -ne 'p02') { throw 'Expected p02 state.' }
$env:AZ104_SUBSCRIPTION_ID = $state.subscriptionId
Assert-LabOwnership -ResourceGroup $state.resourceGroup -LabId 'p02'
$account = Get-LabOutput $state 'storageAccountName'
$principal = Get-LabOutput $state 'vmPrincipalId'
$scope = Get-LabOutput $state 'resourceGroupScope'
$settings = ((Invoke-Az storage account show --name $account --resource-group $state.resourceGroup --output json) -join "`n") | ConvertFrom-Json -AsHashtable
if ($settings.allowSharedKeyAccess -ne $false -or $settings.allowBlobPublicAccess -ne $false -or
    $settings.minimumTlsVersion -ne 'TLS1_2' -or $settings.publicNetworkAccess -ne 'Enabled' -or $settings.networkRuleSet.defaultAction -ne 'Allow') {
    throw 'Storage prerequisites changed; keep networking open for authenticated API access.'
}
$vmName = Get-LabOutput $state 'vmName'
$machine = ((Invoke-Az vm show --name $vmName --resource-group $state.resourceGroup --output json) -join "`n") | ConvertFrom-Json -AsHashtable
if ($machine.provisioningState -ne 'Succeeded' -or $machine.identity.principalId -ne $principal) { throw 'VM/system identity is not ready.' }
$roles = @(((Invoke-Az role assignment list --scope $scope --all --include-inherited --output json) -join "`n") | ConvertFrom-Json)
$reader = @($roles | Where-Object { $_.principalId -eq $principal -and $_.roleDefinitionId.ToLowerInvariant().EndsWith('/acdd72a7-3385-48ef-bd42-f606fba81ae7') })
if (-not $reader.Count) { throw 'The initial VM ARM Reader assignment was not found.' }
$container = Get-LabOutput $state 'containerName'
$blob = Get-LabOutput $state 'blobName'
$exists = ((Invoke-Az storage blob exists --account-name $account --container-name $container --name $blob --auth-mode login --timeout 15 --query exists --output tsv) -join '').Trim()
if ($exists -ne 'true') { throw 'Operator fixture missing; rerun after-deploy after reviewing RBAC.' }
Write-Host 'Infrastructure/fixture prerequisites verified. No learner role was granted. Run the VM IMDS probe before and after the manual role assignment to prove 200/403 and 200/200/403; this check does not prove either phase.'
