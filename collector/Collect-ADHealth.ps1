$ErrorActionPreference = "SilentlyContinue"
$RootDir = Split-Path -Parent $PSScriptRoot
$ConfigPath = Join-Path $RootDir "config.json"

if (-not (Test-Path $ConfigPath)) {
    Write-Error "config.json not found at $ConfigPath"
    exit 1
}

$Config = Get-Content $ConfigPath -Raw | ConvertFrom-Json
$IngestUrl = "http://$($Config.server_host):$($Config.server_port)/ingest"
$Interval = if ($Config.polling_interval_seconds) { [int]$Config.polling_interval_seconds } else { 30 }

Write-Host "AD Health Sentinel Collector started (Interval: ${Interval}s, Target: $IngestUrl)" -ForegroundColor Cyan

while ($true) {
    $Config = Get-Content $ConfigPath -Raw | ConvertFrom-Json
    $Interval = if ($Config.polling_interval_seconds) { [int]$Config.polling_interval_seconds } else { 30 }

    $Payload = @{
        Timestamp           = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")
        Mode                = if ($Config.mock_mode) { "SIMULATION" } else { "LIVE_AD" }
        DCStatus            = @()
        ReplicationFailures = @()
        DiagnosticChecks    = @()
        CriticalEvents      = @()
    }

    if ($Config.mock_mode -eq $true) {
        # Simulated AD Telemetry for local testing without a Domain Controller
        $Payload.DCStatus = @(
            @{ DC = "DC01.corp.local"; LDAP_389 = $true; Kerberos_88 = $true; DNS_53 = $true; Role = "PDC Emulator" },
            @{ DC = "DC02.corp.local"; LDAP_389 = $true; Kerberos_88 = $true; DNS_53 = $false; Role = "Read-Write DC" },
            @{ DC = "DC03-BRANCH.corp.local"; LDAP_389 = $false; Kerberos_88 = $false; DNS_53 = $false; Role = "Branch DC" }
        )

        $Payload.ReplicationFailures = @(
            @{
                Server           = "DC02.corp.local"
                Partner          = "DC01.corp.local"
                FailureCount     = 4
                FirstFailureTime = (Get-Date).AddMinutes(-22).ToString("yyyy-MM-dd HH:mm:ss")
                LastError        = "1722 (The RPC server is unavailable)"
            }
        )

        $Payload.DiagnosticChecks = @(
            @{ DC = "DC01.corp.local"; Test = "SysVolCheck"; Status = "Passed" },
            @{ DC = "DC02.corp.local"; Test = "DNS"; Status = "Failed - DNS port 53 unresponsive" },
            @{ DC = "DC02.corp.local"; Test = "Services (NTDS/Netlogon)"; Status = "Passed" },
            @{ DC = "DC03-BRANCH.corp.local"; Test = "Connectivity"; Status = "Failed - Host unreachable" }
        )

        $Payload.CriticalEvents = @(
            @{
                DC           = "DC02.corp.local"
                TimeCreated  = (Get-Date).AddMinutes(-4).ToString("yyyy-MM-dd HH:mm:ss")
                Id           = 2087
                ProviderName = "Microsoft-Windows-ActiveDirectory_DomainService"
                Message      = "Active Directory Domain Services could not resolve the following DNS host name of the source domain controller to an IP address: DC01.corp.local."
            },
            @{
                DC           = "DC02.corp.local"
                TimeCreated  = (Get-Date).AddMinutes(-3).ToString("yyyy-MM-dd HH:mm:ss")
                Id           = 13508
                ProviderName = "DFSR"
                Message      = "The DFS Replication service is having trouble enabling replication from DC01.corp.local to DC02.corp.local for c:\windows\sysvol\domain."
            },
            @{
                DC           = "DC02.corp.local"
                TimeCreated  = (Get-Date).AddMinutes(-2).ToString("yyyy-MM-dd HH:mm:ss")
                Id           = 4612
                ProviderName = "DFSR"
                Message      = "The DFS Replication service initialized SYSVOL at local path C:\Windows\SYSVOL\domain and is waiting to perform initial replication."
            }
        )
    }
    else {
        # Live Active Directory Collection
        Import-Module ActiveDirectory
        $DCs = if ($Config.auto_discover_dcs) {
            (Get-ADDomainController -Filter *).HostName
        } else {
            $Config.manual_dc_list
        }

        $Lookback = (Get-Date).AddMinutes(-1 * [int]$Config.event_lookback_minutes)

        foreach ($dc in $DCs) {
            $ldap = (Test-NetConnection -ComputerName $dc -Port 389 -WarningAction SilentlyContinue).TcpTestSucceeded
            $kerb = (Test-NetConnection -ComputerName $dc -Port 88 -WarningAction SilentlyContinue).TcpTestSucceeded
            $dns  = (Test-NetConnection -ComputerName $dc -Port 53 -WarningAction SilentlyContinue).TcpTestSucceeded

            $Payload.DCStatus += @{
                DC          = $dc
                LDAP_389    = [bool]$ldap
                Kerberos_88 = [bool]$kerb
                DNS_53      = [bool]$dns
                Role        = "Domain Controller"
            }

            # Check NTDS and Netlogon services directly
            $stoppedSvcs = @()
            foreach ($svcName in @("NTDS", "Netlogon", "DFSR")) {
                $svc = Get-Service -ComputerName $dc -Name $svcName -ErrorAction SilentlyContinue
                if ($svc -and $svc.Status -ne "Running") {
                    $stoppedSvcs += "$svcName ($($svc.Status))"
                }
            }
            if ($stoppedSvcs.Count -gt 0) {
                $Payload.DiagnosticChecks += @{
                    DC     = $dc
                    Test   = "Core Services (NTDS/Netlogon/DFSR)"
                    Status = "Failed - Not running: $($stoppedSvcs -join ', ')"
                }
            } else {
                $Payload.DiagnosticChecks += @{
                    DC     = $dc
                    Test   = "Core Services (NTDS/Netlogon/DFSR)"
                    Status = "Passed"
                }
            }

            $repFails = Get-ADReplicationFailure -Target $dc
            foreach ($f in $repFails) {
                $Payload.ReplicationFailures += @{
                    Server           = $f.Server
                    Partner          = $f.Partner
                    FailureCount     = $f.FailureCount
                    FirstFailureTime = $f.FirstFailureTime.ToString("yyyy-MM-dd HH:mm:ss")
                    LastError        = "$($f.LastError)"
                }
            }

            $dcdiagOut = dcdiag /s:$dc /test:NetLogons /test:SysVolCheck /test:RidManager /q
            if ($dcdiagOut) {
                $Payload.DiagnosticChecks += @{
                    DC     = $dc
                    Test   = "dcdiag (NetLogons/SysVol/RidManager)"
                    Status = ($dcdiagOut -join " | ").Substring(0, [Math]::Min(300, ($dcdiagOut -join " | ").Length))
                }
            } else {
                $Payload.DiagnosticChecks += @{
                    DC     = $dc
                    Test   = "dcdiag Core Checks"
                    Status = "Passed"
                }
            }

            $events = Get-WinEvent -ComputerName $dc -FilterHashtable @{
                LogName   = 'Directory Service', 'DFS Replication', 'DNS Server'
                Level     = 1, 2
                StartTime = $Lookback
            } | Select-Object -First 10

            # Also pull targeted DFSR/SYSVOL replication Event IDs (13508, 4012, 2213)
            $dfsrEvents = Get-WinEvent -ComputerName $dc -FilterHashtable @{
                LogName   = 'DFS Replication'
                Id        = 13508, 4012, 2213
                StartTime = $Lookback
            } | Select-Object -First 5

            $allEvents = @($events) + @($dfsrEvents) | Sort-Object TimeCreated -Descending | Select-Object -Unique -First 12
            foreach ($ev in $allEvents) {
                $cleanMsg = if ($ev.Message) { $ev.Message.Substring(0, [Math]::Min(350, $ev.Message.Length)) } else { "No message body" }
                $Payload.CriticalEvents += @{
                    DC           = $dc
                    TimeCreated  = $ev.TimeCreated.ToString("yyyy-MM-dd HH:mm:ss")
                    Id           = $ev.Id
                    ProviderName = $ev.ProviderName
                    Message      = $cleanMsg
                }
            }
        }
    }

    $JsonBody = $Payload | ConvertTo-Json -Depth 5
    try {
        Invoke-RestMethod -Uri $IngestUrl -Method Post -Body $JsonBody -ContentType "application/json" | Out-Null
        Write-Host "[$($Payload.Timestamp)] Telemetry pushed ($($Payload.Mode))" -ForegroundColor Green
    } catch {
        Write-Host "[$($Payload.Timestamp)] Waiting for backend server at $IngestUrl... (retrying in ${Interval}s)" -ForegroundColor Yellow
    }

    Start-Sleep -Seconds $Interval
}