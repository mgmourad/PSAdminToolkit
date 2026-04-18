function Get-PSATTSInfo {
<#
.SYNOPSIS
    Returns task-sequence step metadata filtered by TS PackageID or name, with
    optional step-name, command-line, and group filters.

.DESCRIPTION
    Pulls SMS_TaskSequencePackage objects that match -TSID or -Name, then
    calls .Get() on each to materialize the Sequence XML and selects <step>
    nodes. Each step can be further filtered by step name (-Step), action /
    command line (-CommandLine), or group / parent-node name (-Group).

    Parameter sets allow any single primary filter or several combinations
    of TSID/Name plus Step/CommandLine/Group. Two switches, -ShowStatus and
    -ShowDescription, add optional fields to the output.

    The original NTTA implementation hardcoded the SCCM server and namespace;
    both now come from Initialize-PSAdminToolkit state.

.PARAMETER TSID
    Task sequence PackageID.

.PARAMETER Name
    Task sequence display name (LIKE match).

.PARAMETER Step
    Step display name (regex match).

.PARAMETER CommandLine
    Step command line / action (regex match).

.PARAMETER Group
    Parent group name within the TS (regex match).

.PARAMETER ShowStatus
    Adds Enabled/Disabled status to the output.

.PARAMETER ShowDescription
    Adds the step description to the output.

.EXAMPLE
    PS> Get-PSATTSInfo -TSID 'P0100123'

    All steps for the specified TS.

.EXAMPLE
    PS> Get-PSATTSInfo -Name 'Windows 11 In-Place Upgrade' -Step 'Apply Image' -ShowStatus

    Apply-Image steps with Enabled/Disabled status.

.NOTES
    Engine   : Windows PowerShell 5.1 (Desktop)
    WMI only : Uses Get-WmiObject against the SMS provider namespace.
    State    : Requires Initialize-PSAdminToolkit so $script:CMServer and
               $script:SMSNS are populated.
#>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, ParameterSetName = 'ByID')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByIDByStep')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByIDByCommand')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByIDByGroup')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByGroupByIDByCommand')]
        [ValidateNotNullOrEmpty()]
        [string] $TSID,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByName')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByNameByStep')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByNameByCommand')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByNameByGroup')]
        [ValidateNotNullOrEmpty()]
        [string] $Name,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByStep')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByNameByStep')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByIDByStep')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByStepByGroup')]
        [ValidateNotNullOrEmpty()]
        [string] $Step,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByCommand')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByNameByCommand')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByIDByCommand')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByGroupByIDByCommand')]
        [ValidateNotNullOrEmpty()]
        [string] $CommandLine,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByStepByGroup')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByNameByGroup')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByIDByGroup')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByGroupByIDByCommand')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByGroup')]
        [ValidateNotNullOrEmpty()]
        [string] $Group,

        [switch] $ShowDescription,
        [switch] $ShowStatus
    )

    if (-not $script:PSAdminToolkitInitialized) {
        throw 'PSAdminToolkit is not initialized. Run Initialize-PSAdminToolkit before calling this function.'
    }

    $wmiParams = @{
        ComputerName = $script:CMServer
        Namespace    = $script:SMSNS
        Class        = 'SMS_TaskSequencePackage'
        ErrorAction  = 'Stop'
    }
    if ($Name) {
        $wmiParams['Filter'] = "Name LIKE '%$Name%'"
    }
    elseif ($TSID) {
        $wmiParams['Filter'] = "PackageID='$TSID'"
    }

    Write-Verbose 'Searching for task sequences...'

    try {
        $tsList = Get-WmiObject @wmiParams
    }
    catch {
        Write-Error "WMI query failed: $($_.Exception.Message)"
        return
    }

    if (-not $tsList) {
        Write-Warning 'No task sequences found matching the criteria.'
        return
    }

    $tsCount = @($tsList).Count
    Write-Verbose "Task Sequence Count:[$tsCount]"

    $tsChoices =
        if ($tsCount -gt 1) {
            $tsList |
                Select-Object @{N='ConsoleFolder';E={$_.ObjectPath}}, PackageID, Name, Sequence |
                Out-GridView -PassThru
        }
        else {
            $tsList
        }

    foreach ($ts in $tsChoices) {
        $tsFull = $tsList | Where-Object { $_.PackageID -eq $ts.PackageID }
        $tsFull.Get()

        [xml]$tsXml = $tsFull.Sequence
        $tsInfo    = Select-Xml -Xml $tsXml -XPath '//step' | ForEach-Object { $_.Node }

        $filtered =
            switch ($PSCmdlet.ParameterSetName) {
                'ByName'               { $tsInfo }
                'ByNameByStep'         { $tsInfo | Where-Object { $_.Name -match $Step } }
                'ByNameByCommand'      { $tsInfo | Where-Object { $_.Action -match $CommandLine } }
                'ByStep'               { $tsInfo | Where-Object { $_.Name -match $Step } }
                'ByCommand'            { $tsInfo | Where-Object { $_.Action -match $CommandLine } }
                'ByID'                 { $tsInfo }
                'ByIDByStep'           { $tsInfo | Where-Object { $_.Name -match $Step } }
                'ByIDByCommand'        { $tsInfo | Where-Object { $_.Action -match $CommandLine } }
                'ByGroup'              { $tsInfo | Where-Object { $_.ParentNode.Name -match $Group } }
                'ByStepByGroup'        { $tsInfo | Where-Object { $_.ParentNode.Name -match $Group } }
                'ByNameByGroup'        { $tsInfo | Where-Object { $_.ParentNode.Name -match $Group } }
                'ByIDByGroup'          { $tsInfo | Where-Object { $_.ParentNode.Name -match $Group } }
                'ByGroupByIDByCommand' { $tsInfo | Where-Object { $_.ParentNode.Name -match $Group -and $_.Action -match $CommandLine } }
            }

        foreach ($tsStep in $filtered) {
            $stepGroup   = $tsStep.ParentNode.Name
            $stepName    = $tsStep.Name
            $stepCommand = $tsStep.Action
            $description = $tsStep.description
            $statusText  = if ($tsStep.disable -eq 'true') { 'Disabled' } else { 'Enabled' }

            $props = [ordered]@{
                TS      = $tsFull.Name
                Group   = $stepGroup
                Step    = $stepName
                Command = $stepCommand
            }
            if ($ShowStatus)      { $props['Status']      = $statusText  }
            if ($ShowDescription) { $props['Description'] = $description }

            [pscustomobject]$props
        }
    }
}
