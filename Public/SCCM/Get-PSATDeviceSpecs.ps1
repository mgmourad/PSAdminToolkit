function Get-PSATDeviceSpecs {
<#
.SYNOPSIS
    Returns hardware specs for SCCM-managed devices.

.DESCRIPTION
    Queries SCCM hardware-inventory classes for a target device and returns a
    single object describing OS, model, CPU, RAM, disks, GPU, audio, and
    network adapters. When called with -HostName a single object is emitted
    per host. When called with -CollectionID the function emits one object
    per device in the collection. Optional -ExportCSV / -Path writes all
    emitted objects to CSV at the provided path.

    Requires Initialize-PSAdminToolkit to have been called so that
    $script:CMServer and $script:SMSNS are populated.

.PARAMETER HostName
    One or more computer names.

.PARAMETER CollectionID
    Exact CollectionID whose members should be enumerated.

.PARAMETER ExportCSV
    Switch. When present, collected results are written to the CSV specified
    by -Path in addition to being emitted to the pipeline.

.PARAMETER Path
    Destination CSV file path. Required when -ExportCSV is used.

.EXAMPLE
    PS> Get-PSATDeviceSpecs -HostName 'P-ABC1234'

    Returns a single object describing P-ABC1234's hardware.

.EXAMPLE
    PS> Get-PSATDeviceSpecs -CollectionID 'P0100600' -ExportCSV -Path 'C:\Temp\specs.csv'

    Enumerates every device in the collection and exports the results to CSV.

.NOTES
    Engine   : Windows PowerShell 5.1 (Desktop)
    WMI only : Uses Get-WmiObject; no CIM cmdlets.
#>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, ParameterSetName = 'ByHostName')]
        [ValidateNotNullOrEmpty()]
        [string[]] $HostName,

        [Parameter(Mandatory = $true, ParameterSetName = 'ByCollectionID')]
        [ValidateNotNullOrEmpty()]
        [string] $CollectionID,

        [Parameter()]
        [switch] $ExportCSV,

        [Parameter()]
        [string] $Path
    )

    if (-not $script:PSAdminToolkitInitialized) {
        throw 'PSAdminToolkit is not initialized. Run Initialize-PSAdminToolkit before calling this function.'
    }

    if ($ExportCSV -and -not $Path) {
        throw 'The -Path parameter is required when -ExportCSV is specified.'
    }

    $wmiParams = @{
        ComputerName = $script:CMServer
        Namespace    = $script:SMSNS
        ErrorAction  = 'SilentlyContinue'
    }

    # Resolve HostNames when starting from a collection
    if ($PSCmdlet.ParameterSetName -eq 'ByCollectionID') {
        $collClass = 'SMS_CM_RES_COLL_' + $CollectionID
        $collDevices = Get-WmiObject @wmiParams -Class $collClass
        if (-not $collDevices) {
            Write-Warning "No devices found in collection '$CollectionID'."
            return
        }
        $HostName = $collDevices.Name
    }

    $allResults = foreach ($machine in $HostName) {
        $resource = Get-WmiObject @wmiParams `
                                  -Class  'SMS_CM_RES_COLL_SMS00001' `
                                  -Filter "Name = '$machine'"
        if (-not $resource) {
            Write-Warning "No SCCM record for '$machine'."
            continue
        }
        $resourceID = $resource.ResourceID

        $os     = Get-WmiObject @wmiParams -Query "SELECT Caption, Version FROM SMS_G_System_OPERATING_SYSTEM WHERE ResourceID = '$resourceID'"
        $cpu    = Get-WmiObject @wmiParams -Query "SELECT Name, NumberOfCores FROM SMS_G_System_PROCESSOR WHERE ResourceID = '$resourceID'"
        $ram    = Get-WmiObject @wmiParams -Query "SELECT TotalPhysicalMemory, TotalVirtualMemory FROM SMS_G_System_X86_PC_MEMORY WHERE ResourceID = '$resourceID'"
        $hdd    = Get-WmiObject @wmiParams -Query "SELECT Name, Description, Size, FreeSpace, FileSystem FROM SMS_G_System_LOGICAL_DISK WHERE ResourceID = '$resourceID'"
        $gpu    = Get-WmiObject @wmiParams -Query "SELECT AdapterRAM, CurrentHorizontalResolution, CurrentVerticalResolution, Name FROM SMS_G_System_VIDEO_CONTROLLER WHERE ResourceID = '$resourceID'"
        $audio  = Get-WmiObject @wmiParams -Query "SELECT Name FROM SMS_G_System_SOUND_DEVICE WHERE ResourceID = '$resourceID'"
        $modem  = Get-WmiObject @wmiParams -Query "SELECT Name, MACAddress, AdapterType FROM SMS_G_System_NETWORK_ADAPTER WHERE ResourceID = '$resourceID'"
        $model  = Get-WmiObject @wmiParams -Query "SELECT Manufacturer, Model FROM SMS_G_System_COMPUTER_SYSTEM WHERE ResourceID = '$resourceID'"

        $ramPhysicalGB = [math]::Round(($ram.TotalPhysicalMemory / 1024 / 1024), 2).ToString() + ' GB'
        $ramVirtualGB  = [math]::Round(($ram.TotalVirtualMemory  / 1024 / 1024), 2).ToString() + ' GB'

        $hddDrives      = @()
        $hddFilesystems = @()
        $hddCapacities  = @()
        $hddFreeSpaces  = @()
        foreach ($d in $hdd) {
            $hddDrives      += $d.Name
            $hddFilesystems += $d.FileSystem
            $hddCapacities  += ([math]::Round($d.Size      / 1024, 2)).ToString() + ' GB'
            $hddFreeSpaces  += ([math]::Round($d.FreeSpace / 1024, 2)).ToString() + ' GB'
        }

        $gpuNames    = @()
        $gpuMemories = @()
        foreach ($g in $gpu) {
            $gpuNames    += $g.Name
            $gpuMemories += ([math]::Round($g.AdapterRAM / 1024 / 1024, 2)).ToString() + ' GB'
        }

        $audioNames   = @()
        foreach ($a in $audio) { $audioNames += $a.Name }

        $modemNames    = @()
        $modemMACs     = @()
        $modemAdapters = @()
        foreach ($m in $modem) {
            $modemNames    += $m.Name
            $modemMACs     += $m.MACAddress
            $modemAdapters += $m.AdapterType
        }

        [pscustomobject][ordered]@{
            HostName       = $machine
            Manufacturer   = $model.Manufacturer
            Model          = $model.Model
            OSName         = $os.Caption
            OSVersion      = $os.Version
            CPUName        = ($cpu.Name | Where-Object { $_ }) -join "`n"
            CPUCores       = ($cpu.NumberOfCores | Where-Object { $null -ne $_ }) -join "`n"
            HDDFileSystem  = ($hddFilesystems | Where-Object { $_ }) -join "`n"
            HDDDrive       = ($hddDrives | Where-Object { $_ }) -join "`n"
            HDDCapacity    = ($hddCapacities | Where-Object { $_ }) -join "`n"
            HDDFreeSpace   = ($hddFreeSpaces | Where-Object { $_ }) -join "`n"
            RAMPhysical    = $ramPhysicalGB
            RAMVirtual     = $ramVirtualGB
            GPUDriver      = ($gpuNames | Where-Object { $_ }) -join "`n"
            GPUMemory      = ($gpuMemories | Where-Object { $_ }) -join "`n"
            Audio          = ($audioNames | Where-Object { $_ }) -join "`n"
            NetworkModem   = ($modemNames | Where-Object { $_ }) -join "`n"
            MACAddress     = ($modemMACs | Where-Object { $_ }) -join "`n"
            ModemAdapter   = ($modemAdapters | Where-Object { $_ }) -join "`n"
        }
    }

    if ($ExportCSV) {
        $allResults | Export-Csv -NoTypeInformation -Path $Path
        Write-Host "Export completed to [$Path]" -ForegroundColor Green
    }

    $allResults
}
