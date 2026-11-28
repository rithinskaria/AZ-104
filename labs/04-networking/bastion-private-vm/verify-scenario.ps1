#Requires -Version 7.3
[CmdletBinding()]
param([Parameter(Mandatory)][string]$StatePath)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 3.0
Import-Module (Join-Path $PSScriptRoot '../../../scripts/Az104.Common.psm1') -Force
$state = Read-LabState -Path $StatePath
if ($state.labId -ne 'p06') { throw 'Wrong lab state.' }
$env:AZ104_SUBSCRIPTION_ID = $state.subscriptionId
Assert-LabOwnership -ResourceGroup $state.resourceGroup -LabId 'p06'
$bastion = ((Invoke-Az network bastion show -g $state.resourceGroup -n (Get-LabOutput -State $state -Name 'bastionName') -o json) -join "`n") | ConvertFrom-Json -AsHashtable
$configs = @(
    if ($bastion.Contains('ipConfigurations')) {
        $bastion.ipConfigurations | Where-Object { $null -ne $_ }
    }
)
if ($bastion.sku.name -ne 'Developer' -or -not $bastion.virtualNetwork.id -or $configs.Count -gt 0 -or
    @($bastion.networkAcls.ipRules).Count -ne 1 -or $bastion.networkAcls.ipRules[0].addressPrefix -notmatch '/32$') {
    throw 'BLOCKED: expected free Developer, virtualNetwork and caller /32 ACL. No paid fallback.'
}
$nic = ((Invoke-Az network nic show --ids (Get-LabOutput -State $state -Name 'nicId') -o json) -join "`n") | ConvertFrom-Json -AsHashtable
foreach ($ip in $nic.ipConfigurations) {
    if (($ip.Contains('publicIpAddress') -and $null -ne $ip.publicIpAddress) -or -not $ip.privateIpAddress) {
        throw 'Workload NIC must have private IPs only.'
    }
}
$pips = @(((Invoke-Az network public-ip list -g $state.resourceGroup -o json) -join "`n") | ConvertFrom-Json -AsHashtable)
if ($pips.Count -ne 0) { throw 'Unexpected public IP resource in this isolated lab.' }
$nsg = ((Invoke-Az network nsg show -g $state.resourceGroup -n (Get-LabOutput -State $state -Name 'nsgName') -o json) -join "`n") | ConvertFrom-Json -AsHashtable
$allows = @($nsg.securityRules | Where-Object { $_.direction -eq 'Inbound' -and $_.access -eq 'Allow' })
if ($allows.Count -ne 1 -or $allows[0].sourceAddressPrefix -ne 'VirtualNetwork' -or $allows[0].destinationPortRange -ne '22') {
    throw 'Unexpected workload inbound permissions.'
}
Write-Host 'Infrastructure verified: Developer SKU, browser /32 ACL, private-only VM NIC, no public IP resources.'
Write-Host 'Portal guest-login evidence PENDING/manual: CLI inspection cannot prove an interactive Bastion session.'
Write-Host 'VirtualNetwork SSH source is broader than Bastion-only. Keep this dedicated VNet unpeered.'
