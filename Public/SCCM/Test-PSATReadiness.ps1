function Test-PSATReadiness {
<#
.SYNOPSIS
    Runs a battery of self-checks against PSAdminToolkit's runtime state.

.DESCRIPTION
    Replaces the legacy dev-stub Test-Function with a real module-readiness
    check suitable for CI pipelines, session bootstraps, and troubleshooting.

    Returns one [pscustomobject] per check with the following shape:

        Check        : <short name>
        Category     : Module | SCCM | MDE | Environment
        Passed       : $true | $false
        Detail       : <human-readable explanation>
        Duration     : [timespan] how long the check took

    Ships the following checks out of the box:

        * Initialize-PSAdminToolkit has been invoked this session.
        * SCCM settings ($script:CMServer, $script:CMSiteCode, $script:SMSNS) are populated.
        * The configured SCCM server is reachable by ICMP.
        * The SMS provider WMI namespace responds (SMS_Site class).
        * MDE credentials ($script:TenantId, $script:ClientId, $script:ClientSecret) are populated.
        * The host is running Windows PowerShell 5.1 Desktop (the supported engine).

    Individual check categories can be skipped with -SkipSCCM, -SkipMDE, or
    -SkipEnvironment. When -FailFast is set, the first failing check raises
    a terminating error; otherwise every check runs and emits its own result
    object, which is the CI-friendly default.

.PARAMETER SkipSCCM
    Skips SCCM-related checks (server reachability, WMI probe).

.PARAMETER SkipMDE
    Skips MDE / Entra ID credential checks.

.PARAMETER SkipEnvironment
    Skips engine / edition checks.

.PARAMETER FailFast
    Throws a terminating error on the first failed check. Useful inside
    `begin {}` blocks of other scripts to bail out before doing real work.

.EXAMPLE
    PS> Test-PSATReadiness | Format-Table Check, Passed, Detail

    Runs all checks and prints a compact report.

.EXAMPLE
    PS> if ((Test-PSATReadiness).Where({ -not $_.Passed })) { throw 'Not ready.' }

    CI-friendly usage: treat any failure as a hard stop.

.NOTES
    Engine   : Windows PowerShell 5.1 (Desktop)
    WMI only : Uses Get-WmiObject; no CIM cmdlets.
    Why it exists : This function deliberately replaces the old Test-Function
                    dev stub. It's shaped like a Pester-friendly contract —
                    one object per assertion, with Passed/Detail — so it can
                    be consumed by CI, dashboards, or exported as JSON.
#>
    [CmdletBinding()]
    param(
        [switch] $SkipSCCM,
        [switch] $SkipMDE,
        [switch] $SkipEnvironment,
        [switch] $FailFast
    )

    # Internal helper: emits one result object and optionally throws.
    $emit = {
        param($Check, $Category, $Passed, $Detail, $Duration)
        $obj = [pscustomobject]@{
            Check    = $Check
            Category = $Category
            Passed   = [bool]$Passed
            Detail   = $Detail
            Duration = $Duration
        }
        if ($FailFast -and -not $obj.Passed) {
            throw "Readiness check failed: $Check -- $Detail"
        }
        $obj
    }

    # -----------------------------------------------------------------
    # 1. Module / state
    # -----------------------------------------------------------------
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $initialized = [bool]$script:PSAdminToolkitInitialized
    $sw.Stop()
    & $emit 'Initialize-PSAdminToolkit invoked' 'Module' $initialized `
        $(if ($initialized) { 'Module state is initialized.' }
          else { 'Call Initialize-PSAdminToolkit before using other functions.' }) `
        $sw.Elapsed

    # -----------------------------------------------------------------
    # 2. SCCM checks
    # -----------------------------------------------------------------
    if (-not $SkipSCCM) {

        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        $sccmConfigured = -not [string]::IsNullOrWhiteSpace($script:CMServer) -and
                          -not [string]::IsNullOrWhiteSpace($script:CMSiteCode) -and
                          -not [string]::IsNullOrWhiteSpace($script:SMSNS)
        $sw.Stop()
        & $emit 'SCCM settings populated' 'SCCM' $sccmConfigured `
            $(if ($sccmConfigured) { "CMServer='$script:CMServer', SiteCode='$script:CMSiteCode', SMSNS='$script:SMSNS'" }
              else { 'CMServer / CMSiteCode / SMSNS not set. Re-run Initialize-PSAdminToolkit.' }) `
            $sw.Elapsed

        if ($sccmConfigured) {
            $sw = [System.Diagnostics.Stopwatch]::StartNew()
            $reachable = Test-Connection -ComputerName $script:CMServer -Count 2 -Quiet -ErrorAction SilentlyContinue
            $sw.Stop()
            & $emit 'SCCM server reachable (ICMP)' 'SCCM' $reachable `
                $(if ($reachable) { "Ping succeeded to '$script:CMServer'." }
                  else { "ICMP probe to '$script:CMServer' failed." }) `
                $sw.Elapsed

            $sw = [System.Diagnostics.Stopwatch]::StartNew()
            $wmiOK = $false
            $wmiDetail = ''
            try {
                $site = Get-WmiObject -ComputerName $script:CMServer `
                                      -Namespace  $script:SMSNS `
                                      -Class      SMS_Site `
                                      -ErrorAction Stop |
                        Select-Object -First 1
                $wmiOK = $null -ne $site
                $wmiDetail = if ($wmiOK) { "SMS_Site responded (SiteCode=$($site.SiteCode), Version=$($site.Version))." }
                             else { 'SMS_Site query returned null.' }
            }
            catch {
                $wmiDetail = "WMI query failed: $($_.Exception.Message)"
            }
            $sw.Stop()
            & $emit 'SMS provider WMI probe' 'SCCM' $wmiOK $wmiDetail $sw.Elapsed
        }
    }

    # -----------------------------------------------------------------
    # 3. MDE checks
    # -----------------------------------------------------------------
    if (-not $SkipMDE) {
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        $mdeConfigured = -not [string]::IsNullOrWhiteSpace($script:TenantId) -and
                         -not [string]::IsNullOrWhiteSpace($script:ClientId) -and
                         $null -ne $script:ClientSecret
        $sw.Stop()
        & $emit 'MDE credentials populated' 'MDE' $mdeConfigured `
            $(if ($mdeConfigured) { "TenantId set, ClientId set, ClientSecret present (SecureString)." }
              else { 'One or more of TenantId / ClientId / ClientSecret are not set.' }) `
            $sw.Elapsed
    }

    # -----------------------------------------------------------------
    # 4. Environment checks
    # -----------------------------------------------------------------
    if (-not $SkipEnvironment) {
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        $isDesktop51 = ($PSVersionTable.PSEdition -eq 'Desktop') -and
                       ($PSVersionTable.PSVersion.Major -eq 5) -and
                       ($PSVersionTable.PSVersion.Minor -ge 1)
        $sw.Stop()
        & $emit 'Engine is Windows PowerShell 5.1' 'Environment' $isDesktop51 `
            ("Detected PSVersion={0}, PSEdition={1}." -f $PSVersionTable.PSVersion, $PSVersionTable.PSEdition) `
            $sw.Elapsed
    }
}
