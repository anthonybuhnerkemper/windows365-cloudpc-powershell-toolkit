#Requires -Version 7.4
#Requires -Modules Microsoft.Graph.Beta.DeviceManagement.Administration
<#
.SYNOPSIS
    Lists Cloud PCs that failed to provision, provisioned with warnings, sit in the grace period
    or have a failed remote action, with a suggested next step for each.
.DESCRIPTION
    Read-only. A Cloud PC goes into the grace period when its user loses the Windows 365 license
    or leaves the provisioning policy group. After the grace period (7 days by default) the
    Cloud PC is deprovisioned and its data is gone, so the report shows the hours left.
    Requires Connect-MgGraph with CloudPC.Read.All.
.PARAMETER GraceEndingWithinHours
    Only include grace period Cloud PCs that end within this many hours. All of them when omitted.
.PARAMETER OutputFolder
    Folder for CSV output. Defaults to ./output.
.EXAMPLE
    ./Get-W365ProvisioningIssueReport.ps1
.EXAMPLE
    ./Get-W365ProvisioningIssueReport.ps1 -GraceEndingWithinHours 48
#>
[CmdletBinding()]
param(
    [ValidateRange(1, 720)][int]$GraceEndingWithinHours,
    [string]$OutputFolder = (Join-Path (Get-Location) 'output')
)
$ErrorActionPreference = 'Stop'
if (-not (Get-MgContext)) { throw 'Not connected. Run Connect-M365Admin -Service Graph first.' }
New-Item -ItemType Directory -Path $OutputFolder -Force | Out-Null

$next = @{
    failed                  = 'Read the status code. Fix the cause (network connection health, license or image), then reprovision.'
    provisionedWithWarnings = 'Usable, but check the status message. Often an Intune enrollment or a policy warning.'
    inGracePeriod           = 'The user lost the license or left the policy group. Give it back to keep the Cloud PC, or end the grace period to free the license now.'
    notProvisioned          = 'Licensed and assigned but not built yet. Check the provisioning policy and the network connection.'
    remoteActionFailed      = 'A restart, restore, resize or reprovision failed. Check the action status and try again.'
}

$now = (Get-Date).ToUniversalTime()
$rows = foreach ($c in @(Get-MgBetaDeviceManagementVirtualEndpointCloudPc -All)) {
    $issues = [System.Collections.Generic.List[string]]::new()
    if ($c.Status -in 'failed', 'provisionedWithWarnings', 'inGracePeriod', 'notProvisioned') { $issues.Add($c.Status) }
    if ($c.LastRemoteActionResult.ActionState -eq 'failed') { $issues.Add('remoteActionFailed') }
    if (-not $issues.Count) { continue }

    $hoursLeft = if ($c.GracePeriodEndDateTime) { [math]::Round(($c.GracePeriodEndDateTime.ToUniversalTime() - $now).TotalHours, 1) } else { $null }
    if ($GraceEndingWithinHours -and $c.Status -eq 'inGracePeriod' -and $null -ne $hoursLeft -and $hoursLeft -gt $GraceEndingWithinHours) { continue }
    $detail = if ($c.StatusDetail) { $c.StatusDetail } else { $c.StatusDetails }

    foreach ($i in $issues) {
        [pscustomobject]@{
            Issue              = $i
            ManagedDeviceName  = $c.ManagedDeviceName
            UserPrincipalName  = $c.UserPrincipalName
            Status             = $c.Status
            StatusCode         = $detail.Code
            StatusMessage      = $detail.Message
            ProvisioningPolicy = $c.ProvisioningPolicyName
            ServicePlan        = $c.ServicePlanName
            NetworkConnection  = $c.OnPremisesConnectionName
            GracePeriodEnd     = $c.GracePeriodEndDateTime
            GraceHoursLeft     = if ($c.Status -eq 'inGracePeriod') { $hoursLeft } else { $null }
            RemoteAction       = $c.LastRemoteActionResult.ActionName
            RemoteActionState  = $c.LastRemoteActionResult.ActionState
            NextStep           = $next[$i]
            CloudPcId          = $c.Id
        }
    }
}

$file = Join-Path $OutputFolder "W365ProvisioningIssues-$(Get-Date -Format 'yyyyMMdd-HHmm').csv"
$rows | Sort-Object Issue, GraceHoursLeft, ManagedDeviceName | Export-Csv -Path $file -NoTypeInformation
$rows | Group-Object Issue | Select-Object Count, Name | Format-Table -AutoSize | Out-String | Write-Information -InformationAction Continue
$soon = @($rows | Where-Object { $null -ne $_.GraceHoursLeft -and $_.GraceHoursLeft -le 24 })
if ($soon) { Write-Warning "$($soon.Count) Cloud PC(s) leave the grace period within 24 hours and will be deprovisioned." }
Write-Information "Issues: $(@($rows).Count). CSV: $file" -InformationAction Continue
