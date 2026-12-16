#Requires -Version 7.4
#Requires -Modules Microsoft.Graph.Beta.DeviceManagement.Administration
<#
.SYNOPSIS
    Compares Windows 365 licenses with the Cloud PCs that actually exist: unused licenses, licensed
    users with no Cloud PC, and Cloud PCs whose user no longer has a license.
.DESCRIPTION
    Read-only. Finds the Windows 365 SKUs in the tenant (SKUs with a CPC_ service plan), the users
    who hold each one, and matches them to dedicated Cloud PCs by user and service plan.
    Writes a summary CSV (one row per SKU) and a detail CSV (one row per gap).
    Shared (frontline shared) Cloud PCs have no single user, so they are only counted.
    Requires Connect-MgGraph with CloudPC.Read.All, Organization.Read.All and User.Read.All.
.PARAMETER SkuPattern
    Regex for the Windows 365 SKU part numbers. Defaults to '^CPC_|WINDOWS_365|W365'.
.PARAMETER OutputFolder
    Folder for CSV output. Defaults to ./output.
.EXAMPLE
    ./Get-W365LicenseGapReport.ps1
#>
[CmdletBinding()]
param(
    [string]$SkuPattern = '^CPC_|WINDOWS_365|W365',
    [string]$OutputFolder = (Join-Path (Get-Location) 'output')
)
$ErrorActionPreference = 'Stop'
if (-not (Get-MgContext)) { throw 'Not connected. Run Connect-M365Admin -Service Graph first.' }
New-Item -ItemType Directory -Path $OutputFolder -Force | Out-Null

function Get-GraphCollection {
    param([string]$Uri, [hashtable]$Headers = @{})
    while ($Uri) {
        $page = Invoke-MgGraphRequest -Method GET -Uri $Uri -Headers $Headers
        foreach ($v in @($page.value)) { $v }
        $Uri = $page.'@odata.nextLink'
    }
}

$skus = @(Get-GraphCollection -Uri 'https://graph.microsoft.com/v1.0/subscribedSkus' | Where-Object {
        $_.skuPartNumber -match $SkuPattern -or @($_.servicePlans | Where-Object { $_.servicePlanName -match '^CPC_' }).Count
    })
if (-not $skus) { Write-Warning 'No Windows 365 SKUs found in this tenant.'; return }

$cloudPcs = @(Get-MgBetaDeviceManagementVirtualEndpointCloudPc -All)
$dedicated = @($cloudPcs | Where-Object { $_.ProvisioningType -ne 'shared' -and $_.UserPrincipalName })
$shared = @($cloudPcs | Where-Object { $_.ProvisioningType -eq 'shared' })

$details = [System.Collections.Generic.List[object]]::new()
$licensedKeys = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
$summary = foreach ($s in $skus) {
    $planIds = @($s.servicePlans | Where-Object { $_.servicePlanName -match '^CPC_' } | ForEach-Object { $_.servicePlanId })
    $uri = "https://graph.microsoft.com/v1.0/users?`$filter=assignedLicenses/any(x:x/skuId eq $($s.skuId))&`$select=id,userPrincipalName,accountEnabled&`$count=true&`$top=999"
    $users = @(Get-GraphCollection -Uri $uri -Headers @{ ConsistencyLevel = 'eventual' })
    $pcs = @($dedicated | Where-Object { $_.ServicePlanId -in $planIds })
    $pcUsers = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($pc in $pcs) { [void]$pcUsers.Add($pc.UserPrincipalName) }

    $noPc = 0
    foreach ($u in $users) {
        foreach ($planId in $planIds) { [void]$licensedKeys.Add("$($u.userPrincipalName)|$planId") }
        if (-not $pcUsers.Contains($u.userPrincipalName)) {
            $noPc++
            $details.Add([pscustomobject]@{
                    Gap               = 'LicensedNoCloudPc'
                    UserPrincipalName = $u.userPrincipalName
                    AccountEnabled    = $u.accountEnabled
                    Sku               = $s.skuPartNumber
                    CloudPc           = $null
                    Status            = $null
                    GracePeriodEnd    = $null
                    Note              = if ($u.accountEnabled -eq $false) { 'Account disabled. Remove the license.' } else { 'Check the user is in a group assigned to a provisioning policy.' }
                })
        }
    }
    $enabled = [int]$s.prepaidUnits.enabled
    [pscustomobject]@{
        Sku                   = $s.skuPartNumber
        Purchased             = $enabled
        Assigned              = [int]$s.consumedUnits
        Available             = $enabled - [int]$s.consumedUnits
        LicensedUsers         = $users.Count
        DedicatedCloudPcs     = $pcs.Count
        LicensedUsersNoCloudPc = $noPc
        SkuId                 = $s.skuId
        CloudPcServicePlanIds = $planIds -join '; '
    }
}

foreach ($pc in $dedicated) {
    if ($licensedKeys.Contains("$($pc.UserPrincipalName)|$($pc.ServicePlanId)")) { continue }
    $details.Add([pscustomobject]@{
            Gap               = if ($pc.Status -eq 'inGracePeriod') { 'CloudPcInGracePeriod' } else { 'CloudPcNoMatchingLicense' }
            UserPrincipalName = $pc.UserPrincipalName
            AccountEnabled    = $null
            Sku               = $pc.ServicePlanName
            CloudPc           = $pc.ManagedDeviceName
            Status            = $pc.Status
            GracePeriodEnd    = $pc.GracePeriodEndDateTime
            Note              = if ($pc.Status -eq 'inGracePeriod') { 'Deprovisioned at GracePeriodEnd unless the license comes back.' } else { 'License removed or changed. Check group based licensing.' }
        })
}

$stamp = Get-Date -Format 'yyyyMMdd-HHmm'
$file = Join-Path $OutputFolder "W365LicenseSummary-$stamp.csv"
$fileD = Join-Path $OutputFolder "W365LicenseGaps-$stamp.csv"
$summary | Sort-Object Sku | Export-Csv -Path $file -NoTypeInformation
$details | Sort-Object Gap, UserPrincipalName | Export-Csv -Path $fileD -NoTypeInformation
$summary | Select-Object Sku, Purchased, Assigned, Available, DedicatedCloudPcs, LicensedUsersNoCloudPc | Format-Table -AutoSize | Out-String | Write-Information -InformationAction Continue
if ($shared) { Write-Information "Shared (frontline) Cloud PCs: $($shared.Count). Not matched to users." -InformationAction Continue }
Write-Information "Gaps: $($details.Count). CSV: $file, $fileD" -InformationAction Continue
