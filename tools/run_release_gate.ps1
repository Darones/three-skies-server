param(
    [int]$Seconds = 300,
    [int]$Clients = 6,
    [int]$LeaveAt = 60,
    [int]$FreezeAt = 90,
    [double]$FreezeFor = 15,
    [int]$Port = 8100,
    [int]$MaxP95Ms = 100,
    [int]$MaxFrameMs = 500,
    [string]$Tag = "",
    [switch]$NoServer
)

# Reference release gate for three-skies (2026-12-03, tools only).
#
# One local Go server (127.0.0.1, DATABASE_URL="", production grace/silence
# defaults) plus $Clients real headless clients of three classes in one normal
# match. Two chaos events, both through the existing Afk6Probe flags:
#   * Gate2 hard-drops its socket at live+$LeaveAt (a player quitting);
#   * Gate1 (first join = host) is frozen at live+$FreezeAt: focus hidden and
#     the tree paused, exactly like tools/net_left_probe.gd's hidden tab. With
#     -FreezeFor > 0 it comes back (a backgrounded tab returning).
#
# At the end it collects, per client and from the server log:
#   0 SCRIPT ERROR / Parse Error / Buffer payload full;
#   frame max / p95 / count >= 100 ms / count >= 500 ms per client;
#   server bots: did they move, total metres, damage events;
#   shard: every carrier change explained by death / afk / disconnect;
#   identity: class + nickname + id of every roster member on every client;
#   RELEASE_GATE=PASS/FAIL with the reason list.
#
#   powershell -File tools/run_release_gate.ps1                     # the 5 min gate
#   powershell -File tools/run_release_gate.ps1 -Seconds 60 -Clients 3 `
#       -LeaveAt 30 -FreezeAt 20 -FreezeFor 10                       # smoke
#
# Logs, per-client JSON, gate.json and SUMMARY.md land in
# docs/qa-release/<timestamp>/. Local only: no deploy, no game code change.

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
Set-Location $root

if ($Clients -lt 2 -or $Clients -gt 6) { throw "-Clients must be 2..6 (roomSlots=6)" }
if ($Seconds -lt 20) { throw "-Seconds must be >= 20" }
if ($LeaveAt -ge $Seconds) { $LeaveAt = 0 }
if ($FreezeAt -ge $Seconds) { $FreezeAt = 0 }
if ([string]::IsNullOrWhiteSpace($Tag)) { $Tag = Get-Date -Format "yyyy-MM-dd_HHmmss" }
$outDir = Join-Path $root ("docs\qa-release\{0}" -f $Tag)
New-Item -ItemType Directory -Force -Path $outDir | Out-Null

$runLog = New-Object System.Collections.ArrayList
function Say([string]$message) {
    Write-Host $message
    [void]$runLog.Add($message)
}

function Test-Server([int]$p) {
    try {
        $response = Invoke-WebRequest -Uri ("http://127.0.0.1:{0}/health" -f $p) -UseBasicParsing -TimeoutSec 2
        return $response.StatusCode -eq 200
    } catch { return $false }
}

function Read-Text([string]$path) {
    if (-not (Test-Path $path)) { return "" }
    return [System.IO.File]::ReadAllText($path, [System.Text.Encoding]::UTF8)
}

function Count-Of([string]$text, [string]$needle) {
    if ([string]::IsNullOrEmpty($text) -or [string]::IsNullOrEmpty($needle)) { return 0 }
    return ([regex]::Matches($text, [regex]::Escape($needle))).Count
}

# ---------------------------------------------------------------- players ----
$allPlayers = @(
    [pscustomobject]@{ Role = "Gate1"; Name = "Gate1"; Id = 301; Class = 0; Team = 0; Freeze = $true;  Drop = $false },
    [pscustomobject]@{ Role = "Gate2"; Name = "Gate2"; Id = 302; Class = 1; Team = 1; Freeze = $false; Drop = $true  },
    [pscustomobject]@{ Role = "Gate3"; Name = "Gate3"; Id = 303; Class = 2; Team = 0; Freeze = $false; Drop = $false },
    [pscustomobject]@{ Role = "Gate4"; Name = "Gate4"; Id = 304; Class = 0; Team = 1; Freeze = $false; Drop = $false },
    [pscustomobject]@{ Role = "Gate5"; Name = "Gate5"; Id = 305; Class = 1; Team = 0; Freeze = $false; Drop = $false },
    [pscustomobject]@{ Role = "Gate6"; Name = "Gate6"; Id = 306; Class = 2; Team = 1; Freeze = $false; Drop = $false }
)
$players = @($allPlayers[0..($Clients - 1)])

# ------------------------------------------------------------------ server ----
$serverPort = 0
for ($i = 0; $i -lt 10; $i++) {
    $candidate = $Port + $i
    $listener = Get-NetTCPConnection -LocalPort $candidate -State Listen -ErrorAction SilentlyContinue
    if (-not $listener) { $serverPort = $candidate; break }
}
if ($serverPort -eq 0) { throw ("no free port in {0}..{1}; stop a stale local server first" -f $Port, ($Port + 9)) }

$serverOut = Join-Path $outDir "server.out.log"
$serverErr = Join-Path $outDir "server.err.log"
$goProcess = $null
$serverPid = 0

$processes = @()
$startedAt = Get-Date

try {
    if (-not $NoServer) {
        Say ("Starting local server on :{0} (DATABASE_URL='', grace/silence = code defaults)" -f $serverPort)
        $env:PORT = "$serverPort"
        $env:DATABASE_URL = ""
        Remove-Item Env:\THREE_SKIES_WS_GRACE_SECONDS -ErrorAction SilentlyContinue
        Remove-Item Env:\THREE_SKIES_WS_HOST_SILENCE_SECONDS -ErrorAction SilentlyContinue
        $goProcess = Start-Process -FilePath "go" -ArgumentList @("run", ".") `
            -WorkingDirectory (Join-Path $root "server") `
            -RedirectStandardOutput $serverOut -RedirectStandardError $serverErr `
            -WindowStyle Hidden -PassThru
        for ($i = 0; $i -lt 90; $i++) {
            Start-Sleep -Seconds 1
            if (Test-Server $serverPort) { break }
        }
        if (-not (Test-Server $serverPort)) { throw ("local server did not start on :{0}" -f $serverPort) }
        try {
            $serverPid = [int](Get-NetTCPConnection -LocalPort $serverPort -State Listen -ErrorAction Stop | Select-Object -First 1).OwningProcess
        } catch { $serverPid = 0 }
        Say ("Server ready on :{0} pid={1}" -f $serverPort, $serverPid)
    } else {
        Say ("Using the server already answering on :{0}" -f $serverPort)
    }

    # --------------------------------------------------------------- clients ----
    foreach ($player in $players) {
        $log = Join-Path $outDir ("{0}_{1}.log" -f $Tag, $player.Role)
        $err = Join-Path $outDir ("{0}_{1}.err.log" -f $Tag, $player.Role)
        $json = Join-Path $outDir ("{0}_{1}.json" -f $Tag, $player.Role)
        $probeArgs = @(
            "--headless", "--path", ".", "--fixed-fps", "60", "tools/Afk6Probe.tscn", "--",
            ("--role={0}" -f $player.Role), ("--pid={0}" -f $player.Id),
            ("--name={0}" -f $player.Name), ("--class={0}" -f $player.Class),
            ("--team={0}" -f $player.Team), ("--ws=ws://127.0.0.1:{0}/ws" -f $serverPort),
            ("--seconds={0}" -f $Seconds), "--pace=60", "--ready",
            ("--out={0}" -f $json), ("--tag={0}-{1}" -f $Tag, $player.Role)
        )
        if ($player.Freeze -and $FreezeAt -gt 0) {
            $probeArgs += @("--freeze-at=$FreezeAt", "--freeze-mode=pause", "--freeze-for=$FreezeFor")
        }
        if ($player.Drop -and $LeaveAt -gt 0) {
            $probeArgs += @("--drop-at=$LeaveAt")
        }
        Say ("Launching {0}: class={1} team={2} {3}" -f $player.Role, $player.Class, $player.Team,
            (($probeArgs | Where-Object { $_ -like "--freeze-at=*" -or $_ -like "--drop-at=*" }) -join " "))
        $process = Start-Process -FilePath "godot_console" -ArgumentList $probeArgs `
            -WorkingDirectory $root -PassThru -WindowStyle Hidden `
            -RedirectStandardOutput $log -RedirectStandardError $err
        $processes += [pscustomobject]@{
            Role = $player.Role; Process = $process; Log = $log; Err = $err; Json = $json
        }
        Start-Sleep -Milliseconds 900
    }

    # ---------------------------------------------------------------- wait ----
    $timeoutSeconds = 60 + $Seconds + 120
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
            Say ("... {0}/{1} client(s) still running" -f $alive, $processes.Count)
        }
        Start-Sleep -Seconds 3
    }

    foreach ($entry in $processes) {
        if ($entry.Process -and -not $entry.Process.HasExited) {
            Say ("Stopping {0} pid {1} (deadline)" -f $entry.Role, $entry.Process.Id)
            Stop-Process -Id $entry.Process.Id -Force -ErrorAction SilentlyContinue
        }
    }
    Start-Sleep -Seconds 2
    foreach ($entry in $processes) {
        $code = -999
        try { $entry.Process.Refresh(); $code = $entry.Process.ExitCode } catch { }
        Say ("{0} exited with code {1}" -f $entry.Role, $code)
    }
} finally {
    foreach ($entry in $processes) {
        if ($entry.Process -and -not $entry.Process.HasExited) {
            Stop-Process -Id $entry.Process.Id -Force -ErrorAction SilentlyContinue
        }
    }
    if (-not $NoServer) {
        if ($serverPid -gt 0) {
            Stop-Process -Id $serverPid -Force -ErrorAction SilentlyContinue
        }
        if ($goProcess -and -not $goProcess.HasExited) {
            Stop-Process -Id $goProcess.Id -Force -ErrorAction SilentlyContinue
        }
        Say "Local server stopped"
    }
}

$elapsedSeconds = [int]((Get-Date) - $startedAt).TotalSeconds
Say ("Run wall time: {0} s" -f $elapsedSeconds)

# ------------------------------------------------------------- analysis ----
$failures = New-Object System.Collections.ArrayList
$warnings = New-Object System.Collections.ArrayList
function Fail([string]$reason) { [void]$failures.Add($reason) }
function Warn([string]$reason) { [void]$warnings.Add($reason) }

$serverText = (Read-Text $serverErr) + "`n" + (Read-Text $serverOut)

$serverScriptErr = Count-Of $serverText "SCRIPT ERROR"
$serverParseErr = Count-Of $serverText "Parse Error"
$serverBufferFull = Count-Of $serverText "Buffer payload full"
if ($serverScriptErr -gt 0) { Fail ("server: SCRIPT ERROR x{0}" -f $serverScriptErr) }
if ($serverParseErr -gt 0) { Fail ("server: Parse Error x{0}" -f $serverParseErr) }
if ($serverBufferFull -gt 0) { Fail ("server: Buffer payload full x{0}" -f $serverBufferFull) }

# Server-side events.
$crystalDrops = @()
$crystalPickups = 0
$crystalDelivers = 0
$crystalRebinds = 0
$dropReasonCounts = @{}
foreach ($m in [regex]::Matches($serverText, "crystal drop room=(\d+) player=(-?\d+) reason=(\w+)")) {
    $reason = $m.Groups[3].Value
    $crystalDrops += [pscustomobject]@{ Player = [int]$m.Groups[2].Value; Reason = $reason }
    if ($dropReasonCounts.ContainsKey($reason)) { $dropReasonCounts[$reason]++ } else { $dropReasonCounts[$reason] = 1 }
}
$crystalPickups = ([regex]::Matches($serverText, "crystal pickup room=\d+ player=-?\d+")).Count
$crystalDelivers = ([regex]::Matches($serverText, "crystal deliver room=\d+ player=-?\d+")).Count
$crystalRebinds = ([regex]::Matches($serverText, "crystal rebind room=\d+ player=-?\d+")).Count
if ($crystalPickups -eq 0 -and $crystalDrops.Count -eq 0) {
    Warn "shard never picked up in this window: no carrier change to verify"
}
$allowedDropReasons = @("death", "afk", "disconnect")
foreach ($reason in $dropReasonCounts.Keys) {
    if ($allowedDropReasons -notcontains $reason) {
        Fail ("crystal drop with unexplained reason '{0}' x{1}" -f $reason, $dropReasonCounts[$reason])
    }
}

$botTicks = @()
foreach ($m in [regex]::Matches($serverText, "\[WS\] bots tick room=(\d+) bots=(\d+) moved=(\d+)")) {
    $botTicks += [pscustomobject]@{ Bots = [int]$m.Groups[2].Value; Moved = [int]$m.Groups[3].Value }
}
$tickWithBots = @($botTicks | Where-Object { $_.Bots -gt 0 })
$tickMoved = @($tickWithBots | Where-Object { $_.Moved -gt 0 })
$slotExpired = ([regex]::Matches($serverText, "\[WS\] slot expired player=\d+")).Count
$disconnects = ([regex]::Matches($serverText, "\[WS\] disconnected player=\d+ grace=")).Count
$hostMoved = ([regex]::Matches($serverText, "\[WS\] host \d+ silent for .*host role moved")).Count
$beginLine = ([regex]::Matches($serverText, "\[WS\] begin room=\d+ .*")) 
$beginBots = 0
if ($beginLine.Count -gt 0) {
    $lastBegin = $beginLine[$beginLine.Count - 1].Value
    if ($lastBegin -match "bots=(\d+)") { $beginBots = [int]$Matches[1] }
}

# Per-client results.
$clientRows = @()
$botStats = @{}
$rosterMaps = @{}
$expectedNames = @{}
foreach ($player in $players) { $expectedNames[$player.Name] = $player.Class }

foreach ($entry in $processes) {
    $logText = Read-Text $entry.Log
    $errText = Read-Text $entry.Err
    $allText = $logText + "`n" + $errText
    $data = $null
    $jsonError = ""
    if (Test-Path $entry.Json) {
        try { $data = Get-Content $entry.Json -Raw | ConvertFrom-Json } catch { $jsonError = $_.Exception.Message }
    }

    $scriptErr = Count-Of $allText "SCRIPT ERROR"
    $parseErr = Count-Of $allText "Parse Error"
    $bufferFull = Count-Of $allText "Buffer payload full"

    $liveLine = ([regex]::Matches($logText, "AFK6 live role=(\S+) name=(\S+) class=(\d+) pid=(\d+) peer=(-?\d+) host=(\w+)"))
    $wasHost = $false
    if ($liveLine.Count -gt 0) { $wasHost = ($liveLine[0].Groups[6].Value -eq "true") }
    $spec = $players | Where-Object { $_.Role -eq $entry.Role } | Select-Object -First 1

    # Freeze evidence: the probe prints its frame counter at both ends, so a
    # freeze that produced frames is visible in the log.
    $freezeBegin = ([regex]::Matches($logText, "freeze begin role=\S+ at=\d+ms mode=\S+ for=[\d.]+s host=(\w+) frames=(\d+)"))
    $freezeEnd = ([regex]::Matches($logText, "freeze end role=\S+ at=\d+ms frames=(\d+)"))
    $hostAtFreeze = $false
    $framesAtFreeze = -1
    $framesAfterFreeze = -1
    if ($freezeBegin.Count -gt 0) {
        $hostAtFreeze = ($freezeBegin[0].Groups[1].Value -eq "true")
        $framesAtFreeze = [int]$freezeBegin[0].Groups[2].Value
    }
    if ($freezeEnd.Count -gt 0) { $framesAfterFreeze = [int]$freezeEnd[0].Groups[1].Value }

    $roster = @()
    foreach ($m in [regex]::Matches($logText, "\[ROSTER\] probe role=\S+ id=(-?\d+) bot=(\w+) name=(.*?) class=(-?\d+) team=(-?\d+) slot=(-?\d+)")) {
        $roster += [pscustomobject]@{
            Id = [int]$m.Groups[1].Value; Bot = ($m.Groups[2].Value -eq "true")
            Name = $m.Groups[3].Value.Trim(); Class = [int]$m.Groups[4].Value
            Team = [int]$m.Groups[5].Value; Slot = [int]$m.Groups[6].Value
        }
    }
    if ($roster.Count -gt 0) { $rosterMaps[$entry.Role] = $roster }

    $frames = "?"; $maxMs = "?"; $p95Ms = "?"; $slow100 = "?"; $slow500 = "?"
    $reason = "NO JSON"; $hangMax = 0; $hangEvents = 0; $frozen = $false; $dropped = $false
    $freezeFrom = -1; $freezeTo = -1; $fps = 0.0; $crystalBad = 0
    $identityCount = 0; $identityBad = 0
    $botDamage = 0
    if ($data -ne $null) {
        $frames = $data.frames; $maxMs = [double]$data.max_frame_ms; $p95Ms = [double]$data.p95_frame_ms
        $slow100 = $data.slow_frames_100; $slow500 = $data.slow_frames_500
        $reason = $data.reason; $hangMax = [int]$data.hang_max_ms; $hangEvents = [int]$data.hang_events
        $frozen = [bool]$data.frozen; $dropped = [bool]$data.dropped
        $freezeFrom = [int]$data.freeze.from_msec; $freezeTo = [int]$data.freeze.to_msec
        $crystalBad = [int]$data.crystal_owner_changes_without_death
        # The intentional freeze is not part of the measured match time.
        $activeMs = [double]$data.live_msec - [math]::Max(0.0, [double]($freezeTo - $freezeFrom))
        if ($activeMs -gt 0.0) { $fps = [math]::Round([double]$data.frames / ($activeMs / 1000.0), 1) }
        foreach ($prop in $data.identity.PSObject.Properties) {
            if ($prop.Name -like "mismatch_*") { $identityBad++ } else { $identityCount++ }
        }
        foreach ($prop in $data.dmg.from_sources.PSObject.Properties) {
            if ([int]$prop.Name -lt 0) { $botDamage += [int]$prop.Value }
        }
    } elseif ($jsonError -ne "") {
        Fail ("{0}: JSON unreadable ({1})" -f $entry.Role, $jsonError)
    }

    if ($scriptErr -gt 0) { Fail ("{0}: SCRIPT ERROR x{1}" -f $entry.Role, $scriptErr) }
    if ($parseErr -gt 0) { Fail ("{0}: Parse Error x{1}" -f $entry.Role, $parseErr) }
    if ($bufferFull -gt 0) { Fail ("{0}: Buffer payload full x{1}" -f $entry.Role, $bufferFull) }

    $intentionallyFrozenToEnd = $spec.Freeze -and $FreezeFor -le 0.0 -and ($null -eq $data)
    if ($null -eq $data -and -not $intentionallyFrozenToEnd) {
        Fail ("{0}: no result JSON (log {1})" -f $entry.Role, $entry.Log)
    }

    $inMatch = -not $dropped
    if ($data -ne $null -and $inMatch) {
        if ([double]$maxMs -gt $MaxFrameMs) { Fail ("{0}: max frame {1} ms > {2} ms" -f $entry.Role, $maxMs, $MaxFrameMs) }
        if ([double]$p95Ms -gt $MaxP95Ms) { Fail ("{0}: p95 frame {1} ms > {2} ms" -f $entry.Role, $p95Ms, $MaxP95Ms) }
        if ([int]$slow500 -gt 0) { Fail ("{0}: {1} frame(s) >= 500 ms" -f $entry.Role, $slow500) }
        if ($frozen -and $FreezeFor -gt 0 -and $hangMax -gt ($FreezeFor * 1000.0 + 3000.0)) {
            Fail ("{0}: watchdog hang {1} ms beyond the intentional {2} s freeze" -f $entry.Role, $hangMax, $FreezeFor)
        }
        if (-not $frozen -and $hangEvents -gt 0) {
            Fail ("{0}: watchdog hang events x{1} (max {2} ms)" -f $entry.Role, $hangEvents, $hangMax)
        }
        if ($fps -gt 0 -and $fps -lt 55.0) {
            Warn ("{0}: effective {1} fps under --pace=60 (host too slow?)" -f $entry.Role, $fps)
        }
    }
    if ($crystalBad -gt 0) {
        Fail ("{0}: shard changed carrier without a death x{1}" -f $entry.Role, $crystalBad)
    }

    # Bot movement observed by this client (negative ids = server bots). The
    # per-client totals are merged below by max, not summed across clients.
    $clientBots = @{}
    foreach ($m in [regex]::Matches($logText, "\[AFK\] moved id=(-?\d+) name=(.*?) moved=([0-9.]+)m team=(-?\d+) bot=1 at=(\d+)ms")) {
        $id = [int]$m.Groups[1].Value
        $dist = [double]$m.Groups[3].Value
        $at = [int]$m.Groups[5].Value
        if (-not $clientBots.ContainsKey($id)) {
            $clientBots[$id] = [pscustomobject]@{
                Id = $id; Name = $m.Groups[2].Value.Trim(); Meters = 0.0; Samples = 0
                FirstAt = $at; LastAt = $at; ZeroSpans = 0; Damage = 0
            }
        }
        $stat = $clientBots[$id]
        $stat.Meters += $dist
        $stat.Samples++
        if ($at -lt $stat.FirstAt) { $stat.FirstAt = $at }
        if ($at -gt $stat.LastAt) { $stat.LastAt = $at }
    }
    foreach ($m in [regex]::Matches($logText, "\[AFK\] moved=0 id=(-?\d+) name=.*? bot=1")) {
        $id = [int]$m.Groups[1].Value
        if ($clientBots.ContainsKey($id)) { $clientBots[$id].ZeroSpans++ }
    }
    if ($data -ne $null) {
        foreach ($prop in $data.dmg.from_sources.PSObject.Properties) {
            $id = 0
            if ([int]::TryParse($prop.Name, [ref]$id) -and $id -lt 0 -and $clientBots.ContainsKey($id)) {
                $clientBots[$id].Damage += [int]$prop.Value
            }
        }
    }
    foreach ($id in $clientBots.Keys) {
        $mine = $clientBots[$id]
        if (-not $botStats.ContainsKey($id)) {
            $botStats[$id] = [pscustomobject]@{
                Id = $id; Name = $mine.Name; MaxMeters = 0.0; Samples = 0
                FirstAt = $mine.FirstAt; LastAt = $mine.LastAt; ZeroSpans = 0; Damage = 0
            }
        }
        $stat = $botStats[$id]
        $stat.MaxMeters = [math]::Max($stat.MaxMeters, $mine.Meters)
        $stat.Samples = [math]::Max($stat.Samples, $mine.Samples)
        $stat.ZeroSpans = [math]::Max($stat.ZeroSpans, $mine.ZeroSpans)
        $stat.Damage = [math]::Max($stat.Damage, $mine.Damage)
        $stat.FirstAt = [math]::Min($stat.FirstAt, $mine.FirstAt)
        $stat.LastAt = [math]::Max($stat.LastAt, $mine.LastAt)
    }

    $clientRows += [pscustomobject]@{
        Role = $entry.Role; Class = $spec.Class; Team = $spec.Team
        Host = $wasHost; Frozen = $frozen; Dropped = $dropped
        HostAtFreeze = $hostAtFreeze
        FramesDuringFreeze = $(if ($framesAtFreeze -ge 0 -and $framesAfterFreeze -ge 0) { $framesAfterFreeze - $framesAtFreeze } else { -1 })
        Frames = $frames; Fps = $fps; MaxMs = $maxMs; P95Ms = $p95Ms
        Slow100 = $slow100; Slow500 = $slow500; HangMax = $hangMax
        ScriptErr = $scriptErr; ParseErr = $parseErr; BufferFull = $bufferFull
        Reason = $reason; Roster = $roster.Count; Identity = $identityCount; IdentityBad = $identityBad
        FreezeFrom = $freezeFrom; FreezeTo = $freezeTo; Json = (Test-Path $entry.Json)
        BotDamage = $botDamage
    }
}

# Identity: every client must know every launched player with the right class,
# and all clients must agree on the same id -> name/class map.
$canonicalIds = ""
$canonicalNames = ""
foreach ($role in $rosterMaps.Keys) {
    $roster = $rosterMaps[$role]
    # A room of roomSlots=6 fills empty seats with bots, so a 3-client smoke
    # still reports six entries (three humans + three bots).
    if ($roster.Count -ne 6 -and $roster.Count -ne $Clients) {
        Fail ("{0}: roster has {1} entries, expected {2} or 6" -f $role, $roster.Count, $Clients)
    }
    foreach ($name in $expectedNames.Keys) {
        $match = @($roster | Where-Object { $_.Name -eq $name })
        if ($match.Count -eq 0) {
            Fail ("{0}: roster misses {1}" -f $role, $name)
        } elseif ($match[0].Class -ne $expectedNames[$name]) {
            Fail ("{0}: roster {1} class {2}, expected {3}" -f $role, $name, $match[0].Class, $expectedNames[$name])
        }
    }
    $ids = ($roster | ForEach-Object { $_.Id } | Sort-Object) -join ","
    $names = ($roster | ForEach-Object { "$($_.Name):$($_.Class):$($_.Id)" } | Sort-Object) -join ","
    if ($canonicalIds -eq "") {
        $canonicalIds = $ids
        $canonicalNames = $names
    } elseif ($ids -ne $canonicalIds -or $names -ne $canonicalNames) {
        Fail ("{0}: roster disagrees with the other clients ({1} vs {2})" -f $role, $ids, $canonicalIds)
    }
}
foreach ($row in $clientRows) {
    if ($row.Json -and -not $row.Dropped) {
        $expectedRemote = $Clients - 1
        if ($row.Identity -lt $expectedRemote) {
            Fail ("{0}: body identity confirmed for {1}/{2} remote players" -f $row.Role, $row.Identity, $expectedRemote)
        }
        if ($row.IdentityBad -gt 0) {
            Fail ("{0}: {1} identity mismatch(es) in the roster" -f $row.Role, $row.IdentityBad)
        }
    }
}

# Bots.
$botsSeen = @($botStats.Values | Sort-Object Id)
$botsWithDistance = @($botsSeen | Where-Object { $_.MaxMeters -gt 3.0 })
if ($botsSeen.Count -eq 0) {
    Warn "no server bots observed in this window (grace/leave did not expire)"
} else {
    if ($botsWithDistance.Count -eq 0) {
        Fail ("{0} bot(s) observed but none moved more than 3 m" -f $botsSeen.Count)
    }
    $movingDamage = @($botsSeen | Where-Object { $_.Damage -gt 0 })
    if ($movingDamage.Count -eq 0) {
        Warn "bots moved but no bot damage events reached the clients"
    }
    if ($tickWithBots.Count -gt 0 -and $tickMoved.Count -eq 0) {
        # A room filled with bots at match start keeps the bot objects of the
        # slots the humans took back, so the heartbeat counts them with moved=0
        # while the real bots move. Report it, do not fail the gate on it.
        Warn "server bot heartbeat reports moved=0 for every tick with bots (phantom bot slots?)"
    }
}
$dropSpec = $players | Where-Object { $_.Drop } | Select-Object -First 1
if ($LeaveAt -gt 0 -and $null -ne $dropSpec) {
    if (-not [regex]::IsMatch($serverText, ("\[WS\] disconnected player={0} grace=" -f $dropSpec.Id))) {
        Fail ("leaver {0} (player {1}) disconnect never reached the server" -f $dropSpec.Name, $dropSpec.Id)
    }
    if (($Seconds - $LeaveAt) -gt 100) {
        if (-not [regex]::IsMatch($serverText, ("\[WS\] slot expired player={0}" -f $dropSpec.Id))) {
            Warn ("leaver slot {0} never expired (grace {1} s not reached?)" -f $dropSpec.Id, 60)
        }
    }
}

# Host migration after the intentional freeze: only required when the frozen
# client really owned the host role at that moment (a late client can lose it).
$frozenRow = @($clientRows | Where-Object { $_.Frozen }) | Select-Object -First 1
if ($null -ne $frozenRow -and $frozenRow.HostAtFreeze -and $FreezeFor -gt 6.0) {
    if ($hostMoved -eq 0) {
        Fail "host was frozen for $FreezeFor s but the server never moved the host role"
    }
}
if ($null -ne $frozenRow -and $frozenRow.FramesDuringFreeze -gt 0) {
    Fail ("{0}: {1} frame(s) produced during the intentional freeze" -f $frozenRow.Role, $frozenRow.FramesDuringFreeze)
}

# --------------------------------------------------------------- verdict ----
$verdict = if ($failures.Count -eq 0) { "PASS" } else { "FAIL" }

# ----------------------------------------------------------------- files ----
$gate = [pscustomobject]@{
    tag = $Tag
    generated_at = (Get-Date).ToString("s")
    verdict = $verdict
    config = [pscustomobject]@{
        seconds = $Seconds; clients = $Clients; leave_at = $LeaveAt
        freeze_at = $FreezeAt; freeze_for = $FreezeFor; port = $serverPort
        max_p95_ms = $MaxP95Ms; max_frame_ms = $MaxFrameMs
        fixed_fps = 60; pace_fps = 60; wall_seconds = $elapsedSeconds
    }
    players = $players
    clients = $clientRows
    bots = $botsSeen
    crystal = [pscustomobject]@{
        drops = $crystalDrops; drop_reasons = $dropReasonCounts
        pickups = $crystalPickups; delivers = $crystalDelivers; rebinds = $crystalRebinds
    }
    server = [pscustomobject]@{
        begin_bots = $beginBots; bot_ticks = $botTicks.Count
        bot_ticks_with_bots = $tickWithBots.Count; bot_ticks_moved = $tickMoved.Count
        disconnects = $disconnects; slot_expired = $slotExpired; host_moved = $hostMoved
    }
    failures = $failures
    warnings = $warnings
}
$gate | ConvertTo-Json -Depth 8 | Set-Content -Path (Join-Path $outDir "gate.json") -Encoding UTF8

$sb = New-Object System.Text.StringBuilder
function Add-Line([string]$line) { [void]$sb.AppendLine($line) }
$freezeText = if ($FreezeAt -gt 0) { "freeze at {0} s for {1} s" -f $FreezeAt, $FreezeFor } else { "no freeze" }
Add-Line ("# Release gate {0}" -f $Tag)
Add-Line ""
Add-Line ("**RELEASE_GATE={0}**  ({1})" -f $verdict, (Get-Date).ToString("yyyy-MM-dd HH:mm"))
Add-Line ""
Add-Line ("Run: {0} clients, {1} s live, leave at {2} s, {3}, port {4}, wall {5} s." -f `
    $Clients, $Seconds, $LeaveAt, $freezeText, $serverPort, $elapsedSeconds)
Add-Line ("Server: local `go run .` from server/, DATABASE_URL='', production grace/host-silence defaults.")
Add-Line ""
Add-Line "## Checks"
Add-Line ""
Add-Line "| check | value | verdict |"
Add-Line "| --- | --- | --- |"
$sumScriptErr = ($clientRows | Measure-Object -Property ScriptErr -Sum).Sum
$sumParseErr = ($clientRows | Measure-Object -Property ParseErr -Sum).Sum
$sumBufferFull = ($clientRows | Measure-Object -Property BufferFull -Sum).Sum
$hardTotal = [int]$sumScriptErr + [int]$sumParseErr + [int]$sumBufferFull + $serverScriptErr + $serverParseErr + $serverBufferFull
Add-Line ("| SCRIPT ERROR / Parse Error / Buffer payload full | {0} | {1} |" -f $hardTotal, $(if ($hardTotal -eq 0) { "ok" } else { "fail" }))
$worstP95 = ($clientRows | Where-Object { $_.P95Ms -ne "?" } | Measure-Object -Property P95Ms -Maximum).Maximum
$worstMax = ($clientRows | Where-Object { $_.MaxMs -ne "?" } | Measure-Object -Property MaxMs -Maximum).Maximum
$sumSlow500 = ($clientRows | Where-Object { $_.Slow500 -ne "?" } | Measure-Object -Property Slow500 -Sum).Sum
$sumSlow100 = ($clientRows | Where-Object { $_.Slow100 -ne "?" } | Measure-Object -Property Slow100 -Sum).Sum
Add-Line ("| worst p95 frame (all clients) | {0} ms (limit {1}) | {2} |" -f $worstP95, $MaxP95Ms, $(if ([double]$worstP95 -le $MaxP95Ms) { "ok" } else { "fail" }))
Add-Line ("| worst max frame (all clients) | {0} ms (limit {1}) | {2} |" -f $worstMax, $MaxFrameMs, $(if ([double]$worstMax -le $MaxFrameMs) { "ok" } else { "fail" }))
Add-Line ("| frames >= 100 ms (sum) | {0} | info |" -f $sumSlow100)
Add-Line ("| frames >= 500 ms (sum) | {0} | {1} |" -f $sumSlow500, $(if ([int]$sumSlow500 -eq 0) { "ok" } else { "fail" }))
Add-Line ("| server bots / ticks with bots / ticks that moved | {0} / {1} / {2} | {3} |" -f `
    $botsSeen.Count, $tickWithBots.Count, $tickMoved.Count, $(if ($botsSeen.Count -eq 0) { "warn" } elseif ($tickMoved.Count -gt 0) { "ok" } else { "warn" }))
$dropSummary = ($dropReasonCounts.GetEnumerator() | ForEach-Object { "{0}={1}" -f $_.Key, $_.Value }) -join ", "
if ([string]::IsNullOrEmpty($dropSummary)) { $dropSummary = "none" }
Add-Line ("| shard drops by reason | {0} | {1} |" -f $dropSummary, $(if (@($dropReasonCounts.Keys | Where-Object { $allowedDropReasons -notcontains $_ }).Count -eq 0) { "ok" } else { "fail" }))
Add-Line ("| shard pickups / delivers / rebinds | {0} / {1} / {2} | info |" -f $crystalPickups, $crystalDelivers, $crystalRebinds)
Add-Line ("| disconnect events (incl. clean exits at the end) / slots expired / host moves | {0} / {1} / {2} | info |" -f $disconnects, $slotExpired, $hostMoved)
if ($null -ne $frozenRow) {
    $freezeSpan = $frozenRow.FreezeTo - $frozenRow.FreezeFrom
    Add-Line ("| freeze on {0} | host={1}, {2} ms, frames during={3} | {4} |" -f `
        $frozenRow.Role, $frozenRow.HostAtFreeze, $freezeSpan, $frozenRow.FramesDuringFreeze,
        $(if ($frozenRow.FramesDuringFreeze -eq 0) { "ok" } else { "info" }))
}
Add-Line ""
Add-Line "## Clients"
Add-Line ""
Add-Line "| role | class | team | host | frozen | dropped | frames | fps | max ms | p95 ms | >=100 | >=500 | roster | identity | reason |"
Add-Line "| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |"
foreach ($row in $clientRows) {
    Add-Line ("| {0} | {1} | {2} | {3} | {4} | {5} | {6} | {7} | {8} | {9} | {10} | {11} | {12} | {13} | {14} |" -f `
        $row.Role, $row.Class, $row.Team, $row.Host, $row.Frozen, $row.Dropped, $row.Frames, $row.Fps,
        $row.MaxMs, $row.P95Ms, $row.Slow100, $row.Slow500, $row.Roster, $row.Identity, $row.Reason)
}
Add-Line ""
if ($botsSeen.Count -gt 0) {
    Add-Line "## Bots (client-observed, max over clients)"
    Add-Line ""
    Add-Line "| bot id | name | metres | samples | zero spans | damage events | first at ms | last at ms |"
    Add-Line "| --- | --- | --- | --- | --- | --- | --- | --- |"
    foreach ($bot in $botsSeen) {
        Add-Line ("| {0} | {1} | {2:N1} | {3} | {4} | {5} | {6} | {7} |" -f `
            $bot.Id, $bot.Name, $bot.MaxMeters, $bot.Samples, $bot.ZeroSpans, $bot.Damage, $bot.FirstAt, $bot.LastAt)
    }
    Add-Line ""
}
Add-Line "## Reasons"
Add-Line ""
if ($failures.Count -eq 0) {
    Add-Line "- (none) - every gate check passed."
} else {
    foreach ($reason in $failures) { Add-Line ("- FAIL: {0}" -f $reason) }
}
if ($warnings.Count -gt 0) {
    Add-Line ""
    foreach ($reason in $warnings) { Add-Line ("- WARN: {0}" -f $reason) }
}
Add-Line ""
Add-Line "Raw data: gate.json, server.err.log, per-client *.log / *.err.log / *.json."
Set-Content -Path (Join-Path $outDir "SUMMARY.md") -Value $sb.ToString() -Encoding UTF8
Set-Content -Path (Join-Path $outDir "run.log") -Value ($runLog -join "`r`n") -Encoding UTF8

Write-Host ""
foreach ($row in $clientRows) {
    Write-Host ("{0}: class={1} host={2} frozen={3} dropped={4} frames={5} fps={6} max={7} p95={8} slow100={9} slow500={10} reason={11}" -f `
        $row.Role, $row.Class, $row.Host, $row.Frozen, $row.Dropped, $row.Frames, $row.Fps,
        $row.MaxMs, $row.P95Ms, $row.Slow100, $row.Slow500, $row.Reason)
}
Write-Host ("server: bots={0} ticks_with_bots={1} ticks_moved={2} drops={3} pickups={4} delivers={5} slot_expired={6} host_moves={7}" -f `
    $botsSeen.Count, $tickWithBots.Count, $tickMoved.Count, $crystalDrops.Count, $crystalPickups, $crystalDelivers, $slotExpired, $hostMoved)
Write-Host ("RUN_DIR {0}" -f $outDir)
if ($failures.Count -gt 0) {
    foreach ($reason in $failures) { Write-Host ("FAIL: {0}" -f $reason) }
}
foreach ($reason in $warnings) { Write-Host ("WARN: {0}" -f $reason) }
Write-Host ("RELEASE_GATE={0}" -f $verdict)
if ($verdict -eq "PASS") { exit 0 }
exit 1
