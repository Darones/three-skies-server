param(
    [ValidateSet("solo", "duo")] [string]$Scenario = "solo",
    [int]$Seconds = 20,
    [string]$Quality = "low",
    [string]$Tag = ""
)

# Network perf runner for tools/net_perf_probe.gd.
#
#   powershell -File tools/run_net_perf.ps1 -Scenario solo -Seconds 20 -Tag solo_low
#   powershell -File tools/run_net_perf.ps1 -Scenario duo  -Seconds 20 -Tag duo_low
#
# Starts a local Go server on 127.0.0.1:8090 if it is not running, then one or
# two real clients (host first, guest 3 s later). Each probe writes a JSON into
# docs/qa-net-perf-2026-11-28/ and prints NET_PERF_JSON_BEGIN..END.
#
# The server must run without a database for local measurements:
#   cd server; $env:PORT="8090"; $env:DATABASE_URL=""; go run .

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
Set-Location $root

$outDir = Join-Path $root "docs\qa-net-perf-2026-11-28"
New-Item -ItemType Directory -Force -Path $outDir | Out-Null
if ([string]::IsNullOrWhiteSpace($Tag)) { $Tag = $Scenario }

function Test-Server {
    try {
        $response = Invoke-WebRequest -Uri "http://127.0.0.1:8090/health" -UseBasicParsing -TimeoutSec 2
        return $response.StatusCode -eq 200
    } catch {
        return $false
    }
}

if (-not (Test-Server)) {
    Write-Host "Starting local server on :8090 ..."
    $env:PORT = "8090"
    $env:DATABASE_URL = ""
    Start-Process -FilePath "go" -ArgumentList @("run", ".") `
        -WorkingDirectory (Join-Path $root "server") `
        -RedirectStandardOutput "$env:TEMP\ts_netperf_server.out.log" `
        -RedirectStandardError "$env:TEMP\ts_netperf_server.err.log" `
        -WindowStyle Hidden | Out-Null
    for ($i = 0; $i -lt 30; $i++) {
        Start-Sleep -Seconds 1
        if (Test-Server) { break }
    }
    if (-not (Test-Server)) { throw "local server did not start on :8090" }
}

function Start-Probe([string]$Role, [int]$PlayerId, [string]$Name, [int]$Class, [int]$Team, [string]$ProbeTag) {
    $json = Join-Path $outDir ("{0}.json" -f $ProbeTag)
    $log = Join-Path $outDir ("{0}.log" -f $ProbeTag)
    $args = @(
        "--path", ".", "tools/NetPerfProbe.tscn", "--",
        "--role=$Role", "--pid=$PlayerId", "--name=$Name",
        "--class=$Class", "--team=$Team",
        "--ws=ws://127.0.0.1:8090/ws",
        "--quality=$Quality", "--novsync",
        "--seconds=$Seconds",
        "--out=$json", "--tag=$ProbeTag"
    )
    Write-Host ("Launching {0}: {1}" -f $ProbeTag, ($args -join " "))
    $process = Start-Process -FilePath "godot_console" -ArgumentList $args `
        -WorkingDirectory $root -PassThru -WindowStyle Minimized `
        -RedirectStandardOutput $log -RedirectStandardError ("{0}.err.log" -f $ProbeTag)
    return $process
}

$hostName = if ($Scenario -eq "solo") { "Solo" } else { "Host" }
$hostProbe = Start-Probe "host" 101 $hostName 0 0 ("{0}_host" -f $Tag)
Start-Sleep -Seconds 3
$guestProbe = $null
if ($Scenario -eq "duo") {
    $guestProbe = Start-Probe "guest" 102 "Guest" 1 1 ("{0}_guest" -f $Tag)
}

$timeoutSeconds = 30 + $Seconds + 40
$deadline = (Get-Date).AddSeconds($timeoutSeconds)
while ((Get-Date) -lt $deadline) {
    $alive = @()
    if ($hostProbe -and -not $hostProbe.HasExited) { $alive += "host" }
    if ($guestProbe -and -not $guestProbe.HasExited) { $alive += "guest" }
    if ($alive.Count -eq 0) { break }
    Start-Sleep -Seconds 3
}

foreach ($process in @($hostProbe, $guestProbe)) {
    if ($process -and -not $process.HasExited) {
        Write-Host ("Probe {0} still running after {1}s, stopping" -f $process.Id, $timeoutSeconds)
        Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue
    }
}

Write-Host ""
Write-Host "=== Results ==="
Get-ChildItem $outDir -Filter ("{0}_*.json" -f $Tag) | ForEach-Object {
    Write-Host ""
    Write-Host ("--- {0} ---" -f $_.Name)
    Get-Content $_.FullName -Raw | Write-Output
}
