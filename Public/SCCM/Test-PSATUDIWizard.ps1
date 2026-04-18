function Test-PSATUDIWizard {
<#
.SYNOPSIS
    Launches the MDT User-Driven Installation (UDI) Wizard in preview mode
    against a UDI XML configuration file.

.DESCRIPTION
    Invokes OSDSetupWizard.exe with the /preview and /xml switches so the
    wizard renders without starting an actual deployment. Useful for task
    sequence authors iterating on UDI panes without having to boot a test
    machine.

    The path to OSDSetupWizard.exe is configurable via -UDIPath; the default
    matches a standard MDT 8456 / 8458 install on 64-bit Windows.

.PARAMETER XMLPath
    Absolute path to the UDI Wizard XML configuration file.

.PARAMETER UDIPath
    Absolute path to OSDSetupWizard.exe. Defaults to the standard MDT install
    location under %ProgramFiles%.

.EXAMPLE
    PS> Test-PSATUDIWizard -XMLPath 'C:\MDT\Scripts\UDIWizard_Config.xml'

    Opens the wizard preview against the standard MDT install.

.EXAMPLE
    PS> Test-PSATUDIWizard -XMLPath 'D:\DeploymentShare\Control\UDIWizard.xml' `
                           -UDIPath 'D:\MDT\Tools\x64\OSDSetupWizard.exe'

    Uses a non-default MDT location.

.NOTES
    Engine   : Windows PowerShell 5.1 (Desktop)
    External : Requires Microsoft Deployment Toolkit (MDT) installed locally.
#>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string] $XMLPath,

        [ValidateNotNullOrEmpty()]
        [string] $UDIPath = 'C:\Program Files\Microsoft Deployment Toolkit\Templates\Distribution\Tools\x64\OSDSetupWizard.exe'
    )

    if (-not (Test-Path -Path $UDIPath -PathType Leaf)) {
        Write-Error "UDI Wizard executable not found: '$UDIPath'. Is MDT installed?"
        return
    }
    if (-not (Test-Path -Path $XMLPath -PathType Leaf)) {
        Write-Error "UDI Wizard XML not found: '$XMLPath'."
        return
    }

    Write-Verbose "Launching '$UDIPath' /preview /xml:$XMLPath"
    & $UDIPath /preview /xml:$XMLPath
}
