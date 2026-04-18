function Get-PSATLastBootTime {
<#
.SYNOPSIS
    Returns the last boot time of one or more remote Windows devices.

.DESCRIPTION
    Pings each device first to avoid a long WMI timeout on unreachable hosts,
    then queries Win32_OperatingSystem.LastBootUpTime over WMI and converts
    the CIM_DATETIME string to a local [datetime] using the WMI object's
    built-in ConvertToDateTime() method.

.PARAMETER HostName
    One or more hostnames to query. Accepts pipeline input by value or by
    property name.

.PARAMETER Count
    Number of ICMP echo requests used for the reachability probe. Default 2.

.EXAMPLE
    PS> Get-PSATLastBootTime -HostName 'LAP-01234'

    HostName    LastBootTime          Reachable
    --------    ------------          ---------
    LAP-01234   2026-04-15 08:12:03     True

.EXAMPLE
    PS> 'LAP-01234','LAP-09999' | Get-PSATLastBootTime

    Pipes two hostnames; returns one object per host regardless of reachability
    so downstream filtering is straightforward.

.NOTES
    Engine   : Windows PowerShell 5.1 (Desktop)
    WMI only : Uses Get-WmiObject by design; no CIM cmdlets.
    Output   : [pscustomobject] with HostName, LastBootTime, Reachable, Error.
#>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, ValueFromPipeline = $true, ValueFromPipelineByPropertyName = $true)]
        [ValidateNotNullOrEmpty()]
        [Alias('ComputerName', 'Name')]
        [string[]] $HostName,

        [ValidateRange(1, 10)]
        [int] $Count = 2
    )

    process {
        foreach ($h in $HostName) {
            $result = [ordered]@{
                HostName     = $h
                LastBootTime = $null
                Reachable    = $false
                Error        = $null
            }

            if (-not (Test-Connection -ComputerName $h -Count $Count -Quiet -ErrorAction SilentlyContinue)) {
                $result.Error = 'Unreachable (ICMP).'
                Write-Verbose "Unable to reach '$h'."
                [pscustomobject] $result
                continue
            }

            $result.Reachable = $true

            try {
                $os = Get-WmiObject -ComputerName $h -Class Win32_OperatingSystem -ErrorAction Stop
                if ($null -ne $os) {
                    $result.LastBootTime = $os.ConvertToDateTime($os.LastBootUpTime)
                }
                else {
                    $result.Error = 'Win32_OperatingSystem returned null.'
                }
            }
            catch {
                $result.Error = $_.Exception.Message
                Write-Verbose "WMI query failed on '$h': $($result.Error)"
            }

            [pscustomobject] $result
        }
    }
}
