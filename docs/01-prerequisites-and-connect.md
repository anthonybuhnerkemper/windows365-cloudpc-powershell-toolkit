# 01 - Prerequisites and connecting

## 1. Install the modules
```powershell
Install-Module Microsoft.Graph.Authentication, Microsoft.Graph.Beta.DeviceManagement.Administration -Scope CurrentUser
```
- `Microsoft.Graph.Authentication` signs you in and gives you `Invoke-MgGraphRequest`.
- `Microsoft.Graph.Beta.DeviceManagement.Administration` has the `*-MgBetaDeviceManagementVirtualEndpoint*` cmdlets for Cloud PCs, policies, network connections and snapshots.

Keep both modules on the same version. Mixed versions are the most common cause of odd Graph module errors.

## 2. Pick the right role
- **Windows 365 Administrator** can run every report and every action.
- **Intune Administrator** works too, but gives much more than Windows 365 needs.
- The license gap report also reads users and licenses. A reader role such as **Global Reader** covers that.

Give the account the smallest role that does the job. Use Privileged Identity Management to turn the role on only when you need it.

## 3. Connect
```powershell
. ./scripts/Connect/Connect-M365Admin.ps1

# Interactive, read only
Connect-M365Admin -Service Graph -Interactive -GraphScopes CloudPC.Read.All, Group.Read.All, Organization.Read.All, User.Read.All

# Interactive, for the action script and -RunHealthCheck
Connect-M365Admin -Service Graph -Interactive -GraphScopes CloudPC.ReadWrite.All

# App-only with a certificate (for scheduled runs)
$env:M365_TENANT_ID       = '00000000-0000-0000-0000-000000000000'
$env:M365_CLIENT_ID       = '00000000-0000-0000-0000-000000000000'
$env:M365_CERT_THUMBPRINT = '0000000000000000000000000000000000000000'
Connect-M365Admin -Service Graph
```

## 4. App-only permissions
Grant these **Application** permissions on your app registration and give admin consent:
- `CloudPC.Read.All` for every report
- `Group.Read.All` for group names in the policy reports
- `Organization.Read.All` and `User.Read.All` for the license gap report
- `CloudPC.ReadWrite.All` only if the app runs the action script

For scheduled reports, leave out `CloudPC.ReadWrite.All`. Run changes as a person, with `-WhatIf` first.

Never put a secret or a certificate in the repo. The `.gitignore` already blocks `*.pfx`, `*.cer` and `output/`.

## 5. A note on beta
Windows 365 is mostly in the Graph **beta** endpoint. Beta APIs can change without notice. If a property comes back empty, check the Graph changelog before you blame your tenant.

When you are done:
```powershell
. ./scripts/Connect/Disconnect-M365Admin.ps1
Disconnect-M365Admin
```
