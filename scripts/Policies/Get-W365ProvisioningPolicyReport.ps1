#Requires -Version 7.4
#Requires -Modules Microsoft.Graph.Beta.DeviceManagement.Administration
<#
.SYNOPSIS
    Reports every Windows 365 provisioning policy: image, join type, network, region, single sign-on,
    assigned groups and how many Cloud PCs it built.
.DESCRIPTION
    Read-only. Writes two CSV files: one row per policy, and one row per group assignment.
    Flags policies with no assignments, no Cloud PCs, single sign-on off, or a network
    connection that is not healthy.
    Requires Connect-MgGraph with CloudPC.Read.All and Group.Read.All (to show group names).
.PARAMETER OutputFolder
    Folder for CSV output. Defaults to ./output.
.EXAMPLE
    ./Get-W365ProvisioningPolicyReport.ps1
#>
[CmdletBinding()]
param(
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

$connections = @{}
foreach ($n in @(Get-MgBetaDeviceManagementVirtualEndpointOnPremiseConnection -All)) { $connections[$n.Id] = $n }

$pcCount = @{}
foreach ($c in @(Get-MgBetaDeviceManagementVirtualEndpointCloudPc -All -Property 'id,provisioningPolicyId,status')) {
    if ($c.ProvisioningPolicyId) { $pcCount[$c.ProvisioningPolicyId] = 1 + [int]$pcCount[$c.ProvisioningPolicyId] }
}

$policies = @(Get-MgBetaDeviceManagementVirtualEndpointProvisioningPolicy -All -ExpandProperty assignments)
$assignmentRows = [System.Collections.Generic.List[object]]::new()
$rows = foreach ($p in $policies) {
    $groups = foreach ($a in @($p.Assignments)) {
        $gid = $a.Target.AdditionalProperties['groupId']
        $name = Get-GroupDisplayName -Id $gid
        $assignmentRows.Add([pscustomobject]@{
                Policy       = $p.DisplayName
                GroupName    = $name
                GroupId      = $gid
                ServicePlan  = $a.Target.AdditionalProperties['servicePlanId']
                AssignmentId = $a.Id
            })
        $name
    }

    $joins = @($p.DomainJoinConfigurations)
    $networks = foreach ($j in $joins) {
        if ($j.OnPremisesConnectionId) {
            $n = $connections[$j.OnPremisesConnectionId]
            if ($n) { "$($n.DisplayName) [$($n.HealthCheckStatus)]" } else { $j.OnPremisesConnectionId }
        }
        elseif ($j.RegionName -or $j.RegionGroup) { "Microsoft hosted ($((@($j.RegionGroup, $j.RegionName) | Where-Object { $_ }) -join '/'))" }
    }

    $flags = [System.Collections.Generic.List[string]]::new()
    if (-not @($p.Assignments).Count) { $flags.Add('NotAssigned') }
    if (-not $pcCount[$p.Id]) { $flags.Add('NoCloudPcs') }
    if ($p.EnableSingleSignOn -eq $false) { $flags.Add('SingleSignOnOff') }
    if ($networks -match '\[(failed|warning)\]') { $flags.Add('NetworkNotHealthy') }

    [pscustomobject]@{
        Policy           = $p.DisplayName
        ProvisioningType = $p.ProvisioningType
        JoinType         = ($joins.DomainJoinType | Sort-Object -Unique) -join '; '
        Network          = $networks -join '; '
        ImageType        = $p.ImageType
        Image            = $p.ImageDisplayName
        SingleSignOn     = $p.EnableSingleSignOn
        Locale           = $p.WindowsSetting.Locale
        NamingTemplate   = $p.CloudPcNamingTemplate
        GracePeriodHours = $p.GracePeriodInHours
        AssignedGroups   = ($groups | Sort-Object) -join '; '
        CloudPcs         = [int]$pcCount[$p.Id]
        Flags            = $flags -join '; '
        Description      = $p.Description
        PolicyId         = $p.Id
    }
}

$stamp = Get-Date -Format 'yyyyMMdd-HHmm'
$file = Join-Path $OutputFolder "W365ProvisioningPolicies-$stamp.csv"
$fileA = Join-Path $OutputFolder "W365ProvisioningPolicyAssignments-$stamp.csv"
$rows | Sort-Object Policy | Export-Csv -Path $file -NoTypeInformation
$assignmentRows | Sort-Object Policy, GroupName | Export-Csv -Path $fileA -NoTypeInformation
$rows | Select-Object Policy, JoinType, CloudPcs, Flags | Format-Table -AutoSize | Out-String | Write-Information -InformationAction Continue
Write-Information "Policies: $(@($rows).Count). CSV: $file, $fileA" -InformationAction Continue
