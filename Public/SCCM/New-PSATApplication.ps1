function New-PSATApplication {
<#
.SYNOPSIS
    Interactive wizard that creates a new MECM/SCCM Application with a Script
    Installer deployment type, optional console folder placement, and optional
    content distribution.

.DESCRIPTION
    New-PSATApplication is an interactive app-creation wizard for Microsoft
    Endpoint Configuration Manager (MECM/SCCM). It prompts for the minimum
    information required to stand up a standard Application + Deployment Type,
    generates an install/uninstall command strategy, and builds a detection
    method.

    High-level flow:
        Stage 0   Ensures the ConfigurationManager module is available and
                  connects to the CMSite PSDrive.
        Stage 1   Prompts for basic metadata (Name, Publisher, Version, Language).
        Stage 1.5 Prompts for architecture (x86 vs x64). This impacts registry
                  paths and detection logic.
        Stage 2   Prompts for the content root (source files + optional
                  syntax.txt / uninstall.txt).
        Stage 2.1 Builds install/uninstall commands via one of:
                    1) PSADT default commands
                    2) Read install command from syntax.txt
                    3) Custom manual entry
                  Uninstall can be sourced from uninstall.txt, registry lookup
                  via Get-PSATRegQuery, or manual entry.
        Stage 3   Creates detection clause(s):
                    1) MSI ProductCode
                    2) Registry (DisplayName / DisplayVersion), architecture aware
                    3) File existence + optional version
        Stage 4   Creates the Application.
        Stage 5   Adds a Script Installer deployment type (InstallForSystem,
                  Hidden UI, WhetherOrNotUserLoggedOn).
        Stage 5.5 Optional flat folder under 'Applications' + Move-CMObject.
        Stage 6   Optional content distribution to one or more DPs.

    This function is intended for interactive operator use (Endpoint
    Engineering / packaging workflow) and is not designed for unattended
    automation without further parameterization.

.PARAMETER WhatIf
    Standard WhatIf support: the core create operations (Application,
    Deployment Type) are gated by ShouldProcess. Prompt-driven stages
    (folder/DP) are not gated because they are operator-chosen.

.PARAMETER Confirm
    Standard Confirm support for the gated operations.

.EXAMPLE
    PS> New-PSATApplication

    Launches the interactive wizard end-to-end.

.EXAMPLE
    PS> New-PSATApplication -Verbose

    Runs with verbose logging for module import, site-drive discovery,
    and internal decisions.

.EXAMPLE
    PS> New-PSATApplication -WhatIf

    Shows ShouldProcess messages for the Application and Deployment Type
    creation steps.

.INPUTS
    None. Inputs are gathered interactively.

.OUTPUTS
    None. Side effects: creates an Application, a Deployment Type, optionally
    a console folder, and optionally triggers content distribution.

.NOTES
    Engine       : Windows PowerShell 5.1 (Desktop)
    Prereqs      : MECM admin console installed (or ConfigurationManager.psd1
                   discoverable). $env:SMS_ADMIN_UI_PATH must be set if the
                   module is not already on PSModulePath.
    Dependencies : Get-CMDistributionPoint, New-CMApplication,
                   Add-CMScriptDeploymentType, Start-CMContentDistribution,
                   Get-CMFolder, New-CMFolder, Move-CMObject,
                   New-CMDetectionClauseWindowsInstaller,
                   New-CMDetectionClauseRegistryKey,
                   New-CMDetectionClauseRegistryKeyValue,
                   New-CMDetectionClauseFile, Get-PSATRegQuery.
    State        : Requires Initialize-PSAdminToolkit.
#>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param()

    if (-not $script:PSAdminToolkitInitialized) {
        throw 'PSAdminToolkit is not initialized. Run Initialize-PSAdminToolkit before calling this function.'
    }

    # -----------------------------------------------------------------------
    # Nested helpers (kept local so this wizard file is self-contained)
    # -----------------------------------------------------------------------

    function Get-PSATSyntaxCommand {
        [CmdletBinding()]
        param(
            [Parameter(Mandatory)]
            [string] $Path
        )

        if (-not (Test-Path -LiteralPath $Path)) {
            throw "syntax file not found: $Path"
        }

        $raw = Get-Content -LiteralPath $Path -Raw
        $cmd = ($raw -replace "`r", '').Trim()
        if (-not $cmd) {
            throw "syntax file is empty: $Path"
        }
        return $cmd
    }

    function Get-PSATUninstallBaseKey {
        param(
            [Parameter(Mandatory)]
            [ValidateSet('x86', 'x64')]
            [string] $Architecture
        )

        if ($Architecture -eq 'x86') {
            return 'SOFTWARE\Wow6432Node\Microsoft\Windows\CurrentVersion\Uninstall'
        }
        return 'SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall'
    }

    function Get-PSATRegistryClauseSplat {
        param(
            [Parameter(Mandatory)][string] $Hive,
            [Parameter(Mandatory)][string] $KeyName,
            [Parameter(Mandatory)][ValidateSet('x86', 'x64')][string] $Architecture
        )

        $s = @{
            Hive    = $Hive
            KeyName = $KeyName
        }
        # CM cmdlets expose this as a switch (-Is64Bit). Only add for x64.
        if ($Architecture -eq 'x64') {
            $s.Is64Bit = $true
        }
        return $s
    }

    function Get-PSATDPNameFromNetworkPath {
        param(
            [Parameter(Mandatory = $true)]
            [string] $NetworkOSPath
        )

        $n = $NetworkOSPath.Trim()
        $n = $n.TrimStart('\')
        $n = $n.TrimEnd('\')
        return $n
    }

    # Extracted helper: drive the "uninstall command selection" submenu.
    # The original wizard had this logic duplicated between cmdChoice '2' and
    # '3'. Consolidated here to a single, parameterized helper.
    function Invoke-PSATUninstallSelection {
        param(
            [Parameter(Mandatory = $true)]
            [string] $ContentRoot
        )

        Write-Host ''
        Write-Host 'How should we get the UNINSTALL command?' -ForegroundColor Yellow
        Write-Host '1) Read uninstall command from uninstall.txt in content root' -ForegroundColor Cyan
        Write-Host '2) Query uninstall string from registry on a test machine (then edit/fix it)' -ForegroundColor Cyan
        Write-Host '3) Enter uninstall command manually' -ForegroundColor Cyan

        $unChoice = Read-Host 'Choice [1/2/3] '
        while ($unChoice -notin @('1', '2', '3')) {
            $unChoice = Read-Host 'Choice [1/2/3] '
        }

        $result = $null

        switch ($unChoice) {

            '1' {
                $uninstallPath = Join-Path $ContentRoot 'uninstall.txt'

                if (-not (Test-Path -LiteralPath $uninstallPath)) {
                    Write-Warning "uninstall.txt not found at: $uninstallPath"
                    Write-Host 'Falling back to manual entry...' -ForegroundColor Yellow
                    $unChoice = '3'
                }
                else {
                    $raw = Get-Content -LiteralPath $uninstallPath -Raw
                    $result = ($raw -replace "`r", '').Trim()

                    if ([string]::IsNullOrWhiteSpace($result)) {
                        Write-Warning 'uninstall.txt is empty. Falling back to manual entry...'
                        $unChoice = '3'
                        $result = $null
                    }
                    else {
                        Write-Host 'Uninstall command loaded from uninstall.txt:' -ForegroundColor Green
                        Write-Host "  $result" -ForegroundColor DarkGray
                    }
                }
            }

            '2' {
                Write-Host ''
                Write-Host 'Enter App Name fragment to search uninstall entries (ex: VLC, Adobe, Zoom)' -ForegroundColor Yellow
                $qName = Read-Host 'DisplayName fragment '
                while ([string]::IsNullOrWhiteSpace($qName)) {
                    Write-Warning 'Please enter a valid app name fragment.'
                    $qName = Read-Host 'DisplayName fragment '
                }

                Write-Host 'Enter testing HostName where the app is already installed' -ForegroundColor Yellow
                $qHost = Read-Host 'HostName '
                while ([string]::IsNullOrWhiteSpace($qHost)) {
                    Write-Warning 'HostName is required for registry query option.'
                    $qHost = Read-Host 'HostName '
                }

                try {
                    $regMatches = Get-PSATRegQuery -AppName $qName -HostName $qHost
                }
                catch {
                    Write-Warning "Get-PSATRegQuery failed: $($_.Exception.Message)"
                    Write-Host 'Falling back to manual entry...' -ForegroundColor Yellow
                    $unChoice = '3'
                    break
                }

                if (-not $regMatches) {
                    Write-Warning "No uninstall entries found matching '$qName' on '$qHost'."
                    Write-Host 'Falling back to manual entry...' -ForegroundColor Yellow
                    $unChoice = '3'
                    break
                }

                [array]$regMatches = $regMatches

                Write-Host ''
                Write-Host ("Found {0} uninstall entries. Select index to use as a starting point:" -f $regMatches.Count) -ForegroundColor Yellow
                for ($i = 0; $i -lt $regMatches.Count; $i++) {
                    $idx = '{0:D2}' -f $i
                    $m   = $regMatches[$i]
                    Write-Host ("[{0}] {1} | Version: {2}" -f $idx, $m.DisplayName, $m.DisplayVersion) -ForegroundColor Cyan
                    if ($m.UninstallString) {
                        Write-Host ("     UninstallString: {0}" -f $m.UninstallString) -ForegroundColor DarkGray
                    }
                }

                $sel = Read-Host 'Index '
                [int]$parsedIdx = 0
                if (-not [int]::TryParse($sel, [ref]$parsedIdx) -or $parsedIdx -lt 0 -or $parsedIdx -ge $regMatches.Count) {
                    Write-Warning 'Invalid selection. Falling back to manual entry...'
                    $unChoice = '3'
                    break
                }

                $pick      = $regMatches[$parsedIdx]
                $suggested = $pick.UninstallString
                if ([string]::IsNullOrWhiteSpace($suggested)) {
                    Write-Warning 'Selected entry has no UninstallString. Falling back to manual entry...'
                    $unChoice = '3'
                    break
                }

                Write-Host ''
                Write-Host 'Suggested uninstall command from registry:' -ForegroundColor Yellow
                Write-Host "  $suggested" -ForegroundColor DarkGray
                Write-Host 'Edit/fix it now (or press ENTER to accept as-is):' -ForegroundColor Yellow

                $manual = Read-Host 'Uninstall Command (edit) '
                if ([string]::IsNullOrWhiteSpace($manual)) {
                    $result = $suggested.Trim()
                }
                else {
                    $result = $manual.Trim()
                }

                Write-Host 'Uninstall command set to:' -ForegroundColor Green
                Write-Host "  $result" -ForegroundColor DarkGray
            }
        }

        # Fallback path (or explicit '3'): manual entry.
        if ($unChoice -eq '3') {
            Write-Host ''
            Write-Host 'Enter uninstall command manually (example: msiexec /x {GUID} /qn /norestart)' -ForegroundColor Yellow
            $manual = Read-Host 'Uninstall Command '
            $result = $manual.Trim()
        }

        # Safety: warn on accidental msiexec /I uninstall entry.
        if ($result -match 'msiexec(\.exe)?\s+/i\b') {
            Write-Warning "Uninstall command contains 'msiexec /I' (install switch). Consider changing it to '/X' for uninstall."
        }

        if ([string]::IsNullOrWhiteSpace($result)) { $result = '' }
        return $result
    }

    # -----------------------------------------------------------------------
    # Stage 0 - Ensure ConfigurationManager module & CMSite drive
    # -----------------------------------------------------------------------
    Write-Verbose 'Importing ConfigurationManager.psd1 and connecting to CMSite drive...'
    try {
        if (-not (Get-Module ConfigurationManager -ListAvailable)) {
            $ui = $env:SMS_ADMIN_UI_PATH
            if ([string]::IsNullOrWhiteSpace($ui)) {
                throw 'Cannot find SMS_ADMIN_UI_PATH. Launch this in an admin console with the MECM console installed.'
            }
            $cmModule = Join-Path (Split-Path $ui -Parent) 'ConfigurationManager.psd1'
            Import-Module $cmModule -ErrorAction Stop
        }
        else {
            Import-Module ConfigurationManager -ErrorAction Stop
        }
    }
    catch {
        Write-Error "Failed to import Configuration Manager module: $($_.Exception.Message)"
        return
    }

    $siteDrive = Get-PSDrive -PSProvider CMSite | Select-Object -First 1
    if (-not $siteDrive) {
        Write-Error "No CMSite PSDrive detected. Start a new 'Configuration Manager' PowerShell console and try again."
        return
    }

    Push-Location
    Set-Location ('{0}:' -f $siteDrive.Name)
    Write-Verbose "Connected to site drive $($siteDrive.Name):"

    try {
        # -------------------------------------------------------------------
        # Stage 1 - App metadata
        # -------------------------------------------------------------------
        Write-Host 'Enter Application Name (ex: VLC 3.0.21)' -ForegroundColor Yellow
        $AppName = Read-Host 'Application Name '
        while ([string]::IsNullOrWhiteSpace($AppName)) {
            Write-Warning 'Please enter a valid name.'
            $AppName = Read-Host 'Application Name '
        }

        Write-Host 'Publisher / Manufacturer (ex: VideoLAN)' -ForegroundColor Yellow
        $Manufacturer = Read-Host 'Manufacturer '
        if ([string]::IsNullOrWhiteSpace($Manufacturer)) { $Manufacturer = 'Unknown' }

        Write-Host 'Software Version (ex: 3.0.21)' -ForegroundColor Yellow
        $Version = Read-Host 'Version '
        if ([string]::IsNullOrWhiteSpace($Version)) { $Version = '' }

        Write-Host 'Optional: Language (ex: en-US)' -ForegroundColor Yellow
        $Language = Read-Host 'Language '
        if ([string]::IsNullOrWhiteSpace($Language)) { $Language = '' }
        Write-Verbose "Language: $Language"

        # -------------------------------------------------------------------
        # Stage 1.5 - Architecture
        # -------------------------------------------------------------------
        Write-Host ''
        Write-Host 'Is this application 32-bit or 64-bit?' -ForegroundColor Yellow
        Write-Host '1) 32-bit (x86)' -ForegroundColor Cyan
        Write-Host '2) 64-bit (x64)' -ForegroundColor Cyan
        $archChoice = Read-Host 'Choice [1/2] '
        while ($archChoice -notin @('1', '2')) {
            $archChoice = Read-Host 'Choice [1/2] '
        }
        $AppArch = if ($archChoice -eq '1') { 'x86' } else { 'x64' }
        Write-Verbose "AppArch selected: $AppArch"

        # -------------------------------------------------------------------
        # Stage 2 - Content root
        # -------------------------------------------------------------------
        Write-Host 'Enter the FULL PATH to the application content root (folder with installer files, optional syntax.txt)' -ForegroundColor Yellow
        $ContentRoot = Read-Host 'Content Path '
        while (-not (Test-Path -LiteralPath "FileSystem::$ContentRoot")) {
            Write-Warning 'Path not found. Try again.'
            $ContentRoot = Read-Host 'Content Path '
        }

        # -------------------------------------------------------------------
        # Stage 2.1 - Install / uninstall command strategy
        # -------------------------------------------------------------------
        Write-Host ''
        Write-Host 'How should this application be installed?' -ForegroundColor Yellow
        Write-Host '1) PSADT default (Invoke-AppDeployToolkit.exe Install/Uninstall)' -ForegroundColor Cyan
        Write-Host '2) Read install command from syntax.txt in the content root' -ForegroundColor Cyan
        Write-Host '3) Enter custom install/uninstall commands (anything you want)' -ForegroundColor Cyan

        $cmdChoice = Read-Host 'Choice [1/2/3] '
        while ($cmdChoice -notin @('1', '2', '3')) {
            $cmdChoice = Read-Host 'Choice [1/2/3] '
        }

        $InstallCmd   = $null
        $UninstallCmd = $null
        $dtSuffix     = $null

        switch ($cmdChoice) {

            '1' {
                # PSADT default commands
                $toolkit = Join-Path $ContentRoot 'Invoke-AppDeployToolkit.exe'
                if (-not (Test-Path -LiteralPath "FileSystem::$toolkit")) {
                    Write-Error "PSADT selected, but Invoke-AppDeployToolkit.exe was not found in: $ContentRoot"
                    Write-Host 'Either point to the correct PSADT content root, or choose option 2/3.' -ForegroundColor Yellow
                    return
                }
                $InstallCmd   = 'Invoke-AppDeployToolkit.exe -DeploymentType Install -DeployMode NonInteractive'
                $UninstallCmd = 'Invoke-AppDeployToolkit.exe -DeploymentType Uninstall -DeployMode NonInteractive'
                $dtSuffix     = 'PSADT'
            }

            '2' {
                # Install command from syntax.txt, then full uninstall-selection submenu.
                # NOTE: The legacy wizard read uninstall.txt here AND then immediately
                # clobbered the value before launching the uninstall submenu - that
                # early read was wasted work. It has been removed. The '1' branch of
                # Invoke-PSATUninstallSelection handles uninstall.txt properly.
                $syntaxPath = Join-Path $ContentRoot 'syntax.txt'
                try {
                    $InstallCmd = Get-PSATSyntaxCommand -Path "FileSystem::$syntaxPath"
                }
                catch {
                    Write-Error "Failed to read syntax.txt: $($_.Exception.Message)"
                    Write-Host 'Fix syntax.txt (or place it in the content root) and re-run, OR choose option 3.' -ForegroundColor Yellow
                    return
                }

                $UninstallCmd = Invoke-PSATUninstallSelection -ContentRoot $ContentRoot

                if ([string]::IsNullOrWhiteSpace($UninstallCmd)) {
                    Write-Host ''
                    Write-Host 'Optional: enter an uninstall command now, or press ENTER to leave blank.' -ForegroundColor Yellow
                    Write-Host 'Note: CM generally expects an uninstall command. If you leave it blank, add it later in the console.' -ForegroundColor DarkYellow
                    $UninstallCmd = Read-Host 'Uninstall Command '
                    if ([string]::IsNullOrWhiteSpace($UninstallCmd)) { $UninstallCmd = '' }
                }

                $dtSuffix = 'Syntax'
            }

            '3' {
                # Fully custom commands
                Write-Host ''
                Write-Host 'Enter the install command EXACTLY as it should run on the client.' -ForegroundColor Yellow
                Write-Host 'Examples:' -ForegroundColor DarkYellow
                Write-Host '  msiexec /i "MyApp.msi" /qn /norestart' -ForegroundColor DarkGray
                Write-Host '  Setup.exe /S /v"/qn"' -ForegroundColor DarkGray
                Write-Host '  Deploy-Application.exe Install NonInteractive' -ForegroundColor DarkGray
                $InstallCmd = Read-Host 'Install Command '
                while ([string]::IsNullOrWhiteSpace($InstallCmd)) {
                    Write-Warning 'Install command cannot be empty.'
                    $InstallCmd = Read-Host 'Install Command '
                }

                $UninstallCmd = Invoke-PSATUninstallSelection -ContentRoot $ContentRoot

                if ([string]::IsNullOrWhiteSpace($UninstallCmd)) { $UninstallCmd = '' }

                $dtSuffix = 'Custom'
            }
        }

        Write-Verbose "InstallCmd:   $InstallCmd"
        Write-Verbose "UninstallCmd: $UninstallCmd"

        # -------------------------------------------------------------------
        # Stage 3 - Detection method
        # -------------------------------------------------------------------
        Write-Host 'Pick a detection method:' -ForegroundColor Yellow
        Write-Host '1) MSI ProductCode' -ForegroundColor Cyan
        Write-Host '2) Registry (DisplayName / DisplayVersion)' -ForegroundColor Cyan
        Write-Host '3) File (exists + version) relative to content root' -ForegroundColor Cyan
        $detChoice = Read-Host 'Choice [1/2/3] '
        while ($detChoice -notin @('1', '2', '3')) {
            $detChoice = Read-Host 'Choice [1/2/3] '
        }

        $detectionClauses = @()

        switch ($detChoice) {

            '1' {
                # MSI ProductCode
                Write-Host 'Enter MSI ProductCode GUID (ex: {12345678-ABCD-1234-ABCD-1234567890AB})' -ForegroundColor Yellow
                $msiGuid = Read-Host 'ProductCode '
                while (-not ($msiGuid -match '^\{[0-9A-Fa-f-]{36}\}$')) {
                    Write-Warning 'Invalid GUID format. Include braces {}.'
                    $msiGuid = Read-Host 'ProductCode '
                }
                $detectionClauses += New-CMDetectionClauseWindowsInstaller -ProductCode $msiGuid
            }

            '2' {
                # Registry detection via Get-PSATRegQuery (local or remote)
                Write-Host 'Enter App Name fragment to query uninstall keys (ex: VLC)' -ForegroundColor Yellow
                $qName = Read-Host 'DisplayName fragment '
                while ([string]::IsNullOrWhiteSpace($qName)) {
                    Write-Warning 'Please enter a valid app name fragment.'
                    $qName = Read-Host 'DisplayName fragment '
                }

                Write-Host 'Enter testing HostName to query that machine, or press ENTER to query your local machine.' -ForegroundColor Yellow
                $qHost = Read-Host 'HostName (optional) '

                $regParams = @{ AppName = $qName }
                if (-not [string]::IsNullOrWhiteSpace($qHost)) {
                    $regParams.HostName = $qHost
                }

                try {
                    $regMatches = Get-PSATRegQuery @regParams
                }
                catch {
                    Write-Error "Get-PSATRegQuery failed: $($_.Exception.Message)"
                    break
                }

                if (-not $regMatches) {
                    Write-Warning "No uninstall entries found matching '$qName'."
                    Write-Host 'No registry detection method will be created automatically. Adjust detection later in the console.' -ForegroundColor Yellow
                    break
                }

                [array]$regMatches = $regMatches

                Write-Host ("Found {0} uninstall entries. Select index:" -f $regMatches.Count) -ForegroundColor Yellow
                for ($i = 0; $i -lt $regMatches.Count; $i++) {
                    $m   = $regMatches[$i]
                    $idx = '{0:D2}' -f $i
                    Write-Host ("[{0}] {1}  Version: {2}  Publisher: {3}  Key: {4}" -f $idx, $m.DisplayName, $m.DisplayVersion, $m.Publisher, $m.PSChildName) -ForegroundColor Cyan
                }

                $sel = Read-Host 'Index '
                [int]$parsedIdx = 0
                if (-not [int]::TryParse($sel, [ref]$parsedIdx) -or $parsedIdx -lt 0 -or $parsedIdx -ge $regMatches.Count) {
                    Write-Error 'Invalid selection. No detection method will be created.'
                    break
                }

                $pick    = $regMatches[$parsedIdx]
                $hive    = 'LocalMachine'
                $base    = Get-PSATUninstallBaseKey -Architecture $AppArch
                $keyPath = "$base\$($pick.PSChildName)"

                Write-Host ''
                Write-Host "Registry detection will target: HKLM\$keyPath  (AppArch: $AppArch)" -ForegroundColor DarkYellow

                Write-Host 'Pick registry detection type:' -ForegroundColor Yellow
                Write-Host '1) Key exists (app present in Uninstall)' -ForegroundColor Cyan
                Write-Host '2) UninstallString equals the recorded value' -ForegroundColor Cyan
                Write-Host '3) DisplayName equals AND DisplayVersion >= minimum version' -ForegroundColor Cyan

                $regDetChoice = Read-Host 'Registry detection choice [1/2/3] '
                while ($regDetChoice -notin @('1', '2', '3')) {
                    $regDetChoice = Read-Host 'Registry detection choice [1/2/3] '
                }

                switch ($regDetChoice) {

                    '1' {
                        $splat = Get-PSATRegistryClauseSplat -Hive $hive -KeyName $keyPath -Architecture $AppArch
                        $detectionClauses += New-CMDetectionClauseRegistryKey @splat
                        Write-Host "Detection: Registry key exists at $hive\$keyPath" -ForegroundColor Green
                    }

                    '2' {
                        if (-not $pick.UninstallString) {
                            Write-Error 'Selected entry has no UninstallString. Cannot use this detection type.'
                            break
                        }
                        $splat = Get-PSATRegistryClauseSplat -Hive $hive -KeyName $keyPath -Architecture $AppArch
                        $detectionClauses += New-CMDetectionClauseRegistryKeyValue @splat `
                                                 -ValueName          'UninstallString' `
                                                 -Value `
                                                 -ExpectedValue      $pick.UninstallString `
                                                 -PropertyType       String `
                                                 -ExpressionOperator IsEquals

                        Write-Host "Detection: UninstallString equals '$($pick.UninstallString)'" -ForegroundColor Green
                    }

                    '3' {
                        if (-not $pick.DisplayName) {
                            Write-Error 'Selected entry has no DisplayName. Cannot use this detection type.'
                            break
                        }
                        $minVer = $pick.DisplayVersion
                        Write-Host "Detected DisplayVersion: $($pick.DisplayVersion)" -ForegroundColor Yellow
                        Write-Host 'Enter minimum version for detection, or press ENTER to use the detected one.' -ForegroundColor Yellow
                        $userVer = Read-Host 'Minimum DisplayVersion '

                        if (-not [string]::IsNullOrWhiteSpace($userVer)) {
                            $minVer = $userVer
                        }

                        $splat = Get-PSATRegistryClauseSplat -Hive $hive -KeyName $keyPath -Architecture $AppArch

                        $detectionClauses += New-CMDetectionClauseRegistryKeyValue @splat `
                                                 -ValueName          'DisplayName' `
                                                 -Value `
                                                 -ExpectedValue      $pick.DisplayName `
                                                 -PropertyType       String `
                                                 -ExpressionOperator IsEquals

                        if ($minVer) {
                            $detectionClauses += New-CMDetectionClauseRegistryKeyValue @splat `
                                                     -ValueName          'DisplayVersion' `
                                                     -Value `
                                                     -ExpectedValue      $minVer `
                                                     -PropertyType       String `
                                                     -ExpressionOperator GreaterEquals

                            Write-Host "Detection: DisplayName = '$($pick.DisplayName)' AND DisplayVersion >= '$minVer'" -ForegroundColor Green
                        }
                        else {
                            Write-Warning 'No version available. Detection will only use DisplayName equality.'
                        }
                    }
                }
            }

            '3' {
                # File detection
                Write-Host ''
                Write-Host 'Enter relative file path under content root for detection.' -ForegroundColor Yellow
                Write-Host 'Tip: for x86 apps on 64-bit Windows, common targets are under Program Files (x86).' -ForegroundColor DarkYellow
                Write-Host 'Example: Files\Vendor\App\App.exe  (or the exact relative path you deploy / verify)' -ForegroundColor DarkGray

                $relPath = Read-Host 'Relative File Path '
                while ([string]::IsNullOrWhiteSpace($relPath)) {
                    $relPath = Read-Host 'Relative File Path '
                }

                Write-Host 'Optionally require a specific FileVersion (ex: 3.0.21). Leave blank to detect file presence only.' -ForegroundColor Yellow
                $fver = Read-Host 'FileVersion '

                if ([string]::IsNullOrWhiteSpace($fver)) {
                    $detectionClauses += New-CMDetectionClauseFile -FilePath $relPath -Existence
                }
                else {
                    $detectionClauses += New-CMDetectionClauseFile -FilePath $relPath -Version $fver -ExpressionOperator IsEquals
                }
            }
        }

        # -------------------------------------------------------------------
        # Stage 4 - Create Application
        # -------------------------------------------------------------------
        $app = $null
        try {
            if ($PSCmdlet.ShouldProcess($AppName, 'Create CM Application')) {
                $app = New-CMApplication -Name              $AppName `
                                         -Publisher         $Manufacturer `
                                         -SoftwareVersion   $Version `
                                         -LocalizedDescription '' `
                                         -LocalizedName     $AppName `
                                         -ErrorAction       Stop
                Write-Host "Created Application: $AppName" -ForegroundColor Green
            }
        }
        catch {
            Write-Error "Failed to create Application: $($_.Exception.Message)"
            return
        }

        # -------------------------------------------------------------------
        # Stage 5 - Add Script Installer Deployment Type
        # -------------------------------------------------------------------
        $dtName = "$AppName - $dtSuffix ($AppArch)"
        try {
            if ($PSCmdlet.ShouldProcess($AppName, "Add Script Installer DeploymentType: $dtName")) {
                Add-CMScriptDeploymentType -ApplicationName          $AppName `
                                           -DeploymentTypeName       $dtName `
                                           -InstallCommand           $InstallCmd `
                                           -UninstallCommand         $UninstallCmd `
                                           -ContentLocation          $ContentRoot `
                                           -AddDetectionClause       $detectionClauses `
                                           -InstallationBehaviorType InstallForSystem `
                                           -LogonRequirementType     WhetherOrNotUserLoggedOn `
                                           -UserInteractionMode      Hidden `
                                           -ErrorAction              Stop | Out-Null

                Write-Host "Added DeploymentType: $dtName" -ForegroundColor Green
            }
        }
        catch {
            Write-Error "Failed to add DeploymentType: $($_.Exception.Message)"
            return
        }

        # -------------------------------------------------------------------
        # Stage 5.5 - Optional console folder placement
        # -------------------------------------------------------------------
        Write-Host 'Do you want to place this application in a specific console folder under "Applications"? [Y/N]' -ForegroundColor Yellow
        $folderChoice = Read-Host 'Choice '
        if ($folderChoice -in @('Y', 'y')) {

            Write-Host 'Enter folder name under Applications (ex: Automated Apps)' -ForegroundColor Yellow
            $folderName = Read-Host 'Folder Name '

            if (-not [string]::IsNullOrWhiteSpace($folderName)) {

                $rootFolderPath = 'Application'
                $fullFolderPath = "$rootFolderPath\$folderName"

                try {
                    $appFolder = Get-CMFolder -FolderPath $fullFolderPath -ErrorAction SilentlyContinue

                    if (-not $appFolder) {
                        Write-Host "Folder '$folderName' does not exist. Creating it under 'Applications' root..." -ForegroundColor Yellow
                        $appFolder = New-CMFolder -Name             $folderName `
                                                  -ParentFolderPath $rootFolderPath `
                                                  -ErrorAction      Stop
                        Write-Host "Created folder: $fullFolderPath" -ForegroundColor Green
                    }
                    else {
                        Write-Host "Using existing folder: $fullFolderPath" -ForegroundColor DarkGray
                    }

                    if ($app) {
                        Move-CMObject -InputObject $app `
                                      -FolderPath $fullFolderPath `
                                      -ErrorAction Stop
                        Write-Host "Moved application '$AppName' into folder '$fullFolderPath'." -ForegroundColor Green
                    }
                    else {
                        Write-Verbose 'Skipping Move-CMObject because $app was not captured (likely -WhatIf).'
                    }
                }
                catch {
                    Write-Error "Failed to move application into folder '$folderName': $($_.Exception.Message)"
                }
            }
            else {
                Write-Warning 'Empty folder name. Leaving application at Applications root.'
            }
        }

        # -------------------------------------------------------------------
        # Stage 6 - Optional content distribution
        # -------------------------------------------------------------------
        Write-Host 'Distribute content to Distribution Points now? [Y/N]' -ForegroundColor Yellow
        $dist = Read-Host 'Choice '
        if ($dist -in @('Y', 'y')) {

            try {
                [array]$dpObjects = Get-CMDistributionPoint
                if (-not $dpObjects -or $dpObjects.Count -eq 0) {
                    Write-Warning 'No distribution points found in the site.'
                    return
                }

                Write-Host 'Available DPs:' -ForegroundColor Yellow
                for ($i = 0; $i -lt $dpObjects.Count; $i++) {
                    $dp  = $dpObjects[$i]
                    $idx = '{0:D2}' -f $i
                    Write-Host ("[{0}] {1}" -f $idx, $dp.NetworkOSPath) -ForegroundColor Cyan
                }

                Write-Host 'Enter one or more DP indices (comma-separated), or press ENTER to distribute to ALL DPs.' -ForegroundColor Yellow
                $sel = Read-Host 'DP Index/Indices '

                $targetDpNames = @()

                if ([string]::IsNullOrWhiteSpace($sel)) {
                    foreach ($dp in $dpObjects) {
                        $targetDpNames += Get-PSATDPNameFromNetworkPath -NetworkOSPath $dp.NetworkOSPath
                    }
                }
                else {
                    $parts = $sel.Split(',') |
                                 ForEach-Object { $_.Trim() } |
                                 Where-Object   { $_ -ne '' }

                    foreach ($p in $parts) {
                        [int]$idxVal = -1
                        if (-not [int]::TryParse($p, [ref]$idxVal) -or $idxVal -lt 0 -or $idxVal -ge $dpObjects.Count) {
                            Write-Warning "Skipping invalid index '$p'."
                            continue
                        }

                        $dp = $dpObjects[$idxVal]
                        $targetDpNames += Get-PSATDPNameFromNetworkPath -NetworkOSPath $dp.NetworkOSPath
                    }

                    if (-not $targetDpNames) {
                        Write-Warning 'No valid DP indices selected. Skipping distribution.'
                        return
                    }
                }

                Write-Host "Distributing application '$AppName' to the following DPs:" -ForegroundColor Yellow
                $targetDpNames | ForEach-Object { Write-Host " - $_" -ForegroundColor Cyan }

                Start-CMContentDistribution -ApplicationName       $AppName `
                                            -DistributionPointName $targetDpNames `
                                            -ErrorAction           Stop

                Write-Host 'Distribution triggered.' -ForegroundColor Green
                Write-Host 'Your application has been created and distributed successfully.' -ForegroundColor Green
            }
            catch {
                Write-Error "Distribution error: $($_.Exception.Message)"
            }
        }
    }
    finally {
        Pop-Location
    }
}
