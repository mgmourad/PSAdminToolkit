function Get-PSATBIOSVersion {
<#
.SYNOPSIS
    Returns BIOS version, model, and manufacturer from SCCM inventory.

.DESCRIPTION
    Queries the SMS provider for the SMS_G_System_PC_BIOS class joined to the
    'All Systems' collection membership view. Supports three parameter sets:
    a single host, all desktops (hostnames matching 'W-%'), or all laptops
    (hostnames matching 'P-%'). Virtual machines are filtered out by the
    IsVirtualMachine attribute.

.PARAMETER HostName
    Single computer name to query. Defaults to the local computer.

.PARAMETER AllDesktops
    Return BIOS versions for every physical workstation whose name begins
    with 'W-'.

.PARAMETER AllLaptops
    Return BIOS versions for every physical workstation whose name begins
    with 'P-'.

.EXAMPLE
    PS> Get-PSATBIOSVersion -HostName 'PC-00123'

    Returns the BIOS version for PC-00123.

.EXAMPLE
    PS> Get-PSATBIOSVersion -AllLaptops

    Returns BIOS versions for all laptops in inventory.

.NOTES
    Engine   : Windows PowerShell 5.1 (Desktop)
    WMI only : Uses Get-WmiObject; no CIM cmdlets.
#>
    [CmdletBinding(DefaultParameterSetName = 'ByHostName')]
    param(
        [Parameter(ValueFromPipeline = $true, ValueFromPipelineByPropertyName = $true,
                   Mandatory = $false, ParameterSetName = 'ByHostName')]
        [ValidateNotNullOrEmpty()]
        [string] $HostName = $env:COMPUTERNAME,

        [Parameter(Mandatory = $false, ParameterSetName = 'ByAllDesktops')]
        [switch] $AllDesktops,

        [Parameter(Mandatory = $false, ParameterSetName = 'ByAllLaptops')]
        [switch] $AllLaptops
    )

    if (-not $script:PSAdminToolkitInitialized) {
        throw 'PSAdminToolkit is not initialized. Run Initialize-PSAdminToolkit before calling this function.'
    }

    $byHostName = @"
SELECT * FROM SMS_G_SYSTEM_PC_BIOS
LEFT JOIN SMS_CM_RES_COLL_SMS00001
ON SMS_G_SYSTEM_PC_BIOS.RESOURCEID
= SMS_CM_RES_COLL_SMS00001.RESOURCEID
LEFT JOIN SMS_G_system_Computer_System
ON SMS_G_system_Computer_System.RESOURCEID
= SMS_G_SYSTEM_PC_BIOS.RESOURCEID
WHERE SMS_CM_RES_COLL_SMS00001.NAME = '$HostName'
"@

    $byAllDesktops = @"
SELECT * FROM SMS_G_SYSTEM_PC_BIOS
LEFT JOIN SMS_CM_RES_COLL_SMS00001
ON SMS_G_SYSTEM_PC_BIOS.RESOURCEID
= SMS_CM_RES_COLL_SMS00001.RESOURCEID
LEFT JOIN SMS_G_system_Computer_System
ON SMS_G_system_Computer_System.RESOURCEID
= SMS_G_SYSTEM_PC_BIOS.RESOURCEID
WHERE SMS_CM_RES_COLL_SMS00001.NAME LIKE 'W-%'
AND SMS_CM_RES_COLL_SMS00001.ISVIRTUALMACHINE !='1'
AND SMS_CM_RES_COLL_SMS00001.DEVICEOS LIKE '%Workstation%'
"@

    $byAllLaptops = @"
SELECT * FROM SMS_G_SYSTEM_PC_BIOS
LEFT JOIN SMS_CM_RES_COLL_SMS00001
ON SMS_G_SYSTEM_PC_BIOS.RESOURCEID
= SMS_CM_RES_COLL_SMS00001.RESOURCEID
LEFT JOIN SMS_G_system_Computer_System
ON SMS_G_system_Computer_System.RESOURCEID
= SMS_G_SYSTEM_PC_BIOS.RESOURCEID
WHERE SMS_CM_RES_COLL_SMS00001.NAME LIKE 'P-%'
AND SMS_CM_RES_COLL_SMS00001.ISVIRTUALMACHINE !='1'
AND SMS_CM_RES_COLL_SMS00001.DEVICEOS LIKE '%Workstation%'
"@

    switch ($PSCmdlet.ParameterSetName) {
        'ByHostName'    { $query = $byHostName }
        'ByAllDesktops' { Write-Verbose 'Gathering BIOS versions for all desktops.'; $query = $byAllDesktops }
        'ByAllLaptops'  { Write-Verbose 'Gathering BIOS versions for all laptops.';  $query = $byAllLaptops }
    }

    $results = Get-WmiObject -ComputerName $script:CMServer `
                             -Namespace    $script:SMSNS `
                             -Query        $query `
                             -ErrorAction  SilentlyContinue

    if ($results) {
        foreach ($r in $results) {
            [pscustomobject][ordered]@{
                HostName     = $r.SMS_CM_RES_COLL_SMS00001.Name
                Model        = $r.SMS_G_system_Computer_System.Model
                BIOSVersion  = $r.SMS_G_SYSTEM_PC_BIOS.Name
                Manufacturer = $r.SMS_G_SYSTEM_PC_BIOS.Manufacturer
            }
        }
    }
    else {
        Write-Warning 'No BIOS version results found.'
    }
}
