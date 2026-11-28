#Requires -Version 7.3
[CmdletBinding()]
param([Parameter(Mandatory)][string]$StatePath)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 3.0
Import-Module (Join-Path $PSScriptRoot '../../../scripts/Az104.Common.psm1') -Force
$state = Read-LabState -Path $StatePath
if ($state.labId -ne 'p09') { throw 'Wrong lab state.' }
$env:AZ104_SUBSCRIPTION_ID = $state.subscriptionId
Assert-LabOwnership -ResourceGroup $state.resourceGroup -LabId 'p09'
$vmId = Get-LabOutput -State $state -Name 'vmId'
$dcrId = Get-LabOutput -State $state -Name 'dcrId'
$vm = ((Invoke-Az vm show -g $state.resourceGroup -n (Get-LabOutput -State $state -Name 'vmName') -o json) -join "`n") | ConvertFrom-Json -AsHashtable
if ($vm.identity.type -notlike '*SystemAssigned*') { throw 'VM system identity missing.' }
$status = ((Invoke-Az vm extension show -g $state.resourceGroup --vm-name (Get-LabOutput -State $state -Name 'vmName') -n AzureMonitorLinuxAgent --query provisioningState -o tsv) -join '').Trim()
if ($status -ne 'Succeeded') { throw 'AMA extension not Succeeded.' }
$dcr = ((Invoke-Az resource show --ids $dcrId --api-version 2023-03-11 -o json) -join "`n") | ConvertFrom-Json -AsHashtable
$sources = $dcr.properties.dataSources
if (@($sources.syslog).Count -ne 1 -or ($sources.syslog[0].facilityNames -join ',') -ne 'local0' -or
    ($sources.syslog[0].streams -join ',') -ne 'Microsoft-Syslog' -or
    ($sources.syslog[0].logLevels -join ',') -ne 'Warning,Error,Critical,Alert,Emergency') { throw 'DCR is not the narrow lesson configuration.' }
foreach ($extra in @('performanceCounters', 'logFiles', 'extensions')) {
    if ($sources.Contains($extra) -and @($sources[$extra]).Count -gt 0) { throw 'Unexpected extra ingestion source.' }
}
$association = ((Invoke-Az resource show --ids "$vmId/providers/Microsoft.Insights/dataCollectionRuleAssociations/p09-syslog" --api-version 2023-03-11 -o json) -join "`n") | ConvertFrom-Json -AsHashtable
if ($association.properties.dataCollectionRuleId -ne $dcrId) { throw 'DCR association points elsewhere.' }
$workspace = ((Invoke-Az monitor log-analytics workspace show -g $state.resourceGroup -n (Get-LabOutput -State $state -Name 'workspaceName') -o json) -join "`n") | ConvertFrom-Json -AsHashtable
if ($workspace.sku.name -ne 'PerGB2018' -or $workspace.retentionInDays -ne 30 -or $workspace.workspaceCapping.dailyQuotaGb -ne 0.1) { throw 'Workspace retention/cap/SKU changed.' }
$heartbeatQuery = "union isfuzzy=true Heartbeat, (datatable(TimeGenerated:datetime, _ResourceId:string, Category:string)[]) | where TimeGenerated > ago(30m) and _ResourceId =~ '$vmId' and Category == 'Azure Monitor Agent' | count"
$syslogQuery = "union isfuzzy=true Syslog, (datatable(TimeGenerated:datetime, _ResourceId:string, Facility:string, ProcessName:string, SyslogMessage:string)[]) | where TimeGenerated > ago(30m) and _ResourceId =~ '$vmId' and Facility == 'local0' and ProcessName == 'AZ104P09' and SyslogMessage contains 'az104-p09-checkpoint' | count"
$customerId = Get-LabOutput -State $state -Name 'workspaceCustomerId'
$queryUrl = "https://api.loganalytics.azure.com/v1/workspaces/$customerId/query"
$heartbeatBody = @{ query = $heartbeatQuery; timespan = 'PT30M' } | ConvertTo-Json -Compress
$eventBody = @{ query = $syslogQuery; timespan = 'PT30M' } | ConvertTo-Json -Compress
# POST to the Logs QUERY endpoint is a read. No optional CLI extension is needed.
$queryFile = [System.IO.Path]::GetTempFileName()
try {
    # @file also avoids az.cmd/PowerShell JSON-quote differences on Windows.
    [System.IO.File]::WriteAllText($queryFile, $heartbeatBody)
    if (-not $IsWindows) { [System.IO.File]::SetUnixFileMode($queryFile, [System.IO.UnixFileMode]'UserRead, UserWrite') }
    $heartbeatResult = ((Invoke-Az rest --method post --url $queryUrl --resource https://api.loganalytics.io --body "@$queryFile" -o json) -join "`n") | ConvertFrom-Json -AsHashtable
    [System.IO.File]::WriteAllText($queryFile, $eventBody)
    $eventResult = ((Invoke-Az rest --method post --url $queryUrl --resource https://api.loganalytics.io --body "@$queryFile" -o json) -join "`n") | ConvertFrom-Json -AsHashtable
}
finally {
    if (Test-Path -LiteralPath $queryFile) { Remove-Item -LiteralPath $queryFile -Force }
}
$heartbeat = [string]$heartbeatResult.tables[0].rows[0][0]
$events = [string]$eventResult.tables[0].rows[0][0]
if ($heartbeat -notmatch '^\d+$' -or $events -notmatch '^\d+$') { throw 'Unexpected KQL count result; no ingestion claim made.' }
$enabled = Invoke-Az monitor metrics alert show -g $state.resourceGroup -n (Get-LabOutput -State $state -Name 'cpuAlertName') --query enabled -o tsv
Write-Host "Infrastructure verified. Last 30 min: AMA Heartbeat=$heartbeat, course Syslog=$events; CPU rule enabled=$enabled."
if ([int]$heartbeat -gt 0 -and [int]$events -gt 0) { Write-Host 'Guest ingestion VERIFIED. Fired/Resolved and optional notification/suppression evidence remain manual.' }
else { Write-Host 'Guest ingestion PENDING: wait/check AMA + DCR/rsyslog and emit the learner event. No live outcome is inferred.' }
