<#
    .SYNOPSIS
        PSAdminToolkit root module loader.

    .DESCRIPTION
        Bootstraps the PSAdminToolkit module by:
          * Declaring module-scope ($script:) configuration variables used by
            SCCM, MDE, Network, and System functions.
          * Recursively dot-sourcing every *.ps1 file under Public\ and Private\.
          * Exporting every function that was dot-sourced.

        Importing this module is intentionally side-effect-free: no WMI calls,
        no network calls, and no environment-specific state is gathered until
        the consumer explicitly calls Initialize-PSAdminToolkit.

    .NOTES
        Target engine : Windows PowerShell 5.1 (Desktop edition)
        WMI only     : No CIM cmdlets; no PS7-exclusive syntax.
#>

# ---------------------------------------------------------------------------
# 1. Module-scope state
# ---------------------------------------------------------------------------
# All $script:-scoped variables are declared here as $null so functions that
# reference them do not throw under Set-StrictMode. They are populated by
# Initialize-PSAdminToolkit at runtime.

# SCCM / ConfigMgr
$script:CMServer    = $null   # FQDN of the SMS Provider / Primary Site server
$script:CMSiteCode  = $null   # 3-character site code (e.g. 'P01')
$script:SMSNS       = $null   # WMI namespace, e.g. 'root\sms\Site_P01'

# Microsoft Defender for Endpoint (Graph / Security API)
$script:TenantId     = $null
$script:ClientId     = $null
$script:ClientSecret = $null  # [securestring] once initialized
$script:GraphToken   = $null  # Cached bearer token object (populated on demand)

# SCCM content source root (UNC path used by New-PSATSoftwareTest and other
# packaging helpers). Populated by Initialize-PSAdminToolkit when supplied.
$script:SCCMStoreRoot = $null

# Caches populated lazily by functions that need them
$script:CMTSInfo = $null      # Task sequence package cache for OSD helpers
$script:TSIDs    = $null
$script:TSName   = $null
$script:MsgID    = $null

# Initialization flag - functions can check this to fail fast with a helpful
# message if the caller forgot to run Initialize-PSAdminToolkit first.
$script:PSAdminToolkitInitialized = $false

# ---------------------------------------------------------------------------
# 2. Recursive dot-sourcing of Public\ and Private\
# ---------------------------------------------------------------------------
$ModuleRoot = Split-Path -Path $PSCommandPath -Parent
Write-Verbose "Importing PSAdminToolkit from '$ModuleRoot'..."

$TargetFolders = @('Public', 'Private')

foreach ($Folder in $TargetFolders) {
    $TargetPath = Join-Path -Path $ModuleRoot -ChildPath $Folder
    if (-not (Test-Path -Path $TargetPath)) {
        Write-Verbose "Skipping '$Folder' (path not found)."
        continue
    }

    # -Recurse so subfolders under Public\ (SCCM, MDE, Network, System) are
    # discovered automatically. Any new subfolder is picked up on next import.
    $Ps1Files = @(Get-ChildItem -Path $TargetPath -Filter '*.ps1' -File -Recurse -ErrorAction SilentlyContinue)
    Write-Verbose ("Loading {0} function file(s) from '{1}'..." -f $Ps1Files.Count, $Folder)

    foreach ($Ps1 in $Ps1Files) {
        try {
            . $Ps1.FullName
            Write-Verbose "  Loaded $($Ps1.FullName.Substring($ModuleRoot.Length + 1))"
        }
        catch {
            Write-Error "Failed to dot-source '$($Ps1.FullName)': $($_.Exception.Message)"
        }
    }
}

# ---------------------------------------------------------------------------
# 3. Export
# ---------------------------------------------------------------------------
# Wildcard export keeps things simple during development. The .psd1 manifest
# (FunctionsToExport) is the authoritative, explicit export list and is kept
# in sync by Update-PSAdminToolkitExports.ps1.
Export-ModuleMember -Function *
