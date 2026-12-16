#Requires -Version 7.4
#Requires -Modules Microsoft.Graph.Beta.DeviceManagement.Administration
<#
.SYNOPSIS
    Reports the health of every Azure network connection (ANC) used by Windows 365, with each
    failed check and Microsoft's recommended action.
.DESCRIPTION
    Read-only by default. Writes two CSV files: one row per connection, and one row per health
    check (DNS, domain join, endpoint connectivity, subnet IP range and so on).
    With -RunHealthCheck it also asks the service to run the checks again. That changes nothing in
    your network, but the new results take several minutes, so run the report again later.
    Requires Connect-MgGraph with CloudPC.Read.All (CloudPC.ReadWrite.All for -RunHealthCheck).
.PARAMETER RunHealthCheck
    Start a new health check on each connection. Supports -WhatIf.
.PARAMETER FailedOnly
    Only include checks that did not pass in the checks CSV.
.PARAMETER OutputFolder
    Folder for CSV output. Defaults to ./output.
.EXAMPLE
    ./Get-W365NetworkConnectionHealth.ps1
.EXAMPLE
    ./Get-W365NetworkConnectionHealth.ps1 -FailedOnly
.EXAMPLE
    ./Get-W365NetworkConnectionHealth.ps1 -RunHealthCheck -WhatIf
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [switch]$RunHealthCheck,
    [switch]$FailedOnly,
    [string]$OutputFolder = (Join-Path (Get-Location) 'output')
)
$ErrorActionPreference = 'Stop'
if (-not (Get-MgContext)) { throw 'Not connected. Run Connect-M365Admin -Service Graph first.' }
New-Item -ItemType Directory -Path $OutputFolder -Force -WhatIf:$false | Out-Null

$select = 'id,displayName,connectionType,healthCheckStatus,healthCheckStatusDetail,inUse,adDomainName,organizationalUnit,subscriptionId,subscriptionName,resourceGroupId,virtualNetworkId,virtualNetworkLocation,subnetId'
$checkRows = [System.Collections.Generic.List[object]]::new()
$rows = foreach ($item in @(Get-MgBetaDeviceManagementVirtualEndpointOnPremiseConnection -All)) {
    # healthCheckStatusDetail is only returned when you ask for it with $select.
    $n = Get-MgBetaDeviceManagementVirtualEndpointOnPremiseConnection -CloudPcOnPremisesConnectionId $item.Id -Property $select
    $detail = $n.HealthCheckStatusDetail
    $checks = @($detail.HealthChecks)
    foreach ($h in $checks) {
        if ($FailedOnly -and $h.Status -eq 'passed') { continue }
        $checkRows.Add([pscustomobject]@{
                Connection        = $n.DisplayName
                Check             = $h.DisplayName
                Status            = $h.Status
                ErrorType         = $h.ErrorType
                RecommendedAction = $h.RecommendedAction
                AdditionalDetail  = if ($h.AdditionalDetail) { $h.AdditionalDetail } else { $h.AdditionalDetails }
                Ended             = $h.EndDateTime
            })
    }

    if ($RunHealthCheck -and $PSCmdlet.ShouldProcess($n.DisplayName, 'Run Azure network connection health checks')) {
        try {
            Invoke-MgGraphRequest -Method POST -Uri "https://graph.microsoft.com/beta/deviceManagement/virtualEndpoint/onPremisesConnections/$($n.Id)/runHealthChecks" | Out-Null
            Write-Information "$($n.DisplayName): health check started" -InformationAction Continue
        }
        catch { Write-Warning "$($n.DisplayName): could not start the health check. $($_.Exception.Message)" }
    }

    [pscustomobject]@{
        Connection       = $n.DisplayName
        JoinType         = if ($n.ConnectionType) { $n.ConnectionType } else { $item.Type }
        HealthStatus     = $n.HealthCheckStatus
        FailedChecks     = @($checks | Where-Object Status -EQ 'failed').Count
        WarningChecks    = @($checks | Where-Object Status -EQ 'warning').Count
        LastCheckEnded   = $detail.EndDateTime
        InUse            = $n.InUse
        AdDomainName     = $n.AdDomainName
        OU               = $n.OrganizationalUnit
        Subscription     = $n.SubscriptionName
        VNetLocation     = $n.VirtualNetworkLocation
        SubnetId         = $n.SubnetId
        ConnectionId     = $n.Id
    }
}

$stamp = Get-Date -Format 'yyyyMMdd-HHmm'
$file = Join-Path $OutputFolder "W365NetworkConnections-$stamp.csv"
$fileC = Join-Path $OutputFolder "W365NetworkChecks-$stamp.csv"
$rows | Sort-Object Connection | Export-Csv -Path $file -NoTypeInformation -WhatIf:$false
$checkRows | Sort-Object Connection, Status, Check | Export-Csv -Path $fileC -NoTypeInformation -WhatIf:$false
$rows | Select-Object Connection, JoinType, HealthStatus, FailedChecks, WarningChecks, InUse | Format-Table -AutoSize | Out-String | Write-Information -InformationAction Continue
$bad = @($rows | Where-Object { $_.HealthStatus -in 'failed', 'warning' -and $_.InUse })
if ($bad) { Write-Warning "$($bad.Count) connection(s) in use are not healthy. New Cloud PCs on them can fail to provision." }
Write-Information "Connections: $(@($rows).Count). CSV: $file, $fileC" -InformationAction Continue
