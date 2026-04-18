function Get-PSATPatchInstallStatus {
<#
.SYNOPSIS
    Returns the per-update software-update evaluation status for a remote
    device, queried directly from the CCM client WMI provider.

.DESCRIPTION
    For each hostname supplied, pings the device, then queries
    root\ccm\clientsdk:CCM_SoftwareUpdate and emits one object per update,
    with EvaluationState translated from its integer code to a human label
    (e.g. 7 -> 'Installing', 13 -> 'Error').

    EvaluationState code map mirrors the documented CCM_SoftwareUpdate
    enumeration from the ConfigMgr client SDK.

.PARAMETER HostName
    One or more hostnames to query. Accepts pipeline input.

.EXAMPLE
    PS> Get-PSATPatchInstallStatus -HostName 'LAP-01234'

    Returns the per-update status rows for LAP-01234.

.EXAMPLE
    PS> 'LAP-01234','LAP-09999' | Get-PSATPatchInstallStatus | Where-Object Status -eq 'Error'

    Pipes two hostnames and filters to updates currently in 'Error' state.

.NOTES
    Engine   : Windows PowerShell 5.1 (Desktop)
    WMI only : Queries root\ccm\clientsdk:CCM_SoftwareUpdate via Get-WmiObject.
    Output   : [pscustomobject] with HostName, Status, PercentComplete, ErrorCode, Update.
#>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true, ValueFromPipeline = $true, ValueFromPipelineByPropertyName = $true)]
        [ValidateNotNullOrEmpty()]
        [Alias('ComputerName', 'Name')]
        [string[]] $HostName
    )

    begin {
        $stateMap = @{
             0 = 'No status';                           1 = 'Available'
             2 = 'Submitted';                           3 = 'Detecting'
             4 = 'Pre-Download';                        5 = 'Download'
             6 = 'Wait Install';                        7 = 'Installing'
             8 = 'Pending Soft Reboot';                 9 = 'Pending Hard Reboot'
            10 = 'Wait Reboot';                        11 = 'Verifying'
            12 = 'Install Complete';                   13 = 'Error'
            14 = 'Wait Service Window';                15 = 'Wait User Logon'
            16 = 'Wait User Logoff';                   17 = 'Wait Job User Logon'
            18 = 'Wait User Reconnect';                19 = 'Pending User Logoff'
            20 = 'Pending Update';                     21 = 'Waiting Retry'
            22 = 'Waiting for Presentation Mode to end'; 23 = 'Wait for Orchestration'
        }
    }

    process {
        foreach ($h in $HostName) {
            Write-Verbose "Probing '$h'..."
            if (-not (Test-Connection -ComputerName $h -Count 2 -Quiet -ErrorAction SilentlyContinue)) {
                Write-Warning "Unable to reach '$h'."
                continue
            }

            try {
                $updates = Get-WmiObject -ComputerName $h `
                                         -Namespace   'root\ccm\clientsdk' `
                                         -Class       'CCM_SoftwareUpdate' `
                                         -ErrorAction Stop
            }
            catch {
                Write-Warning "CCM WMI query failed on '$h': $($_.Exception.Message)"
                continue
            }

            if (-not $updates) {
                Write-Verbose "No CCM_SoftwareUpdate rows on '$h'."
                continue
            }

            foreach ($u in $updates) {
                $status = if ($stateMap.ContainsKey([int]$u.EvaluationState)) {
                    $stateMap[[int]$u.EvaluationState]
                }
                else {
                    "Unknown ($($u.EvaluationState))"
                }

                $percent = if ($null -ne $u.PercentComplete) { $u.PercentComplete } else { 'N/A' }

                [pscustomobject][ordered]@{
                    HostName        = $h
                    Status          = $status
                    PercentComplete = $percent
                    ErrorCode       = $u.ErrorCode
                    Update          = $u.Name
                }
            }
        }
    }
}
