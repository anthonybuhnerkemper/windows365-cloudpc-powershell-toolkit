# 04 - Licenses and usage

Windows 365 Enterprise is licensed per user per month. An unused Cloud PC costs the same as a busy one, so these two reports usually pay for themselves.

## 1. License gaps
```powershell
./scripts/Licensing/Get-W365LicenseGapReport.ps1
```
The script finds Windows 365 SKUs (part numbers that start with `CPC_`), the users who hold each one, and the dedicated Cloud PCs. It matches them by user and service plan.

The summary CSV has one row per SKU: `Purchased`, `Assigned`, `Available`, and how many licensed users have no Cloud PC.

The gaps CSV has one row per problem:
- **LicensedNoCloudPc**: the user pays for a Cloud PC but does not have one. Usually the user is not in a group assigned to a provisioning policy. If `AccountEnabled` is False, remove the license.
- **CloudPcInGracePeriod**: the license is gone and the Cloud PC will be deleted.
- **CloudPcNoMatchingLicense**: the Cloud PC's service plan does not match a license the user holds. Check group based licensing and recent size changes.

Shared (frontline shared) Cloud PCs have no single user, so the script only counts them. If your SKU names do not start with `CPC_`, use `-SkuPattern`.

## 2. Idle and unused Cloud PCs
```powershell
./scripts/Usage/Get-W365IdleCloudPcReport.ps1
./scripts/Usage/Get-W365IdleCloudPcReport.ps1 -IdleDays 14 -LowUsageHours 10 -IncludeActive
```
This pulls the same usage data as the Cloud PC utilization report in Intune and joins it with the inventory. Each Cloud PC gets a `Usage` value:
- **NeverUsed**: no sign in on record.
- **Idle**: no sign in for `-IdleDays` days (30 by default).
- **LowUsage**: fewer than `-LowUsageHours` hours of use in the report window.

The console shows the reclaim candidates per service plan. That is your savings list.

Before you take a Cloud PC away, ask the user and their manager. Some people only need theirs at month end. Then remove the license. The Cloud PC goes into the grace period, so you have a week to undo it.
