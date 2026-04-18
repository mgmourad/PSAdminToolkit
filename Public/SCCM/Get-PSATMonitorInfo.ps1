function Get-PSATMonitorInfo {
<#
.SYNOPSIS
    Returns Dell monitor inventory info by HostName, Model, or SerialNumber.

.DESCRIPTION
    Queries SMS_G_System_DELL_DCIM_DESKTOPMONITOR_1_0 first (live hardware
    inventory), and falls back to SMS_GH_System_DELL_DCIM_DESKTOPMONITOR_1_0
    (historical hardware inventory) when no live results are found. Supports
    lookup by HostName, SerialNumber, Model, or paired host+model /
    host+serial filters.

    Host names are translated from external naming ('P-*' laptop, 'W-*'
    desktop) to the inventory's internal convention ('nb:*' / 'dt:*').

    Requires Initialize-PSAdminToolkit to have been called so that
    $script:CMServer and $script:SMSNS are populated.

.PARAMETER HostName
    Device host name (P-* or W-*).

.PARAMETER SerialNumber
    Substring of the monitor serial number.

.PARAMETER Model
    Exact match on monitor description / model.

.EXAMPLE
    PS> Get-PSATMonitorInfo -HostName 'P-ABC1234'

    Returns monitors associated with P-ABC1234.

.EXAMPLE
    PS> Get-PSATMonitorInfo -Model 'U2720Q'

    Returns every monitor inventoried as model 'U2720Q'.

.NOTES
    Engine   : Windows PowerShell 5.1 (Desktop)
    WMI only : Uses Get-WmiObject; no CIM cmdlets.
#>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHostName')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHostNameByModel')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHostNameBySerialNumber')]
        [ValidateNotNullOrEmpty()]
        [string] $HostName,

        [Parameter(Mandatory = $true, ParameterSetName = 'BySerialNumber')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHostNameBySerialNumber')]
        [ValidateNotNullOrEmpty()]
        [string] $SerialNumber,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByModel')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHostNameByModel')]
        [ValidateNotNullOrEmpty()]
        [string] $Model
    )

    if (-not $script:PSAdminToolkitInitialized) {
        throw 'PSAdminToolkit is not initialized. Run Initialize-PSAdminToolkit before calling this function.'
    }

    function Convert-HostNameToInventoryName {
        param([string] $Name)
        if     ($Name -like 'W-*' -or $Name -like 'w-*') { return ($Name -replace '^[Ww]-', 'dt:') }
        elseif ($Name -like 'P-*' -or $Name -like 'p-*') { return ($Name -replace '^[Pp]-', 'nb:') }
        return $Name
    }

    function Convert-InventoryNameToHostName {
        param([string] $Name)
        if     ($Name -like 'dt:*') { return ($Name -replace '^dt:', 'W-') }
        elseif ($Name -like 'nb:*') { return ($Name -replace '^nb:', 'P-') }
        return $Name
    }

    if ($HostName) {
        if (-not ($HostName -match '^[PpWw]-')) {
            Write-Warning "HostName '$HostName' does not follow the expected P-* or W-* convention."
        }
    }

    $inventoryName = if ($HostName) { Convert-HostNameToInventoryName -Name $HostName } else { $null }

    $queryBuilder = {
        param($Class, $PSName)
        switch ($PSName) {
            'ByHostName'               { "SELECT Description, SerialNumber, SystemName FROM $Class WHERE SystemName = '$inventoryName'" }
            'BySerialNumber'           { "SELECT Description, SerialNumber, SystemName FROM $Class WHERE SerialNumber LIKE '%$SerialNumber%'" }
            'ByModel'                  { "SELECT Description, SerialNumber, SystemName FROM $Class WHERE Description = '$Model'" }
            'ByHostNameByModel'        { "SELECT Description, SerialNumber, SystemName FROM $Class WHERE Description = '$Model' AND SystemName = '$inventoryName'" }
            'ByHostNameBySerialNumber' { "SELECT Description, SerialNumber, SystemName FROM $Class WHERE SerialNumber LIKE '%$SerialNumber%' AND SystemName = '$inventoryName'" }
        }
    }

    $queryLive       = & $queryBuilder 'SMS_G_System_DELL_DCIM_DESKTOPMONITOR_1_0' $PSCmdlet.ParameterSetName
    $queryHistorical = & $queryBuilder 'SMS_GH_System_DELL_DCIM_DESKTOPMONITOR_1_0' $PSCmdlet.ParameterSetName

    $results = Get-WmiObject -ComputerName $script:CMServer `
                             -Namespace    $script:SMSNS `
                             -Query        $queryLive `
                             -ErrorAction  SilentlyContinue |
               Select-Object -Unique SystemName, Description, SerialNumber

    if (-not $results) {
        Write-Verbose 'No live-inventory results. Checking historical inventory.'
        $results = Get-WmiObject -ComputerName $script:CMServer `
                                 -Namespace    $script:SMSNS `
                                 -Query        $queryHistorical `
                                 -ErrorAction  SilentlyContinue |
                   Select-Object -Unique SystemName, Description, SerialNumber
    }

    if (-not $results) {
        Write-Warning 'No monitor information found.'
        return
    }

    foreach ($r in $results) {
        [pscustomobject][ordered]@{
            HostName     = Convert-InventoryNameToHostName -Name $r.SystemName
            Model        = $r.Description
            SerialNumber = $r.SerialNumber
        }
    }
}
