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
$vmss = Get-LabOutput -State $state -Name 'vmssName'
$model = ((Invoke-Az vmss show -g $state.resourceGroup -n $vmss -o json) -join "`n") | ConvertFrom-Json -AsHashtable
if ($model.orchestrationMode -ne 'Uniform' -or $model.overprovision -ne $false -or
    $model.sku.capacity -lt 1 -or $model.sku.capacity -gt 2 -or $model.upgradePolicy.mode -ne 'Manual') {
    throw 'VMSS is no longer the bounded Uniform baseline.'
}
foreach ($nic in $model.virtualMachineProfile.networkProfile.networkInterfaceConfigurations) {
    foreach ($ip in $nic.ipConfigurations) {
        if ($ip.Contains('publicIpAddressConfiguration') -and $null -ne $ip.publicIpAddressConfiguration) {
            throw 'Unexpected per-instance public management address.'
        }
    }
}
$instances = @(((Invoke-Az vmss list-instances -g $state.resourceGroup -n $vmss -o json) -join "`n") | ConvertFrom-Json -AsHashtable)
if ($instances.Count -ne $model.sku.capacity) { throw 'Scale operation still converging; retry.' }
foreach ($instance in $instances) {
    if ($instance.provisioningState -ne 'Succeeded' -or -not $instance.osProfile.computerName) { throw 'Instance not provisioned.' }
}
$lb = ((Invoke-Az network lb show -g $state.resourceGroup -n (Get-LabOutput -State $state -Name 'loadBalancerName') -o json) -join "`n") | ConvertFrom-Json -AsHashtable
$http = @($lb.loadBalancingRules | Where-Object { $_.frontendPort -eq 80 -and $_.disableOutboundSnat })
$probes = @($lb.probes | Where-Object { $_.port -eq 80 -and $_.requestPath -eq '/healthz' })
$natPools = @($lb.inboundNatPools | Where-Object { $null -ne $_ })
$natRules = @($lb.inboundNatRules | Where-Object { $null -ne $_ })
if (@($lb.outboundRules).Count -ne 1 -or $http.Count -ne 1 -or $probes.Count -ne 1 -or
    $natPools.Count -gt 0 -or $natRules.Count -gt 0) { throw 'Unexpected LB rules/management NAT.' }
$auto = ((Invoke-Az monitor autoscale show -g $state.resourceGroup -n (Get-LabOutput -State $state -Name 'autoscaleName') -o json) -join "`n") | ConvertFrom-Json -AsHashtable
if (@($auto.profiles).Count -ne 1 -or $auto.profiles[0].capacity.minimum -ne '1' -or
    $auto.profiles[0].capacity.maximum -ne '2' -or $auto.profiles[0].capacity.default -ne '1' -or
    @($auto.profiles[0].rules).Count -ne 2) { throw 'Autoscale bounds/rules changed.' }
$observed = [System.Collections.Generic.HashSet[string]]::new()
$names = @($instances | ForEach-Object { $_.osProfile.computerName })
$url = Get-LabOutput -State $state -Name 'webUrl'
for ($attempt = 0; $attempt -lt 24; $attempt++) {
    $body = Invoke-RestMethod -Uri $url -Headers @{ Connection = 'close' } -TimeoutSec 10 -DisableKeepAlive
    if ($body.course -ne 'AZ-104' -or $body.release -ne 'v1' -or $body.instance -notin $names) {
        throw 'HTTP identity does not match the provisioned course instances.'
    }
    [void]$observed.Add([string]$body.instance)
    if ($observed.Count -ge $model.sku.capacity) { break }
    Start-Sleep -Seconds 1
}
Write-Host "Infrastructure verified: capacity=$($model.sku.capacity), autoscale enabled=$($auto.enabled). Observed: $($observed -join ', ')"
if ($observed.Count -lt $model.sku.capacity) { Write-Host 'Distribution evidence PENDING. LB uses a flow hash, NOT round robin.' }
elseif ($model.sku.capacity -eq 1) { Write-Host 'One-instance baseline observed. Manual scale-out/autoscale history remains a learner task.' }
else { Write-Host 'Two current web instances observed. Inspect autoscale Run history to prove WHY capacity changed.' }
