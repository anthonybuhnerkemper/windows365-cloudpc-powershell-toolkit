#Requires -Version 7.4
#Requires -Modules Microsoft.Graph.Beta.DeviceManagement.Administration
<#
.SYNOPSIS
    Exports every Windows 365 Cloud PC with its status, size, provisioning policy, user and last sign-in.
.DESCRIPTION
    Read-only. Uses the Graph beta virtualEndpoint API (Get-MgBetaDeviceManagementVirtualEndpointCloudPc)
    and joins each Cloud PC to its service plan, so you get vCPU, RAM and storage in the same row.
    Requires Connect-MgGraph with CloudPC.Read.All.
.PARAMETER Status
    Only include Cloud PCs in these states, for example provisioned, inGracePeriod or failed.
.PARAMETER ProvisioningPolicyName
    Only include Cloud PCs created by this provisioning policy (wildcards allowed).
.PARAMETER OutputFolder
    Folder for CSV output. Defaults to ./output.
.EXAMPLE
    ./Get-W365CloudPcInventory.ps1
.EXAMPLE
    ./Get-W365CloudPcInventory.ps1 -Status inGracePeriod, failed
.EXAMPLE
    ./Get-W365CloudPcInventory.ps1 -ProvisioningPolicyName 'Contoso Finance*'
#>
[CmdletBinding()]
param(
    [string[]]$Status,
    [string]$ProvisioningPolicyName,
    [string]$OutputFolder = (Join-Path (Get-Location) 'output')
)
$ErrorActionPreference = 'Stop'
if (-not (Get-MgContext)) { throw 'Not connected. Run Connect-M365Admin -Service Graph first.' }
New-Item -ItemType Directory -Path $OutputFolder -Force | Out-Null

$plans = @{}
foreach ($p in @(Get-MgBetaDeviceManagementVirtualEndpointServicePlan -All)) { $plans[$p.Id] = $p }

$cloudPcs = @(Get-MgBetaDeviceManagementVirtualEndpointCloudPc -All)
if ($Status) { $cloudPcs = @($cloudPcs | Where-Object { $_.Status -in $Status }) }
if ($ProvisioningPolicyName) { $cloudPcs = @($cloudPcs | Where-Object { $_.ProvisioningPolicyName -like $ProvisioningPolicyName }) }

$now = (Get-Date).ToUniversalTime()
$rows = foreach ($c in $cloudPcs) {
    $plan = if ($c.ServicePlanId) { $plans[$c.ServicePlanId] } else { $null }
    $detail = if ($c.StatusDetail) { $c.StatusDetail } else { $c.StatusDetails }
    $lastLogin = $c.LastLoginResult.Time
    [pscustomobject]@{
        DisplayName            = $c.DisplayName
        ManagedDeviceName      = $c.ManagedDeviceName
        UserPrincipalName      = $c.UserPrincipalName
        Status                 = $c.Status
        StatusCode             = $detail.Code
        StatusMessage          = $detail.Message
        ProvisioningType       = $c.ProvisioningType
        ServicePlan            = $c.ServicePlanName
        VCpu                   = $plan.VCpuCount
        RamGB                  = $plan.RamInGb
        StorageGB              = $plan.StorageInGb
        ProvisioningPolicy     = $c.ProvisioningPolicyName
        NetworkConnection      = $c.OnPremisesConnectionName
        Region                 = $c.DeviceRegionName
        Image                  = $c.ImageDisplayName
        OSVersion              = $c.OSVersion
        PowerState             = $c.PowerState
        DiskEncryption         = $c.DiskEncryptionState
        Connectivity           = $c.ConnectivityResult.Status
        LastSignIn             = $lastLogin
        DaysSinceSignIn        = if ($lastLogin) { [int]($now - $lastLogin.ToUniversalTime()).TotalDays } else { $null }
        GracePeriodEnd         = $c.GracePeriodEndDateTime
        LastRemoteAction       = $c.LastRemoteActionResult.ActionName
        LastRemoteActionState  = $c.LastRemoteActionResult.ActionState
        LastModified           = $c.LastModifiedDateTime
        CloudPcId              = $c.Id
        ManagedDeviceId        = $c.ManagedDeviceId
    }
}

$file = Join-Path $OutputFolder "W365CloudPcs-$(Get-Date -Format 'yyyyMMdd-HHmm').csv"
$rows | Sort-Object ManagedDeviceName | Export-Csv -Path $file -NoTypeInformation
$rows | Group-Object Status | Sort-Object Count -Descending | Select-Object Count, Name | Format-Table -AutoSize | Out-String | Write-Information -InformationAction Continue
$rows | Group-Object ServicePlan | Sort-Object Count -Descending | Select-Object Count, Name | Format-Table -AutoSize | Out-String | Write-Information -InformationAction Continue
Write-Information "Cloud PCs: $(@($rows).Count). CSV: $file" -InformationAction Continue
