function Get-PSATMDEDevice {
<#
.SYNOPSIS
    Queries Microsoft Defender for Endpoint (MDE) for one or more devices by
    hostname and returns a normalized device-info object.

.DESCRIPTION
    Acquires a bearer token from Entra ID using the client-credentials flow
    against the Security Center API scope
    (https://api.securitycenter.microsoft.com/.default), then calls
    /api/machines with an OData $filter matching 'computerDnsName in (...)'.

    For each returned machine, computes a normalized result object with short
    hostname, IP, OS platform/version, UBR, onboarding status, and FirstSeen /
    LastSeen translated from UTC to the local time zone.

    Credentials come from the $script:-scoped values populated by
    Initialize-PSAdminToolkit. This function does NOT accept raw credentials
    on the command line — that forces every consumer to go through the
    module's initialization path and keeps secrets out of shell history.

.PARAMETER HostName
    One or more short hostnames (without domain suffix). The function appends
    the local machine's DNS domain automatically, since the MDE API's
    computerDnsName is FQDN-shaped.

.EXAMPLE
    PS> Get-PSATMDEDevice -HostName 'LAP-01234'

    Returns the MDE row for the matching device.

.EXAMPLE
    PS> 'LAP-01234','LAP-09999' | Get-PSATMDEDevice

    Pipes multiple hostnames.

.NOTES
    Engine   : Windows PowerShell 5.1 (Desktop)
    API      : Microsoft Defender for Endpoint (Security Center) REST API.
    Scope    : App registration requires 'Machine.Read.All' on the
               WindowsDefenderATP resource.
    State    : Requires Initialize-PSAdminToolkit so $script:TenantId,
               $script:ClientId, and $script:ClientSecret are populated.
#>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, ValueFromPipeline = $true, ValueFromPipelineByPropertyName = $true)]
        [ValidateNotNullOrEmpty()]
        [Alias('ComputerName', 'Name')]
        [string[]] $HostName
    )

    begin {
        if (-not $script:PSAdminToolkitInitialized) {
            throw 'PSAdminToolkit is not initialized. Run Initialize-PSAdminToolkit before calling this function.'
        }
        if ([string]::IsNullOrWhiteSpace($script:TenantId) -or
            [string]::IsNullOrWhiteSpace($script:ClientId) -or
            $null -eq $script:ClientSecret) {
            throw 'MDE credentials are not set. Re-run Initialize-PSAdminToolkit with -TenantId, -ClientId, and -ClientSecret.'
        }

        # Resolve DNS domain once per invocation.
        $cs       = Get-WmiObject -Class Win32_ComputerSystem -ErrorAction Stop
        $csDomain = $cs.Domain

        # Unwrap SecureString to plaintext ONLY inside the auth request body.
        $plainSecret = [System.Net.NetworkCredential]::new('', $script:ClientSecret).Password

        $authUrl = "https://login.microsoftonline.com/$($script:TenantId)/oauth2/v2.0/token"
        $tokenBody = @{
            grant_type    = 'client_credentials'
            client_id     = $script:ClientId
            client_secret = $plainSecret
            scope         = 'https://api.securitycenter.microsoft.com/.default'
        }

        try {
            $tokenResponse = Invoke-RestMethod -Uri $authUrl `
                                               -Method POST `
                                               -Body $tokenBody `
                                               -ContentType 'application/x-www-form-urlencoded' `
                                               -ErrorAction Stop
        }
        finally {
            # Scrub the plaintext variable out of memory as soon as possible.
            $plainSecret = $null
        }
        $accessToken = $tokenResponse.access_token
        $tzLocal     = [System.TimeZoneInfo]::Local
    }

    process {
        # Collect all hostnames from this pipeline batch into one OData $filter.
        $fqdnList = ($HostName | ForEach-Object { "'$($_).$csDomain'" }) -join ','
        $uri = "https://api.securitycenter.microsoft.com/api/machines?`$filter=computerDnsName in ($fqdnList)"

        try {
            $response = Invoke-RestMethod -Uri $uri `
                                          -Headers @{ Authorization = "Bearer $accessToken" } `
                                          -ErrorAction Stop
        }
        catch {
            Write-Error "MDE API call failed: $($_.Exception.Message)"
            return
        }

        if (-not $response -or -not $response.value) {
            Write-Verbose 'MDE returned no machines for the supplied hostnames.'
            return
        }

        foreach ($m in $response.value) {
            $dns = $m.computerDnsName
            $shortName = if ($dns -and $dns.Contains('.')) {
                $dns.Substring(0, $dns.IndexOf('.'))
            }
            else { $dns }

            $firstSeen = $null
            $lastSeen  = $null
            try {
                if ($m.firstSeen) {
                    $trimmed = $m.firstSeen.Substring(0, $m.firstSeen.IndexOf('.'))
                    $utc     = [datetime]::ParseExact($trimmed, 'yyyy-MM-ddTHH:mm:ss', [System.Globalization.CultureInfo]::InvariantCulture)
                    $firstSeen = [System.TimeZoneInfo]::ConvertTimeFromUtc($utc, $tzLocal)
                }
                if ($m.lastSeen) {
                    $trimmed = $m.lastSeen.Substring(0, $m.lastSeen.IndexOf('.'))
                    $utc     = [datetime]::ParseExact($trimmed, 'yyyy-MM-ddTHH:mm:ss', [System.Globalization.CultureInfo]::InvariantCulture)
                    $lastSeen  = [System.TimeZoneInfo]::ConvertTimeFromUtc($utc, $tzLocal)
                }
            }
            catch {
                Write-Verbose "Timestamp parse failed for '$shortName': $($_.Exception.Message)"
            }

            $ubr = $null
            if ($m.agentVersion) {
                $parts = $m.agentVersion.Split('.')
                if ($parts.Count -ge 4) { $ubr = $parts[3] }
            }

            [pscustomobject][ordered]@{
                HostName         = $shortName
                IP               = $m.lastIpAddress
                FirstSeen        = $firstSeen
                LastSeen         = $lastSeen
                OS               = $m.osPlatform
                OSVersion        = $m.version
                UBR              = $ubr
                OnboardingStatus = $m.onboardingStatus
            }
        }
    }
}
