function Get-PSATCollectionMembership {
<#
.SYNOPSIS
    Returns the SCCM collections that a device is a member of.

.DESCRIPTION
    Queries SMS_FullCollectionMembership joined to SMS_Collection on the
    SMS provider and returns one row per collection membership for the
    supplied device. Optionally filters the output to collections whose
    Name matches a user-supplied substring.

    Requires Initialize-PSAdminToolkit to have been called so that
    $script:CMServer and $script:SMSNS are populated.

.PARAMETER HostName
    Computer name to look up.

.PARAMETER CollectionName
    Optional substring to filter the returned collections by Name.

.EXAMPLE
    PS> Get-PSATCollectionMembership -HostName 'P-ABC1234'

    Returns every collection P-ABC1234 is a member of.

.EXAMPLE
    PS> Get-PSATCollectionMembership -HostName 'P-ABC1234' -CollectionName 'Windows 11'

    Returns only memberships whose collection name contains 'Windows 11'.

.NOTES
    Engine   : Windows PowerShell 5.1 (Desktop)
    WMI only : Uses Get-WmiObject; no CIM cmdlets.
#>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, ParameterSetName = 'ByName')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByNameByCollection')]
        [ValidateNotNullOrEmpty()]
        [Alias('ComputerName', 'Name', 'Hostname')]
        [string] $HostName,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByNameByCollection')]
        [ValidateNotNullOrEmpty()]
        [string] $CollectionName
    )

    if (-not $script:PSAdminToolkitInitialized) {
        throw 'PSAdminToolkit is not initialized. Run Initialize-PSAdminToolkit before calling this function.'
    }

    $byHostName = @"
SELECT * FROM SMS_Collection
INNER JOIN SMS_FullCollectionMembership ON SMS_FullCollectionMembership.CollectionID = SMS_Collection.CollectionID
WHERE SMS_FullCollectionMembership.Name='$HostName'
Order By Name
"@

    $byHostNameByCollection = @"
SELECT * FROM SMS_Collection
INNER JOIN SMS_FullCollectionMembership ON SMS_FullCollectionMembership.CollectionID = SMS_Collection.CollectionID
WHERE SMS_FullCollectionMembership.Name='$HostName'
AND SMS_Collection.Name LIKE '%$CollectionName%'
Order By Name
"@

    switch ($PSCmdlet.ParameterSetName) {
        'ByName'             { $query = $byHostName }
        'ByNameByCollection' { $query = $byHostNameByCollection }
    }

    Write-Verbose "Searching collection membership for '$HostName'."
    $results = Get-WmiObject -ComputerName $script:CMServer `
                             -Namespace    $script:SMSNS `
                             -Query        $query `
                             -ErrorAction  SilentlyContinue

    if (-not $results) {
        Write-Warning "No collection memberships found for '$HostName'."
        return
    }

    foreach ($r in $results) {
        [pscustomobject][ordered]@{
            HostName      = $r.SMS_FullCollectionMembership.Name
            CollectionID  = $r.SMS_Collection.CollectionID
            Collection    = $r.SMS_Collection.Name
            MemberCount   = $r.SMS_Collection.MemberCount
            ConsoleFolder = $r.SMS_Collection.ObjectPath
        }
    }
}
