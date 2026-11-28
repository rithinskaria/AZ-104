#Requires -Version 7.3
[CmdletBinding()]
param(
    [string]$ResourceGroup,
    [string]$Location = 'eastus',
    [string]$Subscription,
    [string]$AllowedSshIp,
    [string]$VmSize,
    [string]$ParametersFile,
    [switch]$WhatIf,
    [switch]$AllowPaid,
    [switch]$Yes
)
$ErrorActionPreference = 'Stop'
& (Join-Path $PSScriptRoot '../../../scripts/lab.ps1') -Action Cleanup -LabDirectory $PSScriptRoot @PSBoundParameters
