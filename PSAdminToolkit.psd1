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
    # This list is AUTO-MAINTAINED by Update-PSAdminToolkitExports.ps1 — do not
    # edit by hand. Placeholder entries are intentionally left empty until the
    # first port pass completes.
    FunctionsToExport = @(
        'Initialize-PSAdminToolkit'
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
            ReleaseNotes = 'Initial scaffold release. No public functions ported yet beyond Initialize-PSAdminToolkit.'

        } # End of PSData hashtable

    } # End of PrivateData hashtable

}
