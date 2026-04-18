function Get-PSATPingStatus {
<#
.SYNOPSIS
    Asynchronously pings one or more hosts, or every member of an SCCM
    collection, and returns an online/offline summary.

.DESCRIPTION
    Uses [System.Net.NetworkInformation.Ping]::SendPingAsync so the total
    latency is dominated by the slowest host rather than the sum of per-host
    round-trips, which matters when the caller passes a large collection.

    Two parameter sets:

      * ByHostName     : one or more hostnames (pipeline-friendly).
      * ByCollectionID : resolves the collection's membership via WMI and
                         pings every device in it.

    A host is reported Online when at least one of its N pings returns
    Status='Success'.

.PARAMETER HostName
    One or more hostnames. Accepts pipeline input.

.PARAMETER CollectionID
    SCCM device collection ID. Membership is resolved via
    SMS_CM_RES_COLL_<id> in the SMS provider namespace.

.PARAMETER PingCount
    Number of pings to send per host. Default: 2. Valid range: 1-10.

.EXAMPLE
    PS> Get-PSATPingStatus -HostName 'LAP-01234'

    Pings one host and returns {HostName, IP, Online}.

.EXAMPLE
    PS> 'LAP-01234','LAP-09999' | Get-PSATPingStatus -PingCount 4

    Pipes multiple hostnames; 4 pings each.

.EXAMPLE
    PS> Get-PSATPingStatus -CollectionID 'P0100123'

    Pings every member of the specified SCCM collection.

.NOTES
    Engine   : Windows PowerShell 5.1 (Desktop)
    WMI only : Collection membership lookup uses Get-WmiObject.
    State    : -CollectionID mode requires Initialize-PSAdminToolkit to have
               set $script:CMServer and $script:SMSNS.
#>
    [CmdletBinding(DefaultParameterSetName = 'ByHostName')]
    param(
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHostName',
                   ValueFromPipeline = $true, ValueFromPipelineByPropertyName = $true)]
        [ValidateNotNullOrEmpty()]
        [Alias('Computer', 'ComputerName', 'Host')]
        [string[]] $HostName,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByCollectionID')]
        [ValidateNotNullOrEmpty()]
        [string] $CollectionID,

        [ValidateRange(1, 10)]
        [int] $PingCount = 2
    )

    begin {
        $hostnameList = [System.Collections.Generic.List[string]]::new()

        if ($PSCmdlet.ParameterSetName -eq 'ByCollectionID') {
            if (-not $script:PSAdminToolkitInitialized) {
                throw 'PSAdminToolkit is not initialized. Run Initialize-PSAdminToolkit before using -CollectionID.'
            }
            $members = Get-WmiObject -ComputerName $script:CMServer `
                                     -Namespace   $script:SMSNS `
                                     -Class       "SMS_CM_RES_COLL_$CollectionID" `
                                     -ErrorAction Stop
            if ($members) {
                foreach ($m in $members) { $hostnameList.Add($m.Name) }
            }
            Write-Verbose ("Collection '{0}' resolved to {1} device(s)." -f $CollectionID, $hostnameList.Count)
        }
    }

    process {
        if ($PSCmdlet.ParameterSetName -eq 'ByHostName') {
            foreach ($h in $HostName) { $hostnameList.Add($h) }
        }
    }

    end {
        if ($hostnameList.Count -eq 0) {
            Write-Verbose 'No hostnames to ping.'
            return
        }

        Write-Verbose ("Dispatching {0} async ping(s) across {1} host(s)..." -f ($hostnameList.Count * $PingCount), $hostnameList.Count)

        $queue    = [System.Collections.Queue]::new()
        $pingHash = @{}

        foreach ($hn in $hostnameList) {
            if (-not $pingHash.ContainsKey($hn)) {
                $pingHash[$hn] = [System.Collections.ArrayList]::new()
            }
            for ($i = 0; $i -lt $PingCount; $i++) {
                $p = [System.Net.NetworkInformation.Ping]::new()
                $queue.Enqueue(@{
                    Host  = $hn
                    Ping  = $p
                    Async = $p.SendPingAsync($hn)
                })
            }
        }

        while ($queue.Count -gt 0) {
            $item = $queue.Dequeue()
            if ($item.Async.IsCompleted) {
                $null = $pingHash[$item.Host].Add(@{
                    Host          = $item.Host
                    RoundtripTime = $item.Async.Result.RoundtripTime
                    Status        = $item.Async.Result.Status
                    IPAddress     = $item.Async.Result.Address.IPAddressToString
                })
            }
            else {
                $queue.Enqueue($item)
            }
        }

        foreach ($key in $pingHash.Keys) {
            $statuses = $pingHash[$key] | ForEach-Object { $_.Status } | Select-Object -Unique
            $online   = [bool]($statuses -contains 'Success')
            $ip       = ($pingHash[$key] | ForEach-Object { $_.IPAddress } | Where-Object { $_ } | Select-Object -Unique) -join ','

            [pscustomobject][ordered]@{
                HostName = $key
                IP       = $ip
                Online   = $online
            }
        }
    }
}
