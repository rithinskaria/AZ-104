param([string]$StatePath)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '../../../scripts/Az104.Common.psm1') -Force
$state = Read-LabState -Path $StatePath
$account = Get-LabOutput -State $state -Name storageAccountName
$image = Join-Path $PSScriptRoot 'infra/golden-retriever.jpg'
$PSNativeCommandUseErrorActionPreference = $false
for ($attempt = 1; $attempt -le 30; $attempt++) {
    $errorText = (& az storage blob upload --subscription $state.subscriptionId --account-name $account --container-name images --name golden-retriever.jpg --file $image --content-type image/jpeg --auth-mode login --overwrite --output none --only-show-errors 2>&1 | Out-String)
    if ($LASTEXITCODE -eq 0) { Write-Host 'Uploaded the one CC0 image with Entra authentication.'; return }
    if ($errorText -notmatch 'AuthorizationPermissionMismatch|AuthorizationFailure') { throw "Image upload failed: $errorText" }
    if ($attempt -eq 30) { throw "Storage authorization did not propagate: $errorText" }
    Write-Warning "Waiting for Storage role/network propagation ($attempt/30)."
    Start-Sleep -Seconds 10
}
