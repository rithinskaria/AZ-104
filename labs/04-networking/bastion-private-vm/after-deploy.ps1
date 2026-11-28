#Requires -Version 7.3
[CmdletBinding()]
param([Parameter(Mandatory)][string]$StatePath)
$ErrorActionPreference = 'Stop'
& (Join-Path $PSScriptRoot 'verify-scenario.ps1') -StatePath $StatePath
Write-Host 'No packages, NAT, public IP, portal session or paid Bastion SKU was added by setup.'
Write-Host 'Connect in the portal using the generated private key, as described in README.md.'
