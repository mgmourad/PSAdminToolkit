function Get-PSATDiskSpace {
<#
.SYNOPSIS
    Returns C: drive disk-space information for devices in SCCM.

.DESCRIPTION
    Queries SMS_G_System_LOGICAL_DISK joined to the 'All Systems' collection
    and reports size, free space, and percent free for the C: drive of each
    matching device. Supports filtering by HostName, UserName, Model,
    CollectionID, ResourceID, or a switch that returns all devices with less
    than 5 GB free on C:.

    Requires Initialize-PSAdminToolkit to have been called so that
    $script:CMServer and $script:SMSNS are populated.

.PARAMETER HostName
    One or more computer names.

.PARAMETER UserName
    Exact inventory username.

.PARAMETER Model
    Substring of the computer-system Model.

.PARAMETER CollectionID
    Members of a specific collection.

.PARAMETER ResourceID
    One or more SMS ResourceIDs.

.PARAMETER AllLowSpace
    Switch. Returns every device with less than 5 GB free on C:.

.EXAMPLE
    PS> Get-PSATDiskSpace -HostName 'P-ABC1234'

    Returns disk space info for the C: drive of P-ABC1234.

.EXAMPLE
    PS> Get-PSATDiskSpace -AllLowSpace

    Returns every device whose C: drive free space is under 5 GB.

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

        [Parameter(Mandatory = $true, ParameterSetName = 'ByModel')]
        [ValidateNotNullOrEmpty()]
        [string] $Model,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByCollectionID')]
        [ValidateNotNullOrEmpty()]
        [string] $CollectionID,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByResourceID')]
        [ValidateNotNullOrEmpty()]
        [string[]] $ResourceID,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByAllLowSpace')]
        [switch] $AllLowSpace
    )

    if (-not $script:PSAdminToolkitInitialized) {
        throw 'PSAdminToolkit is not initialized. Run Initialize-PSAdminToolkit before calling this function.'
    }

    $byUserName = @"
SELECT * FROM SMS_G_System_LOGICAL_DISK
INNER JOIN SMS_CM_RES_COLL_SMS00001 ON SMS_G_System_LOGICAL_DISK.ResourceID = SMS_CM_RES_COLL_SMS00001.ResourceID
INNER JOIN SMS_R_System ON SMS_R_System.Name = SMS_CM_RES_COLL_SMS00001.Name
WHERE SMS_CM_RES_COLL_SMS00001.Username = '$UserName'
AND SMS_G_System_LOGICAL_DISK.DriveType = '3'
AND SMS_G_System_LOGICAL_DISK.DeviceID = 'C:'
"@

    $byCollectionID = @"
SELECT * FROM SMS_G_System_LOGICAL_DISK
INNER JOIN SMS_CM_RES_COLL_SMS00001 ON SMS_G_System_LOGICAL_DISK.ResourceID = SMS_CM_RES_COLL_SMS00001.ResourceID
WHERE SMS_CM_RES_COLL_SMS00001.ResourceID IN
(
    SELECT ResourceID FROM SMS_CM_RES_COLL_$CollectionID
)
AND SMS_G_System_LOGICAL_DISK.DriveType = '3'
AND SMS_G_System_LOGICAL_DISK.DeviceID = 'C:'
"@

    $byModel = @"
SELECT * FROM SMS_G_System_LOGICAL_DISK
INNER JOIN SMS_CM_RES_COLL_SMS00001 ON SMS_G_System_LOGICAL_DISK.ResourceID = SMS_CM_RES_COLL_SMS00001.ResourceID
INNER JOIN SMS_G_system_Computer_System ON SMS_G_system_Computer_System.Name = SMS_CM_RES_COLL_SMS00001.Name
WHERE SMS_G_system_Computer_System.Model LIKE '%$Model%'
AND SMS_G_System_LOGICAL_DISK.DriveType = '3'
AND SMS_G_System_LOGICAL_DISK.DeviceID = 'C:'
"@

    $byAllLowSpace = @"
SELECT * FROM SMS_G_System_LOGICAL_DISK
INNER JOIN SMS_CM_RES_COLL_SMS00001 ON SMS_G_System_LOGICAL_DISK.ResourceID = SMS_CM_RES_COLL_SMS00001.ResourceID
WHERE SMS_G_System_LOGICAL_DISK.FreeSpace <= '5000'
AND SMS_G_System_LOGICAL_DISK.DriveType = '3'
AND SMS_G_System_LOGICAL_DISK.DeviceID = 'C:'
"@

    switch ($PSCmdlet.ParameterSetName) {
        'ByUserName'     { $query = $byUserName }
        'ByModel'        { $query = $byModel }
        'ByCollectionID' { $query = $byCollectionID }
        'ByAllLowSpace'  { $query = $byAllLowSpace }
        'ByHostName' {
            if (($HostName | Measure-Object).Count -gt 1) {
                $list = ($HostName | ForEach-Object { "'$_'" }) -join ','
                $whereClause = "WHERE SMS_CM_RES_COLL_SMS00001.name IN ($list) AND SMS_G_System_LOGICAL_DISK.DriveType = '3' AND SMS_G_System_LOGICAL_DISK.DeviceID = 'C:'"
            }
            else {
                $whereClause = "WHERE SMS_CM_RES_COLL_SMS00001.name LIKE '%$HostName%' AND SMS_G_System_LOGICAL_DISK.DriveType = '3' AND SMS_G_System_LOGICAL_DISK.DeviceID = 'C:'"
            }
            $query = @"
SELECT * FROM SMS_G_System_LOGICAL_DISK
INNER JOIN SMS_CM_RES_COLL_SMS00001 ON SMS_G_System_LOGICAL_DISK.ResourceID = SMS_CM_RES_COLL_SMS00001.ResourceID
$whereClause
"@
        }
        'ByResourceID' {
            if (($ResourceID | Measure-Object).Count -gt 1) {
                $list = ($ResourceID | ForEach-Object { "'$_'" }) -join ','
                $whereClause = "WHERE SMS_CM_RES_COLL_SMS00001.ResourceID IN ($list) AND SMS_G_System_LOGICAL_DISK.DriveType = '3' AND SMS_G_System_LOGICAL_DISK.DeviceID = 'C:'"
            }
            else {
                $whereClause = "WHERE SMS_CM_RES_COLL_SMS00001.ResourceID = '$ResourceID' AND SMS_G_System_LOGICAL_DISK.DriveType = '3' AND SMS_G_System_LOGICAL_DISK.DeviceID = 'C:'"
            }
            $query = @"
SELECT * FROM SMS_G_System_LOGICAL_DISK
INNER JOIN SMS_CM_RES_COLL_SMS00001 ON SMS_G_System_LOGICAL_DISK.ResourceID = SMS_CM_RES_COLL_SMS00001.ResourceID
$whereClause
"@
        }
    }

    Write-Verbose 'Gathering disk-space information.'
    $results = Get-WmiObject -ComputerName $script:CMServer `
                             -Namespace    $script:SMSNS `
                             -Query        $query `
                             -ErrorAction  SilentlyContinue

    if (-not $results) {
        Write-Warning 'No results found.'
        return
    }

    Write-Verbose "Result count: $(($results | Measure-Object).Count)"

    foreach ($r in $results) {
        $sizeMB = [double] $r.SMS_G_System_LOGICAL_DISK.Size
        $freeMB = [double] $r.SMS_G_System_LOGICAL_DISK.FreeSpace
        $percentFree = if ($sizeMB -gt 0) { [math]::Round(($freeMB / $sizeMB) * 100, 2) } else { 0 }

        [pscustomobject][ordered]@{
            HostName    = $r.SMS_CM_RES_COLL_SMS00001.Name
            DriveLetter = $r.SMS_G_System_LOGICAL_DISK.DeviceID
            VolumeName  = $r.SMS_G_System_LOGICAL_DISK.VolumeName
            FreeSpaceGB = [math]::Round($freeMB / 1024, 2)
            TotalSizeGB = [math]::Round($sizeMB / 1024, 2)
            PercentFree = $percentFree
        }
    }
}
