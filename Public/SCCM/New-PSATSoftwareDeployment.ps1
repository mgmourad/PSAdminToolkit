function New-PSATSoftwareDeployment {
<#
.SYNOPSIS
    Interactive wizard that deploys an existing MECM/SCCM Application to a
    device collection (existing or newly created direct-membership
    collection), with optional content distribution and scheduling presets.

.DESCRIPTION
    Guides the operator through a consistent set of decisions and then
    creates an Application Deployment via New-CMApplicationDeployment.

    Stages:
      0. Verifies a CMSite PSDrive is available.
      1. Pick Application (partial-name search + numbered list).
      2. Pick target device collection, OR create a new direct-membership
         collection (paste hostnames or supply a single-column CSV).
      3. Optional content distribution to a DP Group or a single DP.
      4. Deployment purpose: Available or Required.
      5. Schedule preset (Immediately / Today 6 PM / Tomorrow 6 AM / etc.)
         or custom date/time.
      6. Poll until the deployment becomes visible via query, then print a
         summary.

    All state-changing calls are Microsoft ConfigurationManager module
    cmdlets (New-CMDeviceCollection, Add-CMDeviceCollectionDirectMembershipRule,
    Start-CMContentDistribution, New-CMApplicationDeployment, etc.) and have
    been kept intact.

    SupportsShouldProcess is enabled so individual side-effects can be skipped
    with -WhatIf.

.EXAMPLE
    PS> New-PSATSoftwareDeployment

    Runs the deployment wizard interactively.

.EXAMPLE
    PS> New-PSATSoftwareDeployment -Verbose

    Same wizard with verbose progress output.

.NOTES
    Engine   : Windows PowerShell 5.1 (Desktop)
    External : Requires the ConfigurationManager module loaded and a
               CMSite PSDrive established. RBAC to read applications /
               collections, create collections (optional), distribute
               content (optional), and create application deployments.
#>
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
    param()

    # Stage 0 - CM context sanity check
    $cmDrive = Get-PSDrive -PSProvider CMSite -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $cmDrive) {
        Write-Error 'CMSite PSDrive not found. Launch in the MECM console PowerShell context.'
        return
    }

    # Stage 1 - Resolve Application
    Write-Host 'Enter application name (full or partial). We will search and you will pick from a list.' -ForegroundColor Yellow
    $appInput = Read-Host 'Application Name '
    while ([string]::IsNullOrWhiteSpace($appInput)) {
        Write-Warning 'App name cannot be empty.'
        $appInput = Read-Host 'Application Name '
    }

    $apps = Get-CMApplication -Name ('*{0}*' -f $appInput) | Sort-Object LocalizedDisplayName
    if (-not $apps) {
        Write-Warning "No applications found matching: $appInput"
        return
    }

    Write-Host ''
    Write-Host 'Select Application:' -ForegroundColor Cyan
    $appList = @()
    $i = 1
    foreach ($a in $apps) {
        $appList += $a
        Write-Host ('{0}) {1}' -f $i, $a.LocalizedDisplayName)
        $i++
    }

    $appChoice = Read-Host 'Pick a number '
    while (-not ($appChoice -as [int]) -or [int]$appChoice -lt 1 -or [int]$appChoice -gt $appList.Count) {
        Write-Warning 'Invalid selection.'
        $appChoice = Read-Host 'Pick a number '
    }

    $app     = $appList[[int]$appChoice - 1]
    $appName = $app.LocalizedDisplayName
    Write-Host ''
    Write-Host ("Selected Application: {0}" -f $appName) -ForegroundColor Green

    # Stage 2 - Target Collection
    Write-Host ''
    Write-Host 'Collection options:' -ForegroundColor Yellow
    Write-Host '1) Use existing DEVICE collection'
    Write-Host '2) Create NEW DEVICE collection (Direct Membership only)'
    $collMode = Read-Host 'Choose 1 or 2 '
    while ($collMode -notin @('1','2')) {
        Write-Warning 'Invalid choice.'
        $collMode = Read-Host 'Choose 1 or 2 '
    }

    $collection = $null

    if ($collMode -eq '1') {
        Write-Host ''
        Write-Host 'Enter DEVICE collection name (full or partial).' -ForegroundColor Yellow
        $collInput = Read-Host 'Collection Name '
        while ([string]::IsNullOrWhiteSpace($collInput)) {
            Write-Warning 'Collection name cannot be empty.'
            $collInput = Read-Host 'Collection Name '
        }

        $colls = Get-CMDeviceCollection -Name ('*{0}*' -f $collInput) | Sort-Object Name
        if (-not $colls) {
            Write-Warning "No device collections found matching: $collInput"
            return
        }

        Write-Host ''
        Write-Host 'Select Device Collection:' -ForegroundColor Cyan
        $collList = @()
        $i = 1
        foreach ($c in $colls) {
            $collList += $c
            Write-Host ('{0}) {1}  [{2}]' -f $i, $c.Name, $c.CollectionID)
            $i++
        }

        $collChoice = Read-Host 'Pick a number '
        while (-not ($collChoice -as [int]) -or [int]$collChoice -lt 1 -or [int]$collChoice -gt $collList.Count) {
            Write-Warning 'Invalid selection.'
            $collChoice = Read-Host 'Pick a number '
        }
        $collection = $collList[[int]$collChoice - 1]
    }
    else {
        # 2B - Create new device collection
        Write-Host ''
        Write-Host 'Enter NEW DEVICE collection name:' -ForegroundColor Yellow
        $newCollName = Read-Host 'New Collection Name '
        while ([string]::IsNullOrWhiteSpace($newCollName)) {
            Write-Warning 'New collection name cannot be empty.'
            $newCollName = Read-Host 'New Collection Name '
        }

        Write-Host ''
        Write-Host 'Enter LIMITING collection name (full or partial).' -ForegroundColor Yellow
        $limitInput = Read-Host 'Limiting Collection '
        while ([string]::IsNullOrWhiteSpace($limitInput)) {
            Write-Warning 'Limiting collection cannot be empty.'
            $limitInput = Read-Host 'Limiting Collection '
        }

        $limits = Get-CMDeviceCollection -Name ('*{0}*' -f $limitInput) | Sort-Object Name
        if (-not $limits) {
            Write-Warning "No limiting collections found matching: $limitInput"
            return
        }

        Write-Host ''
        Write-Host 'Select Limiting Collection:' -ForegroundColor Cyan
        $limitList = @()
        $i = 1
        foreach ($l in $limits) {
            $limitList += $l
            Write-Host ('{0}) {1}  [{2}]' -f $i, $l.Name, $l.CollectionID)
            $i++
        }

        $limitChoice = Read-Host 'Pick a number '
        while (-not ($limitChoice -as [int]) -or [int]$limitChoice -lt 1 -or [int]$limitChoice -gt $limitList.Count) {
            Write-Warning 'Invalid selection.'
            $limitChoice = Read-Host 'Pick a number '
        }
        $limitingCollection = $limitList[[int]$limitChoice - 1]

        # Hostname input
        Write-Host ''
        Write-Host 'Hostname input options:' -ForegroundColor Yellow
        Write-Host '1) Paste hostnames (comma/space/newline separated)'
        Write-Host '2) Provide CSV path (one column only)'
        $hnMode = Read-Host 'Choose 1 or 2 '
        while ($hnMode -notin @('1','2')) {
            Write-Warning 'Invalid choice.'
            $hnMode = Read-Host 'Choose 1 or 2 '
        }

        $raw = @()
        if ($hnMode -eq '1') {
            Write-Host ''
            Write-Host 'Paste hostnames. Press ENTER on a blank line to finish.' -ForegroundColor Yellow
            while ($true) {
                $line = Read-Host
                if ([string]::IsNullOrWhiteSpace($line)) { break }
                $raw += $line
            }
        }
        else {
            Write-Host ''
            Write-Host 'Enter full CSV path. CSV must contain ONE column of hostnames.' -ForegroundColor Yellow
            $csvPath = Read-Host 'CSV Path '
            while (-not (Test-Path -LiteralPath $csvPath)) {
                Write-Warning 'Path not found.'
                $csvPath = Read-Host 'CSV Path '
            }
            $rows = Import-Csv -Path $csvPath
            foreach ($r in $rows) {
                foreach ($p in $r.PSObject.Properties) {
                    if (-not [string]::IsNullOrWhiteSpace($p.Value)) {
                        $raw += [string]$p.Value
                    }
                }
            }
        }

        $hostnames = ($raw -join "`n") -split '[,\s]+' |
            ForEach-Object { $_.Trim() } |
            Where-Object { -not [string]::IsNullOrWhiteSpace($_) } |
            Sort-Object -Unique

        if (-not $hostnames -or @($hostnames).Count -eq 0) {
            Write-Error 'No hostnames provided. Aborting.'
            return
        }
        Write-Host ("Hostnames parsed: {0}" -f @($hostnames).Count) -ForegroundColor Green

        if (-not $PSCmdlet.ShouldProcess($newCollName, 'Create device collection and add direct-membership rules')) {
            return
        }

        try {
            Write-Host ("Creating device collection: {0}" -f $newCollName) -ForegroundColor Yellow
            $newColl = New-CMDeviceCollection -Name $newCollName `
                                              -LimitingCollectionId $limitingCollection.CollectionID `
                                              -ErrorAction Stop

            $resolved   = @()
            $unresolved = @()
            foreach ($hn in $hostnames) {
                $dev = Get-CMDevice -Name $hn -ErrorAction SilentlyContinue
                if ($dev) { $resolved += $dev } else { $unresolved += $hn }
            }

            if (@($resolved).Count -eq 0) {
                Write-Error 'None of the hostnames resolved to CM devices. Aborting.'
                return
            }

            foreach ($d in $resolved) {
                Add-CMDeviceCollectionDirectMembershipRule -CollectionId $newColl.CollectionID `
                                                           -ResourceId  $d.ResourceID | Out-Null
            }

            if (@($unresolved).Count -gt 0) {
                Write-Warning ('Unresolved hostnames: {0}' -f ($unresolved -join ', '))
            }

            try {
                Invoke-CMDeviceCollectionUpdate -CollectionId $newColl.CollectionID | Out-Null
            }
            catch {
                Write-Verbose ('Could not trigger membership update: {0}' -f $_.Exception.Message)
            }

            $collection = Get-CMDeviceCollection -Id $newColl.CollectionID
            Write-Host ("Created collection: {0} [{1}]" -f $collection.Name, $collection.CollectionID) -ForegroundColor Green
        }
        catch {
            Write-Error "Error creating collection or membership rules: $($_.Exception.Message)"
            return
        }
    }

    Write-Host ''
    Write-Host ("Target Collection: {0} [{1}]" -f $collection.Name, $collection.CollectionID) -ForegroundColor Green

    # Stage 3 - Content distribution
    try {
        $siteDrive = Get-PSDrive -PSProvider CMSite -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($siteDrive) { Set-Location ('{0}:' -f $siteDrive.Name) }
    }
    catch { }

    $doDist = Read-Host 'Distribute content now? [Y/N] '
    if ($doDist -match '^(Y|y)$') {
        try {
            Write-Host ''
            Write-Host 'Distribution target type:' -ForegroundColor Yellow
            Write-Host '1) Distribution Point Group (recommended)'
            Write-Host '2) Single Distribution Point'
            $distType = Read-Host 'Choose 1 or 2 '
            while ($distType -notin @('1','2')) {
                Write-Warning 'Invalid choice.'
                $distType = Read-Host 'Choose 1 or 2 '
            }

            if ($distType -eq '1') {
                $dpGroupsRaw = Get-CMDistributionPointGroup -ErrorAction Stop
                if (-not $dpGroupsRaw) {
                    Write-Warning 'No Distribution Point Groups were returned.'
                    return
                }

                $dpGroups = $dpGroupsRaw | ForEach-Object {
                    $n = $null
                    if ($_.Name)                       { $n = $_.Name }
                    elseif ($_.GroupName)              { $n = $_.GroupName }
                    elseif ($_.LocalizedDisplayName)   { $n = $_.LocalizedDisplayName }
                    if ($n) { [pscustomobject]@{ Name = $n; Raw = $_ } }
                } | Sort-Object Name -Unique

                if (-not $dpGroups) {
                    Write-Warning 'DP Groups exist, but no printable Name property was found.'
                    return
                }

                Write-Host ("DP Groups found: {0}" -f @($dpGroups).Count) -ForegroundColor Green
                $filter = Read-Host 'Optional: part of the DP Group name to filter (or Enter to show all)'
                if (-not [string]::IsNullOrWhiteSpace($filter)) {
                    $dpGroups = $dpGroups | Where-Object { $_.Name -like ('*{0}*' -f $filter) }
                }
                if (-not $dpGroups) {
                    Write-Warning 'No DP Groups matched your filter.'
                    return
                }

                Write-Host ''
                Write-Host 'Select Distribution Point Group:' -ForegroundColor Cyan
                $i = 1
                foreach ($g in $dpGroups) {
                    Write-Host ('{0}) {1}' -f $i, $g.Name)
                    $i++
                }
                $pick = Read-Host 'Pick a number '
                while (-not ($pick -as [int]) -or [int]$pick -lt 1 -or [int]$pick -gt @($dpGroups).Count) {
                    Write-Warning 'Invalid selection.'
                    $pick = Read-Host 'Pick a number '
                }
                $selectedGroupName = @($dpGroups)[[int]$pick - 1].Name

                if ($PSCmdlet.ShouldProcess("$appName -> $selectedGroupName", 'Start-CMContentDistribution (DP Group)')) {
                    try {
                        Start-CMContentDistribution -ApplicationName $appName `
                                                    -DistributionPointGroupName $selectedGroupName `
                                                    -ErrorAction Stop
                        Write-Host 'Distribution triggered to DP Group.' -ForegroundColor Green
                    }
                    catch {
                        $msg = $_.Exception.Message
                        if ($msg -match 'No content destination was found' -or $msg -match 'already been distributed') {
                            Write-Warning 'Content may already be distributed. Continuing.'
                        }
                        else { throw }
                    }
                }
            }
            else {
                $dpsRaw = Get-CMDistributionPoint -ErrorAction Stop
                if (-not $dpsRaw) {
                    Write-Warning 'No Distribution Points were returned.'
                    return
                }

                $dps = $dpsRaw | ForEach-Object {
                    $n = $null
                    if ($_.ServerName)        { $n = $_.ServerName }
                    elseif ($_.Name)          { $n = $_.Name }
                    elseif ($_.NetworkOSPath) { $n = ($_.NetworkOSPath -replace '^\\\\','' -replace '\\.*$','') }
                    if ($n) { [pscustomobject]@{ Name = $n; Raw = $_ } }
                } | Sort-Object Name -Unique

                if (-not $dps) {
                    Write-Warning 'DPs exist, but no printable ServerName/Name/NetworkOSPath was found.'
                    return
                }

                Write-Host ("DPs found: {0}" -f @($dps).Count) -ForegroundColor Green
                $filter = Read-Host 'Optional: part of the DP name to filter (or Enter to show all)'
                if (-not [string]::IsNullOrWhiteSpace($filter)) {
                    $dps = $dps | Where-Object { $_.Name -like ('*{0}*' -f $filter) }
                }
                if (-not $dps) {
                    Write-Warning 'No DPs matched your filter.'
                    return
                }

                Write-Host ''
                Write-Host 'Select Distribution Point:' -ForegroundColor Cyan
                $i = 1
                foreach ($d in $dps) {
                    Write-Host ('{0}) {1}' -f $i, $d.Name)
                    $i++
                }
                $pick = Read-Host 'Pick a number '
                while (-not ($pick -as [int]) -or [int]$pick -lt 1 -or [int]$pick -gt @($dps).Count) {
                    Write-Warning 'Invalid selection.'
                    $pick = Read-Host 'Pick a number '
                }
                $selectedDpName = @($dps)[[int]$pick - 1].Name

                if ($PSCmdlet.ShouldProcess("$appName -> $selectedDpName", 'Start-CMContentDistribution (DP)')) {
                    try {
                        Start-CMContentDistribution -ApplicationName $appName `
                                                    -DistributionPointName $selectedDpName `
                                                    -ErrorAction Stop
                        Write-Host 'Distribution triggered to DP.' -ForegroundColor Green
                    }
                    catch {
                        $msg = $_.Exception.Message
                        if ($msg -match 'No content destination was found' -or $msg -match 'already been distributed') {
                            Write-Warning 'Content may already be distributed. Continuing.'
                        }
                        else { throw }
                    }
                }
            }
        }
        catch {
            Write-Error "Distribution error: $($_.Exception.Message)"
        }
    }
    else {
        Write-Verbose 'Skipping distribution (per user choice).'
    }

    # Stage 4 - Deployment purpose
    Write-Host ''
    Write-Host 'Deployment purpose:' -ForegroundColor Yellow
    Write-Host '1) Available'
    Write-Host '2) Required'
    $purposeChoice = Read-Host 'Choose 1 or 2 '
    while ($purposeChoice -notin @('1','2')) {
        Write-Warning 'Invalid choice.'
        $purposeChoice = Read-Host 'Choose 1 or 2 '
    }
    $deployPurpose = if ($purposeChoice -eq '1') { 'Available' } else { 'Required' }

    Write-Host ''
    Write-Host 'Schedule presets:' -ForegroundColor Yellow
    Write-Host '1) Immediately'
    Write-Host '2) Today at 6:00 PM'
    Write-Host '3) Tomorrow at 6:00 AM'
    Write-Host '4) Tomorrow at 6:00 PM'
    Write-Host '5) Next Monday at 6:00 AM'
    Write-Host '6) Next Friday at 6:00 PM'
    Write-Host '7) Custom (enter date/time: 2025-12-20 18:00)'
    $schedChoice = Read-Host 'Choose 1-7 '
    while ($schedChoice -notin @('1','2','3','4','5','6','7')) {
        Write-Warning 'Invalid choice.'
        $schedChoice = Read-Host 'Choose 1-7 '
    }

    $now = Get-Date
    $targetTime =
        switch ($schedChoice) {
            '1' { $now }
            '2' { Get-Date -Hour 18 -Minute 0 -Second 0 }
            '3' { (Get-Date).Date.AddDays(1).AddHours(6) }
            '4' { (Get-Date).Date.AddDays(1).AddHours(18) }
            '5' {
                $d = (Get-Date).Date
                while ($d.DayOfWeek -ne 'Monday') { $d = $d.AddDays(1) }
                $d.AddHours(6)
            }
            '6' {
                $d = (Get-Date).Date
                while ($d.DayOfWeek -ne 'Friday') { $d = $d.AddDays(1) }
                $d.AddHours(18)
            }
            '7' {
                $rawDt = Read-Host 'Enter date/time '
                try   { [datetime]::Parse($rawDt) }
                catch { Write-Error 'Invalid date/time format. Aborting.'; return }
            }
        }

    Write-Host ''
    Write-Host ("Deployment: {0} at {1}" -f $deployPurpose, $targetTime) -ForegroundColor Green

    # Stage 5 - Create Deployment
    if (-not $PSCmdlet.ShouldProcess("$appName -> $($collection.Name)", "New-CMApplicationDeployment ($deployPurpose)")) {
        return
    }

    try {
        Write-Host ("Creating deployment for '{0}' to '{1}'..." -f $appName, $collection.Name) -ForegroundColor Yellow
        if ($deployPurpose -eq 'Available') {
            New-CMApplicationDeployment -Name $appName `
                                        -CollectionName   $collection.Name `
                                        -DeployAction     'Install' `
                                        -DeployPurpose    'Available' `
                                        -AvailableDateTime $targetTime `
                                        -ErrorAction      Stop | Out-Null
        }
        else {
            # MVP approach: Available now, Deadline at chosen time
            New-CMApplicationDeployment -Name $appName `
                                        -CollectionName   $collection.Name `
                                        -DeployAction     'Install' `
                                        -DeployPurpose    'Required' `
                                        -AvailableDateTime (Get-Date) `
                                        -DeadlineDateTime  $targetTime `
                                        -ErrorAction      Stop | Out-Null
        }
        Write-Host 'Deployment creation invoked.' -ForegroundColor Green
    }
    catch {
        Write-Error "Error creating deployment: $($_.Exception.Message)"
        return
    }

    # Stage 6 - Validation loop
    Write-Verbose 'Waiting for deployment to show up in queries...'
    $sleepSeconds = 10
    $maxAttempts  = 30
    $attempt      = 1
    $found        = $false

    while ($attempt -le $maxAttempts -and -not $found) {
        try {
            $deps = Get-CMApplicationDeployment -CollectionName $collection.Name -ErrorAction SilentlyContinue
            if ($deps) {
                $match = $deps | Where-Object { $_.SoftwareName -eq $appName -or $_.ApplicationName -eq $appName }
                if ($match) { $found = $true; break }
            }
        }
        catch { }
        Start-Sleep -Seconds $sleepSeconds
        $attempt++
    }

    if ($found) {
        Write-Host 'Deployment is now visible via query.' -ForegroundColor Green
    }
    else {
        Write-Warning 'Deployment not visible via query yet. This can be normal. Verify in MECM console.'
    }

    Write-Host ''
    Write-Host 'Summary:' -ForegroundColor Cyan
    Write-Host ("  Application : {0}" -f $appName)
    Write-Host ("  Collection  : {0}" -f $collection.Name)
    Write-Host ("  Purpose     : {0}" -f $deployPurpose)
    Write-Host ("  Time        : {0}" -f $targetTime)
}
