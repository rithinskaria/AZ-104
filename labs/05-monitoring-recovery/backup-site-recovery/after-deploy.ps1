param([string]$StatePath)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot '../../../scripts/Az104.Common.psm1') -Force
$state = Read-LabState -Path $StatePath
$vm = Get-LabOutput -State $state -Name virtualMachineName
$kernel = '6.8.0-1070-azure'
function Invoke-KernelPreparation {
    $temporary = Join-Path ([System.IO.Path]::GetTempPath()) "az104-kernel-$([guid]::NewGuid().ToString('N')).sh"
    try {
        [System.IO.File]::WriteAllText($temporary, (Get-Content -LiteralPath (Join-Path $PSScriptRoot 'infra/prepare-asr-kernel.sh') -Raw).Replace("`r", ''))
        $result = ((Invoke-Az vm run-command invoke --resource-group $state.resourceGroup --name $vm --command-id RunShellScript --scripts "@$temporary" --output json) -join "`n") | ConvertFrom-Json
        return @($result.value | ForEach-Object { $_.message }) -join "`n"
    }
    finally { if (Test-Path -LiteralPath $temporary) { Remove-Item -LiteralPath $temporary -Force } }
}
$result = Invoke-KernelPreparation
if ($result -match 'AZ104_ASR_REBOOT_REQUIRED:') {
    Write-Host 'Trial-booting the supported kernel; the original kernel remains installed.'
    Invoke-Az vm restart --resource-group $state.resourceGroup --name $vm --output none | Out-Null
    $ready = $false
    for ($attempt = 1; $attempt -le 36; $attempt++) {
        $status = ((Invoke-Az vm get-instance-view --resource-group $state.resourceGroup --name $vm --query 'vmAgent.statuses[0].displayStatus' --output tsv) -join '').Trim()
        if ($status -eq 'Ready') { $ready = $true; break }
        Write-Host "Waiting for the VM agent after reboot ($attempt/36)."
        Start-Sleep -Seconds 5
    }
    if (-not $ready) { throw 'VM agent did not become ready after the trial reboot.' }
    $result = Invoke-KernelPreparation
}
if ($result -notmatch "AZ104_ASR_KERNEL_READY:$([regex]::Escape($kernel))") {
    throw "Running kernel was not verified as $kernel. ASR must not be enabled."
}
Write-Host "Verified running kernel: $kernel. Configure Backup/ASR during the learner tasks."
