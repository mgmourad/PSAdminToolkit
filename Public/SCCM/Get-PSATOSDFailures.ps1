function Get-PSATOSDFailures {
<#
.SYNOPSIS
    Returns task-sequence step-failure status messages across a time window.

.DESCRIPTION
    Queries SMS_StatusMessage joined to SMS_StatMsgInsStrings and
    SMS_StatMsgAttributes for MessageID 11135 within the user-supplied
    lookback (days or hours). Can be scoped to a HostName and/or Step.
    Translates the step task-sequence ID (AttributeID 400) to a friendly
    name when $script:CMTSInfo is available. Use -ShowMACAddress to show
    MAC instead of task sequence (AttributeID 426).

    Requires Initialize-PSAdminToolkit to have been called so that
    $script:CMServer and $script:SMSNS are populated.

.PARAMETER Days
    Look back this many days.

.PARAMETER Hours
    Look back this many hours.

.PARAMETER HostName
    Restrict to a single machine name.

.PARAMETER Step
    Substring match against the step name.

.PARAMETER ShowMACAddress
    Switch. When set, MAC addresses appear instead of task-sequence IDs.

.EXAMPLE
    PS> Get-PSATOSDFailures -Days 3

    Returns step failures across the fleet from the last three days.

.EXAMPLE
    PS> Get-PSATOSDFailures -Hours 24 -HostName 'P-ABC1234'

    Returns step failures on P-ABC1234 from the last 24 hours.

.NOTES
    Engine   : Windows PowerShell 5.1 (Desktop)
    WMI only : Uses Get-WmiObject; no CIM cmdlets.
#>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, ParameterSetName = 'ByDays')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByDaysByName')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByDaysByStep')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByDaysByNameByStep')]
        [int] $Days,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByHours')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHoursByStep')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHoursByName')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHoursByNameByStep')]
        [int] $Hours,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByDaysByName')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHoursByName')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByDaysByNameByStep')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHoursByNameByStep')]
        [ValidateNotNullOrEmpty()]
        [string] $HostName,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByDaysByStep')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHoursByStep')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByDaysByNameByStep')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHoursByNameByStep')]
        [ValidateNotNullOrEmpty()]
        [string] $Step,

        [Parameter()]
        [switch] $ShowMACAddress
    )

    if (-not $script:PSAdminToolkitInitialized) {
        throw 'PSAdminToolkit is not initialized. Run Initialize-PSAdminToolkit before calling this function.'
    }

    if ($ShowMACAddress -and $HostName) {
        Write-Warning 'The -ShowMACAddress parameter is redundant when -HostName is specified.'
    }

    if ($Days) {
        $timeFrame = ((Get-Date).AddDays(-$Days)).ToUniversalTime()
    }
    elseif ($Hours) {
        $timeFrame = ((Get-Date).AddHours(-$Hours)).ToUniversalTime()
    }

    $attributeID = if ($ShowMACAddress) { '426' } else { '400' }

    $baseSelect = @"
select SMS_StatusMessage.*, SMS_StatMsgInsStrings.*, SMS_StatMsgAttributes.* from SMS_StatusMessage
left join SMS_StatMsgInsStrings on SMS_StatMsgInsStrings.RecordID = SMS_StatusMessage.RecordID
left join SMS_StatMsgAttributes on SMS_StatMsgAttributes.RecordID = SMS_StatusMessage.RecordID
where SMS_StatusMessage.MessageID = 11135
and SMS_StatusMessage.Time >= '$timeFrame'
AND SMS_StatMsgAttributes.AttributeID = '$attributeID'
AND SMS_StatMsgInsStrings.InsStrIndex = '1'
"@

    $byName            = $baseSelect
    $failuresByStep    = $baseSelect + " AND SMS_StatMsgInsStrings.InsStrValue LIKE '%$Step%'"
    $failuresByHost    = $baseSelect + " AND SMS_StatusMessage.MachineName = '$HostName'"
    $failuresByHostStep = $baseSelect + " AND SMS_StatusMessage.MachineName = '$HostName' AND SMS_StatMsgInsStrings.InsStrValue LIKE '%$Step%'"

    $byHost = $false
    switch ($PSCmdlet.ParameterSetName) {
        { $_ -in 'ByDays','ByHours' }                       { $query = $byName }
        { $_ -in 'ByDaysByStep','ByHoursByStep' }           { $query = $failuresByStep }
        { $_ -in 'ByDaysByName','ByHoursByName' }           { $query = $failuresByHost;     $byHost = $true }
        { $_ -in 'ByDaysByNameByStep','ByHoursByNameByStep' } { $query = $failuresByHostStep; $byHost = $true }
    }

    Write-Verbose 'Gathering failure info.'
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
        $machine  = $r.SMS_StatusMessage.MachineName
        $stepName = $r.SMS_StatMsgInsStrings.InsStrValue
        $attrVal  = $r.SMS_StatMsgAttributes.AttributeValue

        $timestamp = [System.TimeZoneInfo]::ConvertTimeFromUtc(
            $r.ConvertToDateTime($r.SMS_StatusMessage.Time), $tz
        )

        $props = [ordered]@{
            Date     = $timestamp
            HostName = $machine
            Step     = $stepName
        }

        if ($ShowMACAddress) {
            $props.MAC = $attrVal
        }
        elseif (-not $byHost) {
            $tsName = $attrVal
            if ($script:CMTSInfo) {
                $match = $script:CMTSInfo | Where-Object { $_.PackageID -eq $attrVal } | Select-Object -First 1
                if ($match) { $tsName = $match.Name }
            }
            $props.TSName = $tsName
        }

        if ($byHost) { $props.Remove('HostName') | Out-Null }

        [pscustomobject] $props
    }
}
