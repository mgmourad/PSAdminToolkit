function Get-PSATPatchesBySUG {
<#
.SYNOPSIS
    Returns software update / Software Update Group relationships, filtered by
    SUG name or CI_ID and/or by update name or CI_ID.

.DESCRIPTION
    Queries SMS_CIRelation joined to SMS_AuthorizationList (the SUG) and
    SMS_SoftwareUpdate on the SMS provider. Supports five mutually exclusive
    parameter sets:

      * byName         : filter by SUG display name (LIKE match).
      * byUpdate       : filter by update display name (LIKE match).
      * bySUGID        : filter by SUG CI_ID.
      * byUpdateID     : filter by update CI_ID.
      * byNamebyUpdate : filter by both SUG and update display names.

    Each output row carries the SUG name and CI_ID, the update name and CI_ID,
    the SUG last-status time, and the update's last-modified date, all with
    WMI timestamps parsed into .NET DateTime values.

.PARAMETER Name
    SUG display name (partial match). Used in the byName and byNamebyUpdate sets.

.PARAMETER Update
    Software update display name (partial match). Used in the byUpdate and
    byNamebyUpdate sets.

.PARAMETER SUGID
    SUG CI_ID. Used in the bySUGID set.

.PARAMETER UpdateID
    Software update CI_ID. Used in the byUpdateID set.

.EXAMPLE
    PS> Get-PSATPatchesBySUG -Name 'Monthly Workstation Patches'

    Returns every update contained in any SUG whose display name matches.

.EXAMPLE
    PS> Get-PSATPatchesBySUG -Name 'Third Party Updates' -Update 'Chrome'

    Returns Chrome updates within the Third Party Updates SUG.

.NOTES
    Engine   : Windows PowerShell 5.1 (Desktop)
    WMI only : Uses Get-WmiObject against the SMS provider namespace.
    State    : Requires Initialize-PSAdminToolkit so $script:CMServer and
               $script:SMSNS are populated.
#>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, ParameterSetName = 'byName')]
        [Parameter(Mandatory = $true, ParameterSetName = 'byNamebyUpdate')]
        [ValidateNotNullOrEmpty()]
        [string] $Name,

        [Parameter(Mandatory = $true, ParameterSetName = 'byUpdate')]
        [Parameter(Mandatory = $true, ParameterSetName = 'byNamebyUpdate')]
        [ValidateNotNullOrEmpty()]
        [string] $Update,

        [Parameter(Mandatory = $true, ParameterSetName = 'bySUGID')]
        [ValidateNotNullOrEmpty()]
        [string] $SUGID,

        [Parameter(Mandatory = $true, ParameterSetName = 'byUpdateID')]
        [ValidateNotNullOrEmpty()]
        [string] $UpdateID
    )

    if (-not $script:PSAdminToolkitInitialized) {
        throw 'PSAdminToolkit is not initialized. Run Initialize-PSAdminToolkit before calling this function.'
    }

    Write-Verbose 'Searching for Software Update Groups and Updates...'

    $query =
        switch ($PSCmdlet.ParameterSetName) {
            'byName' {
@"
SELECT * FROM SMS_CIRelation
LEFT JOIN SMS_AuthorizationList
ON SMS_AuthorizationList.CI_ID = SMS_CIRelation.FromCIID
LEFT JOIN SMS_SoftwareUpdate
ON SMS_SoftwareUpdate.CI_ID = SMS_CIRelation.ToCIID
WHERE SMS_AuthorizationList.LocalizedDisplayName like '%$Name%'
"@
            }
            'byUpdate' {
@"
SELECT * FROM SMS_CIRelation
LEFT JOIN SMS_AuthorizationList
ON SMS_AuthorizationList.CI_ID = SMS_CIRelation.FromCIID
LEFT JOIN SMS_SoftwareUpdate
ON SMS_SoftwareUpdate.CI_ID = SMS_CIRelation.ToCIID
WHERE SMS_SoftwareUpdate.LocalizedDisplayName like '%$Update%'
"@
            }
            'bySUGID' {
@"
SELECT * FROM SMS_CIRelation
LEFT JOIN SMS_AuthorizationList
ON SMS_AuthorizationList.CI_ID = SMS_CIRelation.FromCIID
LEFT JOIN SMS_SoftwareUpdate
ON SMS_SoftwareUpdate.CI_ID = SMS_CIRelation.ToCIID
WHERE SMS_AuthorizationList.CI_ID = '$SUGID'
"@
            }
            'byUpdateID' {
@"
SELECT * FROM SMS_CIRelation
LEFT JOIN SMS_AuthorizationList
ON SMS_AuthorizationList.CI_ID = SMS_CIRelation.FromCIID
LEFT JOIN SMS_SoftwareUpdate
ON SMS_SoftwareUpdate.CI_ID = SMS_CIRelation.ToCIID
WHERE SMS_SoftwareUpdate.CI_ID = '$UpdateID'
"@
            }
            'byNamebyUpdate' {
@"
SELECT * FROM SMS_CIRelation
LEFT JOIN SMS_AuthorizationList
ON SMS_AuthorizationList.CI_ID = SMS_CIRelation.FromCIID
LEFT JOIN SMS_SoftwareUpdate
ON SMS_SoftwareUpdate.CI_ID = SMS_CIRelation.ToCIID
WHERE SMS_AuthorizationList.LocalizedDisplayName like '%$Name%'
AND SMS_SoftwareUpdate.LocalizedDisplayName like '%$Update%'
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
        Write-Warning 'No Software Update Groups or Updates found matching the criteria.'
        return
    }

    $sugCount    = @($results.SMS_AuthorizationList | Select-Object -Unique LocalizedDisplayName).Count
    $updateCount = @($results.SMS_SoftwareUpdate).Count
    Write-Verbose ("Found [{0}] Software Update Groups with a total of [{1}] Updates matching the criteria." -f $sugCount, $updateCount)

    foreach ($result in $results) {

        $sugName    = $result.SMS_AuthorizationList.LocalizedDisplayName
        $sugCIID    = $result.SMS_AuthorizationList.CI_ID
        $updName    = $result.SMS_SoftwareUpdate.LocalizedDisplayName
        $updCIID    = $result.SMS_SoftwareUpdate.CI_ID

        $lastModUpdate = $null
        if ($result.SMS_SoftwareUpdate.DateLastModified) {
            try {
                $lastModUpdate = [DateTime]::ParseExact(
                    $result.SMS_SoftwareUpdate.DateLastModified.Substring(0,14),
                    'yyyyMMddHHmmss', $null
                ).ToString('yyyy-MM-dd HH:mm:ss')
            }
            catch {
                Write-Verbose "DateLastModified parse failed for update $updCIID."
            }
        }

        $lastStatusSUG = $null
        if ($result.SMS_AuthorizationList.LastStatusTime) {
            try {
                $lastStatusSUG = [DateTime]::ParseExact(
                    $result.SMS_AuthorizationList.LastStatusTime.Substring(0,14),
                    'yyyyMMddHHmmss', $null
                ).ToString('yyyy-MM-dd HH:mm:ss')
            }
            catch {
                Write-Verbose "LastStatusTime parse failed for SUG $sugCIID."
            }
        }

        [pscustomobject][ordered]@{
            Name               = $sugName
            Update             = $updName
            SUG_CIID           = $sugCIID
            SUGLastStatusTime  = $lastStatusSUG
            Update_CIID        = $updCIID
            UpdateLastModified = $lastModUpdate
        }
    }
}
