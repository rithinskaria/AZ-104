#Requires -Version 7.3
[CmdletBinding()]
param([Parameter(Mandatory)][string]$StatePath)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 3.0
Import-Module (Join-Path $PSScriptRoot '../../../scripts/Az104.Common.psm1') -Force
$state = Read-LabState -Path $StatePath
if ($state.labId -ne 'p09') { throw 'Wrong lab state.' }
$env:AZ104_SUBSCRIPTION_ID = $state.subscriptionId
Assert-LabOwnership -ResourceGroup $state.resourceGroup -LabId 'p09'
$status = ((Invoke-Az vm extension show -g $state.resourceGroup --vm-name (Get-LabOutput -State $state -Name 'vmName') -n AzureMonitorLinuxAgent --query provisioningState -o tsv) -join '').Trim()
if ($status -ne 'Succeeded') { throw 'AMA extension is not Succeeded yet.' }
Write-Host 'AMA infrastructure ready; allow 10-15 minutes for initial DCR download and ingestion.'
Write-Host 'Setup emits NO teaching event/load and adds NO recipients. CPU alert is disabled unless explicitly opted in.'
Write-Host 'Verify Heartbeat, send the one local0.warning event, then enable and exercise the CPU rule manually.'
