# 05 - Restore points and bulk actions

## 1. Restore point coverage
```powershell
./scripts/Usage/Get-W365SnapshotReport.ps1
./scripts/Usage/Get-W365SnapshotReport.ps1 -UserPrincipalName user1@contoso.com -StaleHours 12
```
Windows 365 takes restore points (snapshots) on the schedule in the user settings policy (doc 03). You get two CSV files:
- **Snapshots**: every restore point with its type (automatic or manual), status and expiry.
- **Summary**: one row per Cloud PC with the newest and oldest ready restore point, the last restore and `RestorePointOk`.

`RestorePointOk = False` means no ready restore point in the last `-StaleHours` hours. Check the user settings policy for that user, then check the Cloud PC is healthy.

Run this before a big change, such as a new image or a resize. Then you know every Cloud PC can be rolled back.

## 2. Bulk actions from a CSV
```powershell
./scripts/Actions/Invoke-W365CloudPcActionFromCsv.ps1 -Path ./samples/cloudpc-actions.sample.csv -Action EndGracePeriod -WhatIf
./scripts/Actions/Invoke-W365CloudPcActionFromCsv.ps1 -Path ./reprovision.csv -Action Reprovision
./scripts/Actions/Invoke-W365CloudPcActionFromCsv.ps1 -Path ./restart.csv -Action Restart
```
The CSV needs a `CloudPcId` or a `ManagedDeviceName` column. `Note` is optional and is copied to the results file. Build the CSV from the inventory or the issue report.

| Action | What happens | Runs on |
|---|---|---|
| `Reprovision` | Rebuilds the Cloud PC from its policy. **All data on it is lost.** | provisioned, provisionedWithWarnings, failed |
| `EndGracePeriod` | Deletes the Cloud PC now and frees the license. **All data on it is lost.** | inGracePeriod |
| `Restart` | Restarts the Cloud PC. The user is signed out. | provisioned, provisionedWithWarnings, failed |

Safety built in:
- Rows in the wrong state are skipped, with the reason in the results CSV.
- PowerShell asks before each Cloud PC. Add `-Confirm:$false` only when you are sure.
- `-WhatIf` shows what would happen and still writes the results CSV, so you can review it.

Tell the users before a reprovision or a restart. Check the results CSV, then run the inventory again later to see the new state.
