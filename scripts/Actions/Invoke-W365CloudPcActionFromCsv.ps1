#Requires -Version 7.4
#Requires -Modules Microsoft.Graph.Beta.DeviceManagement.Administration
<#
.SYNOPSIS
    Runs one Cloud PC action (Reprovision, EndGracePeriod or Restart) for every Cloud PC in a CSV.
.DESCRIPTION
    The CSV needs a CloudPcId or a ManagedDeviceName column (either one per row). Optional column
    Note is copied to the results file. See samples/cloudpc-actions.sample.csv. Get the IDs and
    names from Get-W365CloudPcInventory.ps1 or Get-W365ProvisioningIssueReport.ps1.

      Reprovision     Rebuilds the Cloud PC from its policy. Everything on it is lost.
      EndGracePeriod  Deprovisions a Cloud PC in the grace period now and frees the license.
                      Everything on it is lost. Only runs on Cloud PCs in inGracePeriod.
      Restart         Restarts the Cloud PC. The user is signed out.

    Supports -WhatIf and -Confirm. Because Reprovision and EndGracePeriod delete data, PowerShell
    asks before each Cloud PC unless you add -Confirm:$false. Run it with -WhatIf first.
    Requires Connect-MgGraph with CloudPC.ReadWrite.All.
.PARAMETER Path
    Path to the CSV file.
.PARAMETER Action
    Reprovision, EndGracePeriod or Restart.
.PARAMETER OutputFolder
    Folder for the results CSV. Defaults to ./output.
.EXAMPLE
    ./Invoke-W365CloudPcActionFromCsv.ps1 -Path ./samples/cloudpc-actions.sample.csv -Action EndGracePeriod -WhatIf
.EXAMPLE
    ./Invoke-W365CloudPcActionFromCsv.ps1 -Path ./reprovision.csv -Action Reprovision
#>
[CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
param(
    [Parameter(Mandatory)][ValidateScript({ Test-Path $_ -PathType Leaf })][string]$Path,
    [Parameter(Mandatory)][ValidateSet('Reprovision', 'EndGracePeriod', 'Restart')][string]$Action,
    [string]$OutputFolder = (Join-Path (Get-Location) 'output')
)
$ErrorActionPreference = 'Stop'
if (-not (Get-MgContext)) { throw 'Not connected. Run Connect-M365Admin -Service Graph first.' }

$rows = @(Import-Csv $Path)
if (-not $rows) { throw "No rows in $Path" }
$cols = $rows[0].PSObject.Properties.Name
if ('CloudPcId' -notin $cols -and 'ManagedDeviceName' -notin $cols) { throw 'CSV needs a CloudPcId or a ManagedDeviceName column.' }

$endpoint = @{ Reprovision = 'reprovision'; EndGracePeriod = 'endGracePeriod'; Restart = 'reboot' }[$Action]
$byId = @{}
$byName = @{}
foreach ($c in @(Get-MgBetaDeviceManagementVirtualEndpointCloudPc -All)) {
    $byId[$c.Id] = $c
    if ($c.ManagedDeviceName) { $byName[$c.ManagedDeviceName] = $c }
}

$results = foreach ($r in $rows) {
    $key = if ($r.PSObject.Properties['CloudPcId'] -and $r.CloudPcId) { $r.CloudPcId } elseif ($r.PSObject.Properties['ManagedDeviceName']) { $r.ManagedDeviceName } else { $null }
    $c = if ($key -and $byId.ContainsKey($key)) { $byId[$key] } elseif ($key -and $byName.ContainsKey($key)) { $byName[$key] } else { $null }
    $note = if ($r.PSObject.Properties['Note']) { $r.Note } else { $null }
    $result = 'Skipped'
    $message = $null

    if (-not $c) { $message = "Cloud PC '$key' not found." }
    elseif ($Action -eq 'EndGracePeriod' -and $c.Status -ne 'inGracePeriod') { $message = "Status is $($c.Status), not inGracePeriod." }
    elseif ($Action -ne 'EndGracePeriod' -and $c.Status -notin 'provisioned', 'provisionedWithWarnings', 'failed') { $message = "Status is $($c.Status). $Action needs a provisioned or failed Cloud PC." }
    else {
        $label = "$($c.ManagedDeviceName) ($($c.UserPrincipalName))"
        $what = switch ($Action) {
            'Reprovision' { 'Reprovision. All data on the Cloud PC is lost' }
            'EndGracePeriod' { 'End grace period and deprovision. All data on the Cloud PC is lost' }
            'Restart' { 'Restart. The user is signed out' }
        }
        if ($PSCmdlet.ShouldProcess($label, $what)) {
            try {
                Invoke-MgGraphRequest -Method POST -Uri "https://graph.microsoft.com/beta/deviceManagement/virtualEndpoint/cloudPCs/$($c.Id)/$endpoint" | Out-Null
                $result = 'Requested'
                Write-Information "$($label): $Action requested" -InformationAction Continue
            }
            catch { $result = 'Failed'; $message = $_.Exception.Message; Write-Warning "Failed on $($label): $message" }
        }
        else { $result = if ($WhatIfPreference) { 'WhatIf' } else { 'NotConfirmed' }; $message = $what }
    }
    if ($message -and $result -eq 'Skipped') { Write-Warning "Skipping $($key): $message" }

    [pscustomobject]@{
        Input             = $key
        ManagedDeviceName = $c.ManagedDeviceName
        UserPrincipalName = $c.UserPrincipalName
        StatusBefore      = $c.Status
        Action            = $Action
        Result            = $result
        Message           = $message
        Note              = $note
        CloudPcId         = $c.Id
    }
}

New-Item -ItemType Directory -Path $OutputFolder -Force -WhatIf:$false | Out-Null
$file = Join-Path $OutputFolder "W365Action-$Action-$(Get-Date -Format 'yyyyMMdd-HHmm').csv"
$results | Export-Csv -Path $file -NoTypeInformation -WhatIf:$false
$results | Group-Object Result | Select-Object Count, Name | Format-Table -AutoSize | Out-String | Write-Information -InformationAction Continue
Write-Information "Done: $(@($results | Where-Object Result -EQ 'Requested').Count) of $($rows.Count) requested. Results: $file" -InformationAction Continue
