function Add-PSATAADDeviceCollection {
<#
.SYNOPSIS
    Creates a matching AD security group and SCCM device collection for an
    application deployment, then wires them together with a query-based
    membership rule.

.DESCRIPTION
    Given a target name (typically an application name like "App - 7-Zip"),
    this function:
        * Creates an Active Directory security group with the same name
          (under the OU supplied via -ADOUPath) if one does not already exist.
        * Creates an SCCM device collection of the same name (limited by
          -LimitingCollectionID) if one does not already exist.
        * Adds a query-based membership rule to the new collection that
          includes any device whose SystemGroupName contains the target name.
        * Moves the collection to the folder specified by -CollectionFolder.

    All site-specific values (AD OU, SCCM folder path, limiting collection)
    are parameters so that the function can be reused in any environment.

.PARAMETER Name
    The name shared by the AD group and the SCCM collection. Use quotes if
    the value contains spaces.

.PARAMETER ADOUPath
    Distinguished name of the OU that will hold the new AD security group.
    Example: 'OU=SCCM Application Groups,OU=Resources,DC=contoso,DC=local'.

.PARAMETER LimitingCollectionID
    CollectionID of the limiting collection used when creating the new device
    collection. Required because this value is site-specific.

.PARAMETER CollectionFolder
    Full SCCM console folder path under the site PS drive, e.g.
    'P01:\DeviceCollection\Apps\Staging'. The new collection is moved here
    after creation.

.EXAMPLE
    PS P01:\> Add-PSATAADDeviceCollection -Name 'App - 7-Zip' `
        -ADOUPath 'OU=SCCM Application Groups,OU=Resources,DC=contoso,DC=local' `
        -LimitingCollectionID 'P0100020' `
        -CollectionFolder 'P01:\DeviceCollection\Apps\Staging'

    Creates the AD group and SCCM collection named "App - 7-Zip" and stages
    them for deployment work.

.NOTES
    Engine     : Windows PowerShell 5.1 (Desktop)
    Dependency : ActiveDirectory module and the ConfigurationManager module
                 (caller must be in the SCCM PS drive before invocation).
    WMI only   : This function does not perform WMI queries itself but relies
                 on native SCCM cmdlets.
#>
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Medium')]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string] $Name,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string] $ADOUPath,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string] $LimitingCollectionID,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string] $CollectionFolder
    )

    # --- AD group ---------------------------------------------------------
    if (-not (Get-ADGroup -Filter "Name -eq '$Name'" -ErrorAction SilentlyContinue)) {
        if ($PSCmdlet.ShouldProcess($Name, 'Create AD security group')) {
            $groupParams = @{
                Name          = $Name
                GroupScope    = 'Global'
                GroupCategory = 'Security'
                Path          = $ADOUPath
            }
            New-ADGroup @groupParams
            Write-Verbose "Created AD group '$Name' under '$ADOUPath'."
        }
    }
    else {
        Write-Warning "AD group already exists: $Name"
    }

    # --- SCCM collection --------------------------------------------------
    $existing = Get-CMDeviceCollection -Name $Name -ErrorAction SilentlyContinue
    if ($existing) {
        Write-Warning "Collection already exists: $Name"
        return
    }

    if ($PSCmdlet.ShouldProcess($Name, 'Create SCCM device collection')) {
        $collectionParams = @{
            CollectionType       = 'Device'
            Name                 = $Name
            LimitingCollectionId = $LimitingCollectionID
        }
        New-CMCollection @collectionParams | Out-Null
        Write-Verbose "Created SCCM collection '$Name' (limited by $LimitingCollectionID)."

        $queryParams = @{
            CollectionName  = $Name
            RuleName        = "QR - $Name"
            QueryExpression = "select * from SMS_R_System WHERE SystemGroupname LIKE '%$Name%'"
        }
        Add-CMDeviceCollectionQueryMembershipRule @queryParams
        Write-Verbose "Added query membership rule to '$Name'."

        Move-CMObject -InputObject (Get-CMDeviceCollection -Name $Name) `
                      -FolderPath $CollectionFolder
        Write-Verbose "Moved collection '$Name' to '$CollectionFolder'."
    }
}
