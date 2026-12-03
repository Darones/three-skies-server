param(
    [int]$Seconds = 20,
    [int]$GuestCollectAt = 8,
    [string]$Tag = "",
    [switch]$Verify
)

# Coin authority probe runner. Starts a local server on :8095 (DATABASE_URL="")
# and three real clients: host, idle guest, collecting guest.
#
#   powershell -File tools/run_coin_repl.ps1 -Tag before
#
# The host walks the fountain ring from live+3 s and collects coins locally.
# Before the fix the idle guest never saw those coins disappear; after the fix
# guest_picks_received must equal the host pickup total.

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
Set-Location $root

$outDir = Join-Path $root "docs\qa-coins"
New-Item -ItemType Directory -Force -Path $outDir | Out-Null
if ([string]::IsNullOrWhiteSpace($Tag)) { $Tag = Get-Date -Format "HHmmss" }

function Test-Server {
    try {
        $response = Invoke-WebRequest -Uri "http://127.0.0.1:8095/health" -UseBasicParsing -TimeoutSec 2
        return $response.StatusCode -eq 200
    } catch {
        return $false
    }
}

if (Test-Server) {
    try {
        $connections = Get-NetTCPConnection -LocalPort 8095 -State Listen -ErrorAction Stop
        foreach ($connection in $connections) {
            Write-Host ("Stopping old server pid {0} on :8095" -f $connection.OwningProcess)
            Stop-Process -Id $connection.OwningProcess -Force -ErrorAction SilentlyContinue
        }
        Start-Sleep -Seconds 2
    } catch { }
}

if (-not (Test-Server)) {
    Write-Host "Starting local server on :8095 (DATABASE_URL empty) ..."
    $env:PORT = "8095"
    $env:DATABASE_URL = ""
    Start-Process -FilePath "go" -ArgumentList @("run", ".") `
        -WorkingDirectory (Join-Path $root "server") `
        -RedirectStandardOutput "$env:TEMP\ts_coins_server.out.log" `
        -RedirectStandardError "$env:TEMP\ts_coins_server.err.log" `
        -WindowStyle Hidden | Out-Null
    for ($i = 0; $i -lt 40; $i++) {
        Start-Sleep -Seconds 1
        if (Test-Server) { break }
    }
    if (-not (Test-Server)) { throw "local server did not start on :8095" }
}

function Start-Probe([string]$Role, [int]$PlayerId, [string]$Name, [int]$Class, [int]$Team, [double]$CollectAt) {
    $json = Join-Path $outDir ("{0}_{1}.json" -f $Tag, $Role)
    $log = Join-Path $outDir ("{0}_{1}.log" -f $Tag, $Role)
    $args = @(
        "--path", ".", "tools/CoinReplProbe.tscn", "--",
        "--role=$Role", "--pid=$PlayerId", "--name=$Name",
        "--class=$Class", "--team=$Team",
        "--ws=ws://127.0.0.1:8095/ws",
        "--seconds=$Seconds", "--move-at=3",
        "--guest-collect-at=$CollectAt",
        "--out=$json", "--tag=$Tag-$Role", "--coin-log"
    )
    Write-Host ("Launching {0}: {1}" -f $Role, ($args -join " "))
    $process = Start-Process -FilePath "godot_console" -ArgumentList $args `
        -WorkingDirectory $root -PassThru -WindowStyle Minimized `
        -RedirectStandardOutput $log -RedirectStandardError ("{0}.err.log" -f $log)
    return $process
}

$hostProc = Start-Probe "host" 201 "CoinHost" 0 0 0
Start-Sleep -Seconds 2
$guestA = Start-Probe "guestA" 202 "CoinGuestA" 1 1 0
Start-Sleep -Seconds 2
$guestB = Start-Probe "guestB" 203 "CoinGuestB" 2 0 $GuestCollectAt

$timeoutSeconds = 30 + $Seconds + 45
$deadline = (Get-Date).AddSeconds($timeoutSeconds)
while ((Get-Date) -lt $deadline) {
    $alive = 0
    if ($hostProc -and -not $hostProc.HasExited) { $alive++ }
    if ($guestA -and -not $guestA.HasExited) { $alive++ }
    if ($guestB -and -not $guestB.HasExited) { $alive++ }
    if ($alive -eq 0) { break }
    Start-Sleep -Seconds 3
}

foreach ($process in @($hostProc, $guestA, $guestB)) {
    if ($process -and -not $process.HasExited) {
        Write-Host ("Probe pid {0} still running after {1}s, stopping" -f $process.Id, $timeoutSeconds)
        Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue
    }
}

Start-Sleep -Seconds 2
$failures = 0
foreach ($role in @("host", "guestA", "guestB")) {
    $log = Join-Path $outDir ("{0}_{1}.log" -f $Tag, $role)
    if (-not (Test-Path $log)) {
        Write-Host ("{0}: NO LOG" -f $role)
        $failures++
        continue
    }
    $content = Get-Content $log -Raw
    if ($content -match "NET_COIN_RESULT=") {
        $line = ($content -split "`n" | Where-Object { $_ -match "NET_COIN_RESULT=" } | Select-Object -Last 1)
        Write-Host ("{0}: {1}" -f $role, $line.Trim())
    } else {
        $line = ($content -split "`n" | Where-Object { $_ -match "NET_COIN|SCRIPT ERROR|ERROR:" } | Select-Object -Last 5)
        Write-Host ("{0}: NO RESULT. {1}" -f $role, ($line -join " | "))
        $failures++
    }
}

$serverLog = "$env:TEMP\ts_coins_server.err.log"
if (Test-Path $serverLog) {
    Write-Host "Server log: $serverLog"
}

if ($Verify) {
    $hostJson = Join-Path $outDir ("{0}_host.json" -f $Tag)
    $guestAJson = Join-Path $outDir ("{0}_guestA.json" -f $Tag)
    $guestBJson = Join-Path $outDir ("{0}_guestB.json" -f $Tag)
    if (-not ((Test-Path $hostJson) -and (Test-Path $guestAJson) -and (Test-Path $guestBJson))) {
        Write-Host "COIN_REPL_VERIFY=FAIL missing json"
        $failures++
    } else {
        $hostReport = Get-Content $hostJson -Raw | ConvertFrom-Json
        $guestAReport = Get-Content $guestAJson -Raw | ConvertFrom-Json
        $guestBReport = Get-Content $guestBJson -Raw | ConvertFrom-Json
        $hostTotal = [int]$hostReport.host_pickup_total
        $guestAPicks = [int]$guestAReport.guest_picks_received
        $guestBPicks = [int]$guestBReport.guest_picks_received
        $guestBCollected = [int]$guestBReport.local_picked
        $guestAIdle = [int]$guestAReport.local_picked
        Write-Host ("COIN_REPL_VERIFY host_pickups={0} guestA_rx={1} guestB_rx={2} guestB_collected={3} guestA_collected={4}" -f `
            $hostTotal, $guestAPicks, $guestBPicks, $guestBCollected, $guestAIdle)
        if ($hostTotal -le 0) {
            Write-Host "COIN_REPL_VERIFY=FAIL host collected no coins"
            $failures++
        }
        if ($guestAPicks -ne $hostTotal -or $guestBPicks -ne $hostTotal) {
            Write-Host "COIN_REPL_VERIFY=FAIL pickup counts differ"
            $failures++
        }
        if ($guestBCollected -le 0) {
            Write-Host "COIN_REPL_VERIFY=FAIL collecting guest collected nothing"
            $failures++
        }
        if ($guestAIdle -ne 0) {
            Write-Host "COIN_REPL_VERIFY=FAIL idle guest collected coins it did not walk to"
            $failures++
        }
    }
}

Write-Host ""
Write-Host ("COIN_REPL_SUMMARY failures={0} out={1}" -f $failures, $outDir)
if ($failures -gt 0) { exit 1 }
exit 0

