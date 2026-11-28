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
$original = Get-LabOutput -State $state -Name 'dataDiskId'
$recovered = Get-LabOutput -State $state -Name 'recoveredDiskName'
$snapshot = Get-LabOutput -State $state -Name 'snapshotName'
$model = ((Invoke-Az vm show -g $state.resourceGroup -n $vm -o json) -join "`n") | ConvertFrom-Json -AsHashtable
$originalAttachment = @($model.storageProfile.dataDisks | Where-Object { $_.lun -eq 0 -and $_.managedDisk.id -eq $original })
if ($originalAttachment.Count -ne 1) { throw 'Original data disk is no longer at LUN 0.' }
$disks = @(((Invoke-Az disk list -g $state.resourceGroup -o json) -join "`n") | ConvertFrom-Json -AsHashtable)
$snapshots = @(((Invoke-Az snapshot list -g $state.resourceGroup -o json) -join "`n") | ConvertFrom-Json -AsHashtable)
$snap = @($snapshots | Where-Object { $_.name -eq $snapshot })
$copy = @($disks | Where-Object { $_.name -eq $recovered })
if ($snap.Count -eq 0 -or $copy.Count -eq 0) {
    Write-Host 'Infrastructure verified. Scenario PENDING: snapshot and separate recovered disk are learner tasks.'
    return
}
if ($snap.Count -ne 1 -or $snap[0].creationData.sourceResourceId -ne $original) { throw 'Wrong snapshot source.' }
if ($copy.Count -ne 1 -or $copy[0].creationData.sourceResourceId -ne $snap[0].id) { throw 'Wrong recovery disk source.' }
$grown = @($disks | Where-Object { $_.id -eq $original -and $_.diskSizeGb -ge 16 })
if ($grown.Count -ne 1) { throw 'Original disk has not grown to 16 GiB.' }
$attached = @($model.storageProfile.dataDisks | Where-Object { $_.managedDisk.id -eq $copy[0].id -and $_.lun -gt 0 })
if ($attached.Count -ne 1) { throw 'Recovered disk is not attached at a separate nonzero LUN.' }
$key = if ($env:AZ104_SSH_PRIVATE_KEY) { $env:AZ104_SSH_PRIVATE_KEY } else { Join-Path $HOME '.ssh/az104-p04' }
if (-not (Test-Path -LiteralPath $key -PathType Leaf)) { throw 'SSH key missing; checksum NOT verified.' }
$target = Get-LabOutput -State $state -Name 'sshTarget'
Get-Content -LiteralPath (Join-Path $PSScriptRoot 'samples/data-disk.py') -Raw |
    & ssh -o BatchMode=yes -o ConnectTimeout=15 -o StrictHostKeyChecking=accept-new -i $key $target "sudo python3 - verify $($attached[0].lun) $recovered"
if ($LASTEXITCODE -ne 0) { throw 'Guest read-only checksum verification failed.' }
