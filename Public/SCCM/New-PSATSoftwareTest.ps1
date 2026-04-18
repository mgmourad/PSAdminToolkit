function New-PSATSoftwareTest {
<#
.SYNOPSIS
    Interactive test-run harness for an SCCM application payload: stages a
    payload in three locations, copies it to a test VM, and repeatedly
    executes an install command from a local syntax.txt until success.

.DESCRIPTION
    Guides the operator through a short interactive workflow:

      1. Selecting a payload file (EXE/MSI/etc.) on the local machine.
      2. Selecting a test VM (must respond to Test-Connection).
      3. Naming a timestamped run folder, which is created in three places:
         - Local admin share : \\<ThisComputer>\C$\Temp\<RunName>
         - VM admin share    : \\<VM>\C$\Temp\<RunName>
         - SCCM store root   : <SCCMStoreRoot>\<RunName>
      4. Creating and editing syntax.txt (the install command).
      5. Executing the install command on the VM via Invoke-Command.
      6. Retrying on failure until an operator aborts or a success exit
         code (0 / 1641 / 3010) is returned.
      7. Mirroring the VM run folder to the SCCM store via robocopy.
      8. Optionally opening Invoke-CMRemoteControl to the VM.

    The original NTTA implementation hardcoded the SCCM store path
    (\\nttavmsccm01\SCCMStore\Application). That path is now supplied via
    -SCCMStoreRoot, defaulting to $script:SCCMStoreRoot when the toolkit
    initialized it. The initial VM-discovery call to Get-NTTADevice has
    been replaced with Get-PSATDevice.

.PARAMETER SCCMStoreRoot
    UNC path to the SCCM application content-source root. Defaults to
    $script:SCCMStoreRoot.

.PARAMETER DeviceFilterHostname
    Optional filter string passed to Get-PSATDevice when listing candidate
    test VMs. Defaults to 'V-' (the NTTA VM naming prefix was V-420; leave
    the default or supply an appropriate filter for the target environment).

.EXAMPLE
    PS> New-PSATSoftwareTest

    Runs the interactive test workflow end-to-end.

.EXAMPLE
    PS> New-PSATSoftwareTest -SCCMStoreRoot '\\cmcas01\SCCMStore\Application' -Verbose

    Runs with a non-default store root and verbose logging.

.NOTES
    Engine   : Windows PowerShell 5.1 (Desktop)
    External : Requires SMB access to local + VM admin shares, WinRM to
               the VM, write access to the SCCM store root, and
               Invoke-CMRemoteControl from the ConfigurationManager module
               if the final connect step is used.
    State    : Uses $script:SCCMStoreRoot when -SCCMStoreRoot is omitted.
#>
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
    param(
        [Parameter(Mandatory = $false)]
        [ValidateNotNullOrEmpty()]
        [string] $SCCMStoreRoot = $script:SCCMStoreRoot,

        [Parameter(Mandatory = $false)]
        [string] $DeviceFilterHostname = 'V-'
    )

    if (-not $script:PSAdminToolkitInitialized) {
        throw 'PSAdminToolkit is not initialized. Run Initialize-PSAdminToolkit before calling this function.'
    }
    if ([string]::IsNullOrWhiteSpace($SCCMStoreRoot)) {
        throw 'SCCMStoreRoot is not set. Pass -SCCMStoreRoot or configure it via Initialize-PSAdminToolkit.'
    }

    $ts = Get-Date -Format 'yyyyMMddHHmmss'

    # Stage 1 - Pick payload on tester machine
    Write-Host 'Enter the FULL PATH to the payload (ex: C:\Temp\Setup.exe or .msi)' -ForegroundColor Yellow
    $payloadPath = Read-Host 'Payload Path '
    while (-not (Test-Path -LiteralPath $payloadPath)) {
        Write-Warning 'Path not found. Try again.'
        $payloadPath = Read-Host 'Payload Path '
    }
    $payloadName = Split-Path $payloadPath -Leaf

    Write-Verbose 'Checking available testing VMs...'
    try {
        Get-PSATDevice -HostName $DeviceFilterHostname | Format-Table -AutoSize
    }
    catch {
        Write-Verbose "Get-PSATDevice not available or returned no results: $($_.Exception.Message)"
    }

    # Stage 2 - Pick a VM
    Write-Host 'Enter the testing VM hostname' -ForegroundColor Yellow
    $vm = Read-Host 'VM HOSTNAME '
    while (-not (Test-Connection -ComputerName $vm -Count 1 -Quiet)) {
        Write-Warning 'VM is offline. Try again.'
        $vm = Read-Host 'VM HOSTNAME '
    }
    Write-Verbose "VM $vm is online."

    # Stage 3 - Pick a folder name (local, VM, and SCCM store)
    Write-Host 'Enter a short folder name for the test run (ex: Vendor-App-Version)' -ForegroundColor Yellow
    $baseName = Read-Host 'Folder Name '
    while ([string]::IsNullOrWhiteSpace($baseName)) {
        Write-Warning 'Folder name cannot be empty.'
        $baseName = Read-Host 'Folder Name '
    }
    $runName = "$baseName-$ts"
    Write-Verbose "Run name: $runName"

    # PATHS
    $localRunRoot   = "FileSystem::\\$env:COMPUTERNAME\C$\Temp\$runName"
    $vmRunRootUNC   = "FileSystem::\\$vm\C$\Temp\$runName"
    $vmRunRootLocal = "C:\Temp\$runName"
    $sccmRunRoot    = "FileSystem::$SCCMStoreRoot\$runName"

    if (-not $PSCmdlet.ShouldProcess($runName, 'Create run folders and copy payload')) {
        return
    }

    foreach ($p in @($localRunRoot, $vmRunRootUNC, $sccmRunRoot)) {
        if (-not (Test-Path -LiteralPath $p)) {
            New-Item -ItemType Directory -Path $p -Force | Out-Null
        }
    }

    # Stage 4 - syntax.txt creation and install-command input
    Copy-Item -LiteralPath $payloadPath -Destination $localRunRoot -Force
    Write-Verbose "Payload copied to $localRunRoot"

    $localSyntax = Join-Path $localRunRoot 'syntax.txt'
    if (-not (Test-Path -LiteralPath $localSyntax)) {
        '' | Out-File -FilePath $localSyntax -Encoding utf8 -Force
    }

    Write-Host 'A syntax.txt file has been created here (edit it now):' -ForegroundColor Yellow
    Write-Host ($localSyntax -replace '^FileSystem::','') -ForegroundColor Cyan
    Write-Host 'Put EXACTLY the install command you want to run on the VM.' -ForegroundColor Yellow
    Write-Host "Tip: reference the payload as `"$vmRunRootLocal\$payloadName`"; working dir will be $vmRunRootLocal" -ForegroundColor DarkYellow
    Start-Process notepad.exe ($localSyntax -replace '^FileSystem::','') | Out-Null
    Read-Host 'Press ENTER after you save syntax.txt'

    # Stage 5 - Initial copy payload + syntax.txt to test VM
    Copy-Item -Path ($localRunRoot + '\*') -Destination $vmRunRootUNC -Recurse -Force
    Write-Verbose "Copied $localRunRoot to $vmRunRootUNC"
    Write-Host "Copied to VM: $($vmRunRootUNC -replace '^FileSystem::','')" -ForegroundColor Green

    Write-Host 'Running installation command...' -ForegroundColor Yellow

    # Stage 6 - Test loop on VM (recopy syntax.txt only, then execute)
    $successCodes = 0, 1641, 3010
    $installed    = $false

    while (-not $installed) {
        Copy-Item -LiteralPath $localSyntax -Destination (Join-Path $vmRunRootUNC 'syntax.txt') -Force

        try {
            $result = Invoke-Command -ComputerName $vm -ScriptBlock {
                param($vmRunRootLocal, $payloadName)

                if (-not (Test-Path -LiteralPath $vmRunRootLocal)) {
                    try { New-Item -ItemType Directory -Path $vmRunRootLocal -ErrorAction Stop | Out-Null }
                    catch { throw "Cannot ensure working folder '$vmRunRootLocal': $($_.Exception.Message)" }
                }

                $syntaxPath = Join-Path $vmRunRootLocal 'syntax.txt'
                if (-not (Test-Path -LiteralPath $syntaxPath)) { throw "syntax.txt not found at '$syntaxPath' on VM." }
                $cmd = (Get-Content -LiteralPath $syntaxPath -Raw).Trim()
                if (-not $cmd) { throw "syntax.txt is empty at '$syntaxPath'. Edit locally and retry." }

                $payloadPathOnVm = Join-Path $vmRunRootLocal $payloadName
                if (-not (Test-Path -LiteralPath $payloadPathOnVm)) { throw "Payload not found on VM at '$payloadPathOnVm'." }

                Set-Location -Path $vmRunRootLocal
                $psi                        = New-Object System.Diagnostics.ProcessStartInfo
                $psi.FileName               = 'cmd.exe'
                $psi.Arguments              = "/c $cmd"
                $psi.WorkingDirectory       = $vmRunRootLocal
                $psi.RedirectStandardOutput = $true
                $psi.RedirectStandardError  = $true
                $psi.UseShellExecute        = $false

                $p = [System.Diagnostics.Process]::Start($psi)
                $p.WaitForExit()

                [pscustomobject]@{
                    CMD      = $cmd
                    ExitCode = $p.ExitCode
                    StdOut   = $p.StandardOutput.ReadToEnd()
                    StdErr   = $p.StandardError.ReadToEnd()
                }
            } -ArgumentList $vmRunRootLocal, $payloadName -ErrorAction Stop

            Write-Host "Executed: $($result.CMD)" -ForegroundColor Cyan
            Write-Host "ExitCode: $($result.ExitCode)" -ForegroundColor Gray

            if ($successCodes -contains $result.ExitCode) {
                Write-Host "SUCCESS (code $($result.ExitCode))." -ForegroundColor Green
                $installed = $true
            }
            else {
                Write-Warning "Install failed with exit code $($result.ExitCode)."
                if ((Read-Host 'Edit syntax.txt locally and retry? [Y/N]') -notin @('Y','y')) {
                    Write-Verbose 'Stopping. VM copy preserved; nothing sent to SCCM store.'
                    break
                }
            }
        }
        catch {
            Write-Error "Error: $($_.Exception.Message)"
            if ((Read-Host 'Edit syntax.txt locally and retry? [Y/N]') -notin @('Y','y')) {
                Write-Verbose 'Stopping. VM copy preserved; nothing sent to SCCM store.'
                break
            }
        }
    }

    # Stage 7 - On success, mirror VM run folder to SCCM store
    if ($installed) {
        if (-not (Test-Path -LiteralPath $sccmRunRoot)) {
            New-Item -ItemType Directory -Path $sccmRunRoot -Force | Out-Null
        }

        $src = ($vmRunRootUNC -replace '^FileSystem::','')
        $dst = ($sccmRunRoot  -replace '^FileSystem::','')
        $rc  = Start-Process -FilePath 'robocopy.exe' `
                             -ArgumentList "`"$src`" `"$dst`" /e /r:2 /w:3 /mt:16 /np /ndl /nfl" `
                             -Wait -PassThru
        if ($rc.ExitCode -in 0, 1) {
            Write-Host "Copied VM content to SCCM store: $dst" -ForegroundColor Green
        }
        else {
            Write-Error "robocopy failed with exit code $($rc.ExitCode)."
        }

        $rcq = Read-Host "Connect to $vm now via Invoke-CMRemoteControl? [Y/N]"
        if ($rcq -in @('y','Y')) {
            Invoke-CMRemoteControl -DeviceName $vm
        }
    }
}
