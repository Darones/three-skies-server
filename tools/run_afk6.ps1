param(
    [int]$Seconds = 300,
    [int]$FreezeAt = 90,
    [int]$DropAt = 90,
    [int]$Port = 8093,
    [string]$Tag = ""
)

# Test-only runner for tools/Afk6Probe.tscn: six real headless clients in one
# room, all AFK after 60 s. AFK5 simulates a hung tab (focus hidden, no packets,
# socket kept), AFK6 a hard drop. The match keeps running; after the 60 s grace
# both slots become server bots and the surviving host must simulate them.
#
#   powershell -File tools/run_afk6.ps1 -Seconds 300
#
# No game code is modified. Logs + per-client JSON: docs/qa-afk6/<tag>/.

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
Set-Location $root

if ([string]::IsNullOrWhiteSpace($Tag)) { $Tag = Get-Date -Format "HHmmss" }
$outDir = Join-Path $root ("docs\qa-afk6\{0}" -f $Tag)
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
    Write-Host ("Starting local server on :{0} (grace=60 s)" -f $Port)
    $env:PORT = "$Port"
    $env:DATABASE_URL = ""
    $env:THREE_SKIES_WS_GRACE_SECONDS = "60"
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
    @{ Role = "AFK1"; Id = 101; Name = "AFK1"; Class = 0; Team = 0 },
    @{ Role = "AFK2"; Id = 102; Name = "AFK2"; Class = 1; Team = 0 },
    @{ Role = "AFK3"; Id = 103; Name = "AFK3"; Class = 2; Team = 0 },
    @{ Role = "AFK4"; Id = 104; Name = "AFK4"; Class = 0; Team = 1 },
    @{ Role = "AFK5"; Id = 105; Name = "AFK5"; Class = 1; Team = 1 },
    @{ Role = "AFK6"; Id = 106; Name = "AFK6"; Class = 2; Team = 1 }
)

$processes = @()
foreach ($player in $players) {
    $log = Join-Path $outDir ("{0}_{1}.log" -f $Tag, $player.Role)
    $err = Join-Path $outDir ("{0}_{1}.err.log" -f $Tag, $player.Role)
    $json = Join-Path $outDir ("{0}_{1}.json" -f $Tag, $player.Role)
    $extra = @()
    if ($player.Role -eq "AFK5" -and $FreezeAt -gt 0) { $extra += ("--freeze-at={0}" -f $FreezeAt) }
    if ($player.Role -eq "AFK6" -and $DropAt -gt 0) { $extra += ("--drop-at={0}" -f $DropAt) }
    $args = @(
        "--headless", "--path", ".", "tools/Afk6Probe.tscn", "--",
        ("--role={0}" -f $player.Role), ("--pid={0}" -f $player.Id),
        ("--name={0}" -f $player.Name), ("--class={0}" -f $player.Class),
        ("--team={0}" -f $player.Team), ("--ws=ws://127.0.0.1:{0}/ws" -f $Port),
        ("--seconds={0}" -f $Seconds), "--hb",
        ("--out={0}" -f $json), ("--tag={0}-{1}" -f $Tag, $player.Role)
    ) + $extra
    Write-Host ("Launching {0}: pid={1} class={2} {3}" -f $player.Role, $player.Id, $player.Class, ($extra -join " "))
    $process = Start-Process -FilePath "godot_console" -ArgumentList $args `
        -WorkingDirectory $root -PassThru -WindowStyle Hidden `
        -RedirectStandardOutput $log -RedirectStandardError $err
    $processes += [pscustomobject]@{ Role = $player.Role; Process = $process; Log = $log; Err = $err; Json = $json }
    Start-Sleep -Milliseconds 900
}

$timeoutSeconds = $Seconds + 210
$deadline = (Get-Date).AddSeconds($timeoutSeconds)
$lastReport = Get-Date
while ((Get-Date) -lt $deadline) {
    $alive = 0
    foreach ($entry in $processes) {
        if ($entry.Process -and -not $entry.Process.HasExited) { $alive++ }
    }
    if ($alive -eq 0) { break }
    if (((Get-Date) - $lastReport).TotalSeconds -ge 30) {
        $lastReport = Get-Date
        Write-Host ("... {0} client(s) still running" -f $alive)
    }
    Start-Sleep -Seconds 3
}

foreach ($entry in $processes) {
    if ($entry.Process -and -not $entry.Process.HasExited) {
        Write-Host ("Stopping {0} pid {1} (timeout)" -f $entry.Role, $entry.Process.Id)
        Stop-Process -Id $entry.Process.Id -Force -ErrorAction SilentlyContinue
    }
}
Start-Sleep -Seconds 2

Write-Host ""
$failures = 0
$rows = @()
foreach ($entry in $processes) {
    $role = $entry.Role
    if (-not (Test-Path $entry.Log)) {
        Write-Host ("{0}: NO LOG" -f $role)
        $failures++
        continue
    }
    $content = Get-Content $entry.Log -Raw
    $result = (($content -split "`n") | Where-Object { $_ -match "AFK6_RESULT" } | Select-Object -Last 1)
    $slow = ([regex]::Matches($content, "\[HB\] PROBE_SLOW")).Count + ([regex]::Matches($content, "\[HB\] SLOW")).Count
    $hang = ([regex]::Matches($content, "\[HB\] WATCHDOG HANG")).Count
    $scriptErrors = ([regex]::Matches($content, "SCRIPT ERROR")).Count
    $parseErrors = ([regex]::Matches($content, "Parse Error")).Count
    $bufferFull = ([regex]::Matches($content, "Buffer payload full")).Count
    $invalid = ([regex]::Matches($content, "invalid")).Count
    $disconnects = ([regex]::Matches($content, "\[NET\] probe disconnected")).Count
    $focus = ([regex]::Matches($content, "focus hidden")).Count
    $resume = ([regex]::Matches($content, "resume")).Count
    $botZero = ([regex]::Matches($content, "\[BOT\] id=\S+ .*moved=0.00m")).Count
    $afkZero = ([regex]::Matches($content, "\[AFK\] moved=0")).Count
    $data = $null
    if (Test-Path $entry.Json) {
        try { $data = Get-Content $entry.Json -Raw | ConvertFrom-Json } catch { }
    }
    $maxMs = "?"; $p95Ms = "?"; $afkAt = "?"; $coins = "?"; $dmgBotHuman = "?"; $crystalChanges = "?"; $rosterCount = "?"
    if ($data -ne $null) {
        $maxMs = $data.max_frame_ms; $p95Ms = $data.p95_frame_ms
        $afkAt = $data.afk_at_msec; $coins = $data.coins_local
        $dmgBotHuman = $data.dmg.bot_to_human
        $crystalChanges = $data.crystal_owner_changes_without_death
        $rosterCount = $data.identity.Count
    }
    $row = [pscustomobject]@{
        Role = $role; Result = if ($result) { ($result.Trim() -replace "AFK6_RESULT ", "") } else { "NO RESULT" }
        MaxMs = $maxMs; P95Ms = $p95Ms; Slow = $slow; Hang = $hang
        ScriptErr = $scriptErrors; ParseErr = $parseErrors; BufferFull = $bufferFull
        Invalid = $invalid; Disconnect = $disconnects; Focus = $focus; Resume = $resume
        BotZero = $botZero; AfkZero = $afkZero; AfkAt = $afkAt; Coins = $coins
        DmgBotHuman = $dmgBotHuman; CrystalNoDeath = $crystalChanges; Identity = $rosterCount
    }
    $rows += $row
    if (-not $result) { $failures++ }
}
$rows | Format-Table -AutoSize | Out-String -Width 400 | Write-Host

if (Test-Path $serverErr) {
    $serverContent = Get-Content $serverErr -Raw
    $ticks = ([regex]::Matches($serverContent, "\[WS\] bots tick")).Count
    $tickZero = ([regex]::Matches($serverContent, "\[WS\] bots tick .*moved=0")).Count
    $hostMoves = ([regex]::Matches($serverContent, "host role moved|disconnected player|slot expired")).Count
    Write-Host ("server: bots_tick={0} bots_tick_moved0={1} host/grace/expiry_events={2}" -f $ticks, $tickZero, $hostMoves)
}

Write-Host ("AFK6_RUN_DIR {0}" -f $outDir)
Write-Host ("AFK6_SUMMARY tag={0} failures={1}" -f $Tag, $failures)
if ($failures -gt 0) { exit 1 }
exit 0
