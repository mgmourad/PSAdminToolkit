function New-PSATPSADT {
<#
.SYNOPSIS
    Stamps a PowerShell App Deployment Toolkit (PSADT) template into a new
    SCCM package payload folder and stages existing payload files into the
    template's 'Files\' subdirectory.

.DESCRIPTION
    Automates the repetitive setup steps that precede authoring a PSADT-based
    SCCM application:

      1. Copies the PSADT template folder from -TemplateSource into
         -PackagePath.
      2. Moves every pre-existing file already sitting in -PackagePath into
         the template's 'Files\' subfolder, so they become the payload that
         Invoke-AppDeployToolkit.ps1 will install.
      3. Opens Invoke-AppDeployToolkit.ps1 (and syntax.txt if present) in
         Notepad for editing.

    The original version prompted for each path via Read-Host. That was fine
    for interactive use but ugly in automation; here both paths are proper
    parameters, with the Read-Host flow replaced by explicit -Confirm behavior.

.PARAMETER TemplateSource
    UNC or local path to the PSADT template folder to copy in. Typically a
    share like '\\<server>\SCCMStore\Application\PSADT_SIGNED'.

.PARAMETER PackagePath
    UNC or local path to the empty (or existing-payload) package folder that
    will become the SCCM content source.

.PARAMETER SkipOpenEditor
    Suppresses the Notepad launch step. Useful in CI.

.EXAMPLE
    PS> New-PSATPSADT -TemplateSource '\\fs01\Templates\PSADT_SIGNED' `
                      -PackagePath    '\\fs01\SCCMStore\Apps\Acme_Reader_2026'

    Stamps the template, folds any existing files into .\Files\, and opens
    the toolkit script for editing.

.NOTES
    Engine   : Windows PowerShell 5.1 (Desktop)
    External : Expects a PSADT template at -TemplateSource and write access
               to -PackagePath. No SCCM cmdlets are invoked.
#>
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string] $TemplateSource,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string] $PackagePath,

        [switch] $SkipOpenEditor
    )

    # Normalize to a FileSystem:: provider path so UNC roots behave.
    $fsTemplate = "FileSystem::$TemplateSource"
    $fsPackage  = "FileSystem::$PackagePath"

    if (-not (Test-Path -Path $fsTemplate)) {
        Write-Error "Template source not found: '$TemplateSource'."
        return
    }
    if (-not (Test-Path -Path $fsPackage)) {
        Write-Error "Package path not found: '$PackagePath'. Create it first."
        return
    }
    Write-Verbose "Template source : $TemplateSource"
    Write-Verbose "Package path    : $PackagePath"

    $templateLeaf   = Split-Path -Path $TemplateSource -Leaf
    $stampedPath    = Join-Path -Path $PackagePath -ChildPath $templateLeaf
    $filesSubfolder = Join-Path -Path $stampedPath  -ChildPath 'Files'

    if ($PSCmdlet.ShouldProcess($PackagePath, "Copy PSADT template from $TemplateSource")) {
        Copy-Item -Path $fsTemplate -Destination $fsPackage -Recurse -Force -ErrorAction Stop
        Write-Verbose "Copied template into '$stampedPath'."
    }

    # Move every pre-existing file at the package root into <template>\Files\
    # so it becomes the PSADT payload. Exclude the freshly copied template
    # folder itself.
    $payload = @(
        Get-ChildItem -Path $fsPackage -File -ErrorAction SilentlyContinue |
            Where-Object { $_.FullName -notlike "$stampedPath*" }
    )
    if ($payload.Count -gt 0) {
        if (-not (Test-Path -Path "FileSystem::$filesSubfolder")) {
            New-Item -ItemType Directory -Path "FileSystem::$filesSubfolder" -Force | Out-Null
        }
        foreach ($item in $payload) {
            if ($PSCmdlet.ShouldProcess($item.FullName, "Move into $filesSubfolder")) {
                Move-Item -Path $item.FullName -Destination "FileSystem::$filesSubfolder" -Force
            }
        }
        Write-Verbose ("Moved {0} payload file(s) into '{1}'." -f $payload.Count, $filesSubfolder)
    }

    $entryScript = Join-Path -Path $stampedPath -ChildPath 'Invoke-AppDeployToolkit.ps1'
    if (-not (Test-Path -Path "FileSystem::$entryScript")) {
        Write-Warning "Expected entry script not found: '$entryScript'. Template may be incomplete."
        return
    }

    Write-Host "PSADT template created at: $stampedPath" -ForegroundColor Green

    if (-not $SkipOpenEditor) {
        Write-Verbose "Opening '$entryScript' in Notepad."
        Start-Process -FilePath 'notepad.exe' -ArgumentList $entryScript
        $syntaxTxt = Join-Path -Path $PackagePath -ChildPath 'syntax.txt'
        if (Test-Path -Path "FileSystem::$syntaxTxt") {
            Start-Process -FilePath 'notepad.exe' -ArgumentList $syntaxTxt
        }
    }
}
