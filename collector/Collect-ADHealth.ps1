$ErrorActionPreference = "SilentlyContinue"
$RootDir = Split-Path -Parent $PSScriptRoot
$ConfigPath = Join-Path $RootDir "config.json"

if (-not (Test-Path $ConfigPath)) {
    Write-Error "config.json not found at $ConfigPath"
    exit 1
}

$Config = Get-Content $ConfigPath -Raw | ConvertFrom-Json
$IngestUrl = "http://$($Config.server_host):$($Config.server_port)/ingest"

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

        foreach ($ev in $events) {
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
    Write-Host "[$($Payload.Timestamp)] Waiting for backend server at $IngestUrl..." -ForegroundColor Yellow
}