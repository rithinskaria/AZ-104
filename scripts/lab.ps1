#Requires -Version 7.3
[CmdletBinding()]
param(
    [ValidateSet('Deploy', 'Verify', 'Cleanup')][string]$Action = 'Deploy',
    [string]$LabDirectory,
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
Set-StrictMode -Version 3.0
$PSNativeCommandArgumentPassing = if ($IsWindows) { 'Windows' } else { 'Standard' }
$PSNativeCommandUseErrorActionPreference = $false
if ([string]::IsNullOrWhiteSpace($ResourceGroup)) { throw 'Choose a dedicated -ResourceGroup. Existing course groups are never guessed.' }
if (-not (Test-Path -LiteralPath $LabDirectory -PathType Container)) { throw 'Lab directory does not exist.' }
if ($IsWindows -and $LabDirectory -match '[&^%]') { throw 'Move the repository to a path without &, ^ or % for Azure CLI on Windows.' }
if (-not (Get-Command az -ErrorAction SilentlyContinue)) { throw 'Azure CLI is missing. See docs/getting-started.md.' }
Import-Module (Join-Path $PSScriptRoot 'Az104.Common.psm1') -Force
$manifestPath = Join-Path $LabDirectory 'lab.json'
$templatePath = Join-Path $LabDirectory 'infra/main.bicep'
if (-not (Test-Path -LiteralPath $manifestPath) -or -not (Test-Path -LiteralPath $templatePath)) { throw 'Missing lab.json or infra/main.bicep.' }
$manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json -AsHashtable
if ($manifest.id -notmatch '^[a-z0-9-]+$') { throw 'Invalid lab ID in lab.json.' }
if (-not $PSBoundParameters.ContainsKey('Location')) {
    $Location = if ($manifest.Contains('defaultLocation')) { $manifest.defaultLocation } else { 'eastus' }
}
if ($Location -cnotmatch '^[a-z][a-z0-9]+$') { throw 'Use a canonical Azure region code, such as eastus2.' }
if ($Action -eq 'Deploy' -and -not $WhatIf -and $manifest.paid -and -not $AllowPaid) {
    throw 'This lab has a paid-SKU gate. Review its README and add -AllowPaid to deploy.'
}
$accountArguments = @('account', 'show', '--query', 'id', '--output', 'tsv', '--only-show-errors')
if ($Subscription) { $accountArguments += @('--subscription', $Subscription) }
$activeSubscription = (& az @accountArguments) -join ''
if ($LASTEXITCODE -ne 0 -or -not $activeSubscription.Trim()) { throw "Sign in with 'az login' and select the intended subscription." }
$env:AZ104_SUBSCRIPTION_ID = $activeSubscription.Trim()
$env:AZ104_LAB_ID = $manifest.id
$env:AZ104_RESOURCE_GROUP = $ResourceGroup
$env:AZ104_LOCATION = $Location
$statePath = Join-Path $LabDirectory '.lab-state.json'
$env:AZ104_STATE_PATH = $statePath
$keyPath = Join-Path $HOME ".ssh/az104-$($manifest.id)"
$env:AZ104_SSH_PRIVATE_KEY = $keyPath
$deploymentName = 'az104-lab'
Write-Host "Lab: $($manifest.id) | Subscription: $activeSubscription | Resource group: $ResourceGroup"

if ($WhatIf -and $Action -ne 'Deploy') {
    Assert-LabOwnership -ResourceGroup $ResourceGroup -LabId $manifest.id
    Write-Host "$Action preview only. No hooks, deletion or resource changes were run."
    return
}

function Save-State($Outputs) {
    $state = @{
        schemaVersion = 1; labId = $manifest.id; resourceGroup = $ResourceGroup
        subscriptionId = $env:AZ104_SUBSCRIPTION_ID; location = $Location
        deploymentName = $deploymentName; outputs = $Outputs
    }
    [System.IO.File]::WriteAllText($statePath, (ConvertTo-Json -InputObject $state -Depth 40))
    return $state
}
if ($Action -eq 'Cleanup') {
    if (-not $Yes) { throw 'Cleanup requires -Yes after reviewing the resource-group name.' }
    Assert-LabOwnership -ResourceGroup $ResourceGroup -LabId $manifest.id
    Invoke-Az group delete --name $ResourceGroup --yes --output none | Out-Null
    $exists = ((Invoke-Az group exists --name $ResourceGroup --output tsv) -join '').Trim()
    if ($exists -ne 'false') { throw 'Azure has not confirmed resource-group deletion.' }
    if (Test-Path -LiteralPath $statePath) { Remove-Item -LiteralPath $statePath -Force }
    Write-Host "Deleted only the owned lab group: $ResourceGroup"
    return
}
if ($Action -eq 'Verify') {
    Assert-LabOwnership -ResourceGroup $ResourceGroup -LabId $manifest.id
    $deployment = ((Invoke-Az deployment group show --resource-group $ResourceGroup --name $deploymentName --output json) -join "`n") | ConvertFrom-Json -AsHashtable
    if ($deployment.properties.provisioningState -ne 'Succeeded') { throw 'The infrastructure deployment is not Succeeded.' }
    if (-not $deployment.properties.Contains('parameters') -or
        -not $deployment.properties.parameters.Contains('location') -or
        -not $deployment.properties.parameters.location.value) {
        throw 'Deployment has no location parameter. Verify a deployment made with the supported entry point.'
    }
    $Location = $deployment.properties.parameters.location.value
    $env:AZ104_LOCATION = $Location
    $state = Save-State $deployment.properties.outputs
    $hook = Join-Path $LabDirectory 'verify-scenario.ps1'
    if (Test-Path -LiteralPath $hook) { & $hook -StatePath $statePath }
    else { Write-Host 'Infrastructure verified. Complete the learner outcome checks in README.md; no live scenario result is inferred.' }
    Write-LabOutputs -State $state -KeyPath $keyPath
    return
}

$temporary = Join-Path ([System.IO.Path]::GetTempPath()) "az104-$([guid]::NewGuid().ToString('N'))"
New-Item -ItemType Directory -Path $temporary | Out-Null
$wrapperPath = $null
try {
    $compiledPath = Join-Path $temporary 'template.json'
    & az bicep build --file $templatePath --outfile $compiledPath --only-show-errors
    if ($LASTEXITCODE -ne 0) { throw 'Bicep compilation failed.' }
    $compiled = Get-Content -LiteralPath $compiledPath -Raw | ConvertFrom-Json -AsHashtable
    $declared = if ($compiled.Contains('parameters')) { $compiled.parameters } else { @{} }
    $custom = @{}
    if ($ParametersFile) {
        $document = Get-Content -LiteralPath $ParametersFile -Raw | ConvertFrom-Json -AsHashtable
        if (-not $document.Contains('parameters')) { throw 'Use ARM parameter JSON with a parameters object.' }
        $custom = $document.parameters
        foreach ($name in $custom.Keys) {
            if (-not $declared.Contains($name)) { throw "Unknown custom parameter '$name'." }
            if (-not $custom[$name].Contains('value')) { throw "Parameter '$name' requires a value." }
        }
    }
    $publicKey = ''
    if ($manifest.requiresSsh) {
        if (-not (Get-Command ssh-keygen -ErrorAction SilentlyContinue)) { throw 'OpenSSH ssh-keygen is missing.' }
        if ($WhatIf -and -not (Test-Path -LiteralPath $keyPath) -and -not (Test-Path -LiteralPath "$keyPath.pub")) {
            $keyPath = Join-Path $temporary 'preview-key'
        }
        if (-not (Test-Path -LiteralPath $keyPath) -and -not (Test-Path -LiteralPath "$keyPath.pub")) {
            New-Item -ItemType Directory -Path (Split-Path $keyPath) -Force | Out-Null
            & ssh-keygen -q -t rsa -b 3072 -N '' -f $keyPath
            if ($LASTEXITCODE -ne 0) { throw 'SSH key generation failed.' }
        }
        if (-not (Test-Path -LiteralPath $keyPath -PathType Leaf) -or -not (Test-Path -LiteralPath "$keyPath.pub" -PathType Leaf)) {
            throw "Incomplete key pair: $keyPath. Existing files are never overwritten."
        }
        & ssh-keygen -l -f "$keyPath.pub" | Out-Null
        if ($LASTEXITCODE -ne 0) { throw 'SSH public key is invalid.' }
        $publicKey = (Get-Content -LiteralPath "$keyPath.pub" -Raw).Trim()
    }
    if ($declared.Contains('allowedSshIp') -or $declared.Contains('allowedSourceIp')) {
        if ([string]::IsNullOrWhiteSpace($AllowedSshIp)) {
            $AllowedSshIp = ([string](Invoke-RestMethod -Uri 'https://api4.ipify.org' -TimeoutSec 15)).Trim()
        }
        Assert-CanonicalSshIp -Address $AllowedSshIp
    }
    $operator = ''
    if ($declared.Contains('operatorObjectId') -or $declared.Contains('uploaderObjectId')) {
        $operator = ((Invoke-Az rest --method get --url https://graph.microsoft.com/v1.0/me --query id --output tsv) -join '').Trim()
        if (-not $operator) { throw 'This lab requires an interactive Azure user for its initial data-plane role.' }
    }
    $automatic = @{
        location = $Location; namePrefix = "az104-$($manifest.id)"; labId = $manifest.id
        tags = @{ 'az104-managed' = 'learning-labs'; 'az104-lab' = $manifest.id }
        adminPublicKey = $publicKey; sshPublicKey = $publicKey
        allowedSshIp = $AllowedSshIp; allowedSourceIp = $AllowedSshIp
        operatorObjectId = $operator; uploaderObjectId = $operator
    }
    if ($VmSize) { $automatic.vmSize = $VmSize }
    $values = @{}
    foreach ($name in $automatic.Keys) { if ($declared.Contains($name)) { $values[$name] = @{ value = $automatic[$name] } } }
    foreach ($name in $custom.Keys) {
        if ($name -in 'adminPublicKey', 'sshPublicKey', 'operatorObjectId', 'uploaderObjectId' -and
            $custom[$name].value -cne $automatic[$name]) {
            throw 'SSH keys and fixture operator IDs are managed by the entry point; do not override them in parameter files.'
        }
        $values[$name] = $custom[$name]
    }
    foreach ($name in $declared.Keys) {
        if (-not $declared[$name].Contains('defaultValue') -and -not $values.Contains($name)) { throw "Missing required template parameter '$name'." }
    }
    if ($values.Contains('location')) {
        $Location = $values.location.value
        if ($Location -cnotmatch '^[a-z][a-z0-9]+$') { throw 'Use a canonical Azure region code, such as eastus2.' }
        $env:AZ104_LOCATION = $Location
    }
    foreach ($name in 'allowedSshIp', 'allowedSourceIp') {
        if ($values.Contains($name)) { Assert-CanonicalSshIp -Address $values[$name].value }
    }
    $parametersPath = Join-Path $temporary 'parameters.json'
    [System.IO.File]::WriteAllText($parametersPath, (ConvertTo-Json -InputObject @{ parameters = $values } -Depth 40))
    if (-not $IsWindows) {
        [System.IO.File]::SetUnixFileMode($parametersPath, [System.IO.UnixFileMode]'UserRead, UserWrite')
    }
    if ($WhatIf) {
        $wrapperPath = Join-Path (Split-Path $templatePath) ".what-if-$([guid]::NewGuid().ToString('N')).bicep"
        $lines = @(
            "targetScope = 'subscription'", 'param resourceGroupName string', 'param deploymentLocation string'
        )
        foreach ($name in ($values.Keys | Sort-Object)) {
            if ($name -notmatch '^[A-Za-z_][A-Za-z0-9_]*$') { throw "Unsupported parameter identifier '$name'." }
            $kind = $declared[$name].type.ToLowerInvariant()
            if ($kind -eq 'securestring') { $lines += '@secure()'; $kind = 'string' }
            elseif ($kind -eq 'secureobject') { $lines += '@secure()'; $kind = 'object' }
            elseif ($kind -notin 'string', 'object', 'array', 'bool', 'int') { throw "Unsupported parameter type '$kind'." }
            $lines += "param p_$name $kind"
        }
        $lines += @(
            "resource group 'Microsoft.Resources/resourceGroups@2024-03-01' = {",
            '  name: resourceGroupName', '  location: deploymentLocation', '  tags: {',
            "    'az104-managed': 'learning-labs'", "    'az104-lab': '$($manifest.id)'", '  }', '}',
            "module lab './main.bicep' = {", '  scope: resourceGroup(resourceGroupName)', '  params: {'
        )
        foreach ($name in ($values.Keys | Sort-Object)) {
            if ($name -notmatch '^[A-Za-z_][A-Za-z0-9_]*$') { throw "Unsupported parameter identifier '$name'." }
            $lines += "    ${name}: p_$name"
        }
        $lines += @('  }', '  dependsOn: [group]', '}')
        [System.IO.File]::WriteAllText($wrapperPath, ($lines -join "`n"))
        $previewValues = @{
            resourceGroupName = @{ value = $ResourceGroup }
            deploymentLocation = @{ value = $Location }
        }
        foreach ($name in $values.Keys) { $previewValues["p_$name"] = $values[$name] }
        $previewPath = Join-Path $temporary 'preview.json'
        [System.IO.File]::WriteAllText($previewPath, (ConvertTo-Json -InputObject @{ parameters = $previewValues } -Depth 40))
        if (-not $IsWindows) { [System.IO.File]::SetUnixFileMode($previewPath, [System.IO.UnixFileMode]'UserRead, UserWrite') }
        Invoke-Az deployment sub what-if --name "az104-preview-$($manifest.id)" --location $Location --template-file $wrapperPath --parameters "@$previewPath"
        Write-Host 'What-if finished. No deployment, resource-group creation or fixture hook was run.'
        return
    }
    $exists = ((Invoke-Az group exists --name $ResourceGroup --output tsv) -join '').Trim()
    if ($exists -eq 'true') { Assert-LabOwnership -ResourceGroup $ResourceGroup -LabId $manifest.id }
    elseif ($exists -eq 'false') {
        Invoke-Az group create --name $ResourceGroup --location $Location --tags az104-managed=learning-labs "az104-lab=$($manifest.id)" --output none | Out-Null
    }
    else { throw "Unexpected group-exists response: $exists" }
    Invoke-Az deployment group what-if --resource-group $ResourceGroup --template-file $compiledPath --parameters "@$parametersPath" --result-format ResourceIdOnly
    $outputs = ((Invoke-Az deployment group create --name $deploymentName --resource-group $ResourceGroup --template-file $compiledPath --parameters "@$parametersPath" --query properties.outputs --output json) -join "`n") | ConvertFrom-Json -AsHashtable
    $state = Save-State $outputs
    $hook = Join-Path $LabDirectory 'after-deploy.ps1'
    if (Test-Path -LiteralPath $hook) { & $hook -StatePath $statePath }
    Write-Host 'Infrastructure deployed. Follow README.md for the learner tasks.'
    Write-LabOutputs -State $state -KeyPath $keyPath
}
finally {
    if ($wrapperPath -and (Test-Path -LiteralPath $wrapperPath)) { Remove-Item -LiteralPath $wrapperPath -Force }
    foreach ($name in 'template.json', 'parameters.json', 'preview.json', 'preview-key', 'preview-key.pub') {
        $path = Join-Path $temporary $name
        if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Force }
    }
    Remove-Item -LiteralPath $temporary -Force
}
