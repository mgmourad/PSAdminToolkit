function Get-PSATWin11ReadinessInfo {
<#
.SYNOPSIS
    Returns Windows 11 hardware-readiness information for devices in a
    ConfigMgr collection, joined with system and user metadata.

.DESCRIPTION
    Queries the SMS_Win11Readiness class (populated by the built-in 'Windows 11
    Readiness' client setting + HW inventory extensions) joined against the
    target collection's membership view, with optional scoping by readiness
    tier, hostname, or username.

    Results project to a single row per device with Hostname, IsWin11Compatible,
    HasClient, Username, Department (resolved via a second SMS_R_User lookup),
    OS build, LastActive, Model, and Description.

    The original NTTA implementation hardcoded the SCCM server, namespace, and
    the 'All Systems' collection ID. All three are now parameterized (with the
    first two coming from Initialize-PSAdminToolkit state) so the function is
    portable across ConfigMgr hierarchies.

.PARAMETER CompatibilityStatus
    One of 'Compatible', 'Incompatible', or 'All'. Translates to the
    SMS_Win11Readiness.UpgExu tier filter ('Green' / 'Red','Orange' / all).

.PARAMETER HostName
    Single device name to scope the query to.

.PARAMETER UserName
    Single primary-user sAMAccountName to scope the query to.

.PARAMETER ScopeCollectionID
    Collection ID used as the membership anchor. Defaults to 'SMS00001'
    (the built-in 'All Systems' collection).

.EXAMPLE
    PS> Get-PSATWin11ReadinessInfo -CompatibilityStatus Incompatible

    Returns every Red/Orange device in All Systems.

.EXAMPLE
    PS> Get-PSATWin11ReadinessInfo -HostName 'LAP-01234'

    Returns the readiness row for a single device.

.NOTES
    Engine   : Windows PowerShell 5.1 (Desktop)
    WMI only : Uses Get-WmiObject against the SMS provider namespace.
    State    : Requires Initialize-PSAdminToolkit so $script:CMServer and
               $script:SMSNS are populated.
#>
    [CmdletBinding(DefaultParameterSetName = 'ByReadinessState')]
    param(
        [Parameter(Mandatory = $true, ParameterSetName = 'ByReadinessState')]
        [ValidateSet('Compatible', 'Incompatible', 'All')]
        [string] $CompatibilityStatus,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByHostName')]
        [ValidateNotNullOrEmpty()]
        [string] $HostName,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByUserName')]
        [ValidateNotNullOrEmpty()]
        [string] $UserName,

        [ValidateNotNullOrEmpty()]
        [string] $ScopeCollectionID = 'SMS00001'
    )

    if (-not $script:PSAdminToolkitInitialized) {
        throw 'PSAdminToolkit is not initialized. Run Initialize-PSAdminToolkit before calling this function.'
    }

    $tier =
        switch ($CompatibilityStatus) {
            'Compatible'   { "'Green'" }
            'Incompatible' { "'Red','Orange'" }
            'All'          { "'Red','Orange','Green'" }
            default        { "'Red','Orange','Green'" }
        }

    $query =
        switch ($PSCmdlet.ParameterSetName) {
            'ByReadinessState' {
@"
SELECT * FROM SMS_CM_RES_COLL_$ScopeCollectionID
INNER JOIN SMS_Win11Readiness             ON SMS_Win11Readiness.ResourceID = SMS_CM_RES_COLL_$ScopeCollectionID.ResourceID
LEFT  JOIN SMS_G_system_Computer_System   ON SMS_G_system_Computer_System.Name = SMS_CM_RES_COLL_$ScopeCollectionID.Name
LEFT  JOIN SMS_R_System                   ON SMS_R_System.Name = SMS_CM_RES_COLL_$ScopeCollectionID.Name
WHERE SMS_Win11Readiness.CollectionID = '$ScopeCollectionID'
  AND SMS_Win11Readiness.UpgExu IN ($tier)
  AND SMS_CM_RES_COLL_$ScopeCollectionID.IsVirtualMachine != '1'
"@
            }
            'ByHostName' {
@"
SELECT * FROM SMS_CM_RES_COLL_$ScopeCollectionID
INNER JOIN SMS_Win11Readiness             ON SMS_Win11Readiness.ResourceID = SMS_CM_RES_COLL_$ScopeCollectionID.ResourceID
LEFT  JOIN SMS_G_system_Computer_System   ON SMS_G_system_Computer_System.Name = SMS_CM_RES_COLL_$ScopeCollectionID.Name
LEFT  JOIN SMS_R_System                   ON SMS_R_System.Name = SMS_CM_RES_COLL_$ScopeCollectionID.Name
WHERE SMS_Win11Readiness.CollectionID = '$ScopeCollectionID'
  AND SMS_CM_RES_COLL_$ScopeCollectionID.Name = '$HostName'
  AND SMS_CM_RES_COLL_$ScopeCollectionID.IsVirtualMachine != '1'
"@
            }
            'ByUserName' {
@"
SELECT * FROM SMS_CM_RES_COLL_$ScopeCollectionID
INNER JOIN SMS_Win11Readiness             ON SMS_Win11Readiness.ResourceID = SMS_CM_RES_COLL_$ScopeCollectionID.ResourceID
LEFT  JOIN SMS_G_system_Computer_System   ON SMS_G_system_Computer_System.Name = SMS_CM_RES_COLL_$ScopeCollectionID.Name
LEFT  JOIN SMS_R_System                   ON SMS_R_System.Name = SMS_CM_RES_COLL_$ScopeCollectionID.Name
WHERE SMS_Win11Readiness.CollectionID = '$ScopeCollectionID'
  AND SMS_CM_RES_COLL_$ScopeCollectionID.UserName = '$UserName'
  AND SMS_CM_RES_COLL_$ScopeCollectionID.IsVirtualMachine != '1'
"@
            }
        }

    Write-Verbose 'Gathering Win11 readiness rows...'
    try {
        $results = Get-WmiObject -ComputerName $script:CMServer `
                                 -Namespace   $script:SMSNS `
                                 -Query       $query `
                                 -ErrorAction Stop
    }
    catch {
        Write-Error "WMI query failed: $($_.Exception.Message)"
        return
    }

    if (-not $results) {
        Write-Verbose 'No readiness rows matched.'
        return
    }
    Write-Verbose ("Results: {0}" -f @($results).Count)

    # Resolve departments for the primary users in one round-trip.
    $userList = @($results |
                  ForEach-Object { $_."SMS_CM_RES_COLL_$ScopeCollectionID".UserName } |
                  Where-Object { $_ } |
                  Select-Object -Unique)

    $userLookup = @{}
    if ($userList.Count -gt 0) {
        $userFilter = ($userList | ForEach-Object { "'$_'" }) -join ','
        try {
            $allUsers = Get-WmiObject -ComputerName $script:CMServer `
                                      -Namespace   $script:SMSNS `
                                      -Class       'SMS_R_User' `
                                      -Filter      "UserName IN ($userFilter)" `
                                      -ErrorAction Stop
            foreach ($u in $allUsers) { $userLookup[$u.UserName] = $u.Department }
        }
        catch {
            Write-Verbose "User-department enrichment failed: $($_.Exception.Message)"
        }
    }

    foreach ($r in $results) {
        $coll  = $r."SMS_CM_RES_COLL_$ScopeCollectionID"
        $rdns  = $r.SMS_Win11Readiness
        $sys   = $r.SMS_R_System
        $ccs   = $r.SMS_G_system_Computer_System

        $isCompatible =
            switch ($rdns.UpgExu) {
                'Green' { $true }
                default { $false }
            }

        $lastActive = $null
        if ($coll.LastActiveTime) {
            try { $lastActive = $r.ConvertToDateTime($coll.LastActiveTime) }
            catch { Write-Verbose "LastActiveTime parse failed for $($coll.Name)" }
        }

        [pscustomobject][ordered]@{
            Hostname          = $coll.Name
            IsWin11Compatible = $isCompatible
            HasClient         = $coll.IsClient
            Username          = $coll.UserName
            Department        = $userLookup[$coll.UserName]
            OS                = $coll.DeviceOSBuild
            LastActive        = $lastActive
            Model             = $ccs.Model
            Description       = $sys.Description
        }
    }
}
