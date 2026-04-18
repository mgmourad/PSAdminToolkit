function Get-PSATDeviceCollectionMembers {
<#
.SYNOPSIS
    Returns members of an SCCM device collection.

.DESCRIPTION
    Queries the SMS_CM_RES_COLL_<CollectionID> class for a given collection
    and emits one row per device with commonly needed status fields. Accepts
    a CollectionID directly, or a CollectionName substring which presents an
    interactive numbered menu for collection selection.

    Requires Initialize-PSAdminToolkit to have been called so that
    $script:CMServer and $script:SMSNS are populated.

.PARAMETER CollectionID
    Exact CollectionID to query directly, no user prompt.

.PARAMETER CollectionName
    Substring of a collection name. A numbered menu of matches is displayed
    and the selected collection is then queried.

.EXAMPLE
    PS> Get-PSATDeviceCollectionMembers -CollectionID 'P0100600'

    Returns every member of collection P0100600.

.EXAMPLE
    PS> Get-PSATDeviceCollectionMembers -CollectionName 'Windows 11'

    Displays a menu of matching collections and returns the members of the
    chosen collection.

.NOTES
    Engine   : Windows PowerShell 5.1 (Desktop)
    WMI only : Uses Get-WmiObject; no CIM cmdlets.
#>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, ParameterSetName = 'ByCollectionID')]
        [ValidateNotNullOrEmpty()]
        [string] $CollectionID,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByCollectionName')]
        [ValidateNotNullOrEmpty()]
        [string] $CollectionName
    )

    if (-not $script:PSAdminToolkitInitialized) {
        throw 'PSAdminToolkit is not initialized. Run Initialize-PSAdminToolkit before calling this function.'
    }

    if ($PSCmdlet.ParameterSetName -eq 'ByCollectionName') {
        Write-Host 'Finding matching device collections...' -ForegroundColor Yellow
        $wild = '*' + $CollectionName + '*'
        $matches = Get-CMDeviceCollection -Name $wild

        if (-not $matches) {
            Write-Warning "No collections matched '$CollectionName'."
            return
        }

        $menu = for ($i = 0; $i -lt $matches.Count; $i++) {
            $coll = $matches[$i]
            [pscustomobject][ordered]@{
                Num            = ('{0:D2}' -f $i)
                CollectionName = $coll.Name
                CollectionID   = $coll.CollectionID
                MemberCount    = $coll.MemberCount
            }
        }
        $menu | Out-Host

        Write-Host 'Enter NUM for desired collection' -ForegroundColor Yellow
        $choice = [int] (Read-Host 'CHOICE [NUM] ')
        $selected    = $matches[$choice]
        $CollectionID = $selected.CollectionID
    }

    $collection = Get-CMDeviceCollection -CollectionID $CollectionID
    if (-not $collection) {
        Write-Warning "No collection with ID '$CollectionID' was found."
        return
    }

    $collClass = 'SMS_CM_RES_COLL_' + $CollectionID
    $query = @"
SELECT Name, UserName, DeviceOSBuild,
IsActive, IsClient, LastActiveTime,
LastClientCheckTime
FROM $collClass
"@

    Write-Host 'Gathering device collection info...' -ForegroundColor Yellow
    $results = Get-WmiObject -ComputerName $script:CMServer `
                             -Namespace    $script:SMSNS `
                             -Query        $query `
                             -ErrorAction  SilentlyContinue

    if (-not $results) {
        Write-Warning 'No members found.'
        return
    }

    $memberCount = ($results | Measure-Object).Count
    Write-Host "[Member Count]      : $memberCount"                           -ForegroundColor Green
    Write-Host "[Collection Name]   : $($collection.Name)"                    -ForegroundColor Green
    Write-Host "[Limiting Collection]: $($collection.LimitToCollectionName)"  -ForegroundColor Green

    foreach ($r in $results) {
        $lastActive      = $null
        $lastClientCheck = $null
        if ($r.LastActiveTime)      { $lastActive      = $r.ConvertToDateTime($r.LastActiveTime) }
        if ($r.LastClientCheckTime) { $lastClientCheck = $r.ConvertToDateTime($r.LastClientCheckTime) }

        [pscustomobject][ordered]@{
            HostName        = $r.Name
            UserName        = $r.UserName
            OsBuild         = $r.DeviceOSBuild
            IsActive        = $r.IsActive
            IsClient        = $r.IsClient
            LastActive      = $lastActive
            LastClientCheck = $lastClientCheck
        }
    }
}
