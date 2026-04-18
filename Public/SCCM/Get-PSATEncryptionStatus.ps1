function Get-PSATEncryptionStatus {
<#
.SYNOPSIS
    Returns BitLocker encryption status for SCCM-managed devices.

.DESCRIPTION
    Queries SMS_G_System_ENCRYPTABLE_VOLUME joined with the 'All Systems'
    collection for non-virtual, SCCM-managed devices. Can filter by a
    substring HostName match or return every device whose C: drive is not
    currently protected by BitLocker.

    Requires Initialize-PSAdminToolkit to have been called so that
    $script:CMServer and $script:SMSNS are populated.

.PARAMETER HostName
    Substring match against SMS_CM_RES_COLL_SMS00001.Name.

.PARAMETER AllUnencrypted
    Switch. Returns all client-managed, non-VM devices whose C: drive
    ProtectionStatus is not 1.

.EXAMPLE
    PS> Get-PSATEncryptionStatus -HostName 'P-ABC1234'

    Returns encryption status for devices whose name contains 'P-ABC1234'.

.EXAMPLE
    PS> Get-PSATEncryptionStatus -AllUnencrypted

    Returns all managed, non-virtual devices with an unencrypted C: drive.

.NOTES
    Engine   : Windows PowerShell 5.1 (Desktop)
    WMI only : Uses Get-WmiObject; no CIM cmdlets.
#>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHostName')]
        [ValidateNotNullOrEmpty()]
        [string] $HostName,

        [Parameter(Mandatory = $true, ParameterSetName = 'AllUnencrypted')]
        [switch] $AllUnencrypted
    )

    if (-not $script:PSAdminToolkitInitialized) {
        throw 'PSAdminToolkit is not initialized. Run Initialize-PSAdminToolkit before calling this function.'
    }

    $byHostName = @"
SELECT * FROM SMS_CM_RES_COLL_SMS00001
INNER JOIN SMS_G_System_ENCRYPTABLE_VOLUME ON SMS_G_System_ENCRYPTABLE_VOLUME.ResourceID = SMS_CM_RES_COLL_SMS00001.ResourceID
WHERE SMS_G_System_ENCRYPTABLE_VOLUME.DriveLetter = 'C:'
AND SMS_CM_RES_COLL_SMS00001.IsVirtualMachine != '1'
AND SMS_CM_RES_COLL_SMS00001.IsClient = '1'
AND SMS_CM_RES_COLL_SMS00001.Name LIKE '%$HostName%'
"@

    $byAllUnencrypted = @"
SELECT * FROM SMS_CM_RES_COLL_SMS00001
INNER JOIN SMS_G_System_ENCRYPTABLE_VOLUME ON SMS_G_System_ENCRYPTABLE_VOLUME.ResourceID = SMS_CM_RES_COLL_SMS00001.ResourceID
WHERE SMS_G_System_ENCRYPTABLE_VOLUME.DriveLetter = 'C:'
AND SMS_G_System_ENCRYPTABLE_VOLUME.ProtectionStatus != '1'
AND SMS_CM_RES_COLL_SMS00001.IsVirtualMachine != '1'
AND SMS_CM_RES_COLL_SMS00001.IsClient = '1'
"@

    switch ($PSCmdlet.ParameterSetName) {
        'ByHostName'     { $query = $byHostName }
        'AllUnencrypted' { $query = $byAllUnencrypted }
    }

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
        $status = switch ([string] $r.SMS_G_System_ENCRYPTABLE_VOLUME.ProtectionStatus) {
            '0'     { 'Unencrypted' }
            '1'     { 'Encrypted' }
            default { 'UNKNOWN' }
        }

        $lastActive = $null
        if ($r.SMS_CM_RES_COLL_SMS00001.LastActiveTime) {
            $lastActive = $r.ConvertToDateTime($r.SMS_CM_RES_COLL_SMS00001.LastActiveTime)
        }

        [pscustomobject][ordered]@{
            HostName       = $r.SMS_CM_RES_COLL_SMS00001.Name
            IsEncrypted    = $status
            UserName       = $r.SMS_CM_RES_COLL_SMS00001.Username
            OsBuild        = $r.SMS_CM_RES_COLL_SMS00001.DeviceOSBuild
            LastActiveTime = $lastActive
        }
    }
}
