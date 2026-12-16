#Requires -Version 7.4
#Requires -Modules Microsoft.Graph.Beta.DeviceManagement.Administration
<#
.SYNOPSIS
    Finds Cloud PCs that are never used, idle or barely used, so you can reclaim the licenses.
.DESCRIPTION
    Read-only. Pulls the Windows 365 total aggregated remote connection report (the data behind the
    Cloud PC utilization report in Intune) and joins it with the Cloud PC inventory. Each Cloud PC
    gets a Usage value:
      NeverUsed  no sign in on record
      Idle       no sign in for -IdleDays or more
      LowUsage   fewer than -LowUsageHours of use in the report window
      Active     everything else (only in the CSV with -IncludeActive)
    Talk to the user and their manager before you take a Cloud PC away.
    Requires Connect-MgGraph with CloudPC.Read.All.
.PARAMETER IdleDays
    Days since the last sign in that count as idle. Defaults to 30.
.PARAMETER LowUsageHours
    Total hours of use below which a Cloud PC counts as low usage. Defaults to 5.
.PARAMETER IncludeActive
    Also write active Cloud PCs to the CSV.
.PARAMETER OutputFolder
    Folder for CSV output. Defaults to ./output.
.EXAMPLE
    ./Get-W365IdleCloudPcReport.ps1
.EXAMPLE
    ./Get-W365IdleCloudPcReport.ps1 -IdleDays 14 -LowUsageHours 10
#>
[CmdletBinding()]
param(
    [ValidateRange(1, 365)][int]$IdleDays = 30,
    [ValidateRange(0, 1000)][double]$LowUsageHours = 5,
    [switch]$IncludeActive,
    [string]$OutputFolder = (Join-Path (Get-Location) 'output')
)
$ErrorActionPreference = 'Stop'
if (-not (Get-MgContext)) { throw 'Not connected. Run Connect-M365Admin -Service Graph first.' }
New-Item -ItemType Directory -Path $OutputFolder -Force | Out-Null

# The report API returns a file with a Schema (column names) and Values (rows), paged with top and skip.
function Get-CloudPcReportRow {
    param([string]$ReportName, [string[]]$Select, [int]$PageSize = 1000)
    $skip = 0
    do {
        $tmp = [System.IO.Path]::GetTempFileName()
        try {
            $body = @{ top = $PageSize; skip = $skip; select = $Select; filter = ''; search = '' } | ConvertTo-Json
            Invoke-MgGraphRequest -Method POST -Uri "https://graph.microsoft.com/beta/deviceManagement/virtualEndpoint/reports/$ReportName" `
                -Body $body -ContentType 'application/json' -OutputFilePath $tmp | Out-Null
            $report = Get-Content -Path $tmp -Raw | ConvertFrom-Json
        }
        finally { Remove-Item -Path $tmp -Force -ErrorAction SilentlyContinue }
        $cols = @($report.Schema.Column)
        $values = @($report.Values)
        foreach ($v in $values) {
            $row = [ordered]@{}
            for ($i = 0; $i -lt $cols.Count; $i++) { $row[$cols[$i]] = $v[$i] }
            [pscustomobject]$row
        }
        $skip += $values.Count
    } while ($values.Count -eq $PageSize -and $skip -lt [int]$report.TotalRowCount)
}

$usage = @{}
$report = Get-CloudPcReportRow -ReportName 'getTotalAggregatedRemoteConnectionReports' `
    -Select 'CloudPcId', 'ManagedDeviceName', 'UserPrincipalName', 'TotalUsageInHour', 'DaysSinceLastSignIn'
foreach ($r in @($report)) { if ($r.CloudPcId) { $usage[$r.CloudPcId] = $r } }

$now = (Get-Date).ToUniversalTime()
$rows = foreach ($c in @(Get-MgBetaDeviceManagementVirtualEndpointCloudPc -All)) {
    if ($c.Status -notin 'provisioned', 'provisionedWithWarnings') { continue }
    $u = $usage[$c.Id]
    $days = if ($u -and "$($u.DaysSinceLastSignIn)" -ne '') { [int]$u.DaysSinceLastSignIn }
    elseif ($c.LastLoginResult.Time) { [int]($now - $c.LastLoginResult.Time.ToUniversalTime()).TotalDays }
    else { $null }
    $hours = if ($u -and "$($u.TotalUsageInHour)" -ne '') { [math]::Round([double]$u.TotalUsageInHour, 1) } else { 0 }

    $state = if ($null -eq $days) { 'NeverUsed' }
    elseif ($days -ge $IdleDays) { 'Idle' }
    elseif ($hours -lt $LowUsageHours) { 'LowUsage' }
    else { 'Active' }
    if ($state -eq 'Active' -and -not $IncludeActive) { continue }

    [pscustomobject]@{
        Usage              = $state
        ManagedDeviceName  = $c.ManagedDeviceName
        UserPrincipalName  = $c.UserPrincipalName
        DaysSinceSignIn    = $days
        TotalUsageHours    = $hours
        ServicePlan        = $c.ServicePlanName
        ProvisioningPolicy = $c.ProvisioningPolicyName
        ProvisioningType   = $c.ProvisioningType
        CloudPcId          = $c.Id
    }
}

$file = Join-Path $OutputFolder "W365IdleCloudPcs-$(Get-Date -Format 'yyyyMMdd-HHmm').csv"
$rows | Sort-Object Usage, @{ Expression = 'DaysSinceSignIn'; Descending = $true }, ManagedDeviceName | Export-Csv -Path $file -NoTypeInformation
$rows | Group-Object Usage | Select-Object Count, Name | Format-Table -AutoSize | Out-String | Write-Information -InformationAction Continue
$rows | Where-Object Usage -NE 'Active' | Group-Object ServicePlan | Sort-Object Count -Descending | Select-Object Count, @{ n = 'ServicePlan (reclaim candidates)'; e = 'Name' } | Format-Table -AutoSize | Out-String | Write-Information -InformationAction Continue
Write-Information "Rows: $(@($rows).Count). CSV: $file" -InformationAction Continue
