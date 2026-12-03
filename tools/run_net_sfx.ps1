param(
    [int]$Seconds = 24,
    [string]$Tag = "",
    [string]$Mode = "after",
    [int]$Port = 8096
)

# Sound replication probe runner. Starts a local Go server on $Port (no DB) and
# three real clients (host, guest1, guest2) with --sfx-net-log, then counts the
# [SFX-QA] lines game.gd prints per role.
#
#   powershell -File tools/run_net_sfx.ps1 -Mode before -Tag baseline
#   powershell -File tools/run_net_sfx.ps1 -Mode after  -Tag after
#
# Mode "after" gates hit/death/shell_bolt/shell_hit: the host and both guests
# must have heard each event and their counts must differ by at most 1.

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
Set-Location $root

$outDir = Join-Path $root "docs\qa-sound"
New-Item -ItemType Directory -Force -Path $outDir | Out-Null
if ([string]::IsNullOrWhiteSpace($Tag)) { $Tag = Get-Date -Format "HHmmss" }

function Test-Server {
    try {
        $response = Invoke-WebRequest -Uri ("http://127.0.0.1:{0}/health" -f $Port) -UseBasicParsing -TimeoutSec 2
        return $response.StatusCode -eq 200
    } catch {
        return $false
    }
}

if (Test-Server) {
    try {
        $connections = Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction Stop
        foreach ($connection in $connections) {
            Write-Host ("Stopping old server pid {0} on :{1}" -f $connection.OwningProcess, $Port)
            Stop-Process -Id $connection.OwningProcess -Force -ErrorAction SilentlyContinue
        }
        Start-Sleep -Seconds 2
    } catch { }
}

if (-not (Test-Server)) {
    Write-Host ("Starting local server on :{0} (DATABASE_URL empty) ..." -f $Port)
    $env:PORT = "$Port"
    $env:DATABASE_URL = ""
    Start-Process -FilePath "go" -ArgumentList @("run", ".") `
        -WorkingDirectory (Join-Path $root "server") `
        -RedirectStandardOutput ("{0}\ts_sfx_server_{1}.out.log" -f $env:TEMP, $Tag) `
        -RedirectStandardError ("{0}\ts_sfx_server_{1}.err.log" -f $env:TEMP, $Tag) `
        -WindowStyle Hidden | Out-Null
    for ($i = 0; $i -lt 40; $i++) {
        Start-Sleep -Seconds 1
        if (Test-Server) { break }
    }
    if (-not (Test-Server)) { throw ("local server did not start on :{0}" -f $Port) }
}

function Start-Probe([string]$Role, [int]$PlayerId, [string]$Name, [int]$Class, [int]$Team) {
    $log = Join-Path $outDir ("{0}_{1}.log" -f $Tag, $Role)
    $godotArgs = @(
        "--path", ".", "--fixed-fps", "60", "tools/NetSfxProbe.tscn", "--",
        "--role=$Role", "--pid=$PlayerId", "--name=$Name",
        "--class=$Class", "--team=$Team",
        "--ws=ws://127.0.0.1:$Port/ws",
        "--seconds=$Seconds", "--sfx-net-log"
    )
    Write-Host ("Launching {0}: {1}" -f $Role, ($godotArgs -join " "))
    $process = Start-Process -FilePath "godot_console" -ArgumentList $godotArgs `
        -WorkingDirectory $root -PassThru -WindowStyle Minimized `
        -RedirectStandardOutput $log -RedirectStandardError ("{0}.err.log" -f $log)
    return $process
}

$hostProc = Start-Probe "host" 201 "SfxHost" 0 0
Start-Sleep -Seconds 2
$guest1 = Start-Probe "guest1" 202 "SfxGuestOne" 1 1
Start-Sleep -Seconds 2
$guest2 = Start-Probe "guest2" 203 "SfxGuestTwo" 2 0

# ~30 s matchmaking + live span + startup slack.
$timeoutSeconds = 30 + $Seconds + 50
$deadline = (Get-Date).AddSeconds($timeoutSeconds)
while ((Get-Date) -lt $deadline) {
    $alive = 0
    if ($hostProc -and -not $hostProc.HasExited) { $alive++ }
    if ($guest1 -and -not $guest1.HasExited) { $alive++ }
    if ($guest2 -and -not $guest2.HasExited) { $alive++ }
    if ($alive -eq 0) { break }
    Start-Sleep -Seconds 3
}

foreach ($process in @($hostProc, $guest1, $guest2)) {
    if ($process -and -not $process.HasExited) {
        Write-Host ("Probe pid {0} still running after {1}s, stopping" -f $process.Id, $timeoutSeconds)
        Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue
    }
}
Start-Sleep -Seconds 2

function Get-SfxCounts([string]$Path) {
    $counts = @{}
    if (-not (Test-Path $Path)) { return $counts }
    foreach ($line in Get-Content $Path) {
        $match = [regex]::Match($line, '^\[SFX-QA\] role=(host|guest) event=(\w+) src=(-?\d+) target=(-?\d+) via=(\w+) wall=(\d+)')
        if (-not $match.Success) { continue }
        $event = $match.Groups[2].Value
        if (-not $counts.ContainsKey($event)) { $counts[$event] = 0 }
        $counts[$event] = [int]$counts[$event] + 1
    }
    return $counts
}

function Get-SfxWalls([string]$Path) {
    $walls = @{}
    if (-not (Test-Path $Path)) { return $walls }
    foreach ($line in Get-Content $Path) {
        $match = [regex]::Match($line, '^\[SFX-QA\] role=(host|guest) event=(\w+) src=(-?\d+) target=(-?\d+) via=(\w+) wall=(\d+)')
        if (-not $match.Success) { continue }
        $event = $match.Groups[2].Value
        if (-not $walls.ContainsKey($event)) { $walls[$event] = New-Object System.Collections.ArrayList }
        [void]$walls[$event].Add([long]$match.Groups[6].Value)
    }
    return $walls
}

$hostCounts = Get-SfxCounts (Join-Path $outDir ("{0}_host.log" -f $Tag))
$g1Counts = Get-SfxCounts (Join-Path $outDir ("{0}_guest1.log" -f $Tag))
$g2Counts = Get-SfxCounts (Join-Path $outDir ("{0}_guest2.log" -f $Tag))
$hostWalls = Get-SfxWalls (Join-Path $outDir ("{0}_host.log" -f $Tag))
$g1Walls = Get-SfxWalls (Join-Path $outDir ("{0}_guest1.log" -f $Tag))
$g2Walls = Get-SfxWalls (Join-Path $outDir ("{0}_guest2.log" -f $Tag))

function Count-Of($Counts, [string]$Event) {
    if ($Counts.ContainsKey($Event)) { return [int]$Counts[$Event] }
    return 0
}

## Chronological pairing of one guest's event sequence with the host's. Both
## clients receive the same server broadcast, so order is stable; counts may
## differ by one at the start/end (accepted by the count gate). The delta is the
## real delivery latency of the replicated sound on the same system clock.
function Max-Latency($HostWalls, $GuestWalls, [string]$Event) {
    if (-not $HostWalls.ContainsKey($Event) -or -not $GuestWalls.ContainsKey($Event)) { return -1 }
    $hostTimes = @($HostWalls[$Event] | Sort-Object)
    $guestTimes = @($GuestWalls[$Event] | Sort-Object)
    $count = [Math]::Min($hostTimes.Count, $guestTimes.Count)
    if ($count -eq 0) { return -1 }
    $max = 0
    for ($i = 0; $i -lt $count; $i++) {
        $delta = [Math]::Abs([long]$hostTimes[$i] - [long]$guestTimes[$i])
        if ($delta -gt $max) { $max = $delta }
    }
    return $max
}

$gateEvents = @("hit", "death", "shell_bolt", "shell_hit")
$reportEvents = @("hit", "death", "shell_bolt", "shell_hit", "swing", "cast")
$failures = @()
$summary = @()
$summary += ("SFX_TAG={0} mode={1} seconds={2}" -f $Tag, $Mode, $Seconds)

foreach ($event in $reportEvents) {
    $h = Count-Of $hostCounts $event
    $g1 = Count-Of $g1Counts $event
    $g2 = Count-Of $g2Counts $event
    $delta = [Math]::Max([Math]::Abs($h - $g1), [Math]::Abs($h - $g2))
    $line = ("SOUND {0}: host={1}({2}) guest1={3}({4}) guest2={5}({6}) delta={7}" -f `
        $event, $(if ($h -gt 0) { "yes" } else { "no" }), $h, `
        $(if ($g1 -gt 0) { "yes" } else { "no" }), $g1, `
        $(if ($g2 -gt 0) { "yes" } else { "no" }), $g2, $delta)
    Write-Host $line
    $summary += $line
    if ($Mode -eq "after" -and $gateEvents -contains $event) {
        if ($h -le 0) { $failures += ("{0}: host heard nothing" -f $event) }
        if ($g1 -le 0) { $failures += ("{0}: guest1 heard nothing" -f $event) }
        if ($g2 -le 0) { $failures += ("{0}: guest2 heard nothing" -f $event) }
        if ($delta -gt 1) { $failures += ("{0}: count delta {1} > 1" -f $event, $delta) }
        $lat1 = Max-Latency $hostWalls $g1Walls $event
        $lat2 = Max-Latency $hostWalls $g2Walls $event
        $latLine = ("SOUND latency {0}: guest1_max_ms={1} guest2_max_ms={2}" -f $event, $lat1, $lat2)
        Write-Host $latLine
        $summary += $latLine
        if ($lat1 -lt 0 -or $lat2 -lt 0 -or $lat1 -gt 150 -or $lat2 -gt 150) {
            $failures += ("{0}: latency g1={1}ms g2={2}ms (budget 150)" -f $event, $lat1, $lat2)
        }
    }
}

$summaryPath = Join-Path $outDir ("{0}_summary.txt" -f $Tag)
$summary | Set-Content -Path $summaryPath -Encoding UTF8

Write-Host ""
if ($Mode -eq "after") {
    $summary += ("SOUND_SUMMARY failures={0} log={1}" -f $failures.Count, $summaryPath)
    if ($failures.Count -gt 0) {
        foreach ($failure in $failures) { Write-Host ("FAIL " + $failure) }
        Write-Host ("SOUND_SUMMARY failures={0}" -f $failures.Count)
        exit 1
    }
    Write-Host "SOUND_SUMMARY failures=0"
    exit 0
}
Write-Host ("SOUND_BASELINE_SAVED {0}" -f $summaryPath)
exit 0

