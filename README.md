# PSAdminToolkit

A portable, open-source Windows PowerShell 5.1 toolkit for endpoint management automation. Bundles helpers for Microsoft Configuration Manager (SCCM / ConfigMgr), Microsoft Defender for Endpoint (MDE), network diagnostics, and general Windows system inspection — all behind a single initialization call so nothing is hardcoded to a specific tenant, site, or server.

## Design goals

- PowerShell 5.1 (Desktop) only — no PS7-exclusive syntax, no CIM cmdlets (WMI only, by design).
- Zero side effects at import time. All environment-specific state is set through `Initialize-PSAdminToolkit`.
- One function per file, filename equals function name.
- `.psd1` `FunctionsToExport` is auto-maintained by `Update-PSAdminToolkitExports.ps1`.

## Quick start

```powershell
Import-Module .\PSAdminToolkit\PSAdminToolkit.psd1

$secret = Read-Host 'Client secret' -AsSecureString

Initialize-PSAdminToolkit `
    -CMServer     'cm01.contoso.local' `
    -CMSiteCode   'P01' `
    -TenantId     '00000000-0000-0000-0000-000000000000' `
    -ClientId     '11111111-1111-1111-1111-111111111111' `
    -ClientSecret $secret
```

## Layout

```
PSAdminToolkit/
├── README.md
├── PSAdminToolkit.psd1
├── PSAdminToolkit.psm1
├── Update-PSAdminToolkitExports.ps1
├── Public/
│   ├── Initialize-PSAdminToolkit.ps1
│   ├── SCCM/
│   ├── MDE/
│   ├── Network/
│   └── System/
├── Private/
└── Tests/
```

## Status

Scaffold only. SCCM, MDE, Network, and System function sets are ported in subsequent passes.
