function Get-PSATSNOWAssetInfo {
<#
.SYNOPSIS
    Queries a ServiceNow asset CSV export and filters by exactly one criterion.

.DESCRIPTION
    Loads a ServiceNow 'u_asset' / 'asset' CSV export (columns typically include
    u_asset_name, assigned_to, assigned_to.department, Model, Location,
    install_status, warranty_expiration, assigned_to.manager.name) and filters
    the rows by one of eight parameter sets.

    Output is projected to a stable, presentation-friendly column set:
    Hostname, Model, Status, User, Department, Location, Warranty, Manager.

    NOTE: the original NTTA version had a latent bug — the ByManager branch
    filtered on $Warranty instead of $Manager. That is corrected here.

.PARAMETER Path
    Path to the ServiceNow CSV export.

.PARAMETER Hostname
    Asset hostname (partial match against u_asset_name).

.PARAMETER User
    Assigned user (partial match against assigned_to).

.PARAMETER Department
    Department (partial match against assigned_to.department).

.PARAMETER Model
    Hardware model identifier (partial match against Model).

.PARAMETER Location
    Physical location (partial match against Location).

.PARAMETER Status
    Install status. One of: In Use, In Maintenance, In Stock, Asset Terminated,
    Released, Pending, Disposed, Missing.

.PARAMETER Warranty
    Warranty expiration text (partial match against warranty_expiration).

.PARAMETER Manager
    Manager name (partial match against assigned_to.manager.name).

.EXAMPLE
    PS> Get-PSATSNOWAssetInfo -Path 'C:\Exports\SNOW_Assets.csv' -Hostname 'LAP-01234'

    Filter by hostname.

.EXAMPLE
    PS> Get-PSATSNOWAssetInfo -Path 'D:\SNOW.csv' -Status 'In Use'

    Filter by exact install status.

.NOTES
    Engine   : Windows PowerShell 5.1 (Desktop)
    Input    : CSV file (UTF-8 or ASCII). Does not touch ServiceNow APIs.
#>
    [CmdletBinding(DefaultParameterSetName = 'ByHostname')]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string] $Path,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByHostname')]
        [ValidateNotNullOrEmpty()]
        [string] $Hostname,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByUser')]
        [ValidateNotNullOrEmpty()]
        [string] $User,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByDepartment')]
        [ValidateNotNullOrEmpty()]
        [string] $Department,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByModel')]
        [ValidateNotNullOrEmpty()]
        [string] $Model,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByLocation')]
        [ValidateNotNullOrEmpty()]
        [string] $Location,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByStatus')]
        [ValidateSet('In Use', 'In Maintenance', 'In Stock', 'Asset Terminated',
                     'Released', 'Pending', 'Disposed', 'Missing')]
        [string] $Status,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByWarranty')]
        [ValidateNotNullOrEmpty()]
        [string] $Warranty,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByManager')]
        [ValidateNotNullOrEmpty()]
        [string] $Manager
    )

    if (-not (Test-Path -LiteralPath $Path)) {
        Write-Error "Unable to find file: '$Path'."
        return
    }

    try {
        $snow = Import-Csv -LiteralPath $Path -ErrorAction Stop
    }
    catch {
        Write-Error "Failed to import CSV '$Path': $($_.Exception.Message)"
        return
    }

    if (-not $snow) {
        Write-Verbose 'CSV imported but contained no rows.'
        return
    }

    $filtered =
        switch ($PSCmdlet.ParameterSetName) {
            'ByHostname'   { $snow | Where-Object { $_.u_asset_name           -match $Hostname }   }
            'ByUser'       { $snow | Where-Object { $_.assigned_to            -match $User }       }
            'ByDepartment' { $snow | Where-Object { $_.'assigned_to.department' -match $Department } }
            'ByModel'      { $snow | Where-Object { $_.Model                  -match $Model }      }
            'ByLocation'   { $snow | Where-Object { $_.Location               -match $Location }   }
            'ByStatus'     { $snow | Where-Object { $_.install_status         -eq    $Status }     }
            'ByWarranty'   { $snow | Where-Object { $_.warranty_expiration    -match $Warranty }   }
            'ByManager'    { $snow | Where-Object { $_.'assigned_to.manager.name' -match $Manager } }
        }

    if (-not $filtered) {
        Write-Verbose "No rows matched for parameter set '$($PSCmdlet.ParameterSetName)'."
        return
    }

    $filtered | Select-Object `
        @{ N = 'Hostname';   E = { $_.u_asset_name } },
        Model,
        @{ N = 'Status';     E = { $_.install_status } },
        @{ N = 'User';       E = { $_.assigned_to } },
        @{ N = 'Department'; E = { $_.'assigned_to.department' } },
        Location,
        @{ N = 'Warranty';   E = { $_.warranty_expiration } },
        @{ N = 'Manager';    E = { $_.'assigned_to.manager.name' } }
}
