# Windows 365 Cloud PC PowerShell Toolkit

A practical toolkit and step-by-step guide for running **Windows 365 Cloud PCs** as an admin with **PowerShell 7** and **Microsoft Graph**.

It covers a Cloud PC inventory with size, policy and last sign-in, failed provisioning and grace period Cloud PCs, provisioning policies and their groups, user settings (local admin and restore points), Azure network connection health with the failed checks, Windows 365 licenses against the Cloud PCs that really exist, idle and unused Cloud PCs from the usage report, restore point (snapshot) coverage, and one bulk action script to reprovision, restart or end the grace period from a CSV. Every script has comment-based help (`Get-Help ./script.ps1 -Full`), reports export to CSV, and every change supports `-WhatIf` / `-Confirm`.

Windows 365 lives under `deviceManagement/virtualEndpoint` in the Graph **beta** endpoint. The scripts use the **Microsoft.Graph.Beta.DeviceManagement.Administration** module for Cloud PCs and policies, and `Invoke-MgGraphRequest` for reports, licenses and actions. Authentication uses **certificates** (app-only) or **interactive** sign-in via the same `Connect-M365Admin` pattern as [graph-powershell7-admin-toolkit](https://github.com/anthonybuhnerkemper/graph-powershell7-admin-toolkit). No secrets are stored in the repo.

> ⚠️ **Disclaimer:** Test everything in a test tenant first. Examples use `contoso.com`, users like `user1@contoso.com`, Cloud PCs like `CPC-user1-A1B2C` and placeholder GUIDs (`00000000-0000-0000-0000-000000000000`). Beta APIs can change without notice. Review each script before running it in your environment.

## Prerequisites

| Requirement | Version / notes |
|---|---|
| PowerShell | 7.4 or later (`pwsh`), Windows, macOS or Linux |
| Microsoft.Graph.Authentication | Every script (sign-in and `Invoke-MgGraphRequest`) |
| Microsoft.Graph.Beta.DeviceManagement.Administration | Every script (Cloud PCs, policies, network connections, snapshots) |
| Graph permissions | **CloudPC.Read.All** for every report; **Group.Read.All** for group names; **Organization.Read.All** and **User.Read.All** for the license gap report; **CloudPC.ReadWrite.All** for actions and `-RunHealthCheck` |
| Rights | **Windows 365 Administrator** (or Intune Administrator) for delegated runs |

```powershell
Install-Module Microsoft.Graph.Authentication, Microsoft.Graph.Beta.DeviceManagement.Administration -Scope CurrentUser
```

## Quick start

```powershell
git clone https://github.com/anthonybuhnerkemper/windows365-cloudpc-powershell-toolkit.git
cd windows365-cloudpc-powershell-toolkit

. ./scripts/Connect/Connect-M365Admin.ps1
Connect-M365Admin -Service Graph -Interactive -GraphScopes CloudPC.Read.All, Group.Read.All, Organization.Read.All, User.Read.All

# Reports (CSV files land in ./output)
./scripts/Inventory/Get-W365CloudPcInventory.ps1
./scripts/Inventory/Get-W365ProvisioningIssueReport.ps1 -GraceEndingWithinHours 48
./scripts/Policies/Get-W365ProvisioningPolicyReport.ps1
./scripts/Policies/Get-W365UserSettingReport.ps1
./scripts/Network/Get-W365NetworkConnectionHealth.ps1 -FailedOnly
./scripts/Licensing/Get-W365LicenseGapReport.ps1
./scripts/Usage/Get-W365IdleCloudPcReport.ps1 -IdleDays 30
./scripts/Usage/Get-W365SnapshotReport.ps1 -StaleHours 24

# Preview a change before applying it (needs CloudPC.ReadWrite.All)
./scripts/Actions/Invoke-W365CloudPcActionFromCsv.ps1 -Path ./samples/cloudpc-actions.sample.csv -Action EndGracePeriod -WhatIf

. ./scripts/Connect/Disconnect-M365Admin.ps1
Disconnect-M365Admin
```

## Repo map

```text
.github/workflows/pssa.yml  PSScriptAnalyzer CI on push and PR
docs/
  01-prerequisites-and-connect.md
  02-inventory-and-provisioning.md
  03-policies-and-network.md
  04-licenses-and-usage.md
  05-restore-points-and-bulk-actions.md
samples/            cloudpc-actions.sample.csv (fake IDs and names)
scripts/
  Connect/          Connect-M365Admin.ps1, Disconnect-M365Admin.ps1
  Inventory/        Get-W365CloudPcInventory, Get-W365ProvisioningIssueReport
  Policies/         Get-W365ProvisioningPolicyReport, Get-W365UserSettingReport
  Network/          Get-W365NetworkConnectionHealth
  Licensing/        Get-W365LicenseGapReport
  Usage/            Get-W365IdleCloudPcReport, Get-W365SnapshotReport
  Actions/          Invoke-W365CloudPcActionFromCsv
```

## Scripts and permissions

| Script | Needs | Changes? |
|---|---|---|
| Get-W365CloudPcInventory | CloudPC.Read.All | No |
| Get-W365ProvisioningIssueReport | CloudPC.Read.All | No |
| Get-W365ProvisioningPolicyReport | CloudPC.Read.All + Group.Read.All | No |
| Get-W365UserSettingReport | CloudPC.Read.All + Group.Read.All | No |
| Get-W365NetworkConnectionHealth | CloudPC.Read.All (CloudPC.ReadWrite.All with `-RunHealthCheck`) | No, unless `-RunHealthCheck` (starts checks only, `-WhatIf`) |
| Get-W365LicenseGapReport | CloudPC.Read.All + Organization.Read.All + User.Read.All | No |
| Get-W365IdleCloudPcReport | CloudPC.Read.All | No (the report API is a POST, but it only reads) |
| Get-W365SnapshotReport | CloudPC.Read.All | No |
| Invoke-W365CloudPcActionFromCsv | CloudPC.ReadWrite.All | Yes: reprovision, end grace period or restart (`-WhatIf`, asks before each Cloud PC) |

## Cloud PC states in one minute

| Status | What it means |
|---|---|
| `provisioned` | Ready to use |
| `provisionedWithWarnings` | Usable, but something (often Intune enrollment) reported a warning |
| `failed` | Provisioning failed. Fix the cause, then reprovision |
| `inGracePeriod` | The user lost the license or left the policy group. Deprovisioned at `GracePeriodEnd` (7 days by default) |
| `notProvisioned` | Licensed and assigned, but not built yet |

## Related

- [intune-powershell-toolkit](https://github.com/anthonybuhnerkemper/intune-powershell-toolkit): Cloud PCs are Intune managed devices too, so device inventory and compliance apply
- [azure-virtual-desktop-powershell-toolkit](https://github.com/anthonybuhnerkemper/azure-virtual-desktop-powershell-toolkit): the pooled host side of desktops in Azure
- [entra-id-powershell-toolkit](https://github.com/anthonybuhnerkemper/entra-id-powershell-toolkit): leavers and group based licensing, the reasons behind most grace periods
- [graph-powershell7-admin-toolkit](https://github.com/anthonybuhnerkemper/graph-powershell7-admin-toolkit): the shared connect pattern and Microsoft 365 reports

## License

[MIT](LICENSE) © 2026 Anthony Buhnerkemper
