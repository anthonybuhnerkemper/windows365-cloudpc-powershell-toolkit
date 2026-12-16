#Requires -Version 7.4
#Requires -Modules Microsoft.Graph.Beta.DeviceManagement.Administration
<#
.SYNOPSIS
    Reports every Windows 365 user settings policy: local admin, user reset, restore point
    frequency, user restore and cross region disaster recovery, with the assigned groups.
.DESCRIPTION
    Read-only. User settings decide what the user can do on their own Cloud PC. The report flags
    policies that make users local admins, policies with no assignments, and restore points taken
    less often than -MaxRestorePointHours.
    Requires Connect-MgGraph with CloudPC.Read.All and Group.Read.All (to show group names).
.PARAMETER MaxRestorePointHours
    Flag policies that take restore points less often than this. Defaults to 12.
.PARAMETER OutputFolder
    Folder for CSV output. Defaults to ./output.
.EXAMPLE
    ./Get-W365UserSettingReport.ps1
.EXAMPLE
    ./Get-W365UserSettingReport.ps1 -MaxRestorePointHours 6
#>
[CmdletBinding()]
param(
    [ValidateRange(1, 24)][int]$MaxRestorePointHours = 12,
    [string]$OutputFolder = (Join-Path (Get-Location) 'output')
)
$ErrorActionPreference = 'Stop'
if (-not (Get-MgContext)) { throw 'Not connected. Run Connect-M365Admin -Service Graph first.' }
New-Item -ItemType Directory -Path $OutputFolder -Force | Out-Null

$groupNames = @{}
function Get-GroupDisplayName {
    param([string]$Id)
    if (-not $Id) { return $null }
    if (-not $groupNames.ContainsKey($Id)) {
        try { $groupNames[$Id] = (Invoke-MgGraphRequest -Method GET -Uri "https://graph.microsoft.com/v1.0/groups/$($Id)?`$select=displayName").displayName }
        catch { $groupNames[$Id] = "(not found: $Id)" }
    }
    $groupNames[$Id]
}

# frequencyType values map to hours. Older tenants return frequencyInHours instead.
$typeHours = @{ fourHours = 4; sixHours = 6; twelveHours = 12; sixteenHours = 16; twentyFourHours = 24 }

$settings = @(Get-MgBetaDeviceManagementVirtualEndpointUserSetting -All -ExpandProperty assignments)
$rows = foreach ($s in $settings) {
    $rp = $s.RestorePointSetting
    $hours = if ($rp.FrequencyType -and $typeHours.ContainsKey($rp.FrequencyType)) { $typeHours[$rp.FrequencyType] } elseif ($rp.FrequencyInHours) { $rp.FrequencyInHours } else { $null }
    $groups = foreach ($a in @($s.Assignments)) { Get-GroupDisplayName -Id $a.Target.AdditionalProperties['groupId'] }

    $flags = [System.Collections.Generic.List[string]]::new()
    if ($s.LocalAdminEnabled) { $flags.Add('UsersAreLocalAdmin') }
    if (-not @($s.Assignments).Count) { $flags.Add('NotAssigned') }
    if ($hours -and $hours -gt $MaxRestorePointHours) { $flags.Add("RestorePointsEvery${hours}h") }

    [pscustomobject]@{
        Policy                  = $s.DisplayName
        LocalAdminEnabled       = $s.LocalAdminEnabled
        ResetEnabled            = $s.ResetEnabled
        RestorePointEveryHours  = $hours
        UserRestoreEnabled      = $rp.UserRestoreEnabled
        CrossRegionDREnabled    = $s.CrossRegionDisasterRecoverySetting.CrossRegionDisasterRecoveryEnabled
        CrossRegionRestorePoint = $s.CrossRegionDisasterRecoverySetting.MaintainCrossRegionRestorePointEnabled
        AssignedGroups          = ($groups | Sort-Object) -join '; '
        Flags                   = $flags -join '; '
        Created                 = $s.CreatedDateTime
        LastModified            = $s.LastModifiedDateTime
        PolicyId                = $s.Id
    }
}

$file = Join-Path $OutputFolder "W365UserSettings-$(Get-Date -Format 'yyyyMMdd-HHmm').csv"
$rows | Sort-Object Policy | Export-Csv -Path $file -NoTypeInformation
$rows | Select-Object Policy, LocalAdminEnabled, RestorePointEveryHours, UserRestoreEnabled, Flags | Format-Table -AutoSize | Out-String | Write-Information -InformationAction Continue
Write-Information "User settings policies: $(@($rows).Count). CSV: $file" -InformationAction Continue
