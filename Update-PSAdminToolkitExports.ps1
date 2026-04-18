<#
.SYNOPSIS
    Auto-syncs the FunctionsToExport entry inside PSAdminToolkit.psd1 by
    recursively scanning every *.ps1 file under Public\.

.DESCRIPTION
    Two behaviors worth calling out:
      1. Recurses through subfolders (Public\SCCM, Public\MDE, Public\Network,
         Public\System) so functions in any domain folder are picked up.
      2. De-duplicates, sorts alphabetically, and writes the block with
         four-space indentation to match the manifest style.

    It does NOT parse function bodies. It relies on the "one function per file,
    filename equals function name" convention, which is enforced in every
    ported function.

    Run this any time you add, remove, or rename a .ps1 file under Public\.
    Safe to re-run; it is idempotent.

.EXAMPLE
    PS> .\Update-PSAdminToolkitExports.ps1

    Scans .\Public\ recursively and rewrites the FunctionsToExport block in
    .\PSAdminToolkit.psd1 based on the .ps1 filenames found.

.NOTES
    Engine   : Windows PowerShell 5.1 (Desktop)
    Scope    : Edits PSAdminToolkit.psd1 in place. Make a git commit first
               if you want a clean diff after running.
#>

[CmdletBinding()]
param()

# ---------------------------------------------------------------------------
# 1. Resolve paths
# ---------------------------------------------------------------------------
$ModuleRoot   = Split-Path -Path $PSCommandPath -Parent
$Psd1Path     = Join-Path -Path $ModuleRoot -ChildPath 'PSAdminToolkit.psd1'
$PublicFolder = Join-Path -Path $ModuleRoot -ChildPath 'Public'

if (-not (Test-Path -Path $Psd1Path)) {
    Write-Host "ERROR: Manifest not found at '$Psd1Path'." -ForegroundColor Red
    return
}
if (-not (Test-Path -Path $PublicFolder)) {
    Write-Host "ERROR: Public folder not found at '$PublicFolder'." -ForegroundColor Red
    return
}

# ---------------------------------------------------------------------------
# 2. Collect function names (file BaseName, recursive, de-duplicated, sorted)
# ---------------------------------------------------------------------------
$FunctionNames = @(
    Get-ChildItem -Path $PublicFolder -Filter '*.ps1' -File -Recurse |
        Select-Object -ExpandProperty BaseName
) |
    Sort-Object -Unique

if ($FunctionNames.Count -eq 0) {
    Write-Host "WARNING: No .ps1 files found under '$PublicFolder'." -ForegroundColor Yellow
    return
}

# ---------------------------------------------------------------------------
# 3. Locate the FunctionsToExport block in the manifest
# ---------------------------------------------------------------------------
$Lines      = Get-Content -Path $Psd1Path
$StartIndex = -1
for ($i = 0; $i -lt $Lines.Count; $i++) {
    if ($Lines[$i].Trim().StartsWith('FunctionsToExport')) {
        $StartIndex = $i
        break
    }
}

if ($StartIndex -lt 0) {
    Write-Host "ERROR: Could not find 'FunctionsToExport' in '$Psd1Path'." -ForegroundColor Red
    return
}

# Walk forward to the closing ')' of the @( ... ) block.
$EndIndex = -1
for ($j = $StartIndex; $j -lt $Lines.Count; $j++) {
    if ($Lines[$j].Trim() -eq ')') {
        $EndIndex = $j
        break
    }
}

if ($EndIndex -lt 0) {
    Write-Host "ERROR: Could not find the closing ')' of FunctionsToExport in '$Psd1Path'." -ForegroundColor Red
    return
}

# Preserve the leading whitespace of the original FunctionsToExport line so we
# do not accidentally un-indent the manifest.
$LeadingWs = ($Lines[$StartIndex] -replace '\S.*$', '')

# ---------------------------------------------------------------------------
# 4. Build the replacement block
# ---------------------------------------------------------------------------
$NewBlock  = @()
$NewBlock += ($LeadingWs + 'FunctionsToExport = @(')
for ($k = 0; $k -lt $FunctionNames.Count; $k++) {
    $Line = "$LeadingWs    '$($FunctionNames[$k])'"
    if ($k -lt ($FunctionNames.Count - 1)) { $Line += ',' }
    $NewBlock += $Line
}
$NewBlock += ($LeadingWs + ')')

# ---------------------------------------------------------------------------
# 5. Splice it back into the manifest and save
# ---------------------------------------------------------------------------
$Head    = if ($StartIndex -gt 0) { $Lines[0..($StartIndex - 1)] } else { @() }
$Tail    = if ($EndIndex -lt ($Lines.Count - 1)) { $Lines[($EndIndex + 1)..($Lines.Count - 1)] } else { @() }
$NewPsd1 = @($Head) + @($NewBlock) + @($Tail)

Set-Content -Path $Psd1Path -Value $NewPsd1 -Encoding UTF8

# ---------------------------------------------------------------------------
# 6. Report
# ---------------------------------------------------------------------------
Write-Host "Updated FunctionsToExport in '$Psd1Path'" -ForegroundColor Green
Write-Host ("Exported {0} function(s):" -f $FunctionNames.Count) -ForegroundColor Cyan
$FunctionNames | ForEach-Object { Write-Host "   -> $_" -ForegroundColor Yellow }
