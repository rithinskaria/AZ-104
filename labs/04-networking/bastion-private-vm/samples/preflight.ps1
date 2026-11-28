#Requires -Version 7.3
[CmdletBinding()]
param([string]$Location = 'eastus2')
$ErrorActionPreference = 'Stop'
if ($Location -notin @('eastus2', 'westus', 'northeurope', 'westeurope', 'australiaeast')) {
    throw "BLOCKED: $Location is outside this lab Developer-region allowlist. No paid fallback."
}
foreach ($provider in @('Microsoft.Network', 'Microsoft.Compute')) {
    $state = (& az provider show --namespace $provider --query registrationState -o tsv --only-show-errors) -join ''
    if ($LASTEXITCODE -ne 0) { throw "BLOCKED: cannot read $provider registration." }
    if ($state.Trim() -ne 'Registered') { throw "BLOCKED: $provider not registered; ask the subscription administrator." }
}
Write-Host "Region guard passed: $Location. Subscription restrictions may still block Developer; run what-if."
