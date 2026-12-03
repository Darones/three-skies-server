param(
    [int]$Port = 8097,
    [int]$FreezeAtSeconds = 5,
    [int]$LiveSeconds = 35,
    [int]$FreezeForSeconds = 0,
    [int]$MaxStallMsec = 5000,
    [int]$HostSilenceSeconds = 0,
    [string]$Tag = ""
)

# Silent-host reproduction runner for tools/net_left_probe.gd --role=freezer.
#   freezer - first join = room host. At $FreezeAtSeconds after live its tree
#             and NetworkManager stop (a backgrounded tab: no frames, no
#             application packets) while the socket stays open.
#   keeper  - second join; must become host and resume the bots.
#   guest   - third join; its puppets must move again via the keeper.
#
# Measures the longest "all bots still" gap on both survivors (server silence
# window + client adoption together) and prints it against $MaxStallMsec.
#
#   powershell -File tools/run_host_freeze.ps1 -Tag before
#
# Local only: server on 127.0.0.1:$Port, DATABASE_URL empty. No deploy.

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
Set-Location $root

$outDir = Join-Path $root "docs\qa-watchdog"
New-Item -ItemType Directory -Force -Path $outDir | Out-Null
if ([string]::IsNullOrWhiteSpace($Tag)) { $Tag = "freeze-" + (Get-Date -Format "HHmmss") }

function Test-Server {
    try {
        $response = Invoke-WebRequest -Uri ("http://127.0.0.1:{0}/health" -f $Port) -UseBasicParsing -TimeoutSec 2
        return $response.StatusCode -eq 200
    } catch { return $false }
}

if (Test-Server) {
    try {
        $connections = Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction Stop
        foreach ($connection in $connections) {
            Write-Host ("Stopping old local server pid {0} on :{1}" -f $connection.OwningProcess, $Port)
            Stop-Process -Id $connection.OwningProcess -Force -ErrorAction SilentlyContinue
        }
        Start-Sleep -Seconds 2
    } catch { }
}

$serverOut = Join-Path $outDir ("{0}_server.log" -f $Tag)
$serverErr = Join-Path $outDir ("{0}_server.err.log" -f $Tag)
$env:PORT = "$Port"
$env:DATABASE_URL = ""
if ($HostSilenceSeconds -gt 0) {
    $env:THREE_SKIES_WS_HOST_SILENCE_SECONDS = "$HostSilenceSeconds"
} else {
    Remove-Item Env:\THREE_SKIES_WS_HOST_SILENCE_SECONDS -ErrorAction SilentlyContinue
}
Write-Host ("Starting local server on :{0} (host silence env={1})" -f $Port,
    $(if ($HostSilenceSeconds -gt 0) { "$HostSilenceSeconds s" } else { "code default" }))
Start-Process -FilePath "go" -ArgumentList @("run", ".") `
    -WorkingDirectory (Join-Path $root "server") `
    -RedirectStandardOutput $serverOut -RedirectStandardError $serverErr `
    -WindowStyle Hidden | Out-Null
for ($i = 0; $i -lt 60; $i++) {
    Start-Sleep -Seconds 1
    if (Test-Server) { break }
}
if (-not (Test-Server)) { throw "local server did not start on :$Port" }

function Start-Probe([string]$Role, [int]$PlayerId, [string]$Name, [int]$Class, [int]$Team) {
    $json = Join-Path $outDir ("{0}_{1}.json" -f $Tag, $Role)
    $log = Join-Path $outDir ("{0}_{1}.log" -f $Tag, $Role)
    $args = @(
        "--path", ".", "tools/NetLeftProbe.tscn", "--",
        "--role=$Role", "--pid=$PlayerId", "--name=$Name",
        "--class=$Class", "--team=$Team",
        "--ws=ws://127.0.0.1:$Port/ws",
        "--leave-at=$FreezeAtSeconds", "--freeze-at=$FreezeAtSeconds",
        "--freeze-for=$FreezeForSeconds", "--max-stall=$MaxStallMsec",
        "--seconds=$LiveSeconds", "--out=$json", "--tag=$Tag-$Role"
    )
    Write-Host ("Launching {0}: {1}" -f $Role, ($args -join " "))
    $process = Start-Process -FilePath "godot_console" -ArgumentList $args `
        -WorkingDirectory $root -PassThru -WindowStyle Minimized `
        -RedirectStandardOutput $log -RedirectStandardError ("{0}.err.log" -f $log)
    return $process
}

$freezer = Start-Probe "freezer" 201 "Frozen Host" 0 0
Start-Sleep -Seconds 3
$keeper = Start-Probe "keeper" 202 "Keeper" 1 1
Start-Sleep -Seconds 2
$guest = Start-Probe "guest" 203 "Guest" 2 0

# ~30 s matchmaking countdown + live span + startup slack. The freezer stays
# frozen by design, so only the two survivors decide when the run is over.
$timeoutSeconds = 30 + $LiveSeconds + 60
$deadline = (Get-Date).AddSeconds($timeoutSeconds)
while ((Get-Date) -lt $deadline) {
    $alive = 0
    if ($keeper -and -not $keeper.HasExited) { $alive++ }
    if ($guest -and -not $guest.HasExited) { $alive++ }
    if ($alive -eq 0) { break }
    Start-Sleep -Seconds 2
}

foreach ($process in @($freezer, $keeper, $guest)) {
    if ($process -and -not $process.HasExited) {
        Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue
    }
}
Start-Sleep -Seconds 1

Write-Host ""
$failures = 0
foreach ($role in @("keeper", "guest")) {
    $log = Join-Path $outDir ("{0}_{1}.log" -f $Tag, $role)
    if (-not (Test-Path $log)) { Write-Host ("{0}: NO LOG" -f $role); $failures++; continue }
    $content = Get-Content $log -Raw
    $stallLine = ($content -split "`n" | Where-Object { $_ -match "NET_LEFT_STALL" } | Select-Object -Last 1)
    $resultLine = ($content -split "`n" | Where-Object { $_ -match "NET_LEFT_RESULT" } | Select-Object -Last 1)
    if ($stallLine) { Write-Host ("{0}: {1}" -f $role, $stallLine.Trim()) }
    if ($resultLine) {
        Write-Host ("{0}: {1}" -f $role, $resultLine.Trim())
        if ($resultLine -notmatch "NET_LEFT_RESULT=PASS") { $failures++ }
    } else {
        $recent = ($content -split "`n" | Where-Object { $_ -match "SCRIPT ERROR|NET_LEFT .*fail|never reached" } | Select-Object -Last 3)
        Write-Host ("{0}: NO RESULT. {1}" -f $role, ($recent -join " | "))
        $failures++
    }
}

Write-Host ""
$serverLog = Get-Content $serverErr -Raw
$silentMoves = ([regex]::Matches($serverLog, "host \d+ silent for")).Count
$ticks = ([regex]::Matches($serverLog, "\[WS\] bots tick")).Count
Write-Host ("server: host_silent_migrations={0} bots_tick_lines={1} log={2}" -f $silentMoves, $ticks, $serverErr)
$silentLines = ($serverLog -split "`n" | Where-Object { $_ -match "host \d+ silent for|bots tick" } | Select-Object -Last 8)
foreach ($line in $silentLines) { Write-Host ("   " + $line.Trim()) }

Write-Host ""
Write-Host ("HOST_FREEZE_SUMMARY tag={0} failures={1} max_stall_ms={2}" -f $Tag, $failures, $MaxStallMsec)
if ($failures -gt 0) { exit 1 }
exit 0
