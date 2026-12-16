# 03 - Provisioning policies, user settings and network health

## 1. Provisioning policies
```powershell
./scripts/Policies/Get-W365ProvisioningPolicyReport.ps1
```
A provisioning policy decides how a Cloud PC is built: image, join type, network and region, language and naming. You get two CSV files:
- **Policies**: one row per policy, with `CloudPcs` (how many it built) and `Flags`.
- **Assignments**: one row per assigned group.

Flags to act on:
- `NotAssigned`: nobody gets a Cloud PC from this policy. Remove it or assign it.
- `NoCloudPcs`: assigned, but nothing was built. Check the license and the network.
- `SingleSignOnOff`: users sign in twice. Most tenants want single sign on.
- `NetworkNotHealthy`: the Azure network connection behind the policy failed its checks.

## 2. User settings
```powershell
./scripts/Policies/Get-W365UserSettingReport.ps1
./scripts/Policies/Get-W365UserSettingReport.ps1 -MaxRestorePointHours 6
```
User settings decide what users can do on their own Cloud PC. Check these columns:
- `LocalAdminEnabled`: users are local admins. Keep this for a small, named group only.
- `RestorePointEveryHours`: how often a restore point is taken. Shorter means less lost work.
- `UserRestoreEnabled`: users can restore their own Cloud PC from a restore point.
- `CrossRegionDREnabled`: a copy in another region for disaster recovery.

## 3. Azure network connection health
```powershell
./scripts/Network/Get-W365NetworkConnectionHealth.ps1
./scripts/Network/Get-W365NetworkConnectionHealth.ps1 -FailedOnly
./scripts/Network/Get-W365NetworkConnectionHealth.ps1 -RunHealthCheck -WhatIf
```
An Azure network connection (ANC) links Cloud PCs to your own virtual network. The service checks it every few hours: DNS, domain join, endpoint access, free IP addresses in the subnet and more.

The checks CSV has the failed check and Microsoft's `RecommendedAction`. Common fixes:
- **Domain join failed**: the join account password expired or the OU changed.
- **DNS failed**: the virtual network DNS servers cannot find your domain.
- **Endpoint connectivity failed**: a firewall blocks a required Windows 365 URL.
- **Subnet IP range**: the subnet is out of free addresses.

After a fix, start the checks again with `-RunHealthCheck`, wait a few minutes, then run the report again. New Cloud PCs on a failed connection will fail to provision.
