function Get-PSATAppDeploymentErrorInfo {
<#
.SYNOPSIS
    Returns SCCM application deployment error rows with decoded error text.

.DESCRIPTION
    Queries SMS_AppDeploymentErrorAssetDetails joined with the 'All Systems'
    collection view for deployments that have raised an error code. Scope the
    query by AppName, HostName, UserName, CollectionID, or any combination
    thereof. The numeric ErrorCode is translated to human-readable text using
    the canonical ConfigMgr / Windows Installer / Windows Update error map,
    and EnforcementState is similarly translated.

    Requires Initialize-PSAdminToolkit to have been called so that
    $script:CMServer and $script:SMSNS are populated.

.PARAMETER AppName
    Substring match against the deployed application name.

.PARAMETER HostName
    Exact match on the device's computer name.

.PARAMETER CollectionID
    Exact CollectionID of the application deployment target collection.

.PARAMETER UserName
    Exact match on the primary user.

.EXAMPLE
    PS> Get-PSATAppDeploymentErrorInfo -AppName 'chrome' -HostName 'P-ABC1234'

    Returns every failing Chrome deployment on P-ABC1234 with decoded error text.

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
        [Parameter(Mandatory = $true, ParameterSetName = 'ByCollectionIDByAppName')]
        [ValidateNotNullOrEmpty()]
        [string] $AppName,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByHostName')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHostNameByAppName')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByUserNameByHostNameByAppName')]
        [ValidateNotNullOrEmpty()]
        [string] $HostName,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByCollectionID')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByCollectionIDByAppName')]
        [ValidateNotNullOrEmpty()]
        [string] $CollectionID,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByUserName')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByUserNameByAppName')]
        [Parameter(Mandatory = $true, ParameterSetName = 'ByUserNameByHostNameByAppName')]
        [ValidateNotNullOrEmpty()]
        [string] $UserName
    )

    if (-not $script:PSAdminToolkitInitialized) {
        throw 'PSAdminToolkit is not initialized. Run Initialize-PSAdminToolkit before calling this function.'
    }

    $baseFrom = @"
FROM SMS_AppDeploymentErrorAssetDetails
LEFT JOIN SMS_CM_RES_COLL_SMS00001
ON SMS_AppDeploymentErrorAssetDetails.MachineName = SMS_CM_RES_COLL_SMS00001.Name
"@

    $query = switch ($PSCmdlet.ParameterSetName) {
        'ByAppName'                     { "SELECT * $baseFrom WHERE SMS_AppDeploymentErrorAssetDetails.AppName like '%$AppName%'" }
        'ByUserNameByAppName'           { "SELECT * $baseFrom WHERE SMS_AppDeploymentErrorAssetDetails.AppName like '%$AppName%' AND SMS_CM_RES_COLL_SMS00001.UserName = '$UserName'" }
        'ByUserNameByHostNameByAppName' { "SELECT * $baseFrom WHERE SMS_AppDeploymentErrorAssetDetails.AppName like '%$AppName%' AND SMS_CM_RES_COLL_SMS00001.UserName = '$UserName' AND SMS_AppDeploymentErrorAssetDetails.MachineName = '$HostName'" }
        'ByHostNameByAppName'           { "SELECT * $baseFrom WHERE SMS_AppDeploymentErrorAssetDetails.AppName like '%$AppName%' AND SMS_CM_RES_COLL_SMS00001.Name = '$HostName'" }
        'ByHostName'                    { "SELECT * $baseFrom WHERE SMS_AppDeploymentErrorAssetDetails.MachineName = '$HostName'" }
        'ByUserName'                    { "SELECT * $baseFrom WHERE SMS_AppDeploymentErrorAssetDetails.UserName = '$UserName'" }
        'ByCollectionID'                { "SELECT * $baseFrom WHERE SMS_AppDeploymentErrorAssetDetails.CollectionID = '$CollectionID'" }
        'ByCollectionIDByAppName'       { "SELECT * $baseFrom WHERE SMS_AppDeploymentErrorAssetDetails.CollectionID = '$CollectionID' AND SMS_AppDeploymentErrorAssetDetails.AppName like '%$AppName%'" }
    }

    Write-Verbose 'Gathering deployment error results.'
    $results = Get-WmiObject -ComputerName $script:CMServer `
                             -Namespace    $script:SMSNS `
                             -Query        $query `
                             -ErrorAction  SilentlyContinue

    if ($null -eq $results) {
        Write-Warning 'No results found for the specified criteria.'
        return
    }

    Write-Verbose "Result count: $(($results | Measure-Object).Count)"

    # Canonical ConfigMgr / Windows Installer / Windows Update error-code map.
    $errorMap = @{
        0=' Success [Also check Enforcement State]'; 13='The data is invalid.'; 87='One of the parameters was invalid.'
        120='This function is not available for this platform. It is only available on Windows 2000 and Windows XP with Window Installer version 2.0.'
        1259='This error code only occurs with Windows Installer 2.0 and Windows XP or later. Returned if user chooses not to proceed after compatibility warning.'
        1601='The Windows Installer service could not be accessed. Contact your support personnel.'
        1602='User cancelled installation.'; 1603='Fatal error during installation.'
        1604='Installation suspended, incomplete.'; 1605='This action is only valid for products that are currently installed.'
        1606='Feature ID not registered.'; 1607='Component ID not registered.'
        1608='Unknown property.'; 1609='Handle is in an invalid state.'
        1610='The configuration data for this product is corrupt. Contact your support personnel.'
        1611='Component qualifier not present.'
        1612='The installation source is not available. Verify that the source exists and is accessible.'
        1613='This installation package cannot be installed by the Windows Installer service. Install a newer version.'
        1614='Product is uninstalled.'; 1615='SQL query syntax invalid or unsupported.'
        1616='Record field does not exist.'
        1618='Another installation is already in progress. Complete that before proceeding.'
        1619='This installation package could not be opened. Verify its existence and access.'
        1620='Installation package could not be opened. Contact the vendor.'
        1621='Error starting the Windows Installer service UI. Contact support.'
        1622='Error opening installation log file. Verify the log path exists and is writable.'
        1623='The language of this package is not supported by your system.'
        1624='Error applying transforms. Verify transform paths are valid.'
        1625='Installation is forbidden by system policy. Contact administrator.'
        1626='Function could not be executed.'; 1627='Function failed during execution.'
        1628='Invalid or unknown table specified.'; 1629='Data supplied is of wrong type.'
        1630='Data of this type is not supported.'
        1631='The Windows Installer service failed to start. Contact your support personnel.'
        1632='Temp folder is either full or inaccessible. Check permissions and space.'
        1633='Package is not supported on this platform. Contact the vendor.'
        1634='Component not used on this machine.'
        1635='Patch package could not be opened. Verify access and validity.'
        1636='Patch package could not be opened. Contact the vendor.'
        1637='Patch cannot be processed. Install a newer Windows Installer version.'
        1638='Another version of this product is already installed. Use Add/Remove Programs to modify or remove.'
        1639='Invalid command line argument. Refer to the Windows Installer SDK.'
        1640='Installation from a Terminal Server client session not permitted for current user.'
        1641='The installer has started a reboot. Not available on Windows Installer version 1.0.'
        1642='Installer cannot install the upgrade patch because the program being upgraded may be missing or is a different version.'
        1643='Patch package is not permitted by system policy. Requires Windows Installer 2.0 or later.'
        1644='One or more customizations are not permitted by system policy. Requires Windows Installer 2.0 or later.'
        3010='A reboot is required to complete the install. Not an error per se.'
        4294967295='Script execution failed with error code -1'
        10='The unit test error string'
        131072512='The client is successfully assigned with Group Policy Site Assignment'
        131073314='No more data'; 131073589='The scan was skipped because history was valid'
        150201='Deployment failed! Check content source and deployment configuration'
    }

    # Larger blocks (compression, SEDO, certificate, etc.).
    $errorMap[2278689294]='Shutdown received while compressing'
    $errorMap[2278689293]='Unexpected error while compressing'
    $errorMap[2278689292]='Already compressed'
    $errorMap[2278689291]='Failed to create file header while compressing'
    $errorMap[2278689290]='Failed to create file while compressing'
    $errorMap[2278689289]='Failed to create folder while compressing'
    $errorMap[2278689288]='Invalid compressed header in the file'
    $errorMap[2278689287]='Invalid compressed file'
    $errorMap[2278689286]='Failed to compress header'
    $errorMap[2278689285]='The file is no more there to compress'
    $errorMap[2278689284]='Invalid destination for compression'
    $errorMap[2278689283]='Invalid source for compression'
    $errorMap[2278689282]='Compression destination not found'
    $errorMap[2278689281]='Compression source not found'
    $errorMap[2278689029]='SEDO lock request timed out'
    $errorMap[2278689028]='SEDO lock not found'
    $errorMap[2278689027]='Invalid object path for SEDO'
    $errorMap[2278689026]='SEDO request ID not found'
    $errorMap[2278689025]='SEDO needs lock ID or Rel path'
    $errorMap[2278688778]='Certificate not found'
    $errorMap[2278688777]='Invalid data in the certificate'
    $errorMap[2278688776]='Failed to find certificate'
    $errorMap[2278688775]='Failed to decrypt the certificate'
    $errorMap[2278688774]='Failed to delete certificate store'
    $errorMap[2278688773]='Failed to write in the certificate store'
    $errorMap[2278688772]='Failed to open the certificate store'
    $errorMap[2278688771]='Error reading peers encoded certificate'
    $errorMap[2278688770]='Error reading certificate'
    $errorMap[2278688769]='Service Host Name property is either missing or invalid'
    $errorMap[2278688520]='The specified item to update is not found in Site Control File'
    $errorMap[2278688519]='Invalid FQDN found in Site Control File'
    $errorMap[2278688518]='Legacy type item in Site Control File'
    $errorMap[2278688517]='Site not found in Site Control File'
    $errorMap[2278688516]='Bad data in Site Control File'
    $errorMap[2278688515]='Item type not known in Site Control File'
    $errorMap[2278688514]='Item not found in Site Control File'
    $errorMap[2278688513]='Unknown property in Site Control File'
    $errorMap[2278688290]='SRS data source has been modified or deleted'
    $errorMap[2278688289]='SRS root folder is not present'
    $errorMap[2278688288]='SRS is not installed or not properly configured'
    $errorMap[2278688277]='SRS web service is not running'
    $errorMap[2278688018]='The machine is not assigned to this site'
    $errorMap[2278688017]='The machine is not an SMS client'
    $errorMap[2278688016]='Machine not found foreign key constraint'
    $errorMap[2278687767]='Auto Deployment Rule download failed'
    $errorMap[2278687766]='No rule filters specified for the Auto Deployment Rule'
    $errorMap[2278687765]='Auto Deployment Rule results exceeded the maximum number of updates'
    $errorMap[2278687764]='Cannot Configure WU/MU as an upstream server on Peer Primary'
    $errorMap[2278687763]='Active SUP not selected'
    $errorMap[2278687759]='WSUS Server component failure'
    $errorMap[2278687758]='WSUS Server Database connection failure'
    $errorMap[2278687757]='Failed to set Parent WSUS Configuration on the child sites'
    $errorMap[2278687756]='WSUS server not ready'
    $errorMap[2278687499]='Device Setting Item not found Foreign Key Constraint'
    $errorMap[2278687242]='SDM Type not found Foreign Key Constraint'
    $errorMap[2278687241]='Related SDM Package not found Foreign Key Constraint'
    $errorMap[2278687240]='SDM Package was not found Foreign Key Constraint'
    $errorMap[2278687239]='SDM Type not found Foreign Key Constraint'
    $errorMap[2278687238]='EULA is not found Foreign Key Constraint'
    $errorMap[2278687237]='Update Source was not found Foreign Key Constraint'
    $errorMap[2278687236]='CI Type not found Foreign Key Constraint'
    $errorMap[2278687235]='The category was not found Foreign Key Constraint'
    $errorMap[2278687234]='Configuration Item not found Foreign Key Constraint'
    $errorMap[2278687233]='Operation on Old Configuration Item when a newer instance exists in the Database'
    $errorMap[2278686977]='Collection not found foreign key constraint'
    $errorMap[2278686768]='Error while creating inbox'
    $errorMap[2278686752]='Thread is signaled to be stopped'
    $errorMap[2278686739]='Registry write error'
    $errorMap[2278686738]='Registry read error'
    $errorMap[2278686737]='Registry connection error'
    $errorMap[2278686728]='SQL send batch error'
    $errorMap[2278686727]='SQL queue row error'
    $errorMap[2278686726]='SQL table binding error'
    $errorMap[2278686725]='SQL deadlock error'
    $errorMap[2278686724]='SQL error while registering type'
    $errorMap[2278686723]='SQL Error'
    $errorMap[2278686722]='SQL connection error'
    $errorMap[2278686721]='Invalid data'
    $errorMap[2278686189]='Unsupported setting discovery source'
    $errorMap[2278686188]='Referenced setting not found in CI'
    $errorMap[2278686187]='Data type conversion failed'
    $errorMap[2278686186]='Invalid parameter to WMI-derived setting'
    $errorMap[2278686185]='Not applicable for this device'
    $errorMap[2278686184]='Remediation failed'

    # Software distribution / package / install errors.
    $errorMap[2278563844]='The software distribution policy was not found'
    $errorMap[2278563842]='The software distribution policy for this program was not found'
    $errorMap[2278560402]='The virtual application is in use'
    $errorMap[2278560401]='The virtual environment is not applicable'
    $errorMap[2278560400]='An error occurred when querying the App-V WMI provider'
    $errorMap[2278560399]='The App-V time command returned failure'
    $errorMap[2278560398]='Could not uninstall the App-V deployment type because of conflict.'
    $errorMap[2278560396]='Could not find a streaming distribution point for the App-V package'
    $errorMap[2278560395]='The App-V application is not installed'
    $errorMap[2278560394]='The App-V client has reported a launch error'
    $errorMap[2278560390]='The App-V package has already installed a higher version by another deployment type.'
    $errorMap[2278560389]='A dependent App-V package is not installed'
    $errorMap[2278560385]='A supported App-V client is not installed'
    $errorMap[2278560384]='The virtual application is currently in use'
    $errorMap[2278560337]='The application deployment type handler could not be initialized.'
    $errorMap[2278560336]='The computer restart cannot be initiated because a software installation job is in progress'
    $errorMap[2278560272]='Failed to get content locations'
    $errorMap[2278560260]='No distribution points were found for the requested content'
    $errorMap[2278560259]='The client cache is currently in use by a running program or by a download in progress'
    $errorMap[2278560258]='The content download cannot be performed because the total size of the client cache is smaller than the size of the requested content'
    $errorMap[2278560257]='The content download cannot be performed because there is not enough available space in the cache or the disk is full'
    $errorMap[2278560256]='No content request was found with the given handle'
    $errorMap[2278560010]='A fatal error occurred while preparing to execute the program. Not retried.'
    $errorMap[2278560009]='Failed to verify that the given file is a valid installation package'
    $errorMap[2278560008]='Failed to access all the provided program locations. Not retried.'
    $errorMap[2278560007]='Failed to access all the provided program locations. May retry.'
    $errorMap[2278560006]='Failed to verify the executable file is valid or to construct the associated command line'
    $errorMap[2278560005]='Error getting process information for the launched program; execution not monitored'
    $errorMap[2278560004]='The command line for this program is invalid'
    $errorMap[2278560003]='A nonfatal error occurred while preparing to execute the program; will retry.'
    $errorMap[2278560002]='An error occurred while creating the execution context'
    $errorMap[2278560001]='A fatal error has been encountered while attempting to run the program; not retried.'
    $errorMap[2278560000]='A non-fatal error has been encountered while attempting to run the program; will retry.'
    $errorMap[2278559768]='The program cannot run at this time because the client is on the internet'
    $errorMap[2278559767]='The content hash string or hash version is empty or incorrect'
    $errorMap[2278559765]='Failed to notify the caller that software distribution is paused'
    $errorMap[2278559764]='The program cannot run because it is targeted to a user that requires user input'
    $errorMap[2278559763]='This program cannot run because it depends on another program that has not run successfully before'
    $errorMap[2278559762]='There is no program currently running'
    $errorMap[2278559761]='The execution request was not found'
    $errorMap[2278559760]='A system restart is in progress, or there is a pending execution that requires a computer restart'
    $errorMap[2278559753]='Failed to get data from WMI'
    $errorMap[2278559752]='Failed to indicate the client cache is currently in use'
    $errorMap[2278559750]='The requested program is not currently pending'
    $errorMap[2278559749]='The policy for this program does not exist or is invalid'
    $errorMap[2278559748]='The program is disabled'
    $errorMap[2278559746]='Another execution for this program is already pending'
    $errorMap[2278559745]='Another software execution is in progress, or a restart is pending'

    # Content / updates.
    $errorMap[2278557708]='No WDS session is available'
    $errorMap[2278557707]='MCS Encountered WDS error'
    $errorMap[2278557706]='Invalid MCS configuration'
    $errorMap[2278557705]='The package is not multicast enabled'
    $errorMap[2278557704]='The package is not multicast shared'
    $errorMap[2278557703]='Invalid path specified for Package'
    $errorMap[2278557702]='MCS Server is Busy with many clients'
    $errorMap[2278557701]='MCS Encryption is empty'
    $errorMap[2278557700]='Error performing MCS health check'
    $errorMap[2278557699]='Error opening MCS session'
    $errorMap[2278557698]='MCS protocol version mismatch'
    $errorMap[2278557697]='General MCS Failure'
    $errorMap[2278557696]='The content transfer manager job is in an unexpected state'
    $errorMap[2278557461]='No updates specified in the requested job'
    $errorMap[2278557460]='User-based install not allowed as system restart is pending'
    $errorMap[2278557459]='Software updates detection results have not been received yet'
    $errorMap[2278557458]='A system restart is required to complete the installation'
    $errorMap[2278557457]='Software updates deployment not active yet'
    $errorMap[2278557456]='Failed to compare process creation time'
    $errorMap[2278557455]='Invalid updates installer path'
    $errorMap[2278557454]='The empty command line specified'
    $errorMap[2278557453]='The software update failed when attempted'
    $errorMap[2278557452]='Software update execution timeout'
    $errorMap[2278557451]='Failed to create a process'
    $errorMap[2278557450]='Invalid command line'
    $errorMap[2278557449]='Failed to resume the monitoring of the process'
    $errorMap[2278557448]='Software Updates Install not required'
    $errorMap[2278557447]='Job Id mismatch'
    $errorMap[2278557446]='No active job exists'
    $errorMap[2278557445]='Pause state required'
    $errorMap[2278557444]='A hard reboot is pending'
    $errorMap[2278557443]='Another software updates install job is in progress'
    $errorMap[2278557442]='Assignment policy not found'
    $errorMap[2278557441]='Software updates download not allowed at this time'
    $errorMap[2278557440]='Software updates installation not allowed at this time'
    $errorMap[2278557337]='The scan is already in progress'
    $errorMap[2278557336]='Software update being attempted is not actionable'
    $errorMap[2278557335]='The software update is already installed but just requires a reboot to complete the installation'
    $errorMap[2278557334]='The software update is already installed'
    $errorMap[2278557333]='Incomplete scan results'
    $errorMap[2278557332]='WSUS source already exists'
    $errorMap[2278557331]='Windows Updates Agent version too low'
    $errorMap[2278557330]='Group policy conflict'
    $errorMap[2278557329]='Software update source not found'
    $errorMap[2278557328]='The software update is not applicable'
    $errorMap[2278557297]='Waiting for a third-party orchestration engine to initiate the installation'
    $errorMap[2278557290]='None of the child software updates of a bundle are applicable'
    $errorMap[2278557289]='Not able to get software updates content locations at this time'
    $errorMap[2278557288]='Software update still detected as actionable after apply'
    $errorMap[2278557287]='No current or future service window exists to install software updates'
    $errorMap[2278557286]='Software updates cannot be installed outside the service window'
    $errorMap[2278557285]='No updates to process in the job'
    $errorMap[2278557284]='Updates handler job was canceled'
    $errorMap[2278557283]='Failed to report installation status of software updates'
    $errorMap[2278557282]='Failed to trigger the installation of software updates'
    $errorMap[2278557281]='Error while detecting updates status after installation success'
    $errorMap[2278557280]='Unable to monitor a software updates execution'
    $errorMap[2278557273]='An error occurred reading policy for software update'
    $errorMap[2278557272]='Software updates processing was canceled'
    $errorMap[2278557271]='Error while detecting software updates status after scan success'
    $errorMap[2278557270]='Updates handler was unable to continue due to an internal error'
    $errorMap[2278557269]='Failed to install one or more software updates'
    $errorMap[2278557268]='Software update install failure occurred'
    $errorMap[2278557267]='Software update download failure occurred'
    $errorMap[2278557266]='Software update policy was not found'
    $errorMap[2278557265]='Post-install scan failed'
    $errorMap[2278557264]='Pre-install scan failed'
    $errorMap[2278557236]='Legacy scanner not supported'
    $errorMap[2278557235]='The offline scan is pending'
    $errorMap[2278557234]='The online scan is pending'
    $errorMap[2278557233]='Scan retry is pending'
    $errorMap[2278557232]='Maximum retries exhausted'
    $errorMap[2278557225]='Rescan of the updates is pending'
    $errorMap[2278557224]='Invalid content location'
    $errorMap[2278557223]='Process instance not found'
    $errorMap[2278557222]='Invalid process instance information'
    $errorMap[2278557192]='Invalid instance type'
    $errorMap[2278557191]='Content not found'
    $errorMap[2278557190]='Offline scan tool history not found'
    $errorMap[2278557189]='The scan tool has been removed'
    $errorMap[2278557188]='The ScanTool not found in the job queue'
    $errorMap[2278557187]='The ScanTool Policy has been removed'
    $errorMap[2278557186]='Content location request timeout occurred'
    $errorMap[2278557185]='Scanning for updates timed out'
    $errorMap[2278557184]='Scan Tool Policy not found'

    # CI / detection / policy.
    $errorMap[2278556738]='An enforcement action was attempted for a simulated deployment'
    $errorMap[2278556737]='The deployment metadata is not available on the client'
    $errorMap[2278556736]='Expected policy documents are incomplete or missing'
    $errorMap[2278556704]='The detection rules refer to an unsupported WMI namespace'
    $errorMap[2278556675]='The detection rules contain an unsupported datatype'
    $errorMap[2278556674]='The detection rules contain an invalid operator'
    $errorMap[2278556673]='An incorrect XML expression was found when evaluating the detection rules'
    $errorMap[2278556672]='An unexpected error occurred when evaluating the detection rules'
    $errorMap[2278556464]='This application deployment type does not support being enforced with a required deployment'
    $errorMap[2278556458]='The uninstall command line is invalid'
    $errorMap[2278556457]='Application requirement evaluation or detection failed'
    $errorMap[2278556456]='Configuration item digest not found'
    $errorMap[2278556455]='The script is not signed'
    $errorMap[2278556454]='The application deployment metadata was not found in WMI'
    $errorMap[2278556453]='The application was still detected after uninstalling was completed'
    $errorMap[2278556452]='The application was not detected after the installation was completed'
    $errorMap[2278556451]='No user is logged on'
    $errorMap[2278556450]='Rule conflict'
    $errorMap[2278556449]='The script execution has timed out'
    $errorMap[2278556448]='The script host has not been installed yet'
    $errorMap[2278556447]='Script for discovery returned invalid data'
    $errorMap[2278556446]='Unsupported configuration - Install for User on a device'
    $errorMap[2278556445]='Unsupported configuration - user targeted but configured to install when no user is logged in'
    $errorMap[2278556438]='CI Agent job was canceled'
    $errorMap[2278556437]='The CI version info data is not available'
    $errorMap[2278556436]='CI Version Info timed out'
    $errorMap[2278556313]='The client does not recognize this type of signature'
    $errorMap[2278556312]='The clients database record could not be validated'
    $errorMap[2278556311]='Invalid key'
    $errorMap[2278556310]='The client failed to process one or more CI documents'
    $errorMap[2278556309]='Registration certificate is either missing or invalid'
    $errorMap[2278556308]='Unable to verify Policy'
    $errorMap[2278556307]='Client unable to Refresh Site server signing certificate'
    $errorMap[2278556306]='Client unable to compute message signature for InBand Auth'
    $errorMap[2278556305]='No task sequence policies assigned'
    $errorMap[2278556304]='The job contains no items'
    $errorMap[2278556297]='Failed to decompress CI documents'
    $errorMap[2278556296]='Failed to decompress configuration item'
    $errorMap[2278556295]='The signing certificate is missing'
    $errorMap[2278556294]='Invalid SMS authority'
    $errorMap[2278556293]='Search criteria verb is either missing or invalid'
    $errorMap[2278556292]='Missing subject name'
    $errorMap[2278556291]='Missing private key'
    $errorMap[2278556290]='More than one certificate was found'
    $errorMap[2278556289]='No certificate matching criteria specified'
    $errorMap[2278556288]='Empty certificate store'
    $errorMap[2278556287]='SHA could not bind as NAP Agent might not be running'
    $errorMap[2278556286]='Bad HTTP status code'
    $errorMap[2278556285]='CI documents download failed due to hash mismatch'
    $errorMap[2278556284]='CI documents download timed out'
    $errorMap[2278556283]='General CI documents download failure'
    $errorMap[2278556282]='Configuration item download failed due to hash mismatch'
    $errorMap[2278556281]='Configuration item download timed out'
    $errorMap[2278556280]='General configuration item download failure'
    $errorMap[2278556279]='Insufficient resources to complete the operation'
    $errorMap[2278556278]='A system restart is required'
    $errorMap[2278556277]='Failed to acquire the lock'
    $errorMap[2278556276]='No callback completion interface specified'
    $errorMap[2278556275]='The component has already been requested to pause'
    $errorMap[2278556274]='Component is disabled'
    $errorMap[2278556273]='Component is paused'
    $errorMap[2278556272]='The component is not paused'
    $errorMap[2278556271]='Pause cookie did not match'
    $errorMap[2278556270]='Pause duration too big'
    $errorMap[2278556269]='Pause duration too small'
    $errorMap[2278556268]='Status not found'
    $errorMap[2278556267]='Agent type not found'
    $errorMap[2278556266]='Key type not found'
    $errorMap[2278556265]='Required management point not found'
    $errorMap[2278556264]='Compilation failed'
    $errorMap[2278556263]='Download failed'
    $errorMap[2278556262]='Inconsistent data'
    $errorMap[2278556261]='Invalid store state'
    $errorMap[2278556260]='Invalid operation'
    $errorMap[2278556259]='Invalid message received from DTS'
    $errorMap[2278556258]='The type of DTS message received is unknown'
    $errorMap[2278556257]='Failed to persist configuration item definition'
    $errorMap[2278556256]='Job state is not valid for the action being requested'
    $errorMap[2278556255]='Client disconnected'
    $errorMap[2278556254]='Message not sufficiently trusted to forward to an endpoint'
    $errorMap[2278556253]='Invalid XML document (schema validation failed)'
    $errorMap[2278556236]='Encountered invalid XML schema document'
    $errorMap[2278556235]='Name already exists'
    $errorMap[2278556234]='The job is already connected'
    $errorMap[2278556233]='Property is not valid for the given configuration item type'
    $errorMap[2278556232]='There was an error in network communication'
    $errorMap[2278556231]='A component required to perform the operation was missing or not registered'
    $errorMap[2278556230]='There was an error evaluating the health of the client'
    $errorMap[2278556229]='The object/subsystem has already been initialized'
    $errorMap[2278556228]='The object or subsystem has not been initialized'
    $errorMap[2278556227]='Public key mismatch'
    $errorMap[2278556226]='Stored procedure failed'
    $errorMap[2278556225]='Failed to connect to database'
    $errorMap[2278556224]='Insufficient disk space'
    $errorMap[2278556217]='Client id not found'
    $errorMap[2278556216]='Public key not found'
    $errorMap[2278556215]='Reply mode incompatible'
    $errorMap[2278556214]='Low memory'
    $errorMap[2278556213]='Syntax error occurred while parsing'
    $errorMap[2278556212]='An internal endpoint cannot receive a remote message'
    $errorMap[2278556211]='Message not trusted'
    $errorMap[2278556210]='Message not signed'
    $errorMap[2278556209]='Transient error'
    $errorMap[2278556208]='Error logging on as given credentials'
    $errorMap[2278556201]='Failed to get credentials'
    $errorMap[2278556200]='Invalid endpoint'
    $errorMap[2278556199]='Functionality disabled'
    $errorMap[2278556198]='Invalid protocol'
    $errorMap[2278556197]='Invalid address type'
    $errorMap[2278556196]='Invalid message'
    $errorMap[2278556195]='Version mismatch'
    $errorMap[2278556194]='Operation canceled'
    $errorMap[2278556193]='Invalid user'
    $errorMap[2278556192]='Invalid type'
    $errorMap[2278556185]='Global service not set'
    $errorMap[2278556184]='Invalid service settings'
    $errorMap[2278556183]='Data is corrupt'
    $errorMap[2278556182]='Invalid service parameter'
    $errorMap[2278556181]='Item not found'
    $errorMap[2278556180]='Invalid name length'
    $errorMap[2278556179]='Timeout occurred'
    $errorMap[2278556178]='Context is closed'
    $errorMap[2278556177]='Invalid Address'
    $errorMap[2278556176]='Invalid Translator'
    $errorMap[2278556169]='Data type mismatch'
    $errorMap[2278556168]='Invalid command'
    $errorMap[2278556167]='Parsing error'
    $errorMap[2278556166]='Invalid file'
    $errorMap[2278556165]='Invalid path'
    $errorMap[2278556164]='Data too large'
    $errorMap[2278556163]='No data supplied'
    $errorMap[2278556162]='Service is shutting down'
    $errorMap[2278556161]='Incorrect name format'
    $errorMap[2278556160]='Name not found'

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
        $rawError       = $r.SMS_AppDeploymentErrorAssetDetails.ErrorCode
        $rawEnforcement = $r.SMS_AppDeploymentErrorAssetDetails.EnforcementState

        $errorText = if ($null -ne $rawError -and $errorMap.ContainsKey([int64]$rawError)) {
            $errorMap[[int64]$rawError]
        } else {
            'UNKNOWN ERROR! PLEASE CHECK ENFORCEMENT STATE.'
        }

        $enforcementText = if ($null -ne $rawEnforcement -and $enforcementMap.ContainsKey([int]$rawEnforcement)) {
            $enforcementMap[[int]$rawEnforcement]
        } else {
            'UNKNOWN_STATE'
        }

        [pscustomobject][ordered]@{
            AppName          = $r.SMS_AppDeploymentErrorAssetDetails.AppName
            Error            = $errorText
            EnforcementState = $enforcementText
            CollectionID     = $r.SMS_AppDeploymentErrorAssetDetails.CollectionID
            CollectionName   = $r.SMS_AppDeploymentErrorAssetDetails.CollectionName
            HostName         = $r.SMS_AppDeploymentErrorAssetDetails.MachineName
            UserName         = $r.SMS_CM_RES_COLL_SMS00001.UserName
        }
    }
}
