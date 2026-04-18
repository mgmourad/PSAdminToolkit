function Get-PSATAppDeploymentInfo {
<#
.SYNOPSIS
    Returns SCCM application deployment status information.

.DESCRIPTION
    Queries SMS_AppDeploymentAssetDetails joined with the 'All Systems'
    collection to return one row per (application, device, deployment) with
    the human-readable deployment status and enforcement state.

    Scope the query with any combination of AppName, CollectionID, UserName,
    HostName, or Status. When AppName is not supplied the function returns
    every deployment that matches the other filters.

    Requires Initialize-PSAdminToolkit to have been called so that
    $script:CMServer and $script:SMSNS are populated.

.PARAMETER AppName
    Substring match against the deployed application name.

.PARAMETER CollectionID
    Exact CollectionID of the application deployment target collection.

.PARAMETER UserName
    Exact match on the primary user of the device.

.PARAMETER HostName
    Exact match on the device's computer name.

.PARAMETER Status
    One of Success, InProgress, RequirementsNotMet, Unknown, Error. Filters
    to deployments in that status.

.EXAMPLE
    PS> Get-PSATAppDeploymentInfo -AppName 'chrome' -HostName 'P-ABC1234'

    Returns every Chrome deployment row tied to P-ABC1234.

.EXAMPLE
    PS> Get-PSATAppDeploymentInfo -CollectionID 'P0100600' -Status Error

    Returns every failed deployment for members of collection P0100600.

.NOTES
    Engine   : Windows PowerShell 5.1 (Desktop)
    WMI only : Uses Get-WmiObject; no CIM cmdlets.
#>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, ParameterSetName = 'ByAppName')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByUserNameByAppName')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByUserNameByHostNameByAppName')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHostNameByAppName')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByStatusByHostNameByAppName')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByStatusByAppName')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByCollectionIDByAppName')]
        [ValidateNotNullOrEmpty()]
        [string] $AppName,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByCollectionID')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByCollectionIDByStatus')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByCollectionIDByAppName')]
        [ValidateNotNullOrEmpty()]
        [string] $CollectionID,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByStatus')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByStatusByAppName')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByStatusByHostName')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByStatusByHostNameByAppName')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByCollectionIDByStatus')]
        [ValidateSet('Success', 'InProgress', 'RequirementsNotMet', 'Unknown', 'Error')]
        [string] $Status,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByHostName')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHostNameByAppName')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByUserNameByHostNameByAppName')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByStatusByHostName')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByStatusByHostNameByAppName')]
        [ValidateNotNullOrEmpty()]
        [string] $HostName,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByUserName')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByUserNameByAppName')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByUserNameByHostNameByAppName')]
        [ValidateNotNullOrEmpty()]
        [string] $UserName
    )

    if (-not $script:PSAdminToolkitInitialized) {
        throw 'PSAdminToolkit is not initialized. Run Initialize-PSAdminToolkit before calling this function.'
    }

    $statusNum = switch ($Status) {
        'Success'            { '1' }
        'InProgress'         { '2' }
        'RequirementsNotMet' { '3' }
        'Unknown'            { '4' }
        'Error'              { '5' }
    }

    $baseFrom = @"
FROM SMS_AppDeploymentAssetDetails
LEFT JOIN SMS_CM_RES_COLL_SMS00001
ON SMS_AppDeploymentAssetDetails.MachineName = SMS_CM_RES_COLL_SMS00001.Name
"@

    $query = switch ($PSCmdlet.ParameterSetName) {
        'ByAppName'                     { "SELECT * $baseFrom WHERE SMS_AppDeploymentAssetDetails.AppName like '%$AppName%'" }
        'ByUserNameByAppName'           { "SELECT * $baseFrom WHERE SMS_AppDeploymentAssetDetails.AppName like '%$AppName%' AND SMS_CM_RES_COLL_SMS00001.UserName = '$UserName'" }
        'ByUserNameByHostNameByAppName' { "SELECT * $baseFrom WHERE SMS_AppDeploymentAssetDetails.AppName like '%$AppName%' AND SMS_CM_RES_COLL_SMS00001.UserName = '$UserName' AND SMS_AppDeploymentAssetDetails.MachineName = '$HostName'" }
        'ByHostNameByAppName'           { "SELECT * $baseFrom WHERE SMS_AppDeploymentAssetDetails.AppName like '%$AppName%' AND SMS_CM_RES_COLL_SMS00001.Name = '$HostName'" }
        'ByStatusByHostNameByAppName'   { "SELECT * $baseFrom WHERE SMS_AppDeploymentAssetDetails.AppName like '%$AppName%' AND SMS_AppDeploymentAssetDetails.StatusType = '$statusNum' AND SMS_CM_RES_COLL_SMS00001.Name = '$HostName'" }
        'ByCollectionID'                { "SELECT * $baseFrom WHERE SMS_AppDeploymentAssetDetails.CollectionID = '$CollectionID'" }
        'ByCollectionIDByStatus'        { "SELECT * $baseFrom WHERE SMS_AppDeploymentAssetDetails.CollectionID = '$CollectionID' AND SMS_AppDeploymentAssetDetails.StatusType = '$statusNum'" }
        'ByCollectionIDByAppName'       { "SELECT * $baseFrom WHERE SMS_AppDeploymentAssetDetails.CollectionID = '$CollectionID' AND SMS_AppDeploymentAssetDetails.AppName like '%$AppName%'" }
        'ByStatus'                      { "SELECT * $baseFrom WHERE SMS_AppDeploymentAssetDetails.StatusType = '$statusNum'" }
        'ByStatusByAppName'             { "SELECT * $baseFrom WHERE SMS_AppDeploymentAssetDetails.StatusType = '$statusNum' AND SMS_AppDeploymentAssetDetails.AppName = '$AppName'" }
        'ByStatusByHostName'            { "SELECT * $baseFrom WHERE SMS_AppDeploymentAssetDetails.StatusType = '$statusNum' AND SMS_AppDeploymentAssetDetails.MachineName = '$HostName'" }
        'ByHostName'                    { "SELECT * $baseFrom WHERE SMS_AppDeploymentAssetDetails.MachineName = '$HostName'" }
        'ByUserName'                    { "SELECT * $baseFrom WHERE SMS_CM_RES_COLL_SMS00001.UserName = '$UserName'" }
    }

    Write-Verbose 'Gathering deployment results.'
    $results = Get-WmiObject -ComputerName $script:CMServer `
                             -Namespace    $script:SMSNS `
                             -Query        $query `
                             -ErrorAction  SilentlyContinue

    if ($null -eq $results) {
        Write-Warning 'No results found for the specified criteria.'
        return
    }

    Write-Verbose "Result count: $(($results | Measure-Object).Count)"

    $statusMap = @{
        1 = 'Success'
        2 = 'InProgress'
        3 = 'RequirementsNotMet'
        4 = 'Unknown'
        5 = 'Error'
    }

    $enforcementMap = @{
        1000 = 'Success'; 1001 = 'Already Compliant'; 1002 = 'Simulate Success'
        2000 = 'In progress'; 2001 = 'Waiting for content'; 2002 = 'Installing'
        2003 = 'Restart to continue'; 2004 = 'Waiting for maintenance window'
        2005 = 'Waiting for schedule'; 2006 = 'Downloading dependent content'
        2007 = 'Installing dependent content'; 2008 = 'Restart to complete'
        2009 = 'Content downloaded'; 2010 = 'Waiting for update'
        2011 = 'Waiting for user session reconnect'; 2012 = 'Waiting for user logoff'
        2013 = 'Waiting for user logon'; 2014 = 'Waiting To Install'
        2015 = 'Waiting Retry'; 2016 = 'Waiting For Presentation Mode'
        2017 = 'Waiting For Orchestration'; 2018 = 'Waiting For Network'
        2019 = 'Pending App-V Virtual Environment Update'; 2020 = 'Updating App-V Virtual Environment'
        3000 = 'Requirements not met'; 3001 = 'Host Platform Not Applicable'
        4000 = 'Unknown'; 5000 = 'Deployment failed'; 5001 = 'Evaluation failed'
        5002 = 'Deployment failed'; 5003 = 'Failed to locate content'
        5004 = 'Dependency installation failed'; 5005 = 'Failed to download dependent content'
        5006 = 'Conflicts with another application deployment'; 5007 = 'Waiting Retry'
        5008 = 'Failed to uninstall superseded deployment type'
        5009 = 'Failed to download superseded deployment type'
        5010 = 'Failed to updating App-V Virtual Environment'
    }

    foreach ($r in $results) {
        $rawStatus      = $r.SMS_AppDeploymentAssetDetails.StatusType
        $rawEnforcement = $r.SMS_AppDeploymentAssetDetails.EnforcementState

        $resultStatus = if ($statusMap.ContainsKey([int]$rawStatus)) {
            $statusMap[[int]$rawStatus]
        } else { 'UNKNOWN_STATUS' }

        $resultEnforcement = if ($enforcementMap.ContainsKey([int]$rawEnforcement)) {
            $enforcementMap[[int]$rawEnforcement]
        } else { 'UNKNOWN_STATE' }

        [pscustomobject][ordered]@{
            AppName          = $r.SMS_AppDeploymentAssetDetails.AppName
            Status           = $resultStatus
            EnforcementState = $resultEnforcement
            CollectionID     = $r.SMS_AppDeploymentAssetDetails.CollectionID
            CollectionName   = $r.SMS_AppDeploymentAssetDetails.CollectionName
            HostName         = $r.SMS_AppDeploymentAssetDetails.MachineName
            UserName         = $r.SMS_CM_RES_COLL_SMS00001.UserName
        }
    }
}
