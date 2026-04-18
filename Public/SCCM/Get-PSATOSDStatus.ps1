function Get-PSATOSDStatus {
<#
.SYNOPSIS
    Returns task-sequence step status messages across a time window.

.DESCRIPTION
    Queries SMS_StatusMessage joined to SMS_StatMsgInsStrings and
    SMS_StatMsgAttributes for task-sequence-related message IDs within the
    user-supplied lookback (days or hours). Supports filtering by HostName,
    Step name, and/or Status (Disabled/Skipped/Success/Failure/Reboot). Uses
    $script:CMTSInfo when present to translate task-sequence IDs.

    Requires Initialize-PSAdminToolkit to have been called so that
    $script:CMServer and $script:SMSNS are populated.

.PARAMETER Days
    Look back this many days.

.PARAMETER Hours
    Look back this many hours.

.PARAMETER HostName
    Exact machine name filter.

.PARAMETER Step
    Substring match against the step name.

.PARAMETER Status
    One of Disabled, Skipped, Success, Failure, Reboot.

.PARAMETER ShowMACAddress
    Switch. When set, MAC addresses appear instead of task-sequence IDs.

.EXAMPLE
    PS> Get-PSATOSDStatus -Days 1 -HostName 'P-ABC1234'

    Returns status messages for the P-ABC1234 task sequence from the last day.

.EXAMPLE
    PS> Get-PSATOSDStatus -Hours 6 -Status Failure

    Returns failure events across the fleet for the last six hours.

.NOTES
    Engine   : Windows PowerShell 5.1 (Desktop)
    WMI only : Uses Get-WmiObject; no CIM cmdlets.
#>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, ParameterSetName = 'ByDaysByName')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByDaysByStep')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByDaysByStatus')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByDaysByStepByName')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByDaysByNameByStatus')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByDaysByStepByStatus')]
        [int] $Days,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByHoursByName')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHoursByStepByName')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHoursByStep')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHoursByStatus')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHoursByNameByStatus')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHoursByStepByStatus')]
        [int] $Hours,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByDaysByName')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHoursByName')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByDaysByStepByName')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHoursByStepByName')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByDaysByNameByStatus')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHoursByNameByStatus')]
        [ValidateNotNullOrEmpty()]
        [string] $HostName,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByDaysByStepByName')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHoursByStepByName')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByDaysByStep')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHoursByStep')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByDaysByStepByStatus')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHoursByStepByStatus')]
        [ValidateNotNullOrEmpty()]
        [string] $Step,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByDaysByStatus')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHoursByStatus')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByDaysByNameByStatus')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHoursByNameByStatus')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByDaysByStepByStatus')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHoursByStepByStatus')]
        [ValidateSet('Disabled', 'Skipped', 'Success', 'Failure', 'Reboot')]
        [string] $Status,

        [Parameter()]
        [switch] $ShowMACAddress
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

    if ($Status) {
        $msgID = switch ($Status) {
            'Disabled' { '11128' }
            'Skipped'  { '11130' }
            'Success'  { '11134' }
            'Failure'  { '11135' }
            'Reboot'   { '11142' }
        }
    }

    $baseSelect = @"
select SMS_StatusMessage.*, SMS_StatMsgInsStrings.*, SMS_StatMsgAttributes.* from SMS_StatusMessage
left join SMS_StatMsgInsStrings on SMS_StatMsgInsStrings.RecordID = SMS_StatusMessage.RecordID
left join SMS_StatMsgAttributes on SMS_StatMsgAttributes.RecordID = SMS_StatusMessage.RecordID
where SMS_StatusMessage.Time >= '$timeFrame'
AND SMS_StatusMessage.Component LIKE '%task%'
AND SMS_StatMsgAttributes.AttributeID = '$attributeID'
AND SMS_StatMsgInsStrings.InsStrIndex = '1'
"@

    $byHost          = $baseSelect + " AND SMS_StatusMessage.MessageID != '11902' AND SMS_StatusMessage.MachineName = '$HostName'"
    $byHostByStep    = $baseSelect + " AND SMS_StatusMessage.MessageID != '11902' AND SMS_StatusMessage.MachineName = '$HostName' AND SMS_StatMsgInsStrings.InsStrValue LIKE '%$Step%'"
    $byStep          = $baseSelect + " AND SMS_StatusMessage.MessageID != '11902' AND SMS_StatMsgInsStrings.InsStrValue LIKE '%$Step%'"
    $byStepStatus    = $baseSelect + " AND SMS_StatMsgInsStrings.InsStrValue LIKE '%$Step%' AND SMS_StatusMessage.MessageID = '$msgID'"
    $byHostStatus    = $baseSelect + " AND SMS_StatusMessage.MachineName = '$HostName' AND SMS_StatusMessage.MessageID = '$msgID'"
    $byTimeStatus    = $baseSelect + " AND SMS_StatusMessage.MessageID = '$msgID'"

    switch ($PSCmdlet.ParameterSetName) {
        { $_ -in 'ByDaysByName','ByHoursByName' }                 { $query = $byHost }
        { $_ -in 'ByDaysByStep','ByHoursByStep' }                 { $query = $byStep }
        { $_ -in 'ByDaysByStatus','ByHoursByStatus' }             { $query = $byTimeStatus }
        { $_ -in 'ByDaysByNameByStatus','ByHoursByNameByStatus' } { $query = $byHostStatus }
        { $_ -in 'ByDaysByStepByStatus','ByHoursByStepByStatus' } { $query = $byStepStatus }
        { $_ -in 'ByDaysByStepByName','ByHoursByStepByName' }     { $query = $byHostByStep }
    }

    Write-Verbose 'Gathering results.'
    $results = Get-WmiObject -ComputerName $script:CMServer `
                             -Namespace    $script:SMSNS `
                             -Query        $query `
                             -ErrorAction  SilentlyContinue

    if (-not $results) {
        Write-Warning 'No results found.'
        return
    }

    Write-Verbose "Result count: $(($results | Measure-Object).Count)"

    $statusMap = @{
        '11128' = 'Disabled'
        '11130' = 'Skipped'
        '11134' = 'Success'
        '11135' = 'Failure'
        '11138' = 'FailureIgnored'
        '11142' = 'Reboot'
    }

    $tz = [System.TimeZoneInfo]::Local

    foreach ($r in $results) {
        $msgIDVal  = [string] $r.SMS_StatusMessage.MessageID
        $machine   = $r.SMS_StatusMessage.MachineName
        $stepName  = $r.SMS_StatMsgInsStrings.InsStrValue
        $attrVal   = $r.SMS_StatMsgAttributes.AttributeValue

        $timestamp = [System.TimeZoneInfo]::ConvertTimeFromUtc(
            $r.ConvertToDateTime($r.SMS_StatusMessage.Time), $tz
        )

        $stepStatus = if ($statusMap.ContainsKey($msgIDVal)) { $statusMap[$msgIDVal] } else { $msgIDVal }

        if ($ShowMACAddress) {
            [pscustomobject][ordered]@{
                Date     = $timestamp
                HostName = $machine
                Step     = $stepName
                Status   = $stepStatus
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
                Step     = $stepName
                Status   = $stepStatus
                TS       = $tsName
            }
        }
    }
}
