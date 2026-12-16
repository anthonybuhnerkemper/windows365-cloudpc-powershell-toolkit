#Requires -Version 7.4
#Requires -Modules Microsoft.Graph.Beta.DeviceManagement.Administration
<#
.SYNOPSIS
    Reports Cloud PC restore points (snapshots): how many each Cloud PC has, the newest and oldest,
    and which Cloud PCs have no recent restore point.
.DESCRIPTION
    Read-only. Writes two CSV files: every snapshot, and one row per Cloud PC with a
    RestorePointOk flag. Restore points are taken on the schedule set in the user settings
    policy (see Get-W365UserSettingReport.ps1). Manual snapshots show as SnapshotType manual.
    Shared (frontline shared) Cloud PCs are left out.
    Requires Connect-MgGraph with CloudPC.Read.All.
.PARAMETER StaleHours
    A Cloud PC whose newest ready restore point is older than this is flagged. Defaults to 24.
.PARAMETER UserPrincipalName
    Only include Cloud PCs for these users.
.PARAMETER OutputFolder
    Folder for CSV output. Defaults to ./output.
.EXAMPLE
    ./Get-W365SnapshotReport.ps1
.EXAMPLE
    ./Get-W365SnapshotReport.ps1 -UserPrincipalName user1@contoso.com -StaleHours 12
#>
[CmdletBinding()]
param(
    [ValidateRange(1, 720)][int]$StaleHours = 24,
    [string[]]$UserPrincipalName,
    [string]$OutputFolder = (Join-Path (Get-Location) 'output')
)
$ErrorActionPreference = 'Stop'
if (-not (Get-MgContext)) { throw 'Not connected. Run Connect-M365Admin -Service Graph first.' }
New-Item -ItemType Directory -Path $OutputFolder -Force | Out-Null

$cloudPcs = @(Get-MgBetaDeviceManagementVirtualEndpointCloudPc -All | Where-Object { $_.ProvisioningType -ne 'shared' -and $_.Status -notin 'notProvisioned', 'provisioning', 'failed', 'deprovisioning' })
if ($UserPrincipalName) { $cloudPcs = @($cloudPcs | Where-Object { $_.UserPrincipalName -in $UserPrincipalName }) }
$byPc = @{}
foreach ($c in $cloudPcs) { $byPc[$c.Id] = $c }

$snapshots = @(Get-MgBetaDeviceManagementVirtualEndpointSnapshot -All | Where-Object { $byPc.ContainsKey($_.CloudPcId) })
$detail = foreach ($s in $snapshots) {
    $c = $byPc[$s.CloudPcId]
    [pscustomobject]@{
        ManagedDeviceName = $c.ManagedDeviceName
        UserPrincipalName = $c.UserPrincipalName
        Created           = $s.CreatedDateTime
        SnapshotType      = $s.SnapshotType
        Status            = $s.Status
        Expires           = $s.ExpirationDateTime
        LastRestored      = $s.LastRestoredDateTime
        SnapshotId        = $s.Id
        CloudPcId         = $s.CloudPcId
    }
}

$now = (Get-Date).ToUniversalTime()
$grouped = @{}
foreach ($d in $detail) { if (-not $grouped.ContainsKey($d.CloudPcId)) { $grouped[$d.CloudPcId] = [System.Collections.Generic.List[object]]::new() }; $grouped[$d.CloudPcId].Add($d) }
$summary = foreach ($c in $cloudPcs) {
    $list = if ($grouped.ContainsKey($c.Id)) { @($grouped[$c.Id]) } else { @() }
    $ready = @($list | Where-Object { $_.Status -eq 'ready' -and $_.Created } | Sort-Object Created)
    $newest = if ($ready) { $ready[-1].Created } else { $null }
    $age = if ($newest) { [math]::Round(($now - $newest.ToUniversalTime()).TotalHours, 1) } else { $null }
    $restored = @($list | Where-Object LastRestored | Sort-Object LastRestored)
    [pscustomobject]@{
        ManagedDeviceName   = $c.ManagedDeviceName
        UserPrincipalName   = $c.UserPrincipalName
        Snapshots           = $list.Count
        Manual              = @($list | Where-Object SnapshotType -EQ 'manual').Count
        NewestReady         = $newest
        OldestReady         = if ($ready) { $ready[0].Created } else { $null }
        HoursSinceNewest    = $age
        LastRestored        = if ($restored) { $restored[-1].LastRestored } else { $null }
        RestorePointOk      = [bool]($null -ne $age -and $age -le $StaleHours)
        CloudPcId           = $c.Id
    }
}

$stamp = Get-Date -Format 'yyyyMMdd-HHmm'
$file = Join-Path $OutputFolder "W365RestorePointSummary-$stamp.csv"
$fileD = Join-Path $OutputFolder "W365Snapshots-$stamp.csv"
$summary | Sort-Object RestorePointOk, ManagedDeviceName | Export-Csv -Path $file -NoTypeInformation
$detail | Sort-Object ManagedDeviceName, Created | Export-Csv -Path $fileD -NoTypeInformation
$bad = @($summary | Where-Object { -not $_.RestorePointOk })
if ($bad) { Write-Warning "$($bad.Count) Cloud PC(s) have no ready restore point in the last $StaleHours hours." }
Write-Information "Cloud PCs: $(@($summary).Count), snapshots: $(@($detail).Count). CSV: $file, $fileD" -InformationAction Continue
