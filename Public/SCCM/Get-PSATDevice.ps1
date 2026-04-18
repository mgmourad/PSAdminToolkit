function Get-PSATDevice {
<#
.SYNOPSIS
    Returns general device information from the SCCM 'All Systems' collection.

.DESCRIPTION
    Looks up devices in SMS_CM_RES_COLL_SMS00001 joined to hardware-inventory
    classes and returns a structured object per matching row. Supports
    lookup by HostName, UserName, full user display name, department,
    description, model, MAC address, collection ID, or resource ID.

    Requires Initialize-PSAdminToolkit to have been called so that
    $script:CMServer and $script:SMSNS are populated.

.PARAMETER HostName
    One or more device names. For multiple values an IN clause is used;
    for a single value a LIKE '%value%' match is used.

.PARAMETER UserName
    Exact username match.

.PARAMETER User
    Substring match against SMS_R_User.FullUserName.

.PARAMETER Department
    Substring match against SMS_R_User.Department.

.PARAMETER Description
    Substring match against SMS_R_System.Description. Must also be combined
    with a host substring in -HostNameFilter.

.PARAMETER Model
    Substring match against SMS_G_system_Computer_System.Model.

.PARAMETER MACAddress
    Substring match against SMS_CM_RES_COLL_SMS00001.MACAddress.

.PARAMETER CollectionID
    Members of the collection with the specified ID are returned.

.PARAMETER ResourceID
    One or more SMS ResourceIDs.

.EXAMPLE
    PS> Get-PSATDevice -HostName 'P-ABC1234'

    Returns the device row for P-ABC1234.

.EXAMPLE
    PS> Get-PSATDevice -UserName 'jdoe'

    Returns every device owned by jdoe.

.NOTES
    Engine   : Windows PowerShell 5.1 (Desktop)
    WMI only : Uses Get-WmiObject; no CIM cmdlets.
#>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHostName')]
        [ValidateNotNullOrEmpty()]
        [string[]] $HostName,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByUserName')]
        [ValidateNotNullOrEmpty()]
        [string] $UserName,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByUser')]
        [ValidateNotNullOrEmpty()]
        [string] $User,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByDepartment')]
        [ValidateNotNullOrEmpty()]
        [string] $Department,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByDescription')]
        [ValidateNotNullOrEmpty()]
        [string] $Description,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByModel')]
        [ValidateNotNullOrEmpty()]
        [string] $Model,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByMAC')]
        [ValidateNotNullOrEmpty()]
        [string] $MACAddress,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByCollectionID')]
        [ValidateNotNullOrEmpty()]
        [string] $CollectionID,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByResourceID')]
        [ValidateNotNullOrEmpty()]
        [string[]] $ResourceID
    )

    if (-not $script:PSAdminToolkitInitialized) {
        throw 'PSAdminToolkit is not initialized. Run Initialize-PSAdminToolkit before calling this function.'
    }

    $byUserName = @"
SELECT * FROM SMS_CM_RES_COLL_SMS00001
INNER JOIN SMS_G_system_Computer_System ON SMS_G_system_Computer_System.Name = SMS_CM_RES_COLL_SMS00001.Name
INNER JOIN SMS_R_System ON SMS_R_System.Name = SMS_CM_RES_COLL_SMS00001.Name
WHERE SMS_CM_RES_COLL_SMS00001.Username='$UserName'
"@

    $byUser = @"
SELECT * FROM SMS_CM_RES_COLL_SMS00001
INNER JOIN SMS_G_system_Computer_System ON SMS_G_system_Computer_System.Name = SMS_CM_RES_COLL_SMS00001.Name
WHERE Username IN
(
    SELECT Username FROM SMS_R_User
    WHERE FullUserName LIKE '%$User%'
)
"@

    $byMAC = @"
SELECT * FROM SMS_CM_RES_COLL_SMS00001
INNER JOIN SMS_G_system_Computer_System ON SMS_G_system_Computer_System.Name = SMS_CM_RES_COLL_SMS00001.Name
WHERE MACAddress LIKE '%$MACAddress%'
"@

    $byCollectionID = @"
SELECT * FROM SMS_CM_RES_COLL_SMS00001
INNER JOIN SMS_G_system_Computer_System ON SMS_G_system_Computer_System.Name = SMS_CM_RES_COLL_SMS00001.Name
WHERE SMS_CM_RES_COLL_SMS00001.ResourceID IN
(
    SELECT ResourceID FROM SMS_CM_RES_COLL_$CollectionID
)
"@

    $byModel = @"
SELECT * FROM SMS_CM_RES_COLL_SMS00001
INNER JOIN SMS_G_system_Computer_System ON SMS_G_system_Computer_System.Name = SMS_CM_RES_COLL_SMS00001.Name
WHERE Model LIKE '%$Model%'
"@

    $byDescription = @"
SELECT * FROM SMS_CM_RES_COLL_SMS00001
INNER JOIN SMS_G_system_Computer_System ON SMS_G_system_Computer_System.Name = SMS_CM_RES_COLL_SMS00001.Name
INNER JOIN SMS_R_System ON SMS_R_System.Name = SMS_CM_RES_COLL_SMS00001.Name
WHERE SMS_R_System.Description LIKE '%$Description%'
"@

    $byDepartment = @"
SELECT * FROM SMS_CM_RES_COLL_SMS00001
INNER JOIN SMS_G_system_Computer_System ON SMS_G_system_Computer_System.Name = SMS_CM_RES_COLL_SMS00001.Name
WHERE Username IN
(
    SELECT Username FROM SMS_R_User
    WHERE Department LIKE '%$Department%'
)
"@

    switch ($PSCmdlet.ParameterSetName) {
        'ByUserName'     { $query = $byUserName }
        'ByUser'         { $query = $byUser }
        'ByDepartment'   { $query = $byDepartment }
        'ByMAC'          { $query = $byMAC }
        'ByModel'        { $query = $byModel }
        'ByDescription'  { $query = $byDescription }
        'ByCollectionID' { $query = $byCollectionID }
        'ByHostName' {
            if (($HostName | Measure-Object).Count -gt 1) {
                $list = ($HostName | ForEach-Object { "'$_'" }) -join ','
                $whereClause = "WHERE SMS_CM_RES_COLL_SMS00001.name IN ($list)"
            }
            else {
                $whereClause = "WHERE SMS_CM_RES_COLL_SMS00001.name LIKE '%$HostName%'"
            }
            $query = @"
SELECT * FROM SMS_CM_RES_COLL_SMS00001
INNER JOIN SMS_G_system_Computer_System ON SMS_G_system_Computer_System.Name = SMS_CM_RES_COLL_SMS00001.Name
INNER JOIN SMS_R_System ON SMS_R_System.Name = SMS_CM_RES_COLL_SMS00001.Name
$whereClause
"@
        }
        'ByResourceID' {
            if (($ResourceID | Measure-Object).Count -gt 1) {
                $list = ($ResourceID | ForEach-Object { "'$_'" }) -join ','
                $whereClause = "WHERE SMS_CM_RES_COLL_SMS00001.ResourceID IN ($list)"
            }
            else {
                $whereClause = "WHERE SMS_CM_RES_COLL_SMS00001.ResourceID = '$ResourceID'"
            }
            $query = @"
SELECT * FROM SMS_CM_RES_COLL_SMS00001
INNER JOIN SMS_G_system_Computer_System ON SMS_G_system_Computer_System.Name = SMS_CM_RES_COLL_SMS00001.Name
INNER JOIN SMS_R_System ON SMS_R_System.Name = SMS_CM_RES_COLL_SMS00001.Name
$whereClause
"@
        }
    }

    Write-Verbose 'Gathering device information.'
    $results = Get-WmiObject -ComputerName $script:CMServer `
                             -Namespace    $script:SMSNS `
                             -Query        $query `
                             -ErrorAction  SilentlyContinue

    if (-not $results) {
        Write-Warning 'No devices matched the specified criteria.'
        return
    }

    # Build a user lookup table for the matched usernames.
    $usernames = $results.SMS_CM_RES_COLL_SMS00001.Username |
                 Where-Object { $_ } | Select-Object -Unique
    $userInfo = $null
    if ($usernames) {
        $userList = ($usernames | ForEach-Object { "'$_'" }) -join ','
        $userInfo = Get-WmiObject -ComputerName $script:CMServer `
                                  -Namespace    $script:SMSNS `
                                  -Class        SMS_R_User `
                                  -Filter       "Username IN ($userList)" `
                                  -ErrorAction  SilentlyContinue
    }

    foreach ($result in $results) {
        $deviceName = $result.SMS_CM_RES_COLL_SMS00001.Name
        $osName     = if ($result.SMS_CM_RES_COLL_SMS00001.DeviceOS) {
                          ($result.SMS_CM_RES_COLL_SMS00001.DeviceOS -split ' ')[3]
                      } else { $null }
        $osBuild    = $result.SMS_CM_RES_COLL_SMS00001.DeviceOSBuild
        $isOnline   = $result.SMS_CM_RES_COLL_SMS00001.CNIsOnline
        $modelVal   = $result.SMS_G_system_Computer_System.Model
        $un         = $result.SMS_CM_RES_COLL_SMS00001.Username
        $dept       = if ($userInfo) {
                          ($userInfo | Where-Object { $_.Username -eq $un } |
                           Select-Object -ExpandProperty Department -ErrorAction SilentlyContinue)
                      } else { $null }

        $hasClient = switch ($result.SMS_R_System.Client) {
            '1'     { $true }
            '0'     { $false }
            default { $null }
        }

        $deviceDesc = if ($result.SMS_R_System.Description) { $result.SMS_R_System.Description } else { $null }

        $lastActive = $null
        if ($result.SMS_CM_RES_COLL_SMS00001.LastActiveTime) {
            $lastActive = $result.ConvertToDateTime($result.SMS_CM_RES_COLL_SMS00001.LastActiveTime)
        }

        $formFactor = 'Unknown'
        if ($deviceName -and $deviceName.Length -ge 2) {
            switch ($deviceName.Substring(0, 2)) {
                'P-' { $formFactor = 'Laptop' }
                'W-' { $formFactor = 'Desktop' }
                'M'  { $formFactor = 'Desktop' }
                'V-' { $formFactor = 'Virtual' }
                'WV' { $formFactor = 'Virtual' }
            }
        }

        [pscustomobject][ordered]@{
            FormFactor  = $formFactor
            HostName    = $deviceName
            HasClient   = $hasClient
            UserName    = $un
            Department  = $dept
            OSBuild     = $osBuild
            OSName      = $osName
            IsOnline    = $isOnline
            LastActive  = $lastActive
            Model       = $modelVal
            Description = $deviceDesc
        }
    }
}
