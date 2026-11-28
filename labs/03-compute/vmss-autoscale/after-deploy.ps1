#Requires -Version 7.3
[CmdletBinding()]
param([Parameter(Mandatory)][string]$StatePath)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 3.0
Import-Module (Join-Path $PSScriptRoot '../../../scripts/Az104.Common.psm1') -Force
$state = Read-LabState -Path $StatePath
if ($state.labId -ne 'p05') { throw 'Wrong lab state.' }
$env:AZ104_SUBSCRIPTION_ID = $state.subscriptionId
Assert-LabOwnership -ResourceGroup $state.resourceGroup -LabId 'p05'
$enabled = Invoke-Az monitor autoscale show -g $state.resourceGroup -n (Get-LabOutput -State $state -Name 'autoscaleName') --query enabled -o tsv
Write-Host "Infrastructure ready; autoscale enabled=$enabled. Cloud-init may need another 2-5 minutes."
Write-Host 'Setup starts no CPU load and performs no scaling. Complete the manual one-to-two baseline first.'
Write-Host 'SSH keys are configured, but there is NO public SSH/NAT endpoint. Use Run Command for the bounded learner load.'
