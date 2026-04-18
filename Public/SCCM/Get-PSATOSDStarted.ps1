function Get-PSATOSDStarted {
<#
.SYNOPSIS
    Returns task-sequence start status messages across a time window.

.DESCRIPTION
    Queries SMS_StatusMessage joined to SMS_StatMsgInsStrings and
    SMS_StatMsgAttributes for MessageID 11144 (started from Windows PE) or
    11140 (started from full OS when -FromFullOS is used) within the user-
    supplied lookback (days or hours). Can be scoped by HostName, MAC
    address, or a task-sequence name substring. Uses $script:CMTSInfo when
    present to translate the task-sequence ID to a friendly name.

    Requires Initialize-PSAdminToolkit to have been called so that
    $script:CMServer and $script:SMSNS are populated.

.PARAMETER Days
    Look back this many days.

.PARAMETER Hours
    Look back this many hours.

.PARAMETER HostName
    Exact machine name filter.

.PARAMETER MACAddress
    Exact MAC address filter.

.PARAMETER TS
    Task sequence name substring. Matched against $script:CMTSInfo.

.PARAMETER ShowMACAddress
    Switch. When set, MAC addresses appear instead of task-sequence IDs.

.PARAMETER FromFullOS
    Switch. When set, filters to MessageID 11140 (started from full OS)
    instead of 11144 (started from Windows PE).

.EXAMPLE
    PS> Get-PSATOSDStarted -Days 7

    Returns every task-sequence start event in the last week.

.EXAMPLE
    PS> Get-PSATOSDStarted -Hours 12 -HostName 'P-ABC1234'

    Returns task-sequence start events on P-ABC1234 in the last 12 hours.

.NOTES
    Engine   : Windows PowerShell 5.1 (Desktop)
    WMI only : Uses Get-WmiObject; no CIM cmdlets.
#>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, ParameterSetName = 'ByDays')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByDaysByName')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByDaysByMAC')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByDaysByTS')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByDaysByFullOS')]
        [int] $Days,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByHours')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHoursByMAC')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHoursByName')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHoursByTS')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHoursByFullOS')]
        [int] $Hours,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByDaysByName')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHoursByName')]
        [ValidateNotNullOrEmpty()]
        [string] $HostName,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByDaysByMAC')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHoursByMAC')]
        [ValidateNotNullOrEmpty()]
        [string] $MACAddress,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByDaysByTS')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHoursByTS')]
        [ValidateNotNullOrEmpty()]
        [string] $TS,

        [Parameter()]
        [switch] $ShowMACAddress,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByDaysByFullOS')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHoursByFullOS')]
        [switch] $FromFullOS
    )

    if (-not $script:PSAdminToolkitInitialized) {
        throw 'PSAdminToolkit is not initialized. Run Initialize-PSAdminToolkit before calling this function.'
    }

    if ($Days) {
        $timeFrame = ((Get-Date).AddDays(-$Days)).ToUniversalTime()
    }
    elseif ($Hours) {
        $timeFrame = ((Get-Date).AddHours(-$Hours)).ToUniversalTime()
    }

    $attributeID = if ($ShowMACAddress) { '426' } else { '400' }
    $messageID   = if ($FromFullOS)     { '11140' } else { '11144' }

    $baseSelect = @"
select SMS_StatusMessage.*, SMS_StatMsgInsStrings.*, SMS_StatMsgAttributes.* from SMS_StatusMessage
left join SMS_StatMsgInsStrings on SMS_StatMsgInsStrings.RecordID = SMS_StatusMessage.RecordID
left join SMS_StatMsgAttributes on SMS_StatMsgAttributes.RecordID = SMS_StatusMessage.RecordID
where SMS_StatusMessage.MessageID = '$messageID'
and SMS_StatusMessage.Time >= '$timeFrame'
AND SMS_StatMsgAttributes.AttributeID = '$attributeID'
AND SMS_StatMsgInsStrings.InsStrIndex = '0'
"@

    $byTime = $baseSelect
    $byName = $baseSelect + " AND SMS_StatusMessage.MachineName = '$HostName'"
    $byMAC  = $baseSelect + @"

AND SMS_StatMsgAttributes.RecordID IN
(
    SELECT SMS_StatMsgAttributes.RecordID FROM SMS_StatMsgAttributes
    WHERE SMS_StatMsgAttributes.AttributeValue = '$MACAddress'
)
"@

    if ($TS) {
        $tsIDs = ''
        if ($script:CMTSInfo) {
            $matches = $script:CMTSInfo | Where-Object { $_.Name -match $TS }
            if ($matches) {
                $tsIDs = ($matches.PackageID | ForEach-Object { "'$_'" }) -join ','
            }
        }
    }
    $byTS = $baseSelect + @"

AND SMS_StatMsgAttributes.RecordID IN
(
    SELECT SMS_StatMsgAttributes.RecordID FROM SMS_StatMsgAttributes
    WHERE SMS_StatMsgAttributes.AttributeValue IN ($tsIDs)
)
"@

    $byFullOS = $baseSelect + @"

AND SMS_StatusMessage.MachineName NOT IN
(
    SELECT MachineName FROM SMS_StatusMessage
    WHERE MessageID = '11144'
)
"@

    switch ($PSCmdlet.ParameterSetName) {
        { $_ -in 'ByDays','ByHours' }                   { $query = $byTime }
        { $_ -in 'ByDaysByName','ByHoursByName' }       { $query = $byName }
        { $_ -in 'ByDaysByMAC','ByHoursByMAC' }         { $query = $byMAC }
        { $_ -in 'ByDaysByTS','ByHoursByTS' }           { $query = $byTS }
        { $_ -in 'ByDaysByFullOS','ByHoursByFullOS' }   { $query = $byFullOS }
    }

    Write-Verbose 'Gathering OSD-start info.'
    $results = Get-WmiObject -ComputerName $script:CMServer `
                             -Namespace    $script:SMSNS `
                             -Query        $query `
                             -ErrorAction  SilentlyContinue

    if (-not $results) {
        Write-Warning 'No results found.'
        return
    }

    Write-Verbose "Result count: $(($results | Measure-Object).Count)"

    $tz = [System.TimeZoneInfo]::Local

    foreach ($r in $results) {
        $machine = $r.SMS_StatusMessage.MachineName
        $attrVal = $r.SMS_StatMsgAttributes.AttributeValue
        $timestamp = [System.TimeZoneInfo]::ConvertTimeFromUtc(
            $r.ConvertToDateTime($r.SMS_StatusMessage.Time), $tz
        )

        if ($ShowMACAddress) {
            [pscustomobject][ordered]@{
                Date     = $timestamp
                HostName = $machine
                MAC      = $attrVal
            }
        }
        else {
            $tsName = $attrVal
            if ($script:CMTSInfo) {
                $match = $script:CMTSInfo | Where-Object { $_.PackageID -eq $attrVal } | Select-Object -First 1
                if ($match) { $tsName = $match.Name }
            }
            [pscustomobject][ordered]@{
                Date     = $timestamp
                HostName = $machine
                TS       = $tsName
            }
        }
    }
}
