function Get-PSATPatchTSFailures {
<#
.SYNOPSIS
    Returns patch task-sequence failure rows (status message 11135) for a task
    sequence, optionally scoped to a single host or to a collection.

.DESCRIPTION
    Queries the SMS_StatMsgInsStrings / SMS_StatMsgWithInsStrings views on the
    SMS provider for status messages with MessageID = 11135 (the standard
    task-sequence step failure message), filtered by the task sequence's
    PackageID (stored as an attribute on SMS_StatMsgAttributes) and the step
    name captured in InsString2.

    Three parameter sets:
      * ByTS         : fan out across all machines for the TS.
      * ByHostname   : scope to a single machine.
      * ByCollection : scope to the resolved membership of a collection.

    Each output row carries a localized timestamp, hostname, step name, and a
    decoded error (Win32 error for codes <= 15000, hex for larger values, with
    a friendly label for the common 0x800F081E 'Update not applicable' case).

.PARAMETER TSID
    Task sequence PackageID (e.g. 'P0100123').

.PARAMETER Step
    Task sequence step name — LIKE match against InsString2. Supports partial
    text (e.g. 'Install Updates').

.PARAMETER Hostname
    Single computer to scope to (ByHostname set).

.PARAMETER CollectionID
    Device collection to scope to (ByCollection set). Uses SMS_CM_RES_COLL_<id>.

.EXAMPLE
    PS> Get-PSATPatchTSFailures -TSID 'P0100123' -Step 'Install Updates'

    Every failure of the 'Install Updates' step across all machines.

.EXAMPLE
    PS> Get-PSATPatchTSFailures -TSID 'P0100123' -CollectionID 'P0100020' -Step 'Install Updates'

    Same failures, scoped to members of P0100020.

.NOTES
    Engine   : Windows PowerShell 5.1 (Desktop)
    WMI only : Uses Get-WmiObject against the SMS provider namespace.
    State    : Requires Initialize-PSAdminToolkit so $script:CMServer and
               $script:SMSNS are populated.
#>
    [CmdletBinding(DefaultParameterSetName = 'ByTS')]
    param(
        [Parameter(Mandatory = $true, ParameterSetName = 'ByTS')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHostname')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByCollection')]
        [ValidateNotNullOrEmpty()]
        [string] $TSID,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByTS')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHostname')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByCollection')]
        [ValidateNotNullOrEmpty()]
        [string] $Step,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByHostname')]
        [ValidateNotNullOrEmpty()]
        [string] $Hostname,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByCollection')]
        [ValidateNotNullOrEmpty()]
        [string] $CollectionID
    )

    if (-not $script:PSAdminToolkitInitialized) {
        throw 'PSAdminToolkit is not initialized. Run Initialize-PSAdminToolkit before calling this function.'
    }

    $query =
        switch ($PSCmdlet.ParameterSetName) {
            'ByTS' {
@"
SELECT * FROM SMS_StatMsgInsStrings
WHERE MessageID = '11135'
  AND RecordID IN
  (
    SELECT RecordID FROM SMS_StatMsgAttributes WHERE AttributeValue='$TSID'
  )
  AND InsString2 LIKE '%$Step%'
"@
            }
            'ByHostname' {
@"
SELECT * FROM SMS_StatMsgInsStrings
WHERE MessageID = '11135'
  AND RecordID IN
  (
    SELECT RecordID FROM SMS_StatMsgAttributes WHERE AttributeValue='$TSID'
  )
  AND MachineName='$Hostname'
  AND InsString2 LIKE '%$Step%'
"@
            }
            'ByCollection' {
@"
SELECT * FROM SMS_StatMsgWithInsStrings
WHERE MessageID = '11135'
  AND RecordID IN
  (
    SELECT RecordID FROM SMS_StatMsgAttributes WHERE AttributeValue='$TSID'
  )
  AND ResourceID IN
  (
    SELECT ResourceID FROM SMS_CM_RES_COLL_$CollectionID
  )
  AND InsString2 LIKE '%$Step%'
"@
            }
        }

    Write-Verbose "WQL: $query"

    try {
        $results = Get-WmiObject -ComputerName $script:CMServer `
                                 -Namespace   $script:SMSNS `
                                 -Query       $query `
                                 -ErrorAction Stop
    }
    catch {
        Write-Error "WMI query failed: $($_.Exception.Message)"
        return
    }

    if (-not $results) {
        Write-Verbose 'No failure rows for the supplied filter.'
        return
    }

    Write-Verbose ("{0} failure row(s) returned." -f @($results).Count)
    $tz = [System.TimeZoneInfo]::Local

    foreach ($r in $results) {
        [int64]$errorCode = $r.Win32Error

        $errorMessage =
            if ($errorCode -le 15000) {
                $msg = (& net.exe helpmsg $errorCode 2>$null) -join ' '
                "$errorCode - $($msg.Trim())"
            }
            else {
                $hex = '{0:X}' -f $errorCode
                if ($hex -eq '800F081E') { "$hex - Update not applicable" } else { $hex }
            }

        $msgTime = $null
        try {
            $utc     = $r.ConvertToDateTime($r.Time)
            $msgTime = [System.TimeZoneInfo]::ConvertTimeFromUtc($utc, $tz)
        }
        catch {
            Write-Verbose "Timestamp parse failed for record $($r.RecordID): $($_.Exception.Message)"
        }

        [pscustomobject][ordered]@{
            Date     = $msgTime
            Hostname = $r.MachineName
            Step     = $r.InsString2
            Error    = $errorMessage
        }
    }
}
