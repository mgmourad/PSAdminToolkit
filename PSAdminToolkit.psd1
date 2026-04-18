#
# Module manifest for module 'PSAdminToolkit'
#
# Generic, portable PowerShell 5.1 toolkit for Endpoint Management automation:
# SCCM / ConfigMgr, Microsoft Defender for Endpoint, network diagnostics, and
# general Windows system inspection.
#

@{

    # Script module or binary module file associated with this manifest.
    RootModule        = 'PSAdminToolkit.psm1'

    # Version number of this module.
    ModuleVersion     = '0.1.0'

    # Supported PSEditions (Desktop = Windows PowerShell 5.x)
    CompatiblePSEditions = @('Desktop')

    # ID used to uniquely identify this module
    GUID              = 'fe010d71-9259-46f6-8551-e307d476ca67'

    # Author of this module
    Author            = 'Mohammed Mourad'

    # Company or vendor of this module
    CompanyName       = 'Community'

    # Copyright statement for this module
    Copyright         = '(c) 2026 Mohammed Mourad. Released under the MIT License.'

    # Description of the functionality provided by this module
    Description       = 'Portable Windows PowerShell 5.1 toolkit for endpoint management automation: SCCM / ConfigMgr, Microsoft Defender for Endpoint, network diagnostics, and general Windows system inspection. WMI-only; no CIM, no PS7 syntax.'

    # Minimum version of the Windows PowerShell engine required by this module
    PowerShellVersion = '5.1'

    # Functions to export from this module.
    # Kept in sync with the files under Public\ by Update-PSAdminToolkitExports.ps1.
    # Private helpers under Private\ (and nested helpers inside public wizard
    # files) are deliberately NOT exported.
    FunctionsToExport = @(
        'Add-PSATAADDeviceCollection',
        'Add-PSATDeviceToCollection',
        'Get-PSATAppDeploymentErrorInfo',
        'Get-PSATAppDeploymentInfo',
        'Get-PSATApplicationInfo',
        'Get-PSATBIOSConfig',
        'Get-PSATBIOSInfo',
        'Get-PSATBIOSVersion',
        'Get-PSATBitLockerRecoveryKey',
        'Get-PSATCollectionMembership',
        'Get-PSATDevice',
        'Get-PSATDeviceCollectionMembers',
        'Get-PSATDeviceSpecs',
        'Get-PSATDiskSpace',
        'Get-PSATEncryptionStatus',
        'Get-PSATIPAddress',
        'Get-PSATInstalledSoftware',
        'Get-PSATLastBootTime',
        'Get-PSATMDEDevice',
        'Get-PSATMonitorInfo',
        'Get-PSATOSDFailureInfo',
        'Get-PSATOSDFailures',
        'Get-PSATOSDStarted',
        'Get-PSATOSDStatus',
        'Get-PSATPatchInstallStatus',
        'Get-PSATPatchReport',
        'Get-PSATPatchStatus',
        'Get-PSATPatchTSFailures',
        'Get-PSATPatchTSNotStarted',
        'Get-PSATPatchesBySUG',
        'Get-PSATPingStatus',
        'Get-PSATRegQuery',
        'Get-PSATSNOWAssetInfo',
        'Get-PSATTSInfo',
        'Get-PSATUserInfo',
        'Get-PSATWin11ReadinessInfo',
        'Initialize-PSAdminToolkit',
        'New-PSATApplication',
        'New-PSATPSADT',
        'New-PSATSoftwareDeployment',
        'New-PSATSoftwareTest',
        'Remove-PSATOldSUGs',
        'Test-PSATReadiness',
        'Test-PSATUDIWizard'
    )

    # Cmdlets to export from this module.
    CmdletsToExport   = @()

    # Variables to export from this module
    VariablesToExport = @()

    # Aliases to export from this module.
    AliasesToExport   = @()

    # Private data to pass to the module specified in RootModule/ModuleToProcess.
    PrivateData       = @{

        PSData = @{

            # Tags applied to this module. These help with module discovery in online galleries.
            Tags         = @('SCCM', 'ConfigMgr', 'MDE', 'Defender', 'Endpoint', 'Automation', 'WMI', 'PowerShell5')

            # A URL to the license for this module.
            LicenseUri   = 'https://opensource.org/licenses/MIT'

            # A URL to the main website for this project.
            ProjectUri   = 'https://github.com/mgmourad/PSAdminToolkit'

            # ReleaseNotes of this module
            ReleaseNotes = 'v0.1.0 - First port pass complete. 43 public functions across SCCM / MDE / Network / System. WMI-only. Windows PowerShell 5.1 (Desktop) target.'

        } # End of PSData hashtable

    } # End of PrivateData hashtable

}
