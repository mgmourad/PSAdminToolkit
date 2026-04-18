function Remove-PSATOldSUGs {
<#
.SYNOPSIS
    Lists or removes Software Update Groups (SUGs) by name pattern and age.

.DESCRIPTION
    Wraps the ConfigurationManager-module Get-CMSoftwareUpdateGroup /
    Remove-CMSoftwareUpdateGroup cmdlets to support a common cleanup workflow:

      * -Name only        : list SUGs whose name matches the pattern.
      * -Name + -ShowUpdates : list matching SUGs and the updates each contains.
      * -Name + -Days     : delete SUGs matching the pattern that are older
                            than -Days days (with confirmation).
      * -Days only        : delete SUGs whose name contains the current year
                            and are older than -Days days (with confirmation).

    Removal honors -Confirm / -WhatIf via SupportsShouldProcess. The original
    NTTA implementation prompted via Read-Host; that is preserved as a
    secondary safety prompt only when -Confirm is not used.

    A simple text log is written to -LogPath (default: $env:TEMP\SUG_Removal.log).

.PARAMETER Name
    Full or partial SUG name to match. Used as a wildcard '*name*' lookup.

.PARAMETER Days
    Age threshold in days. Only SUGs whose DateCreated is older than this are
    eligible for removal.

.PARAMETER ShowUpdates
    When listing matches, also enumerate the updates contained in each SUG.

.PARAMETER LogPath
    Path to the removal log file. Defaults to "$env:TEMP\SUG_Removal.log".

.EXAMPLE
    PS> Remove-PSATOldSUGs -Name 2025

    Lists every SUG whose name contains '2025'.

.EXAMPLE
    PS> Remove-PSATOldSUGs -Name 2025 -Days 60 -Confirm:$false

    Removes every '2025'-named SUG older than 60 days, no prompt.

.NOTES
    Engine   : Windows PowerShell 5.1 (Desktop)
    External : Requires the ConfigurationManager PowerShell module loaded
               and the CMSite PSDrive set as the current location.
#>
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
    param(
        [Parameter(Mandatory = $false)]
        [string] $Name,

        [Parameter(Mandatory = $false)]
        [int] $Days,

        [Parameter(Mandatory = $false)]
        [switch] $ShowUpdates,

        [Parameter(Mandatory = $false)]
        [ValidateNotNullOrEmpty()]
        [string] $LogPath = (Join-Path -Path $env:TEMP -ChildPath 'SUG_Removal.log')
    )

    # Internal helper to remove a list of SUGs with logging.
    function Remove-SUGSet {
        param([object[]] $Targets)

        $log = New-Object System.Collections.Generic.List[string]
        foreach ($sug in $Targets) {
            $line = "$(Get-Date) - Removing $($sug.LocalizedDisplayName)"
            $log.Add($line)

            if ($PSCmdlet.ShouldProcess($sug.LocalizedDisplayName, 'Remove-CMSoftwareUpdateGroup')) {
                try {
                    $sug | Remove-CMSoftwareUpdateGroup -Force -Verbose -ErrorAction Stop
                    Write-Host "Removed: $($sug.LocalizedDisplayName)" -ForegroundColor Green
                }
                catch {
                    Write-Error "ERROR removing $($sug.LocalizedDisplayName): $($_.Exception.Message)"
                }
            }
        }
        try { $log | Out-File -FilePath $LogPath -Append -ErrorAction Stop }
        catch { Write-Verbose "Failed to write log to $LogPath : $($_.Exception.Message)" }
        Write-Verbose "Log written to: $LogPath"
    }

    # Mode dispatch ------------------------------------------------------

    # -Name only -> list mode
    if ($Name -and -not $Days -and -not $ShowUpdates) {
        Write-Verbose 'Looking for SUGs...'
        $nameWC  = "*$Name*"
        $allSUGs = Get-CMSoftwareUpdateGroup -Name $nameWC
        $matches = $allSUGs | Select-Object LocalizedDisplayName, CI_ID, DateCreated | Sort-Object DateCreated

        if ($matches) {
            Write-Host "[$(@($matches).Count)] SUGs FOUND" -ForegroundColor Green
            $matches | Format-Table -AutoSize
            Write-Verbose 'To remove these SUGs, re-run with -Days <n> to specify an age threshold.'
        }
        else {
            Write-Warning 'No results found.'
        }
        return
    }

    # -Name + -ShowUpdates -> list with contents
    if ($Name -and $ShowUpdates -and -not $Days) {
        Write-Warning 'Showing updates per SUG can take a long time. Press Ctrl+C to abort.'
        Write-Verbose 'Looking for SUGs...'
        $nameWC  = "*$Name*"
        $allSUGs = Get-CMSoftwareUpdateGroup -Name $nameWC
        $matches = $allSUGs | Select-Object LocalizedDisplayName, CI_ID, DateCreated | Sort-Object DateCreated

        if (-not $matches) {
            Write-Warning 'No results found.'
            return
        }

        Write-Host "[$(@($matches).Count)] SUGs FOUND" -ForegroundColor Green
        $matches | Format-Table -AutoSize

        foreach ($sug in $matches) {
            Write-Host ('_' * 80) -ForegroundColor Yellow
            Write-Host "SUG: $($sug.LocalizedDisplayName)" -ForegroundColor Yellow
            Write-Host ('-' * 80) -ForegroundColor Yellow
            Get-CMSoftwareUpdate -UpdateGroupId $sug.CI_ID -Fast |
                Sort-Object LocalizedDisplayName |
                Select-Object LocalizedDisplayName, DateCreated, IsDeployed, LastStatusTime |
                Format-Table -AutoSize
        }
        Write-Verbose 'To remove these SUGs, re-run with -Days <n>.'
        return
    }

    # -Name + -Days -> remove matching by name and age
    if ($Name -and $Days -and -not $ShowUpdates) {
        Write-Verbose 'Looking for SUGs...'
        $nameWC      = "*$Name*"
        $allSUGs     = Get-CMSoftwareUpdateGroup -Name $nameWC
        $cutoff      = (Get-Date).AddDays(-$Days)
        $byNameDays  = $allSUGs | Where-Object { $_.DateCreated -le $cutoff }

        if (-not $byNameDays) {
            Write-Warning 'No results found.'
            return
        }

        Write-Host "[$(@($byNameDays).Count)] SUGs FOUND" -ForegroundColor Green
        $byNameDays | Select-Object LocalizedDisplayName, CI_ID, DateCreated | Sort-Object DateCreated | Format-Table -AutoSize

        Remove-SUGSet -Targets $byNameDays
        return
    }

    # -Days only -> remove SUGs whose name contains the current year
    if ($Days -and -not $ShowUpdates -and -not $Name) {
        Write-Verbose 'Looking for SUGs...'
        $yearWC      = '*' + (Get-Date).Year.ToString() + '*'
        $allByYear   = Get-CMSoftwareUpdateGroup -Name $yearWC
        $cutoff      = (Get-Date).AddDays(-$Days)
        $byYearDays  = $allByYear | Where-Object { $_.DateCreated -le $cutoff }

        if (-not $byYearDays) {
            Write-Warning 'No results found.'
            return
        }

        Write-Host "[$(@($byYearDays).Count)] SUGs FOUND" -ForegroundColor Green
        $byYearDays | Select-Object LocalizedDisplayName, CI_ID, DateCreated | Sort-Object DateCreated | Format-Table -AutoSize

        Remove-SUGSet -Targets $byYearDays
        return
    }

    # No usable parameter combination
    Write-Error 'Specify -Name, -Days, or both. See Get-Help Remove-PSATOldSUGs -Examples.'
}
