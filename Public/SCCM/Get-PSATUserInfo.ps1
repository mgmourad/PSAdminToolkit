function Get-PSATUserInfo {
<#
.SYNOPSIS
    Queries the SCCM SMS_R_User class for one or more matching user accounts.

.DESCRIPTION
    Issues a WQL query against SMS_R_User on the SMS provider, filtered by one
    of five criteria (Username, full name LIKE, Department LIKE, Title LIKE,
    Manager LIKE). Returns a normalized object with first-name-first display
    names, parsed out of the AD distinguished-name shaped FullUserName /
    Manager fields that ConfigMgr stores.

    The original NTTA implementation had a duplicate $ByUsername hash assignment
    and used Write-Host for the no-result branch. Both cleaned up here.

.PARAMETER Username
    Exact match against SMS_R_User.UserName (sAMAccountName style).

.PARAMETER User
    LIKE match against SMS_R_User.FullUserName.

.PARAMETER Department
    LIKE match against SMS_R_User.Department.

.PARAMETER Title
    LIKE match against SMS_R_User.Title.

.PARAMETER Manager
    LIKE match against SMS_R_User.Manager (note: ConfigMgr stores this as a
    distinguished-name fragment, e.g. 'CN=Lastname Firstname,OU=...').

.EXAMPLE
    PS> Get-PSATUserInfo -Username 'jdoe'

    Exact-match a single account.

.EXAMPLE
    PS> Get-PSATUserInfo -Department 'Information Technology'

    Returns every IT user.

.NOTES
    Engine   : Windows PowerShell 5.1 (Desktop)
    WMI only : Uses Get-WmiObject against the SMS provider namespace.
    State    : Requires Initialize-PSAdminToolkit so $script:CMServer and
               $script:SMSNS are populated.
#>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, ParameterSetName = 'ByUsername')]
        [ValidateNotNullOrEmpty()]
        [string] $Username,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByUser')]
        [ValidateNotNullOrEmpty()]
        [string] $User,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByDepartment')]
        [ValidateNotNullOrEmpty()]
        [string] $Department,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByTitle')]
        [ValidateNotNullOrEmpty()]
        [string] $Title,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByManager')]
        [ValidateNotNullOrEmpty()]
        [string] $Manager
    )

    if (-not $script:PSAdminToolkitInitialized) {
        throw 'PSAdminToolkit is not initialized. Run Initialize-PSAdminToolkit before calling this function.'
    }

    $query =
        switch ($PSCmdlet.ParameterSetName) {
            'ByUsername'   { "SELECT * FROM SMS_R_User WHERE UserName = '$Username'" }
            'ByUser'       { "SELECT * FROM SMS_R_User WHERE FullUserName LIKE '%$User%'" }
            'ByDepartment' { "SELECT * FROM SMS_R_User WHERE Department LIKE '%$Department%'" }
            'ByTitle'      { "SELECT * FROM SMS_R_User WHERE Title LIKE '%$Title%'" }
            'ByManager'    { "SELECT * FROM SMS_R_User WHERE Manager LIKE '%$Manager%'" }
        }

    Write-Verbose "WQL: $query"

    try {
        $results = Get-WmiObject -ComputerName $script:CMServer `
                                 -Namespace   $script:SMSNS `
                                 -Query       $query `
                                 -ErrorAction Stop
    }
    catch {
        Write-Error "WMI query failed against '$script:CMServer': $($_.Exception.Message)"
        return
    }

    if (-not $results) {
        Write-Verbose 'No matching users.'
        return
    }

    foreach ($r in $results) {
        $managerDisplay = $null
        if ($r.Manager) {
            # ConfigMgr stores Manager as something like 'CN=Smith John,OU=Users,...'.
            # Pull just the CN= component, strip the prefix, then split last/first.
            $cn = ($r.Manager -split ',' | Where-Object { $_ -match '^CN=' } | Select-Object -First 1)
            if ($cn) {
                $cnValue = $cn -replace '^CN=', ''
                $parts   = $cnValue -split '\s+', 2
                if ($parts.Count -eq 2) {
                    $managerDisplay = "$($parts[1]) $($parts[0])"
                }
                else {
                    $managerDisplay = $cnValue
                }
            }
        }

        # FullUserName in SCCM is typically 'Lastname, Firstname'.
        $userDisplay = $r.FullUserName
        if ($userDisplay -and $userDisplay.Contains(',')) {
            $bits = $userDisplay -split ',\s*', 2
            if ($bits.Count -eq 2) {
                $userDisplay = "$($bits[1]) $($bits[0])"
            }
        }

        [pscustomobject][ordered]@{
            User       = $userDisplay
            Username   = $r.UserName
            Department = $r.Department
            Title      = $r.Title
            Manager    = $managerDisplay
        }
    }
}
