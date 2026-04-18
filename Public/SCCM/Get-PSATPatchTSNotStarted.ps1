function Get-PSATPatchTSNotStarted {
<#
.SYNOPSIS
    Returns members of an SCCM device collection where a specified task
    sequence deployment has a status of 'Not Started'.

.DESCRIPTION
    Queries SMS_ClassicDeploymentAssetDetails filtered to the given task
    sequence PackageID + CollectionID, StatusType = 4 ('Not Started'), and
    scoped to the collection's resolved membership view (SMS_CM_RES_COLL_<id>).

    Useful for chasing devices that are sitting on a deployment without ever
    having kicked off, e.g. for monthly patch task sequences.

.PARAMETER TSID
    Task sequence PackageID to evaluate (ConfigMgr PackageID format,
    e.g. 'P0100123').

.PARAMETER CollectionID
    Device collection ID to scope the query to.

.EXAMPLE
    PS> Get-PSATPatchTSNotStarted -TSID 'P0100123' -CollectionID 'P0100020'

    Returns devices in P0100020 that have not started the P0100123 task sequence.

.NOTES
    Engine   : Windows PowerShell 5.1 (Desktop)
    WMI only : Uses Get-WmiObject against the SMS provider namespace.
    State    : Requires Initialize-PSAdminToolkit so $script:CMServer and
               $script:SMSNS are populated.
#>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string] $TSID,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string] $CollectionID
    )

    if (-not $script:PSAdminToolkitInitialized) {
        throw 'PSAdminToolkit is not initialized. Run Initialize-PSAdminToolkit before calling this function.'
    }

    $query = @"
SELECT * FROM SMS_ClassicDeploymentAssetDetails
WHERE PackageID='$TSID'
  AND CollectionID='$CollectionID'
  AND StatusType='4'
  AND DeviceID IN (SELECT ResourceID FROM SMS_CM_RES_COLL_$CollectionID)
"@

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
        Write-Verbose "No 'Not Started' rows for TS '$TSID' on collection '$CollectionID'."
        return
    }

    Write-Verbose ("{0} 'Not Started' row(s) found." -f @($results).Count)

    foreach ($r in $results) {
        [pscustomobject][ordered]@{
            HostName   = $r.DeviceName
            Collection = $r.CollectionName
            TS         = $r.PackageName
        }
    }
}
