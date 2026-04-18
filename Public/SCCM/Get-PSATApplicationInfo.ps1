function Get-PSATApplicationInfo {
<#
.SYNOPSIS
    Returns ConfigMgr application metadata matching a name substring.

.DESCRIPTION
    Queries SMS_ApplicationLatest joined to SMS_DeploymentSummary and returns
    the resulting applications with their content location, install command,
    and primary collection. With -Deployed, only applications that currently
    have a deployment are returned. With -ShowAll, additional metadata
    (CollectionID, ApplicationID, CreatedBy, DeploymentIntent, FeatureType,
    PackageID) is attached to each output object.

    Requires Initialize-PSAdminToolkit to have been called so that
    $script:CMServer and $script:SMSNS are populated.

.PARAMETER Name
    Substring matched against SMS_ApplicationLatest.LocalizedDisplayName.

.PARAMETER Deployed
    Limit results to applications that are currently deployed.

.PARAMETER ShowAll
    Attach additional fields to each output object.

.EXAMPLE
    PS> Get-PSATApplicationInfo -Name 'Google Chrome'

    Returns every app whose display name contains 'Google Chrome'.

.EXAMPLE
    PS> Get-PSATApplicationInfo -Name '7-Zip' -Deployed -ShowAll

    Returns deployed 7-Zip applications, including full deployment metadata.

.NOTES
    Engine     : Windows PowerShell 5.1 (Desktop)
    Dependency : ConfigurationManager PowerShell module (for Get-CMApplication /
                 ConvertTo-CMApplication) and caller must be in the SCCM PS drive.
    WMI only   : Uses Get-WmiObject for the SMS provider queries; no CIM cmdlets.
#>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string] $Name,

        [switch] $Deployed,

        [switch] $ShowAll
    )

    if (-not $script:PSAdminToolkitInitialized) {
        throw 'PSAdminToolkit is not initialized. Run Initialize-PSAdminToolkit before calling this function.'
    }

    $query = @"
SELECT * FROM SMS_ApplicationLatest
LEFT JOIN SMS_DeploymentSummary
ON SMS_ApplicationLatest.LocalizedDisplayName = SMS_DeploymentSummary.ApplicationName
WHERE SMS_ApplicationLatest.LocalizedDisplayName LIKE '%$Name%'
"@

    if ($Deployed) {
        $results = Get-WmiObject -ComputerName $script:CMServer -Namespace $script:SMSNS -Query $query |
                   Where-Object { $_.SMS_ApplicationLatest.IsDeployed -eq 'True' }
    }
    else {
        $results = Get-WmiObject -ComputerName $script:CMServer -Namespace $script:SMSNS -Query $query
    }

    if ($null -eq $results) {
        Write-Warning "No applications found matching '$Name'."
        return
    }

    foreach ($result in $results) {
        $app        = $result.SMS_ApplicationLatest
        $deployment = $result.SMS_DeploymentSummary

        $deploymentIntentHR = switch ($deployment.DeploymentIntent) {
            '1'     { 'Required' }
            '2'     { 'Available' }
            default { $null }
        }
        $featureTypeHR = switch ($deployment.FeatureType) {
            '1'     { 'Application' }
            '2'     { 'Program' }
            '5'     { 'Software Update' }
            default { $null }
        }

        $appID           = $app.CI_ID
        $appName         = $app.LocalizedDisplayName
        $contentLocation = (Get-CMApplication -Fast -Id $appID | ConvertTo-CMApplication).DeploymentTypes.Installer.Contents.Location
        $installCommand  = (Get-CMApplication -Fast -Id $appID | ConvertTo-CMApplication).DeploymentTypes.Installer.InstallCommandLine

        $props = [ordered]@{
            ApplicationName = $appName
            ContentLocation = $contentLocation
            InstallCommand  = $installCommand
            CollectionName  = $deployment.CollectionName
        }
        $obj = [pscustomobject]$props

        if ($ShowAll) {
            Add-Member -InputObject $obj -NotePropertyName 'CollectionID'     -NotePropertyValue $deployment.CollectionID -Force
            Add-Member -InputObject $obj -NotePropertyName 'ApplicationID'    -NotePropertyValue $appID                  -Force
            Add-Member -InputObject $obj -NotePropertyName 'CreatedBy'        -NotePropertyValue $app.CreatedBy          -Force
            Add-Member -InputObject $obj -NotePropertyName 'DeploymentIntent' -NotePropertyValue $deploymentIntentHR     -Force
            Add-Member -InputObject $obj -NotePropertyName 'FeatureType'      -NotePropertyValue $featureTypeHR          -Force
            Add-Member -InputObject $obj -NotePropertyName 'PackageID'        -NotePropertyValue $deployment.PackageID   -Force
        }

        $obj
    }
}
