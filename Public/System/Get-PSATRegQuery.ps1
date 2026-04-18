function Get-PSATRegQuery {
<#
.SYNOPSIS
    Queries the Windows uninstall registry hives (64-bit and 32-bit) for an
    application by display name or product GUID, locally or on a remote host.

.DESCRIPTION
    Reads HKLM\SOFTWARE\...\Uninstall\* and HKLM\SOFTWARE\WOW6432Node\...\Uninstall\*
    and returns the standard inventory fields (Publisher, DisplayName,
    DisplayVersion, InstallLocation, UninstallString, PSChildName).

    Three usage modes via parameter sets:

      * ByAppName : LIKE-match on DisplayName.
      * ByGUID    : exact MSI ProductCode (e.g. '{12345678-ABCD-EF12-3456-1234567890AB}').
      * Remote    : combines either of the above with -HostName, runs the query
                    on the remote host via Invoke-Command (WinRM).

    For remote queries, the function resolves DNS and pings before invoking, and
    can optionally refuse to query hosts whose resolved IP matches a caller-supplied
    block-list pattern (useful for honoring environment-specific egress policies).
    The original NTTA implementation hardcoded a 172.* / 10.128.* deny list as
    'security policy'; that has been parameterized via -BlockedIPPattern so the
    function isn't bound to one site's network plan.

.PARAMETER AppName
    Application display name. Substring match (LIKE *AppName*). Mutually
    exclusive with -GUID.

.PARAMETER GUID
    MSI product GUID, including curly braces. Mutually exclusive with -AppName.

.PARAMETER HostName
    Optional remote computer name (DNS-resolvable). When supplied, the lookup
    runs on that host via WinRM.

.PARAMETER BlockedIPPattern
    One or more wildcard patterns to block remote queries against. The resolved
    IP is matched with -like for each pattern. Default: empty (no blocks).

.EXAMPLE
    PS> Get-PSATRegQuery -AppName 'Google Chrome'

    Returns local uninstall entries whose DisplayName contains 'Google Chrome'.

.EXAMPLE
    PS> Get-PSATRegQuery -GUID '{12345678-ABCD-EF12-3456-1234567890AB}'

    Returns the local uninstall entry for the exact GUID.

.EXAMPLE
    PS> Get-PSATRegQuery -AppName 'Zoom' -HostName 'LAP-01234'

    Resolves and pings LAP-01234, then runs the lookup remotely via WinRM.

.EXAMPLE
    PS> Get-PSATRegQuery -AppName 'Zoom' -HostName 'LAP-01234' -BlockedIPPattern '172.*','10.128.*'

    Same as above but blocks remote queries against those IP ranges.

.NOTES
    Engine   : Windows PowerShell 5.1 (Desktop)
    Remoting : Uses Invoke-Command (WinRM) when -HostName is supplied.
    State    : Stateless — does not consume Initialize-PSAdminToolkit values.
#>
    [CmdletBinding(DefaultParameterSetName = 'ByAppName')]
    param(
        [Parameter(Mandatory = $true, ParameterSetName = 'ByAppName')]
        [Parameter(Mandatory = $true, ParameterSetName = 'RemoteByAppName')]
        [ValidateNotNullOrEmpty()]
        [string] $AppName,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByGUID')]
        [Parameter(Mandatory = $true, ParameterSetName = 'RemoteByGUID')]
        [ValidatePattern('^\{[0-9A-Fa-f]{8}-([0-9A-Fa-f]{4}-){3}[0-9A-Fa-f]{12}\}$')]
        [string] $GUID,

        [Parameter(Mandatory = $true, ParameterSetName = 'RemoteByAppName')]
        [Parameter(Mandatory = $true, ParameterSetName = 'RemoteByGUID')]
        [ValidateNotNullOrEmpty()]
        [Alias('ComputerName')]
        [string] $HostName,

        [Parameter(ParameterSetName = 'RemoteByAppName')]
        [Parameter(ParameterSetName = 'RemoteByGUID')]
        [string[]] $BlockedIPPattern
    )

    $hivePaths = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )

    # Local-only path: no HostName supplied.
    if ($PSCmdlet.ParameterSetName -in @('ByAppName', 'ByGUID')) {
        foreach ($hive in $hivePaths) {
            try {
                if ($PSCmdlet.ParameterSetName -eq 'ByGUID') {
                    $result = Get-ItemProperty -Path "$($hive.TrimEnd('*'))$GUID" -ErrorAction SilentlyContinue
                }
                else {
                    $result = Get-ItemProperty -Path $hive -ErrorAction SilentlyContinue |
                              Where-Object { $_.DisplayName -like "*$AppName*" }
                }
            }
            catch {
                Write-Verbose "Hive '$hive' read failed: $($_.Exception.Message)"
                continue
            }

            if ($result) {
                $result | Select-Object Publisher, DisplayName, DisplayVersion,
                                        InstallLocation, UninstallString, PSChildName
            }
        }
        return
    }

    # Remote path: validate connectivity first.
    try {
        $resolved = Resolve-DnsName -Name $HostName -Type A -ErrorAction Stop
    }
    catch {
        Write-Error "DNS resolution failed for '$HostName': $($_.Exception.Message)"
        return
    }

    $hostIP = ($resolved | Where-Object { $_.IPAddress } | Select-Object -First 1).IPAddress
    if (-not $hostIP) {
        Write-Error "Could not resolve an A record for '$HostName'."
        return
    }
    Write-Verbose "Resolved '$HostName' to $hostIP."

    if ($BlockedIPPattern) {
        foreach ($pattern in $BlockedIPPattern) {
            if ($hostIP -like $pattern) {
                Write-Warning "Resolved IP '$hostIP' matches blocked pattern '$pattern'. Aborting remote query."
                return
            }
        }
    }

    if (-not (Test-Connection -ComputerName $hostIP -Count 2 -Quiet -ErrorAction SilentlyContinue)) {
        Write-Warning "Host '$HostName' ($hostIP) is not reachable."
        return
    }

    # Remote scriptblock — return the same projection as the local path. We pass
    # both AppName and GUID; the scriptblock branches on whichever one is set.
    $remoteScript = {
        param($AppName, $GUID, $hivePaths)
        foreach ($hive in $hivePaths) {
            try {
                if ($GUID) {
                    $result = Get-ItemProperty -Path "$($hive.TrimEnd('*'))$GUID" -ErrorAction SilentlyContinue
                }
                else {
                    $result = Get-ItemProperty -Path $hive -ErrorAction SilentlyContinue |
                              Where-Object { $_.DisplayName -like "*$AppName*" }
                }
            }
            catch { continue }

            if ($result) {
                $result | Select-Object Publisher, DisplayName, DisplayVersion,
                                        InstallLocation, UninstallString, PSChildName
            }
        }
    }

    try {
        Invoke-Command -ComputerName $HostName `
                       -ScriptBlock   $remoteScript `
                       -ArgumentList  $AppName, $GUID, $hivePaths `
                       -ErrorAction   Stop
    }
    catch {
        Write-Error "Remote query on '$HostName' failed: $($_.Exception.Message)"
    }
}
