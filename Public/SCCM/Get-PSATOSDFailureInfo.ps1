function Get-PSATOSDFailureInfo {
<#
.SYNOPSIS
    Returns raw task-sequence failure status-message records (MessageID 11135).

.DESCRIPTION
    Queries SMS_StatMsgWithInsStrings for MessageID 11135 (task-sequence step
    failure) filtered by HostName, Step name substring, or both. Returns the
    raw WMI objects unchanged so callers can inspect every field.

    Requires Initialize-PSAdminToolkit to have been called so that
    $script:CMServer and $script:SMSNS are populated.

.PARAMETER HostName
    Exact computer name on which the step failed.

.PARAMETER Step
    Substring match against the task-sequence step name.

.EXAMPLE
    PS> Get-PSATOSDFailureInfo -HostName 'P-ABC1234'

    Returns failure records for P-ABC1234.

.EXAMPLE
    PS> Get-PSATOSDFailureInfo -Step 'Apply Operating System'

    Returns every failure matching that step name.

.NOTES
    Engine   : Windows PowerShell 5.1 (Desktop)
    WMI only : Uses Get-WmiObject; no CIM cmdlets.
#>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHostName')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHostNameByStep')]
        [ValidateNotNullOrEmpty()]
        [string] $HostName,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByStep')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHostNameByStep')]
        [ValidateNotNullOrEmpty()]
        [string] $Step
    )

    if (-not $script:PSAdminToolkitInitialized) {
        throw 'PSAdminToolkit is not initialized. Run Initialize-PSAdminToolkit before calling this function.'
    }

    $messageID = '11135'

    switch ($PSCmdlet.ParameterSetName) {
        'ByHostName'       { $query = "SELECT * FROM SMS_StatMsgWithInsStrings WHERE MessageID = '$messageID' AND MachineName = '$HostName'" }
        'ByStep'           { $query = "SELECT * FROM SMS_StatMsgWithInsStrings WHERE MessageID = '$messageID' AND InsString2 LIKE '%$Step%'" }
        'ByHostNameByStep' { $query = "SELECT * FROM SMS_StatMsgWithInsStrings WHERE MessageID = '$messageID' AND MachineName = '$HostName' AND InsString2 LIKE '%$Step%'" }
    }

    $results = Get-WmiObject -ComputerName $script:CMServer `
                             -Namespace    $script:SMSNS `
                             -Query        $query `
                             -ErrorAction  SilentlyContinue

    if (-not $results) {
        Write-Warning 'No results found.'
        return
    }

    $results
}
