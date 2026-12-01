param(
    [int]$LeaveAtSeconds = 6,
    [int]$LiveSeconds = 22,
    [int]$GraceSeconds = 8,
    [string]$Tag = ""
)

# Reproduction runner for tools/net_left_probe.gd (the "one player left, bots
# froze" bug). Starts a local Go server when :8090 is not answering, then three
# real clients:
#   leaver  - joins first, becomes the room host (its local AI owns the bots),
#             hard-quits $LeaveAtSeconds s after live.
#   keeper  - second join; the host role moves here on the drop.
#   guest   - third join, stays a guest.
#
# Grace is shortened to $GraceSeconds so the run also covers the grace-expiry
# path: player_left + bot_roster + the replacement bot for the leaver's slot.
#
#   powershell -File tools/run_net_left.ps1 -Tag run1
#
# PASS: every survivor prints NET_LEFT_RESULT=PASS (bots moved > 1 m in the 5 s
# after host_changed and after the roster, tx <= 200/s) and no client log
# contains "Buffer payload full".

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
Set-Location $root

$outDir = Join-Path $root "docs\qa-net-left"
New-Item -ItemType Directory -Force -Path $outDir | Out-Null
if ([string]::IsNullOrWhiteSpace($Tag)) { $Tag = Get-Date -Format "HHmmss" }

function Test-Server {
    try {
        $response = Invoke-WebRequest -Uri "http://127.0.0.1:8090/health" -UseBasicParsing -TimeoutSec 2
        return $response.StatusCode -eq 200
    } catch {
        return $false
    }
}

if (Test-Server) {
    # A leftover server from an earlier run would keep the old grace window and
    # silently skip the roster part of the scenario. Restart it with the grace
    # this run needs.
    try {
        $connections = Get-NetTCPConnection -LocalPort 8090 -State Listen -ErrorAction Stop
        foreach ($connection in $connections) {
            Write-Host ("Stopping old server pid {0} on :8090" -f $connection.OwningProcess)
            Stop-Process -Id $connection.OwningProcess -Force -ErrorAction SilentlyContinue
        }
        Start-Sleep -Seconds 2
    } catch { }
}

if (-not (Test-Server)) {
    Write-Host "Starting local server on :8090 (grace=$GraceSeconds s) ..."
    $env:PORT = "8090"
    $env:DATABASE_URL = ""
    $env:THREE_SKIES_WS_GRACE_SECONDS = "$GraceSeconds"
    Start-Process -FilePath "go" -ArgumentList @("run", ".") `
        -WorkingDirectory (Join-Path $root "server") `
        -RedirectStandardOutput "$env:TEMP\ts_netleft_server.out.log" `
        -RedirectStandardError "$env:TEMP\ts_netleft_server.err.log" `
        -WindowStyle Hidden | Out-Null
    for ($i = 0; $i -lt 40; $i++) {
        Start-Sleep -Seconds 1
        if (Test-Server) { break }
    }
    if (-not (Test-Server)) { throw "local server did not start on :8090" }
}

function Start-Probe([string]$Role, [int]$PlayerId, [string]$Name, [int]$Class, [int]$Team) {
    $json = Join-Path $outDir ("{0}_{1}.json" -f $Tag, $Role)
    $log = Join-Path $outDir ("{0}_{1}.log" -f $Tag, $Role)
    $args = @(
        "--path", ".", "tools/NetLeftProbe.tscn", "--",
        "--role=$Role", "--pid=$PlayerId", "--name=$Name",
        "--class=$Class", "--team=$Team",
        "--ws=ws://127.0.0.1:8090/ws",
        "--leave-at=$LeaveAtSeconds", "--seconds=$LiveSeconds",
        "--out=$json", "--tag=$Tag-$Role"
    )
    Write-Host ("Launching {0}: {1}" -f $Role, ($args -join " "))
    $process = Start-Process -FilePath "godot_console" -ArgumentList $args `
        -WorkingDirectory $root -PassThru -WindowStyle Minimized `
        -RedirectStandardOutput $log -RedirectStandardError ("{0}.err.log" -f $log)
    return $process
}

$leaver = Start-Probe "leaver" 101 "Leaver" 0 0
Start-Sleep -Seconds 3
$keeper = Start-Probe "keeper" 102 "Keeper" 1 1
Start-Sleep -Seconds 2
$guest = Start-Probe "guest" 103 "Guest" 2 0

# ~30 s matchmaking countdown + live span + startup slack.
$timeoutSeconds = 30 + $LiveSeconds + 45
$deadline = (Get-Date).AddSeconds($timeoutSeconds)
while ((Get-Date) -lt $deadline) {
    $alive = 0
    if ($leaver -and -not $leaver.HasExited) { $alive++ }
    if ($keeper -and -not $keeper.HasExited) { $alive++ }
    if ($guest -and -not $guest.HasExited) { $alive++ }
    if ($alive -eq 0) { break }
    Start-Sleep -Seconds 3
}

foreach ($process in @($leaver, $keeper, $guest)) {
    if ($process -and -not $process.HasExited) {
        Write-Host ("Probe pid {0} still running after {1}s, stopping" -f $process.Id, $timeoutSeconds)
        Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue
    }
}

Start-Sleep -Seconds 2
$failures = 0
foreach ($role in @("keeper", "guest")) {
    $log = Join-Path $outDir ("{0}_{1}.log" -f $Tag, $role)
    if (-not (Test-Path $log)) {
        Write-Host ("{0}: NO LOG" -f $role)
        $failures++
        continue
    }
    $content = Get-Content $log -Raw
    if ($content -match "NET_LEFT_RESULT=PASS") {
        $line = ($content -split "`n" | Where-Object { $_ -match "NET_LEFT_RESULT" } | Select-Object -Last 1)
        Write-Host ("{0}: {1}" -f $role, $line.Trim())
    } else {
        $line = ($content -split "`n" | Where-Object { $_ -match "NET_LEFT_RESULT|NET_LEFT .*fail|SCRIPT ERROR" } | Select-Object -Last 3)
        Write-Host ("{0}: FAIL / no result. {1}" -f $role, ($line -join " | "))
        $failures++
    }
}

$bufferFull = 0
$botLines = 0
foreach ($file in (Get-ChildItem $outDir -Filter ("{0}_*.log" -f $Tag))) {
    $content = Get-Content $file.FullName -Raw
    $matches = ([regex]::Matches($content, "Buffer payload full")).Count
    if ($matches -gt 0) {
        Write-Host ("{0}: Buffer payload full x{1}" -f $file.Name, $matches)
        $bufferFull += $matches
    }
    $botLines += ([regex]::Matches($content, "\[BOT\] id=")).Count
}
$serverLog = "$env:TEMP\ts_netleft_server.err.log"
if (Test-Path $serverLog) {
    $serverContent = Get-Content $serverLog -Raw
    $hostMoves = ([regex]::Matches($serverContent, "host changed|disconnected player|slot expired")).Count
    Write-Host ("server events (grace/host-change/expiry): {0}" -f $hostMoves)
}

Write-Host ""
Write-Host ("NET_LEFT_SUMMARY failures={0} buffer_payload_full={1} bot_heartbeat_lines={2}" -f $failures, $bufferFull, $botLines)
if ($failures -gt 0 -or $bufferFull -gt 0) {
    exit 1
}
exit 0
