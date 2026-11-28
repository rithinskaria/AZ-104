#Requires -Version 7.3
[CmdletBinding()]
param([Parameter(Mandatory)][string]$StatePath)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 3.0
Import-Module (Join-Path $PSScriptRoot '../../../scripts/Az104.Common.psm1') -Force
$state = Read-LabState $StatePath
if ($state.labId -ne 'p03') { throw 'Expected p03 state.' }
$env:AZ104_SUBSCRIPTION_ID = $state.subscriptionId
Assert-LabOwnership -ResourceGroup $state.resourceGroup -LabId 'p03'
$scope = Get-LabOutput $state 'resourceGroupScope'
foreach ($output in 'auditAssignmentName', 'inheritAssignmentName', 'locationAssignmentName') {
    $name = Get-LabOutput $state $output
    $assignment = ((Invoke-Az policy assignment show --name $name --scope $scope --output json) -join "`n") | ConvertFrom-Json -AsHashtable
    if ($assignment.scope -ine $scope -or $assignment.enforcementMode -notin @('DoNotEnforce', 'Default') -or
        -not $assignment.policyDefinitionId.StartsWith('/providers/Microsoft.Authorization/policyDefinitions/', [System.StringComparison]::OrdinalIgnoreCase)) {
        throw 'A lab assignment is not RG-scoped against a built-in definition.'
    }
    Write-Host "${name}: $($assignment.enforcementMode)"
}
$account = Get-LabOutput $state 'storageAccountName'
Invoke-Az storage account show --name $account --resource-group $state.resourceGroup --query '{name:name,projectTag:tags.project,sharedKey:allowSharedKeyAccess}' --output json
Write-Host 'Prerequisites inspected without enforcing policies, starting remediation or removing locks. Manual policy-state, inherited-tag, RequestDisallowedByPolicy and ScopeLocked checkpoints are still required; compliance evaluation is asynchronous.'
