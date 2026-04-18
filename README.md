# PSAdminToolkit

A Windows PowerShell 5.1 module for Endpoint Management automation — ConfigMgr (SCCM/MECM), Microsoft Defender for Endpoint, network diagnostics, and Windows system inspection. 44 functions, one initialization call, zero runtime dependencies beyond the stock ConfigMgr admin console stack.

![PowerShell](https://img.shields.io/badge/PowerShell-5.1-blue?logo=powershell)
![Platform](https://img.shields.io/badge/Platform-Windows%2010%2B%20%7C%20Server%202016%2B-lightgrey)
![License](https://img.shields.io/badge/License-MIT-green)
![WMI only](https://img.shields.io/badge/WMI-only-informational)

---

## Why this exists

Every MECM shop ends up with the same pile of one-off `.ps1` files. One script per task, half of them hardcoding site codes and server FQDNs, half of them copy-pasting the same WMI query five different ways. The site code is in line 7 of every script and nobody remembers why.

PSAdminToolkit is what happened when I sat down with three years of those scripts, pulled the common plumbing out, and made every environment-specific value a parameter instead of a magic string. Same workflows, new contract: one module, one `Initialize-PSAdminToolkit` call per session, and every query knows exactly where to go.

If you've ever watched a ConfigMgr helper silently return `$null` because someone used `Get-CimInstance` against the SMS Provider namespace — yeah, this addresses that too. The SMS Provider isn't CIM-compliant. Every query in this module uses `Get-WmiObject`. Boring, correct, and it works on every primary I've ever touched.

---

## What's in the box

| Category | Count | Representative functions |
|---|---:|---|
| SCCM devices & collections | 8 | `Get-PSATDevice`, `Add-PSATDeviceToCollection`, `Get-PSATCollectionMembership` |
| Patching & Software Update Groups | 7 | `Get-PSATPatchReport`, `Get-PSATPatchesBySUG`, `Remove-PSATOldSUGs` |
| Application lifecycle | 7 | `New-PSATApplication`, `New-PSATPSADT`, `Get-PSATAppDeploymentErrorInfo` |
| OSD / Task Sequences | 5 | `Get-PSATOSDFailures`, `Get-PSATOSDStatus`, `Get-PSATTSInfo` |
| Hardware, BIOS, BitLocker | 6 | `Get-PSATBIOSConfig`, `Get-PSATMonitorInfo`, `Get-PSATBitLockerRecoveryKey` |
| Windows 11 readiness | 1 | `Get-PSATWin11ReadinessInfo` |
| Microsoft Defender for Endpoint | 1 | `Get-PSATMDEDevice` |
| Network & system inspection | 3 | `Get-PSATPingStatus`, `Get-PSATRegQuery`, `Get-PSATIPAddress` |
| ServiceNow CMDB lookup | 1 | `Get-PSATSNOWAssetInfo` |
| Session init & diagnostics | 2 | `Initialize-PSAdminToolkit`, `Test-PSATReadiness` |

Full authoritative list lives in [`PSAdminToolkit.psd1`](./PSAdminToolkit.psd1) under `FunctionsToExport`.

---

## Install

No PSGallery listing yet. For now, either clone directly into a module path or drop a copy alongside your existing tooling.

```powershell
# User-scope (no admin required):
git clone https://github.com/mgmourad/PSAdminToolkit.git `
    "$HOME\Documents\WindowsPowerShell\Modules\PSAdminToolkit"

# System-wide (admin):
git clone https://github.com/mgmourad/PSAdminToolkit.git `
    "$env:ProgramFiles\WindowsPowerShell\Modules\PSAdminToolkit"
```

Verify it's discoverable:

```powershell
Get-Module -ListAvailable PSAdminToolkit
Import-Module PSAdminToolkit -Verbose
(Get-Command -Module PSAdminToolkit).Count   # should report 44
```

---

## Quickstart

One call sets up everything the rest of the module needs. The client secret is kept in module-scope state as a `SecureString` — nothing is persisted to disk.

```powershell
Import-Module PSAdminToolkit

$secret = Read-Host 'MDE client secret' -AsSecureString

Initialize-PSAdminToolkit `
    -CMServer       'cm01.contoso.local' `
    -CMSiteCode     'P01' `
    -SCCMStoreRoot  '\\fs01\SCCMStore\Application' `
    -TenantId       '00000000-0000-0000-0000-000000000000' `
    -ClientId       '11111111-1111-1111-1111-111111111111' `
    -ClientSecret   $secret `
    -PassThru
```

Now every other function in the toolkit knows where to query:

```powershell
# Device lookup (WMI against SMS Provider):
Get-PSATDevice -HostName 'LAP-01234'

# Per-collection patch compliance report:
Get-PSATPatchReport -CollectionName 'All Workstations' |
    Export-Csv .\patches.csv -NoTypeInformation

# Win11 hardware-readiness gap analysis with primary-user departments:
Get-PSATWin11ReadinessInfo -CompatibilityStatus Incompatible |
    Group-Object Department |
    Select-Object Name, Count |
    Sort-Object Count -Descending

# Device inventory from Defender for Endpoint (Graph-authenticated):
Get-PSATMDEDevice -Filter "lastSeen ge $((Get-Date).AddDays(-7).ToString('o'))"
```

If you forget to initialize, every function that needs environment state throws a clear error telling you what's missing — no silent failures, no mystery `$null`.

---

## Architecture notes

A few deliberate choices worth calling out.

**WMI over CIM.** The SMS Provider namespace (`root\sms\Site_<code>`) exposes classes that CIM can't deserialize cleanly — some return join-projected pseudo-objects when you query with `Get-CimInstance`. Every query in this module uses `Get-WmiObject`. If Microsoft ships a first-class CIM provider for ConfigMgr, that's a v2 problem.

**Windows PowerShell 5.1 (Desktop), not 7+.** The ConfigMgr console ships 5.1. Every production MECM primary I've ever touched has 5.1 as its default. Cross-compat between 5.1 and 7 is doable but doubles your test surface for marginal benefit in this domain. One supported engine, one test matrix.

**Module-scope state, not globals.** `Initialize-PSAdminToolkit` populates `$script:`-scoped variables — site code, SMS Provider FQDN, tenant ID, etc. Nothing leaks into the global scope, so the module coexists cleanly with anything else you have loaded. Unloading the module cleans up its state.

**Import is side-effect-free.** Importing the `.psd1` dot-sources functions and nothing else. No WMI calls, no HTTP calls, no credential prompts, no environment probing. You can drop `Import-Module PSAdminToolkit` into a `$PROFILE` or a CI bootstrap script without worrying about what it'll touch.

**One function per file. Comment-based help on every single one.** 44 files you can diff independently, blame independently, version independently. The `.psd1` `FunctionsToExport` list is kept explicit — not wildcarded — and auto-synced by [`Update-PSAdminToolkitExports.ps1`](./Update-PSAdminToolkitExports.ps1) so it's always the authoritative export surface.

**Consistent pattern across functions.** State guard at the top, comment-based help block, `[CmdletBinding()]` with parameter sets where it makes sense, `[pscustomobject][ordered]@{}` for output, `SupportsShouldProcess` + `ConfirmImpact = 'High'` for anything that writes. If you've read two functions in this module, you've essentially read all 44.

---

## Requirements

**All functions:**
- Windows 10+ or Windows Server 2016+
- Windows PowerShell 5.1 (the engine under `C:\Windows\System32\WindowsPowerShell\v1.0\`, not PowerShell 7)

**ConfigMgr functions additionally need:**
- MECM admin console installed, or the `ConfigurationManager.psd1` module discoverable on `PSModulePath`
- Access to an SMS Provider — resolvable by FQDN and reachable over the network
- RBAC rights appropriate to the operation (read-only for `Get-*`, full control for creation/distribution)
- For `New-PSATApplication`: a CMSite PSDrive accessible from your session

**`Get-PSATMDEDevice` additionally needs:**
- Entra ID app registration with `Machine.Read.All` on the Microsoft Defender for Endpoint API (Graph-level permission — app registration, not delegated)
- The tenant ID, client ID, and secret passed to `Initialize-PSAdminToolkit`

**`New-PSATSoftwareTest` additionally needs:**
- SMB access to the test VM's `C$\Temp`
- WinRM enabled between your workstation and the test VM (so `Invoke-Command` works)
- Write access to the SCCM content-source root passed as `-SCCMStoreRoot`

---

## Function highlights

Every function ships with full comment-based help. The usual suspects for digging in:

```powershell
Get-Help Get-PSATPatchReport -Full
Get-Help New-PSATApplication -Examples
Get-Help Get-PSATWin11ReadinessInfo -Parameter *
```

A few that are worth a closer look:

`Get-PSATWin11ReadinessInfo` joins `SMS_Win11Readiness` against the collection membership view and resolves primary-user departments in a single round-trip `SMS_R_User` lookup. Pass `-CompatibilityStatus Incompatible` and a collection ID (defaults to `All Systems`), get back a per-device report with hostname, OS build, model, owner, department, and last-active time. Suitable for dropping straight into a change record.

`New-PSATApplication` is the interactive ConfigMgr app-creation wizard. It handles all three common install strategies (PSADT, vendor-provided `syntax.txt`, fully custom), all three detection strategies (MSI ProductCode / registry / file+version), architecture-aware registry views so x86 apps land under `Wow6432Node` correctly, optional console-folder placement via `Move-CMObject`, and optional DP distribution with per-DP selection. `SupportsShouldProcess` gates the create calls so `-WhatIf` actually means something.

`Get-PSATRegQuery` reads any `HKLM\...\Uninstall` subtree locally or remotely, with a configurable deny-list for networks you don't want to touch (helpful if you're in a segment where broad registry remoting is considered rude). It powers the registry-detection path in `New-PSATApplication` and the uninstall-command auto-discovery in `New-PSATSoftwareTest`.

`Remove-PSATOldSUGs` does age-based SUG cleanup with `SupportsShouldProcess` and an append-only run log. Shows you the list before it touches anything, and logs every removal so you've got a paper trail for change review.

---

## Known limitations

In the spirit of honesty:

- **The `New-PSAT*` wizards are interactive.** They call `Read-Host`. If you need unattended app creation, fork the wizard and swap the prompts for parameters — the underlying `Add-CMScriptDeploymentType` / `New-CMApplication` calls are already parameterized internally.
- **MDE auth is app-registration only.** No device-code flow yet. Rotate your secret if it's been committed anywhere.
- **No Pester tests in-repo yet.** Next on the list.
- **Session state is in-memory.** If you want persistent config across sessions, wrap `Initialize-PSAdminToolkit` in a profile script.
- **No PSGallery listing yet.** Clone-and-copy for now.

---

## Development

```powershell
# Dev-load directly from the repo:
Import-Module .\PSAdminToolkit.psd1 -Force -Verbose

# Re-sync the explicit FunctionsToExport list after adding new files:
.\Update-PSAdminToolkitExports.ps1
```

New public functions go under `Public\<Domain>\Verb-PSAT<Noun>.ps1`. Private helpers under `Private\`. One function per file. Every function starts with the state guard, has full comment-based help, and uses `Get-WmiObject` — not `Get-CimInstance` — for SMS Provider queries.

Pull requests welcome. If you're porting your own helpers into this structure, the easiest path is: copy `Public/SCCM/Get-PSATLastBootTime.ps1` as a template for read-only queries, or `Public/SCCM/Add-PSATDeviceToCollection.ps1` for anything with `ShouldProcess`. Both are short and follow the full pattern.

---

## Roadmap

Rough order of "next up":

1. Pester coverage — at minimum the read-only `Get-*` functions against a mocked SMS Provider
2. Intune parity (`Get-PSATIntuneDevice`, etc.) for hybrid fleets
3. SecretManagement integration so `Initialize-PSAdminToolkit` can pull the MDE secret from a vault instead of `Read-Host`
4. PowerShell 7 compatibility pass (likely 7.4+; 7.0 is skipping)
5. GitHub Actions: PSScriptAnalyzer on every PR + automated manifest sync check

---

## A note on provenance

This module is a sanitized port of an internal toolkit I maintained at a previous employer. Before publishing, I did a full pass stripping Authenticode signatures, hardcoded tenant IDs, internal hostnames, WMI-namespace IPs, and — embarrassingly but unavoidably — one leaked Entra app-registration client secret. The secret was rotated immediately. If you're publishing your own internal tooling, I cannot recommend strongly enough: grep for GUIDs, grep for `ClientSecret`, grep for internal hostnames before you push.

---

## License

[MIT](./LICENSE). Do what you want with it.

---

## Author

**Mohammed Mourad** — Endpoint Management & PowerShell automation engineer, currently focused on bringing DevOps practices to endpoint fleets at scale.

Find me on [GitHub](https://github.com/mgmourad) or [LinkedIn](https://www.linkedin.com/in/mgmourad/).
