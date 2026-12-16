# 02 - Inventory and provisioning problems

## 1. The Cloud PC inventory
```powershell
./scripts/Inventory/Get-W365CloudPcInventory.ps1
./scripts/Inventory/Get-W365CloudPcInventory.ps1 -Status failed, inGracePeriod
./scripts/Inventory/Get-W365CloudPcInventory.ps1 -ProvisioningPolicyName 'Contoso Finance*'
```
One row per Cloud PC. The script joins each Cloud PC to its service plan, so `VCpu`, `RamGB` and `StorageGB` are in the same row as the user and the policy.

Useful columns:
- `Status` and `StatusCode`: the state and, when something went wrong, the reason.
- `NetworkConnection`: the Azure network connection it uses. Empty means a Microsoft hosted network.
- `DaysSinceSignIn`: from the last sign in result. Doc 04 has a better usage report.
- `GracePeriodEnd`: set only for Cloud PCs in the grace period.
- `LastRemoteAction` and `LastRemoteActionState`: the last restart, restore, resize or reprovision and how it went.

## 2. What needs attention today?
```powershell
./scripts/Inventory/Get-W365ProvisioningIssueReport.ps1
./scripts/Inventory/Get-W365ProvisioningIssueReport.ps1 -GraceEndingWithinHours 48
```
Each row has an `Issue` and a `NextStep`:
- **failed**: read `StatusCode`. Network connection problems and image problems are the usual causes. Fix them first, then reprovision (doc 05).
- **provisionedWithWarnings**: the user can work, but check the message.
- **inGracePeriod**: the user lost the license or left the policy group. The Cloud PC is deleted at `GracePeriodEnd`.
- **notProvisioned**: licensed and assigned, but not built yet.
- **remoteActionFailed**: an action you or the user started did not finish.

## 3. Grace period is a safety net
When a license is removed, the Cloud PC is not deleted right away. It goes into the grace period (7 days by default). In that time:
- Give the license back, and the Cloud PC returns to normal.
- Or end the grace period early to free the license now (doc 05).

The report warns you about any Cloud PC that leaves the grace period within 24 hours. Check those first. After that the data is gone.
