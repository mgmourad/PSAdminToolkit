function Initialize-PSAdminToolkit {
<#
.SYNOPSIS
    Initializes PSAdminToolkit module state for the current PowerShell session.

.DESCRIPTION
    Populates the module-scope ($script:) configuration variables that the
    rest of PSAdminToolkit relies on. This function is intentionally the one
    and only entry point for setting environment-specific values (SCCM site,
    Entra ID app registration) so that no other function in the module has to
    hardcode tenant IDs, site codes, server names, or credentials.

    Call this once per session (typically in a profile or at the top of a
    script) BEFORE invoking any other toolkit function.

    Variables set by this function:
        $script:CMServer                   - SMS provider FQDN
        $script:CMSiteCode                 - 3-character ConfigMgr site code
        $script:SMSNS                      - WMI namespace 'root\sms\Site_<code>'
        $script:SCCMStoreRoot              - UNC path to the SCCM content source root
        $script:TenantId                   - Entra ID tenant GUID
        $script:ClientId                   - App registration client ID
        $script:ClientSecret               - App registration client secret (SecureString)
        $script:PSAdminToolkitInitialized  - Set to $true on success

.PARAMETER CMServer
    Fully qualified domain name of the ConfigMgr SMS Provider / primary site
    server. Example: 'cm01.contoso.local'.

.PARAMETER CMSiteCode
    Three-character ConfigMgr site code. Example: 'P01'. Used to build the
    WMI namespace automatically as 'root\sms\Site_<CMSiteCode>'.

.PARAMETER TenantId
    Microsoft Entra ID (Azure AD) tenant GUID used for MDE / Graph calls.

.PARAMETER ClientId
    Application (client) ID of the Entra ID app registration used for MDE /
    Graph calls.

.PARAMETER ClientSecret
    Client secret for the Entra ID app registration, provided as a
    [System.Security.SecureString]. To supply it interactively, use
    Read-Host -AsSecureString. The plaintext value is never stored on disk by
    this module.

.PARAMETER SCCMStoreRoot
    Optional UNC path to the SCCM content source root used by packaging
    helpers (e.g. New-PSATSoftwareTest, New-PSATPSADT). Example:
    '\\fs01\SCCMStore\Application'.

.PARAMETER PassThru
    If specified, emits a [pscustomobject] summarizing the initialized state
    (secret redacted) so the caller can confirm what was set.

.EXAMPLE
    PS> $secret = Read-Host 'Client secret' -AsSecureString
    PS> Initialize-PSAdminToolkit -CMServer 'cm01.contoso.local' `
                                  -CMSiteCode 'P01' `
                                  -TenantId   '00000000-0000-0000-0000-000000000000' `
                                  -ClientId   '11111111-1111-1111-1111-111111111111' `
                                  -ClientSecret $secret

    Initializes the toolkit for a ConfigMgr primary site with code 'P01' and
    the provided Entra ID app registration.

.EXAMPLE
    PS> Initialize-PSAdminToolkit -CMServer 'cm01.contoso.local' -CMSiteCode 'P01'

    Initializes only the SCCM side; MDE-dependent functions will fail fast
    with a helpful error until Entra ID parameters are also supplied.

.EXAMPLE
    PS> Initialize-PSAdminToolkit -CMServer cm01 -CMSiteCode P01 -PassThru

    Initializes and returns an object describing the state for confirmation.

.INPUTS
    None. Parameters must be supplied by name.

.OUTPUTS
    None by default. [pscustomobject] when -PassThru is specified.

.NOTES
    Engine     : Windows PowerShell 5.1 (Desktop)
    WMI only   : The SMSNS namespace is consumed by Get-WmiObject, not Get-CimInstance.
    Idempotent : Calling this function repeatedly simply overwrites the
                 existing module state; the last call wins.
#>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $false)]
        [ValidateNotNullOrEmpty()]
        [string] $CMServer,

        [Parameter(Mandatory = $false)]
        [ValidatePattern('^[A-Za-z0-9]{3}$')]
        [string] $CMSiteCode,

        [Parameter(Mandatory = $false)]
        [ValidatePattern('^[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$')]
        [string] $TenantId,

        [Parameter(Mandatory = $false)]
        [ValidatePattern('^[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$')]
        [string] $ClientId,

        [Parameter(Mandatory = $false)]
        [System.Security.SecureString] $ClientSecret,

        [Parameter(Mandatory = $false)]
        [ValidateNotNullOrEmpty()]
        [string] $SCCMStoreRoot,

        [switch] $PassThru
    )

    begin {
        Write-Verbose 'Initialize-PSAdminToolkit: start.'
    }

    process {
        # --- SCCM --------------------------------------------------------
        if ($PSBoundParameters.ContainsKey('CMServer')) {
            $script:CMServer = $CMServer
            Write-Verbose "Set `$script:CMServer = '$CMServer'"
        }

        if ($PSBoundParameters.ContainsKey('CMSiteCode')) {
            $script:CMSiteCode = $CMSiteCode.ToUpper()
            $script:SMSNS      = "root\sms\Site_$($script:CMSiteCode)"
            Write-Verbose "Set `$script:CMSiteCode = '$($script:CMSiteCode)'"
            Write-Verbose "Set `$script:SMSNS      = '$($script:SMSNS)'"
        }

        # --- MDE / Entra ID ---------------------------------------------
        if ($PSBoundParameters.ContainsKey('TenantId')) {
            $script:TenantId = $TenantId
            Write-Verbose "Set `$script:TenantId = '$TenantId'"
        }

        if ($PSBoundParameters.ContainsKey('ClientId')) {
            $script:ClientId = $ClientId
            Write-Verbose "Set `$script:ClientId = '$ClientId'"
        }

        if ($PSBoundParameters.ContainsKey('ClientSecret')) {
            $script:ClientSecret = $ClientSecret
            Write-Verbose 'Set $script:ClientSecret (SecureString, value redacted).'
        }

        # --- Packaging / content source ----------------------------------
        if ($PSBoundParameters.ContainsKey('SCCMStoreRoot')) {
            $script:SCCMStoreRoot = $SCCMStoreRoot
            Write-Verbose "Set `$script:SCCMStoreRoot = '$SCCMStoreRoot'"
        }

        $script:PSAdminToolkitInitialized = $true
    }

    end {
        if ($PassThru) {
            [pscustomobject]@{
                CMServer         = $script:CMServer
                CMSiteCode       = $script:CMSiteCode
                SMSNS            = $script:SMSNS
                SCCMStoreRoot    = $script:SCCMStoreRoot
                TenantId         = $script:TenantId
                ClientId         = $script:ClientId
                ClientSecretSet  = [bool]$script:ClientSecret
                Initialized      = $script:PSAdminToolkitInitialized
                InitializedAtUtc = (Get-Date).ToUniversalTime()
            }
        }

        Write-Verbose 'Initialize-PSAdminToolkit: complete.'
    }
}
