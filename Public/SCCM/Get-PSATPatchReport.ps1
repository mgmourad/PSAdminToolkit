function Get-PSATPatchReport {
<#
.SYNOPSIS
    Returns per-device software update (patch) deployment results for a named
    deployment, optionally scoped to a single device collection. A summary
    compliance report is available via -ShowReport.

.DESCRIPTION
    Queries SMS_SUMDeploymentAssetDetails joined against the resolved
    membership of the target collection, enriched with primary user /
    department metadata from SMS_R_User. Per-device rows include the
    decoded StatusType (Success / InProgress / Unknown / Failure), last
    enforcement message, and resolved error message (via SrsResources.dll
    when the ConfigMgr console is installed locally).

    Two parameter sets:
      * ByDeployment   : scoped to the default 'All Systems' (SMS00001).
      * ByCollectionID : scoped to a caller-supplied collection.

    The original NTTA implementation hardcoded the SCCM server and namespace;
    these now come from Initialize-PSAdminToolkit state.

.PARAMETER DeploymentName
    Deployment (AssignmentName) to report on. LIKE-matched, so partial text works.

.PARAMETER CollectionID
    Collection ID scope. If omitted, defaults to 'SMS00001' (All Systems).

.PARAMETER ShowReport
    Emits a human-readable summary (count / compliance percentage / failure
    breakdown) instead of per-device rows.

.EXAMPLE
    PS> Get-PSATPatchReport -DeploymentName 'Monthly Workstation Patches'

    Per-device compliance across All Systems.

.EXAMPLE
    PS> Get-PSATPatchReport -DeploymentName 'Windows Cumulative' -CollectionID 'P0100020' -ShowReport

    Summarized compliance scoped to collection P0100020.

.NOTES
    Engine   : Windows PowerShell 5.1 (Desktop)
    WMI only : Uses Get-WmiObject against the SMS provider namespace.
    State    : Requires Initialize-PSAdminToolkit so $script:CMServer and
               $script:SMSNS are populated.
#>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, ParameterSetName = 'ByDeployment')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByCollectionID')]
        [ValidateNotNullOrEmpty()]
        [string] $DeploymentName,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByCollectionID')]
        [ValidateNotNullOrEmpty()]
        [string] $CollectionID,

        [switch] $ShowReport
    )

    if (-not $script:PSAdminToolkitInitialized) {
        throw 'PSAdminToolkit is not initialized. Run Initialize-PSAdminToolkit before calling this function.'
    }

    $collectionInfo = $null
    if ($PSBoundParameters.ContainsKey('CollectionID')) {
        try {
            $collectionInfo = Get-WmiObject -ComputerName $script:CMServer `
                                            -Namespace   $script:SMSNS `
                                            -Class       'SMS_Collection' `
                                            -Filter      "CollectionID='$CollectionID'" `
                                            -ErrorAction Stop
        }
        catch {
            Write-Error "Failed to look up collection [$CollectionID]: $($_.Exception.Message)"
            return
        }
        if (-not $collectionInfo) {
            Write-Error "Unable to find collection [$CollectionID]."
            return
        }
    }
    else {
        $CollectionID = 'SMS00001'
    }

    $wmiClass = "SMS_CM_RES_COLL_$CollectionID"

    $query = @"
SELECT * FROM $wmiClass
LEFT JOIN SMS_SUMDeploymentAssetDetails ON SMS_SUMDeploymentAssetDetails.ResourceID = $wmiClass.ResourceID
AND SMS_SUMDeploymentAssetDetails.AssignmentName LIKE '%$DeploymentName%'
LEFT JOIN SMS_R_User ON SMS_R_User.Username = $wmiClass.username
AND SMS_R_User.EmployeeID IS NOT NULL WHERE DeviceOS LIKE '%work%'
AND IsClient='1'
AND ResourceID NOT IN
(
    SELECT ResourceID FROM SMS_R_System WHERE DistinguishedName LIKE '%JIT%'
    AND OperatingSystemNameandVersion LIKE '%work%'
)
"@

    Write-Verbose 'Gathering results. Please wait...'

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
        Write-Warning "No deployment results found for [$DeploymentName] in [$CollectionID]."
        return
    }

    $resultsCount = @($results).Count
    Write-Verbose "Results:[$resultsCount]"
    Write-Verbose "Deployment:[$DeploymentName]"
    Write-Verbose "Collection:[$($collectionInfo.Name)]"

    $resolvedDeployment = ($results.SMS_SUMDeploymentAssetDetails | Select-Object -Unique AssignmentName).AssignmentName

    # Optional error-message decoder — only available where the ConfigMgr
    # console is installed locally. Missing DLL is not fatal.
    $errorLibLoaded       = $false
    $errorCodeLibraryPath = 'C:\Program Files (x86)\ConfigMgr Console\bin\SrsResources.dll'
    if (Test-Path -Path $errorCodeLibraryPath) {
        try {
            [void][System.Reflection.Assembly]::LoadFrom($errorCodeLibraryPath)
            $errorLibLoaded = $true
        }
        catch {
            Write-Verbose "Failed to load SrsResources.dll: $($_.Exception.Message)"
        }
    }

    $patchStatusInfo = foreach ($result in $results) {
        $devRow = $result.$wmiClass

        $osBuild        = $devRow.DeviceOSBuild
        $userName       = $devRow.UserName
        $department     = $result.SMS_R_User.Department
        $onlineStatus   = $devRow.CNIsOnline
        $deviceName     = $devRow.Name
        $assignmentName = $result.SMS_SUMDeploymentAssetDetails.AssignmentName
        $collectionName = $collectionInfo.Name

        $lastActiveTime = $null
        if ($devRow.LastActiveTime) {
            try { $lastActiveTime = $result.ConvertToDateTime($devRow.LastActiveTime) }
            catch { Write-Verbose "LastActiveTime parse failed for $deviceName." }
        }

        $statusType        = $result.SMS_SUMDeploymentAssetDetails.StatusType
        $statusDescription = $result.SMS_SUMDeploymentAssetDetails.LastEnforcementMessageDesc
        $errorCode         = $result.SMS_SUMDeploymentAssetDetails.LastEnforcementErrorCode

        $errorMessage = $null
        if ($errorCode) {
            $errorMessageDesc = $null
            if ($errorLibLoaded) {
                try { $errorMessageDesc = [SrsResources.Localization]::GetErrorMessage($errorCode, 'en-US') }
                catch { Write-Verbose "GetErrorMessage failed for $errorCode." }
            }
            $errorMessage = if ($errorMessageDesc) { "$errorCode - $errorMessageDesc" } else { "$errorCode" }
        }

        $patchStatus =
            switch ($statusType) {
                '1'     { 'Success' }
                '2'     { 'InProgress' }
                '4'     { 'Unknown' }
                '5'     { 'Failure' }
                default { $null }
            }

        [pscustomobject][ordered]@{
            Hostname   = $deviceName
            Online     = $onlineStatus
            OS         = $osBuild
            LastActive = $lastActiveTime
            Username   = $userName
            Department = $department
            Status     = $patchStatus
            StatusDesc = $statusDescription
            Error      = $errorMessage
        }
    }

    if ($ShowReport) {
        $numberTargeted      = @($patchStatusInfo).Count
        $numberSuccess       = @($patchStatusInfo | Where-Object { $_.Status -eq 'Success' }).Count
        $numberNonCompliant  = @($patchStatusInfo | Where-Object { $_.Status -ne 'Success' }).Count
        $numberFailed        = @($patchStatusInfo | Where-Object { $_.Status -match 'fail' }).Count
        $numberInProgress    = @($patchStatusInfo | Where-Object { $_.Status -match 'Progress' }).Count
        $numberUnknown       = @($patchStatusInfo | Where-Object { $_.Status -match 'Unknown' }).Count
        $numberNotReady      = @($patchStatusInfo | Where-Object { $null -eq $_.Status }).Count

        $compliancePercentage =
            if ($numberTargeted -gt 0) { '{0:P}' -f ($numberSuccess / $numberTargeted) } else { '0.00%' }

        $targetCollection = $collectionInfo.Name
        $patchDeployment  = $resolvedDeployment

        Write-Host ''
        Write-Host '##########SCCM Patch Compliance Summary##########' -ForegroundColor Magenta
        Write-Host "Date:[$(Get-Date)]"
        Write-Host ''
        Write-Host "Device Collection:[$targetCollection]"
        Write-Host "Patch Deployment:[$patchDeployment]"
        Write-Host "Devices Targeted:[$numberTargeted]"
        Write-Host "Compliant:[$numberSuccess]" -ForegroundColor Green
        Write-Host "Non-Compliant:[$numberNonCompliant]" -ForegroundColor Red
        Write-Host "Compliance Percentage:[$compliancePercentage]" -ForegroundColor Yellow

        Write-Host ''
        Write-Host '##########Non-Compliance Details##########' -ForegroundColor Magenta
        Write-Host "Non-Compliant:[$numberNonCompliant]"
        Write-Host "Failure:[$numberFailed]" -ForegroundColor Red
        Write-Host "In Progress:[$numberInProgress]" -ForegroundColor Yellow
        Write-Host "Unknown:[$numberUnknown]" -ForegroundColor Gray
        Write-Host "Not Ready:[$numberNotReady]" -ForegroundColor Cyan
    }
    else {
        $patchStatusInfo
    }
}
