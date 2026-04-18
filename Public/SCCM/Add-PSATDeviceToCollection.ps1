function Add-PSATDeviceToCollection {
<#
.SYNOPSIS
    Adds a single device to an SCCM collection as a direct-membership rule.

.DESCRIPTION
    Resolves the device's SMS ResourceID by hostname, validates the target
    collection exists, and (if both are found) adds the device as a
    direct-membership rule. Uses native ConfigurationManager cmdlets under
    the hood (Get-CMDevice, Get-CMDeviceCollection,
    Add-CMDeviceCollectionDirectMembershipRule) and therefore requires the
    ConfigurationManager PowerShell module to be loaded and the caller's
    current location to be inside the SCCM PS drive (e.g. 'P01:\').

.PARAMETER CollectionID
    The ConfigMgr CollectionID of the target device collection. Format is
    typically '<SiteCode><8-hex-digits>', e.g. 'P0100123'.

.PARAMETER HostName
    The computer name (NetBIOS or FQDN) of the device to add.

.EXAMPLE
    PS P01:\> Add-PSATDeviceToCollection -CollectionID 'P0100123' -HostName 'LAP-01234'

    Adds LAP-01234 as a direct-membership rule of collection P0100123.

.NOTES
    Engine       : Windows PowerShell 5.1 (Desktop)
    Dependency   : Microsoft ConfigurationManager PowerShell module; the
                   caller must be in the SCCM PS drive before invocation.
    Side-effect  : Writes a new direct-membership rule to ConfigMgr. Re-running
                   with the same inputs is benign (ConfigMgr deduplicates).
#>
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string] $CollectionID,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string] $HostName
    )

    # Calls Get-CMDevice / Get-CMDeviceCollection from Microsoft's
    # ConfigurationManager module. These are native cmdlets, NOT our own
    # PSAT-prefixed wrappers, so no name collision occurs.
    $resourceID = (Get-CMDevice -Name $HostName -ErrorAction SilentlyContinue).ResourceID
    if (-not $resourceID) {
        Write-Warning "ResourceID not found for host '$HostName'. Aborting."
        return
    }
    Write-Verbose "ResourceID $resourceID found for '$HostName'."

    $deviceCollection = Get-CMDeviceCollection -CollectionID $CollectionID -ErrorAction SilentlyContinue
    if (-not $deviceCollection) {
        Write-Warning "Collection '$CollectionID' not found. Aborting."
        return
    }
    Write-Verbose ("Collection '{0}' (members: {1}, limited by: {2})" -f `
        $deviceCollection.Name, $deviceCollection.MemberCount, $deviceCollection.LimitToCollectionName)

    if ($PSCmdlet.ShouldProcess("$HostName -> $($deviceCollection.Name)", 'Add direct-membership rule')) {
        Add-CMDeviceCollectionDirectMembershipRule `
            -CollectionId $CollectionID `
            -ResourceId   $resourceID `
            -ErrorAction  Stop
    }
}
