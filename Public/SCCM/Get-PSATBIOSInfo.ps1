function Get-PSATBIOSInfo {
<#
.SYNOPSIS
    Returns BIOS version, model, and user data for devices in SCCM inventory.

.DESCRIPTION
    Queries SMS_G_System_PC_BIOS joined to SMS_G_System_COMPUTER_SYSTEM and
    supports filtering by HostName, Model, BIOSVersion, UserName, or
    ResourceID. Virtual machines are filtered out by excluding manufacturers
    containing 'vmware'.

    Requires Initialize-PSAdminToolkit to have been called so that
    $script:CMServer and $script:SMSNS are populated.

.PARAMETER HostName
    Exact match on the computer's Name.

.PARAMETER Model
    Substring match on the computer-system Model.

.PARAMETER BIOSVersion
    Substring match on the SMBIOS version string.

.PARAMETER UserName
    Substring match on the inventory-reported primary user.

.PARAMETER ResourceID
    Exact match on the SMS ResourceID.

.EXAMPLE
    PS> Get-PSATBIOSInfo -HostName 'P-ABC1234'

    Returns the BIOS inventory row for P-ABC1234.

.EXAMPLE
    PS> Get-PSATBIOSInfo -Model 'XPS 15 9575'

    Returns BIOS inventory rows for every device of that model.

.NOTES
    Engine   : Windows PowerShell 5.1 (Desktop)
    WMI only : Uses Get-WmiObject; no CIM cmdlets.
#>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHostName')]
        [ValidateNotNullOrEmpty()]
        [string] $HostName,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByModel')]
        [ValidateNotNullOrEmpty()]
        [string] $Model,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByBIOSVersion')]
        [ValidateNotNullOrEmpty()]
        [string] $BIOSVersion,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByUserName')]
        [ValidateNotNullOrEmpty()]
        [string] $UserName,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByResourceID')]
        [ValidateNotNullOrEmpty()]
        [string] $ResourceID
    )

    if (-not $script:PSAdminToolkitInitialized) {
        throw 'PSAdminToolkit is not initialized. Run Initialize-PSAdminToolkit before calling this function.'
    }

    $byHostName = @"
SELECT *
FROM SMS_G_System_PC_BIOS
LEFT JOIN SMS_G_System_COMPUTER_SYSTEM
ON SMS_G_System_PC_BIOS.ResourceID =
SMS_G_System_COMPUTER_SYSTEM.ResourceID
WHERE SMS_G_System_COMPUTER_SYSTEM.Name ='$HostName'
AND SMS_G_System_PC_BIOS.Manufacturer NOT LIKE '%vmware%'
"@

    $byModel = @"
SELECT *
FROM SMS_G_System_PC_BIOS
LEFT JOIN SMS_G_System_COMPUTER_SYSTEM
ON SMS_G_System_PC_BIOS.ResourceID =
SMS_G_System_COMPUTER_SYSTEM.ResourceID
WHERE SMS_G_System_COMPUTER_SYSTEM.Model like '%$Model%'
AND SMS_G_System_PC_BIOS.Manufacturer NOT LIKE '%vmware%'
"@

    $byBIOSVersion = @"
SELECT *
FROM SMS_G_System_PC_BIOS
LEFT JOIN SMS_G_System_COMPUTER_SYSTEM
ON SMS_G_System_PC_BIOS.ResourceID =
SMS_G_System_COMPUTER_SYSTEM.ResourceID
WHERE SMS_G_System_PC_BIOS.BIOSVersion like '%$BIOSVersion%'
AND SMS_G_System_PC_BIOS.Manufacturer NOT LIKE '%vmware%'
"@

    $byUserName = @"
SELECT *
FROM SMS_G_System_PC_BIOS
LEFT JOIN SMS_G_System_COMPUTER_SYSTEM
ON SMS_G_System_PC_BIOS.ResourceID =
SMS_G_System_COMPUTER_SYSTEM.ResourceID
WHERE SMS_G_System_COMPUTER_SYSTEM.UserName like '%$UserName%'
AND SMS_G_System_PC_BIOS.Manufacturer NOT LIKE '%vmware%'
"@

    $byResourceID = @"
SELECT *
FROM SMS_G_System_PC_BIOS
LEFT JOIN SMS_G_System_COMPUTER_SYSTEM
ON SMS_G_System_PC_BIOS.ResourceID =
SMS_G_System_COMPUTER_SYSTEM.ResourceID
WHERE SMS_G_System_PC_BIOS.ResourceID ='$ResourceID'
AND SMS_G_System_PC_BIOS.Manufacturer NOT LIKE '%vmware%'
"@

    switch ($PSCmdlet.ParameterSetName) {
        'ByHostName'    { $query = $byHostName }
        'ByModel'       { $query = $byModel }
        'ByBIOSVersion' { $query = $byBIOSVersion }
        'ByUserName'    { $query = $byUserName }
        'ByResourceID'  { $query = $byResourceID }
    }

    $results = Get-WmiObject -ComputerName $script:CMServer `
                             -Namespace    $script:SMSNS `
                             -Query        $query `
                             -ErrorAction  SilentlyContinue

    if ($null -eq $results) {
        Write-Warning 'No BIOS information found.'
        return
    }

    Write-Verbose "$(($results | Measure-Object).Count) result(s) found."

    foreach ($r in $results) {
        $userClean = $r.SMS_G_System_COMPUTER_SYSTEM.UserName -replace '^[^\\]+\\', ''
        [pscustomobject][ordered]@{
            HostName    = $r.SMS_G_System_COMPUTER_SYSTEM.Name
            BIOSVersion = $r.SMS_G_System_PC_BIOS.SMBIOSBIOSVersion
            Model       = $r.SMS_G_System_COMPUTER_SYSTEM.Model
            UserName    = $userClean
            ResourceID  = $r.SMS_G_System_PC_BIOS.ResourceID
        }
    }
}
