function Get-PSATIPAddress {
<#
.SYNOPSIS
    Returns IP/MAC/NIC info from SCCM inventory for devices or users.

.DESCRIPTION
    Queries SMS_G_System_Network_Adapter_Configuration joined with an SCCM
    collection membership class and returns one object per adapter row. By
    default the 'All Systems' collection (SMS00001) is used; a specific
    CollectionID can be supplied to scope the query. Optional IPAddress
    substring further filters the result set.

    Requires Initialize-PSAdminToolkit to have been called so that
    $script:CMServer and $script:SMSNS are populated.

.PARAMETER HostName
    DNS host name of the device to query.

.PARAMETER CollectionID
    Exact CollectionID whose members should be queried.

.PARAMETER User
    Substring match on the primary user name.

.PARAMETER IPAddress
    Optional substring match on IPAddress, e.g. '10.0.'.

.EXAMPLE
    PS> Get-PSATIPAddress -HostName 'P-ABC1234'

    Returns every IP-bearing adapter for P-ABC1234.

.EXAMPLE
    PS> Get-PSATIPAddress -CollectionID 'P0100600' -IPAddress '10.0.'

    Returns adapters in that collection whose IP starts with '10.0.'.

.NOTES
    Engine   : Windows PowerShell 5.1 (Desktop)
    WMI only : Uses Get-WmiObject; no CIM cmdlets.
#>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHostName')]
        [ValidateNotNullOrEmpty()]
        [string] $HostName,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByCollectionID')]
        [ValidateNotNullOrEmpty()]
        [string] $CollectionID,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByUser')]
        [ValidateNotNullOrEmpty()]
        [string] $User,

        [Parameter()]
        [string] $IPAddress
    )

    if (-not $script:PSAdminToolkitInitialized) {
        throw 'PSAdminToolkit is not initialized. Run Initialize-PSAdminToolkit before calling this function.'
    }

    switch ($PSCmdlet.ParameterSetName) {
        'ByHostName'     { $wqlCollectionID = 'SMS00001' }
        'ByCollectionID' { $wqlCollectionID = $CollectionID }
        'ByUser'         { $wqlCollectionID = 'SMS00001' }
    }

    $ipFilter = ''
    if ($IPAddress) {
        $ipFilter = "AND SMS_G_System_Network_Adapter_Configuration.IPAddress LIKE '%$IPAddress%'"
    }

    $baseQuery = @"
SELECT * FROM SMS_CM_RES_COLL_$wqlCollectionID
INNER JOIN SMS_G_System_Network_Adapter_Configuration ON SMS_G_System_Network_Adapter_Configuration.ResourceID = SMS_CM_RES_COLL_$wqlCollectionID.ResourceID
WHERE IPAddress IS NOT NULL
AND Servicename != 'VMSNPXYMP'
"@

    switch ($PSCmdlet.ParameterSetName) {
        'ByHostName'     { $query = $baseQuery + " AND DNSHostname = '$HostName' $ipFilter" }
        'ByCollectionID' { $query = $baseQuery + " $ipFilter" }
        'ByUser'         { $query = $baseQuery + " AND SMS_CM_RES_COLL_SMS00001.Username LIKE '%$User%' $ipFilter" }
    }

    $results = Get-WmiObject -ComputerName $script:CMServer `
                             -Namespace    $script:SMSNS `
                             -Query        $query `
                             -ErrorAction  SilentlyContinue

    if (-not $results) {
        Write-Warning 'No results found.'
        return
    }

    foreach ($r in $results) {
        $ipList = $r.SMS_G_System_Network_Adapter_Configuration.IPAddress
        $ip = if ($ipList -and $ipList.Contains(',')) {
            $ipList.Substring(0, $ipList.IndexOf(','))
        } else {
            $ipList
        }

        [pscustomobject][ordered]@{
            HostName   = $r.SMS_G_System_Network_Adapter_Configuration.DNSHostname
            NICDriver  = $r.SMS_G_System_Network_Adapter_Configuration.Servicename
            IP         = $ip
            MAC        = $r.SMS_G_System_Network_Adapter_Configuration.MACAddress
            ResourceID = $r.SMS_G_System_Network_Adapter_Configuration.ResourceID
            User       = $r."SMS_CM_RES_COLL_$wqlCollectionID".Username
        }
    }
}
