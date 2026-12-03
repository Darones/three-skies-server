param(
    [int]$Seconds = 60,
    [int]$Port = 8101,
    [string]$Tag = ""
)

# Test-only runner: three real headless clients in one room on the local Go
# server (DATABASE_URL empty, no production touched). Proves the bot goal change
# does not introduce SCRIPT ERROR / parse errors on host or guests.
#
#   powershell -File tools/run_botgoal_net.ps1 -Seconds 60
#
# Logs: docs/qa-botgoal/net-<tag>/.

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
Set-Location $root

if ([string]::IsNullOrWhiteSpace($Tag)) { $Tag = Get-Date -Format "HHmmss" }
$outDir = Join-Path $root ("docs\qa-botgoal\net-{0}" -f $Tag)
New-Item -ItemType Directory -Force -Path $outDir | Out-Null

function Test-Server([int]$p) {
    try {
        $response = Invoke-WebRequest -Uri ("http://127.0.0.1:{0}/health" -f $p) -UseBasicParsing -TimeoutSec 2
        return $response.StatusCode -eq 200
    } catch { return $false }
}

$serverOut = Join-Path $outDir "server.out.log"
$serverErr = Join-Path $outDir "server.err.log"
if (-not (Test-Server $Port)) {
    Write-Host ("Starting local server on :{0}" -f $Port)
    $env:PORT = "$Port"
    $env:DATABASE_URL = ""
    Start-Process -FilePath "go" -ArgumentList @("run", ".") `
        -WorkingDirectory (Join-Path $root "server") `
        -RedirectStandardOutput $serverOut -RedirectStandardError $serverErr `
        -WindowStyle Hidden | Out-Null
    for ($i = 0; $i -lt 45; $i++) {
        Start-Sleep -Seconds 1
        if (Test-Server $Port) { break }
    }
    if (-not (Test-Server $Port)) { throw ("local server did not start on :{0}" -f $Port) }
} else {
    Write-Host ("Server already answering on :{0}; using it" -f $Port)
}

$players = @(
    @{ Role = "HOST"; Id = 201; Name = "GoalHost"; Class = 0; Team = 0 },
    @{ Role = "GUEST1"; Id = 202; Name = "GoalGuest1"; Class = 1; Team = 0 },
    @{ Role = "GUEST2"; Id = 203; Name = "GoalGuest2"; Class = 2; Team = 1 }
)

$processes = @()
foreach ($player in $players) {
    $log = Join-Path $outDir ("{0}_{1}.log" -f $Tag, $player.Role)
    $err = Join-Path $outDir ("{0}_{1}.err.log" -f $Tag, $player.Role)
    $json = Join-Path $outDir ("{0}_{1}.json" -f $Tag, $player.Role)
    $args = @(
        "--headless", "--path", ".", "tools/Afk6Probe.tscn", "--",
        ("--role={0}" -f $player.Role), ("--pid={0}" -f $player.Id),
        ("--name={0}" -f $player.Name), ("--class={0}" -f $player.Class),
        ("--team={0}" -f $player.Team), ("--ws=ws://127.0.0.1:{0}/ws" -f $Port),
        ("--seconds={0}" -f $Seconds), "--hb",
        ("--out={0}" -f $json), ("--tag={0}-{1}" -f $Tag, $player.Role)
    )
    Write-Host ("Launching {0}: pid={1} class={2} team={3}" -f $player.Role, $player.Id, $player.Class, $player.Team)
    $process = Start-Process -FilePath "godot_console" -ArgumentList $args `
        -WorkingDirectory $root -PassThru -WindowStyle Hidden `
        -RedirectStandardOutput $log -RedirectStandardError $err
    $processes += [pscustomobject]@{ Role = $player.Role; Process = $process; Log = $log; Err = $err; Json = $json }
    Start-Sleep -Milliseconds 900
}

$deadline = (Get-Date).AddSeconds($Seconds + 150)
while ((Get-Date) -lt $deadline) {
    $alive = 0
    foreach ($entry in $processes) {
        if ($entry.Process -and -not $entry.Process.HasExited) { $alive++ }
    }
    if ($alive -eq 0) { break }
    Start-Sleep -Seconds 3
}

foreach ($entry in $processes) {
    if ($entry.Process -and -not $entry.Process.HasExited) {
        Write-Host ("Stopping {0} pid {1} (timeout)" -f $entry.Role, $entry.Process.Id)
        Stop-Process -Id $entry.Process.Id -Force -ErrorAction SilentlyContinue
    }
}

Write-Host ""
$failures = 0
$rows = @()
foreach ($entry in $processes) {
    if (-not (Test-Path $entry.Log)) {
        Write-Host ("{0}: NO LOG" -f $entry.Role)
        $failures++
        continue
    }
    $content = Get-Content $entry.Log -Raw
    $live = (($content -split "`n") | Where-Object { $_ -match "AFK6 live" } | Select-Object -Last 1)
    $scriptErrors = ([regex]::Matches($content, "SCRIPT ERROR")).Count
    $parseErrors = ([regex]::Matches($content, "Parse Error")).Count
    $hang = ([regex]::Matches($content, "WATCHDOG HANG")).Count
    $rows += [pscustomobject]@{
        Role = $entry.Role
        Live = if ($live) { "yes" } else { "NO" }
        ScriptErr = $scriptErrors
        ParseErr = $parseErrors
        Hang = $hang
    }
    if (-not $live) { $failures++ }
    if ($scriptErrors -gt 0 -or $parseErrors -gt 0) { $failures++ }
}
$rows | Format-Table -AutoSize | Out-String -Width 300 | Write-Host
if ($serverErr -and (Test-Path $serverErr)) {
    $serverContent = Get-Content $serverErr -Raw
    $panic = ([regex]::Matches($serverContent, "panic")).Count
    Write-Host ("server: panics={0}" -f $panic)
    if ($panic -gt 0) { $failures++ }
}
Write-Host ("BOTGOAL_NET_RUN_DIR {0}" -f $outDir)
Write-Host ("BOTGOAL_NET_SUMMARY tag={0} failures={1}" -f $Tag, $failures)
if ($failures -gt 0) { exit 1 }
exit 0
