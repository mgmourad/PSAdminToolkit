function Get-PSATBIOSConfig {
<#
.SYNOPSIS
    Retrieves Dell BIOS configuration details from the ConfigMgr inventory.

.DESCRIPTION
    Queries the SMS provider for Dell DCIM BIOS enumeration data either for a
    single host or across all devices of a given model. The result is a set of
    BIOS settings, their possible values, and the currently configured value
    as reported by the ConfigMgr hardware inventory.

    Requires Initialize-PSAdminToolkit to have been called so that
    $script:CMServer and $script:SMSNS are populated.

.PARAMETER HostName
    Single computer name to query. Exact match.

.PARAMETER Model
    Substring match against the computer-system Model. Useful to compare BIOS
    settings across a fleet of the same hardware model.

.EXAMPLE
    PS> Get-PSATBIOSConfig -HostName 'PC-00123'

    Retrieves BIOS setting values reported for PC-00123.

.EXAMPLE
    PS> Get-PSATBIOSConfig -Model 'Latitude 7'

    Retrieves distinct BIOS setting options across every device whose model
    name contains 'Latitude 7'.

.NOTES
    Engine   : Windows PowerShell 5.1 (Desktop)
    WMI only : Uses Get-WmiObject; no CIM cmdlets.
    Output   : PSCustomObject with BIOS_Setting, Value_Desc, Value_NUM, Value_Current.
#>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHostName')]
        [ValidateNotNullOrEmpty()]
        [string] $HostName,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByModel')]
        [ValidateNotNullOrEmpty()]
        [string] $Model
    )

    if (-not $script:PSAdminToolkitInitialized) {
        throw 'PSAdminToolkit is not initialized. Run Initialize-PSAdminToolkit before calling this function.'
    }

    $byHostName = @"
SELECT * FROM SMS_G_System_DELL_DCIM_BIOSENUMERATION_1_0
LEFT JOIN SMS_G_System_COMPUTER_SYSTEM
ON SMS_G_System_DELL_DCIM_BIOSENUMERATION_1_0.resourceid
= SMS_G_System_COMPUTER_SYSTEM.resourceid
WHERE SMS_G_System_COMPUTER_SYSTEM.Name = '$HostName'
"@

    $byModel = @"
SELECT DISTINCT SMS_G_System_DELL_DCIM_BIOSENUMERATION_1_0.attributename,
SMS_G_System_DELL_DCIM_BIOSENUMERATION_1_0.possiblevaluesdescription,
SMS_G_System_DELL_DCIM_BIOSENUMERATION_1_0.possiblevalues,
SMS_G_System_DELL_DCIM_BIOSENUMERATION_1_0.currentvalue
FROM SMS_G_System_DELL_DCIM_BIOSENUMERATION_1_0
WHERE ResourceID in (SELECT ResourceID FROM
SMS_G_System_COMPUTER_SYSTEM WHERE Model like '%$Model%')
"@

    switch ($PSCmdlet.ParameterSetName) {
        'ByHostName' {
            Write-Verbose "Gathering BIOS information for host '$HostName'."
            $results = Get-WmiObject -ComputerName $script:CMServer `
                                     -Namespace    $script:SMSNS `
                                     -Query        $byHostName `
                                     -ErrorAction  SilentlyContinue
            if ($null -ne $results) {
                $out = foreach ($r in $results) {
                    [pscustomobject][ordered]@{
                        BIOS_Setting  = $r.SMS_G_System_DELL_DCIM_BIOSENUMERATION_1_0.attributename
                        Value_Desc    = $r.SMS_G_System_DELL_DCIM_BIOSENUMERATION_1_0.possiblevaluesdescription
                        Value_NUM     = $r.SMS_G_System_DELL_DCIM_BIOSENUMERATION_1_0.possiblevalues
                        Value_Current = $r.SMS_G_System_DELL_DCIM_BIOSENUMERATION_1_0.currentvalue
                    }
                }
                $out | Sort-Object BIOS_Setting
            }
            else {
                Write-Warning "No BIOS configuration results found for '$HostName'."
            }
        }

        'ByModel' {
            Write-Verbose "Gathering BIOS information for model '$Model'."
            $results = Get-WmiObject -ComputerName $script:CMServer `
                                     -Namespace    $script:SMSNS `
                                     -Query        $byModel `
                                     -ErrorAction  SilentlyContinue
            if ($null -ne $results) {
                $deviceCount = ($results.SMS_G_System_DELL_DCIM_BIOSENUMERATION_1_0 |
                                ForEach-Object { $_.resourceid } | Get-Unique).Count
                Write-Verbose "$deviceCount device(s) contributed to the distinct result set."

                foreach ($r in $results) {
                    [pscustomobject][ordered]@{
                        BIOS_Setting  = $r.attributename
                        Value_Desc    = $r.possiblevaluesdescription
                        Value_NUM     = $r.possiblevalues
                        Value_Current = $r.currentvalue
                    }
                }
            }
            else {
                Write-Warning "No BIOS configuration results found for model '$Model'."
            }
        }
    }
}
