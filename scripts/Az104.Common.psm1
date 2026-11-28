Set-StrictMode -Version 3.0
function Invoke-Az {
    $arguments = @($args)
    if ($env:AZ104_SUBSCRIPTION_ID -and $arguments[0] -notin 'ad', 'bicep', 'version') {
        $arguments += @('--subscription', $env:AZ104_SUBSCRIPTION_ID)
    }
    $result = & az @arguments --only-show-errors
    if ($LASTEXITCODE -ne 0) {
        throw "Azure CLI failed (exit $LASTEXITCODE) running '$($args[0])'. Review the Azure error above."
    }
    return $result
}
function Read-LabState {
    param([Parameter(Mandatory)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "Lab state is missing: $Path" }
    return Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json -AsHashtable
}
function Get-LabOutput {
    param([Parameter(Mandatory)]$State, [Parameter(Mandatory)][string]$Name)
    if (-not $State.outputs.Contains($Name) -or $null -eq $State.outputs[$Name].value) {
        throw "Missing deployment output '$Name'."
    }
    return $State.outputs[$Name].value
}
function Assert-CanonicalSshIp {
    param([string]$Address)
    $parsed = $null
    if ($Address -notmatch '^\d{1,3}(\.\d{1,3}){3}$' -or
        -not [System.Net.IPAddress]::TryParse($Address, [ref]$parsed) -or
        $parsed.AddressFamily -ne [System.Net.Sockets.AddressFamily]::InterNetwork -or
        $parsed.ToString() -cne $Address) {
        throw 'SSH source must be one canonical IPv4, without CIDR or wildcard.'
    }
}
function Assert-LabOwnership {
    param([string]$ResourceGroup, [string]$LabId)
    $group = ((Invoke-Az group show --name $ResourceGroup --output json) -join "`n") | ConvertFrom-Json -AsHashtable
    if ($group.tags['az104-managed'] -ne 'learning-labs' -or $group.tags['az104-lab'] -ne $LabId) {
        throw "Refusing '$ResourceGroup': its ownership tags do not match this lab."
    }
}
function Write-LabOutputs {
    param($State, [string]$KeyPath)
    foreach ($entry in $State.outputs.GetEnumerator()) {
        $value = if ($entry.Value.value -is [string]) { $entry.Value.value } else { ConvertTo-Json -InputObject $entry.Value.value -Compress -Depth 20 }
        Write-Host "$($entry.Key): $value"
    }
    if ($KeyPath) {
        $targets = @()
        foreach ($name in 'sshTarget', 'clientSshTarget') {
            if ($State.outputs.Contains($name)) { $targets += $State.outputs[$name].value }
        }
        if ($State.outputs.Contains('virtualMachines')) {
            foreach ($vm in $State.outputs.virtualMachines.value) {
                if ($vm.Contains('sshTarget')) { $targets += $vm.sshTarget }
            }
        }
        foreach ($target in $targets) { if ($target) { Write-Host "ssh -i `"$KeyPath`" $target" } }
    }
}
Export-ModuleMember -Function Invoke-Az, Read-LabState, Get-LabOutput, Assert-CanonicalSshIp, Assert-LabOwnership, Write-LabOutputs
