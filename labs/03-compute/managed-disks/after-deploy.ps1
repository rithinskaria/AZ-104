#Requires -Version 7.3
[CmdletBinding()]
param([Parameter(Mandatory)][string]$StatePath)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 3.0
Import-Module (Join-Path $PSScriptRoot '../../../scripts/Az104.Common.psm1') -Force
$state = Read-LabState -Path $StatePath
if ($state.labId -ne 'p04') { throw 'Wrong lab state.' }
$env:AZ104_SUBSCRIPTION_ID = $state.subscriptionId
Assert-LabOwnership -ResourceGroup $state.resourceGroup -LabId 'p04'
$vm = Get-LabOutput -State $state -Name 'vmName'
$disk = Get-LabOutput -State $state -Name 'dataDiskName'
$model = ((Invoke-Az vm show --resource-group $state.resourceGroup --name $vm --output json) -join "`n") | ConvertFrom-Json -AsHashtable
$matches = @($model.storageProfile.dataDisks | Where-Object { $_.lun -eq 0 -and $_.name -eq $disk -and $_.diskSizeGb -eq 8 })
if ($matches.Count -ne 1) { throw 'Expected exactly the named 8-GiB data disk at LUN 0.' }
Write-Host 'Infrastructure ready. Setup did NOT format/mount a disk or create a snapshot.'
Write-Host 'Follow README: inspect IMDS + Azure LUN alias, explicitly initialize the blank disk, then snapshot.'
