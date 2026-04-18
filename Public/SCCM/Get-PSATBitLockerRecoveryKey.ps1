function Get-PSATBitLockerRecoveryKey {
<#
.SYNOPSIS
    Returns BitLocker recovery key information for a device from Active Directory.

.DESCRIPTION
    Looks up the supplied hostname in Active Directory, then reads any
    msFVE-RecoveryInformation objects attached to the computer account.
    Each such object is returned with its creation time and recovery password.
    The function returns no output if the device exists but has no recovery
    keys escrowed.

.PARAMETER HostName
    Computer name to look up. Typical conventions:
        * Laptop : P-ABC1234
        * Desktop: W-ABC1234
        * VM     : V-ABC1234

.EXAMPLE
    PS> Get-PSATBitLockerRecoveryKey -HostName 'P-ABC1234'

    Returns one row per recovery key object stored against P-ABC1234.

.NOTES
    Engine     : Windows PowerShell 5.1 (Desktop)
    Dependency : ActiveDirectory module.
    WMI only   : Not applicable; this function uses ADSI only.
#>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [Alias('ComputerName', 'Name', 'Hostname')]
        [string] $HostName
    )

    if (-not (Get-Module ActiveDirectory)) {
        Import-Module ActiveDirectory -ErrorAction Stop
    }

    $deviceInfo = Get-ADComputer -Filter "Name -eq '$HostName'" -ErrorAction SilentlyContinue
    if ($null -eq $deviceInfo) {
        Write-Warning "Unable to find device '$HostName' in Active Directory."
        return
    }

    $bitLockerInfo = Get-ADObject -Filter "objectclass -eq 'msFVE-RecoveryInformation'" `
                                  -SearchBase $deviceInfo.DistinguishedName `
                                  -Properties * `
                                  -ErrorAction SilentlyContinue

    if ($null -eq $bitLockerInfo) {
        Write-Verbose "No BitLocker recovery keys escrowed for '$HostName'."
        return
    }

    foreach ($entry in $bitLockerInfo) {
        [pscustomobject][ordered]@{
            Created     = $entry.Created
            HostName    = $deviceInfo.Name
            RecoveryKey = $entry.'msFVE-RecoveryPassword'
        }
    }
}
