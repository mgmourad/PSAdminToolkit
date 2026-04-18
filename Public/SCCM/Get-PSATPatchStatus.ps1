function Get-PSATPatchStatus {
<#
.SYNOPSIS
    Returns per-device patch deployment status from
    SMS_SUMDeploymentAssetDetails, optionally summarized into a compliance
    report.

.DESCRIPTION
    Builds a WQL query against SMS_SUMDeploymentAssetDetails based on the
    selected parameter set: any combination of -Hostname, -CollectionName,
    -DeploymentName, and -Status (where Status maps to StatusType
    1=Success / 2=InProgress / 4=Unknown / 5=Failure, plus the
    'AllNonCompliant' alias which translates to StatusType != 1).

    Each output row carries Hostname, Collection, Deployment, decoded Status,
    last enforcement message, and a human-readable error message decoded via
    SrsResources.dll when the ConfigMgr console is installed locally.

    The original NTTA implementation hardcoded the SCCM server and namespace;
    both now come from Initialize-PSAdminToolkit state.

.PARAMETER Hostname
    Device name (LIKE match).

.PARAMETER CollectionName
    Collection name (LIKE match).

.PARAMETER DeploymentName
    Deployment / AssignmentName (LIKE match).

.PARAMETER Status
    One of 'AllNonCompliant', 'Success', 'InProgress', 'Unknown', 'Failure'.

.PARAMETER ShowReport
    Emits a summarized compliance report instead of per-device rows.

.EXAMPLE
    PS> Get-PSATPatchStatus -Hostname 'P-ABC1234'

    All deployment results for one device.

.EXAMPLE
    PS> Get-PSATPatchStatus -CollectionName 'Finance Workstations' -Status AllNonCompliant -ShowReport

    Compliance summary for a collection.

.NOTES
    Engine   : Windows PowerShell 5.1 (Desktop)
    WMI only : Uses Get-WmiObject against the SMS provider namespace.
    State    : Requires Initialize-PSAdminToolkit so $script:CMServer and
               $script:SMSNS are populated.
#>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHostname')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHostnameByDeployment')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHostnameByStatus')]
        [ValidateNotNullOrEmpty()]
        [string] $Hostname,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByCollection')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByCollectionByDeployment')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByCollectionByStatus')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByCollectionByDeploymentByStatus')]
        [ValidateNotNullOrEmpty()]
        [string] $CollectionName,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByDeployment')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHostnameByDeployment')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByCollectionByDeployment')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByDeploymentByStatus')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByCollectionByDeploymentByStatus')]
        [ValidateNotNullOrEmpty()]
        [string] $DeploymentName,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByStatus')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHostnameByStatus')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByCollectionByStatus')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByDeploymentByStatus')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByCollectionByDeploymentByStatus')]
        [ValidateSet('AllNonCompliant', 'Success', 'InProgress', 'Unknown', 'Failure')]
        [string] $Status,

        [switch] $ShowReport
    )

    if (-not $script:PSAdminToolkitInitialized) {
        throw 'PSAdminToolkit is not initialized. Run Initialize-PSAdminToolkit before calling this function.'
    }

    $statusFilter =
        switch ($Status) {
            'Success'         { "StatusType='1'" }
            'InProgress'      { "StatusType='2'" }
            'Unknown'         { "StatusType='4'" }
            'Failure'         { "StatusType='5'" }
            'AllNonCompliant' { "StatusType!='1'" }
            default           { $null }
        }

    $query =
        switch ($PSCmdlet.ParameterSetName) {
            'ByHostname' {
@"
SELECT * FROM SMS_SUMDeploymentAssetDetails
WHERE DeviceName LIKE '%$Hostname%'
"@
            }
            'ByHostnameByDeployment' {
@"
SELECT * FROM SMS_SUMDeploymentAssetDetails
WHERE DeviceName LIKE '%$Hostname%'
AND AssignmentName LIKE '%$DeploymentName%'
"@
            }
            'ByHostnameByStatus' {
@"
SELECT * FROM SMS_SUMDeploymentAssetDetails
WHERE DeviceName LIKE '%$Hostname%'
AND $statusFilter
"@
            }
            'ByCollection' {
@"
SELECT * FROM SMS_SUMDeploymentAssetDetails
WHERE CollectionName LIKE '%$CollectionName%'
"@
            }
            'ByCollectionByDeployment' {
@"
SELECT * FROM SMS_SUMDeploymentAssetDetails
WHERE CollectionName LIKE '%$CollectionName%'
AND AssignmentName LIKE '%$DeploymentName%'
"@
            }
            'ByCollectionByStatus' {
@"
SELECT * FROM SMS_SUMDeploymentAssetDetails
WHERE CollectionName LIKE '%$CollectionName%'
AND $statusFilter
"@
            }
            'ByCollectionByDeploymentByStatus' {
@"
SELECT * FROM SMS_SUMDeploymentAssetDetails
WHERE CollectionName LIKE '%$CollectionName%'
AND AssignmentName LIKE '%$DeploymentName%'
AND $statusFilter
"@
            }
            'ByDeployment' {
@"
SELECT * FROM SMS_SUMDeploymentAssetDetails
WHERE AssignmentName LIKE '%$DeploymentName%'
"@
            }
            'ByDeploymentByStatus' {
@"
SELECT * FROM SMS_SUMDeploymentAssetDetails
WHERE AssignmentName LIKE '%$DeploymentName%'
AND $statusFilter
"@
            }
            'ByStatus' {
@"
SELECT * FROM SMS_SUMDeploymentAssetDetails
WHERE $statusFilter
"@
            }
        }

    Write-Verbose 'Gathering results. Please wait...'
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
        Write-Warning 'No deployment results found for the supplied filter.'
        return
    }

    Write-Verbose ("Results:[{0}]" -f @($results).Count)

    # Optional error-message decoder — only available where the ConfigMgr
    # console is installed locally.
    $errorLibLoaded       = $false
    $errorCodeLibraryPath = 'C:\Program Files (x86)\Microsoft Configuration Manager\AdminConsole\bin\SrsResources.dll'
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
        $assignmentName    = $result.AssignmentName
        $collectionName    = $result.CollectionName
        $deviceName        = $result.DeviceName
        $statusType        = $result.StatusType
        $statusDescription = $result.LastEnforcementMessageDesc
        $errorCode         = $result.LastEnforcementErrorCode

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
            Collection = $collectionName
            Deployment = $assignmentName
            Status     = $patchStatus
            StatusDesc = $statusDescription
            Error      = $errorMessage
        }
    }

    if ($ShowReport) {
        $numberTargeted     = @($patchStatusInfo).Count
        $numberSuccess      = @($patchStatusInfo | Where-Object { $_.Status -eq 'Success' }).Count
        $numberNonCompliant = @($patchStatusInfo | Where-Object { $_.Status -ne 'Success' }).Count
        $numberFailed       = @($patchStatusInfo | Where-Object { $_.Status -match 'fail' }).Count
        $numberInProgress   = @($patchStatusInfo | Where-Object { $_.Status -match 'Progress' }).Count
        $numberUnknown      = @($patchStatusInfo | Where-Object { $_.Status -match 'Unknown' }).Count

        $compliancePercentage =
            if ($numberTargeted -gt 0) { '{0:P}' -f ($numberSuccess / $numberTargeted) } else { '0.00%' }

        $targetCollection = ($patchStatusInfo | Select-Object -Unique Collection).Collection
        $patchDeployment  = ($patchStatusInfo | Select-Object -Unique Deployment).Deployment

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
    }
    else {
        $patchStatusInfo
    }
}
