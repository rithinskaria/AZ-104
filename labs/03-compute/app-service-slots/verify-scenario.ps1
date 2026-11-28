#Requires -Version 7.3
[CmdletBinding()]
param([Parameter(Mandatory)][string]$StatePath)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 3.0
Import-Module (Join-Path $PSScriptRoot '../../../scripts/Az104.Common.psm1') -Force
$state = Read-LabState -Path $StatePath
if ($state.labId -ne 'p08') { throw 'Wrong lab state.' }
$env:AZ104_SUBSCRIPTION_ID = $state.subscriptionId
Assert-LabOwnership -ResourceGroup $state.resourceGroup -LabId 'p08'
$app = Get-LabOutput -State $state -Name 'appName'
$appId = Get-LabOutput -State $state -Name 'appId'
$productionUrl = Get-LabOutput -State $state -Name 'productionUrl'
$stagingUrl = Get-LabOutput -State $state -Name 'stagingUrl'
$actual = ((Invoke-Az webapp show -g $state.resourceGroup -n $app -o json) -join "`n") | ConvertFrom-Json -AsHashtable
if ("https://$($actual.defaultHostName)/" -ne $productionUrl -or -not $actual.httpsOnly) { throw 'Production hostname/HTTPS policy changed.' }
foreach ($slot in @('production', 'staging')) {
    $slotArguments = if ($slot -eq 'staging') { @('--slot', 'staging') } else { @() }
    $scope = if ($slot -eq 'staging') { "$appId/slots/staging" } else { $appId }
    $config = ((Invoke-Az webapp config show -g $state.resourceGroup -n $app @slotArguments -o json) -join "`n") | ConvertFrom-Json -AsHashtable
    $site = ((Invoke-Az webapp show -g $state.resourceGroup -n $app @slotArguments -o json) -join "`n") | ConvertFrom-Json -AsHashtable
    if (-not $site.httpsOnly -or $config.ftpsState -ne 'Disabled' -or
        $config.minTlsVersion -ne '1.2' -or $config.scmMinTlsVersion -ne '1.2') { throw "$slot HTTPS/TLS/FTP policies changed." }
    foreach ($method in @('ftp', 'scm')) {
        $policy = ((Invoke-Az resource show --ids "$scope/basicPublishingCredentialsPolicies/$method" --api-version 2024-11-01 -o json) -join "`n") | ConvertFrom-Json -AsHashtable
        if ($policy.properties.allow -ne $false) { throw "$slot $method basic publishing is enabled." }
    }
}
$sticky = ((Invoke-Az resource show --ids "$appId/config/slotConfigNames" --api-version 2024-11-01 -o json) -join "`n") | ConvertFrom-Json -AsHashtable
if ('LAB_SLOT' -notin $sticky.properties.appSettingNames) { throw 'LAB_SLOT is no longer slot-sticky.' }
$production = (Invoke-WebRequest -Uri $productionUrl -TimeoutSec 60).Content
$staging = (Invoke-WebRequest -Uri $stagingUrl -TimeoutSec 60).Content
if ($production -notmatch '<p id="slot-label">production</p>' -or $staging -notmatch '<p id="slot-label">staging</p>') {
    throw 'Slot-sticky labels do not match their endpoints.'
}
$prodRelease = [regex]::Match($production, 'name="az104-release" content="(v[12])"').Groups[1].Value
$stageRelease = [regex]::Match($staging, 'name="az104-release" content="(v[12])"').Groups[1].Value
switch ("$prodRelease/$stageRelease") {
    'v1/v2' { Write-Host 'Baseline OR rollback observed: production=v1, staging=v2. Swap history is not inferred.' }
    'v2/v1' { Write-Host 'Swapped mapping verified: production=v2, staging=v1.' }
    default { throw "Unexpected release mapping: $prodRelease/$stageRelease." }
}
Write-Host "Verified HTTPS/TLS/basic-auth policies, sticky labels and unchanged production hostname: $productionUrl"
