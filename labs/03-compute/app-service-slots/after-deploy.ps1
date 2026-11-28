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
$temporary = Join-Path ([System.IO.Path]::GetTempPath()) "az104-p08-$([guid]::NewGuid().ToString('N'))"
New-Item -ItemType Directory -Path $temporary | Out-Null
try {
    foreach ($version in @('v1', 'v2')) {
        $files = @(
            (Join-Path $PSScriptRoot "samples/$version/default.aspx"),
            (Join-Path $PSScriptRoot 'samples/web.config')
        )
        Compress-Archive -LiteralPath $files -DestinationPath (Join-Path $temporary "$version.zip") -CompressionLevel Optimal
    }
    # Disabled SCM basic auth forces Entra authentication (Azure CLI >= 2.48.1).
    Invoke-Az webapp deploy -g $state.resourceGroup -n $app --type zip --src-path (Join-Path $temporary 'v1.zip') --clean true --restart true --timeout 600000 -o none | Out-Null
    Invoke-Az webapp deploy -g $state.resourceGroup -n $app --slot staging --type zip --src-path (Join-Path $temporary 'v2.zip') --clean true --restart true --timeout 600000 -o none | Out-Null
    Write-Host 'Prepared v1 in production and v2 in staging using Entra-authenticated ZIP deployment.'
    Write-Host 'Temporary ZIPs are removed on exit. Warmup, swap and rollback are learner tasks, NOT setup.'
}
finally {
    foreach ($version in @('v1', 'v2')) {
        $archive = Join-Path $temporary "$version.zip"
        if (Test-Path -LiteralPath $archive) { Remove-Item -LiteralPath $archive -Force }
    }
    Remove-Item -LiteralPath $temporary -Force
}
