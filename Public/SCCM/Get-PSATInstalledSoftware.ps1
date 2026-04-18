function Get-PSATInstalledSoftware {
<#
.SYNOPSIS
    Returns installed-software rows from SCCM inventory by host, app, or publisher.

.DESCRIPTION
    Queries both SMS_G_System_Add_Remove_Programs (32-bit) and
    SMS_G_System_Add_Remove_Programs_64 (64-bit) and emits a unified result
    set annotated with an Arch column. Supports HostName, AppName,
    Publisher, and pairwise combinations of these filters.

    Requires Initialize-PSAdminToolkit to have been called so that
    $script:CMServer and $script:SMSNS are populated.

.PARAMETER HostName
    Exact computer name.

.PARAMETER AppName
    Substring match on DisplayName.

.PARAMETER Publisher
    Substring match on Publisher.

.EXAMPLE
    PS> Get-PSATInstalledSoftware -HostName 'P-ABC1234'

    Returns every installed-program entry for P-ABC1234.

.EXAMPLE
    PS> Get-PSATInstalledSoftware -AppName 'Chrome' -Publisher 'Google'

    Returns Chrome entries published by Google across all devices.

.NOTES
    Engine   : Windows PowerShell 5.1 (Desktop)
    WMI only : Uses Get-WmiObject; no CIM cmdlets.
#>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHostName')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHostNameByApp')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHostNameByPublisher')]
        [ValidateNotNullOrEmpty()]
        [string] $HostName,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByApp')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHostNameByApp')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByAppByPublisher')]
        [ValidateNotNullOrEmpty()]
        [string] $AppName,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByPublisher')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHostNameByPublisher')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByAppByPublisher')]
        [ValidateNotNullOrEmpty()]
        [string] $Publisher
    )

    if (-not $script:PSAdminToolkitInitialized) {
        throw 'PSAdminToolkit is not initialized. Run Initialize-PSAdminToolkit before calling this function.'
    }

    # 64-bit queries
    $q64ByName = @"
SELECT * FROM SMS_G_System_Add_Remove_Programs_64
INNER JOIN SMS_CM_RES_COLL_SMS00001 ON SMS_CM_RES_COLL_SMS00001.ResourceID = SMS_G_System_Add_Remove_Programs_64.ResourceID
WHERE SMS_G_System_Add_Remove_Programs_64.DisplayName LIKE '%$AppName%'
"@
    $q64ByPublisher = @"
SELECT * FROM SMS_G_System_Add_Remove_Programs_64
INNER JOIN SMS_CM_RES_COLL_SMS00001 ON SMS_CM_RES_COLL_SMS00001.ResourceID = SMS_G_System_Add_Remove_Programs_64.ResourceID
WHERE SMS_G_System_Add_Remove_Programs_64.Publisher LIKE '%$Publisher%'
"@
    $q64ByHost = @"
SELECT * FROM SMS_G_System_Add_Remove_Programs_64
INNER JOIN SMS_CM_RES_COLL_SMS00001 ON SMS_CM_RES_COLL_SMS00001.ResourceID = SMS_G_System_Add_Remove_Programs_64.ResourceID
WHERE Name = '$HostName'
"@
    $q64ByAppByPub = @"
SELECT * FROM SMS_G_System_Add_Remove_Programs_64
INNER JOIN SMS_CM_RES_COLL_SMS00001 ON SMS_CM_RES_COLL_SMS00001.ResourceID = SMS_G_System_Add_Remove_Programs_64.ResourceID
WHERE SMS_G_System_Add_Remove_Programs_64.DisplayName LIKE '%$AppName%'
AND SMS_G_System_Add_Remove_Programs_64.Publisher LIKE '%$Publisher%'
"@
    $q64ByHostByApp = @"
SELECT * FROM SMS_G_System_Add_Remove_Programs_64
INNER JOIN SMS_CM_RES_COLL_SMS00001 ON SMS_CM_RES_COLL_SMS00001.ResourceID = SMS_G_System_Add_Remove_Programs_64.ResourceID
WHERE DisplayName LIKE '%$AppName%'
AND Name = '$HostName'
"@
    $q64ByHostByPub = @"
SELECT * FROM SMS_G_System_Add_Remove_Programs_64
INNER JOIN SMS_CM_RES_COLL_SMS00001 ON SMS_CM_RES_COLL_SMS00001.ResourceID = SMS_G_System_Add_Remove_Programs_64.ResourceID
WHERE Publisher LIKE '%$Publisher%'
AND Name = '$HostName'
"@

    # 32-bit queries
    $q32ByName = @"
SELECT * FROM SMS_G_System_Add_Remove_Programs
INNER JOIN SMS_CM_RES_COLL_SMS00001 ON SMS_CM_RES_COLL_SMS00001.ResourceID = SMS_G_System_Add_Remove_Programs.ResourceID
WHERE SMS_G_System_Add_Remove_Programs.DisplayName LIKE '%$AppName%'
"@
    $q32ByPublisher = @"
SELECT * FROM SMS_G_System_Add_Remove_Programs
INNER JOIN SMS_CM_RES_COLL_SMS00001 ON SMS_CM_RES_COLL_SMS00001.ResourceID = SMS_G_System_Add_Remove_Programs.ResourceID
WHERE SMS_G_System_Add_Remove_Programs.Publisher LIKE '%$Publisher%'
"@
    $q32ByHost = @"
SELECT * FROM SMS_G_System_Add_Remove_Programs
INNER JOIN SMS_CM_RES_COLL_SMS00001 ON SMS_CM_RES_COLL_SMS00001.ResourceID = SMS_G_System_Add_Remove_Programs.ResourceID
WHERE Name = '$HostName'
"@
    $q32ByAppByPub = @"
SELECT * FROM SMS_G_System_Add_Remove_Programs
INNER JOIN SMS_CM_RES_COLL_SMS00001 ON SMS_CM_RES_COLL_SMS00001.ResourceID = SMS_G_System_Add_Remove_Programs.ResourceID
WHERE SMS_G_System_Add_Remove_Programs.DisplayName LIKE '%$AppName%'
AND SMS_G_System_Add_Remove_Programs.Publisher LIKE '%$Publisher%'
"@
    $q32ByHostByApp = @"
SELECT * FROM SMS_G_System_Add_Remove_Programs
INNER JOIN SMS_CM_RES_COLL_SMS00001 ON SMS_CM_RES_COLL_SMS00001.ResourceID = SMS_G_System_Add_Remove_Programs.ResourceID
WHERE DisplayName LIKE '%$AppName%'
AND Name = '$HostName'
"@
    $q32ByHostByPub = @"
SELECT * FROM SMS_G_System_Add_Remove_Programs
INNER JOIN SMS_CM_RES_COLL_SMS00001 ON SMS_CM_RES_COLL_SMS00001.ResourceID = SMS_G_System_Add_Remove_Programs.ResourceID
WHERE Publisher LIKE '%$Publisher%'
AND Name = '$HostName'
"@

    switch ($PSCmdlet.ParameterSetName) {
        'ByHostName'            { $query64 = $q64ByHost;       $query32 = $q32ByHost }
        'ByApp'                 { $query64 = $q64ByName;       $query32 = $q32ByName }
        'ByPublisher'           { $query64 = $q64ByPublisher;  $query32 = $q32ByPublisher }
        'ByAppByPublisher'      { $query64 = $q64ByAppByPub;   $query32 = $q32ByAppByPub }
        'ByHostNameByApp'       { $query64 = $q64ByHostByApp;  $query32 = $q32ByHostByApp }
        'ByHostNameByPublisher' { $query64 = $q64ByHostByPub;  $query32 = $q32ByHostByPub }
    }

    Write-Verbose 'Gathering 32-bit installed software...'
    $res32 = Get-WmiObject -ComputerName $script:CMServer `
                           -Namespace    $script:SMSNS `
                           -Query        $query32 `
                           -ErrorAction  SilentlyContinue

    Write-Verbose 'Gathering 64-bit installed software...'
    $res64 = Get-WmiObject -ComputerName $script:CMServer `
                           -Namespace    $script:SMSNS `
                           -Query        $query64 `
                           -ErrorAction  SilentlyContinue

    $total = (($res32 | Measure-Object).Count) + (($res64 | Measure-Object).Count)
    Write-Verbose "Result count: $total"

    foreach ($r in $res32) {
        [pscustomobject][ordered]@{
            HostName    = $r.SMS_CM_RES_COLL_SMS00001.Name
            Arch        = 'x32'
            Publisher   = $r.SMS_G_System_Add_Remove_Programs.Publisher
            DisplayName = $r.SMS_G_System_Add_Remove_Programs.DisplayName
            Version     = $r.SMS_G_System_Add_Remove_Programs.Version
        }
    }
    foreach ($r in $res64) {
        [pscustomobject][ordered]@{
            HostName    = $r.SMS_CM_RES_COLL_SMS00001.Name
            Arch        = 'x64'
            Publisher   = $r.SMS_G_System_Add_Remove_Programs_64.Publisher
            DisplayName = $r.SMS_G_System_Add_Remove_Programs_64.DisplayName
            Version     = $r.SMS_G_System_Add_Remove_Programs_64.Version
        }
    }
}
