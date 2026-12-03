param(
    [int]$Seconds = 24,
    [int]$GuestCollectAt = 0,
    [int]$DropAt = 8,
    [string]$Mode = "replicate",
    [int]$Port = 8096,
    [int]$GraceSeconds = 4,
    [string]$Tag = "",
    [switch]$Verify
)

# Coin authority probe runner. Port 8096 by default: the Battle3v3Probe owns
# 8095 on this machine. Starts a local server with DATABASE_URL="" and three
# real clients (host, guestA, guestB).
#
#   powershell -File tools/run_coin_repl.ps1 -Mode migrate -Tag mig1
#   powershell -File tools/run_coin_repl.ps1 -Mode reconnect -Tag rec1
#
# migrate: the host closes its socket at live+$DropAt and exits. The server
# moves the host role immediately (grace $GraceSeconds holds the slot); the new
# host must continue coin ids and the two remaining lists must match.
# reconnect: same drop, but the old host resumes during grace. It must return as
# a guest with one list and no duplicated gold.

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
Set-Location $root

$outDir = Join-Path $root "docs\qa-coins"
New-Item -ItemType Directory -Force -Path $outDir | Out-Null
if ([string]::IsNullOrWhiteSpace($Tag)) { $Tag = Get-Date -Format "HHmmss" }
if ($Mode -notin @("replicate", "migrate", "reconnect")) { throw "unknown -Mode $Mode" }
if ($GuestCollectAt -le 0 -and $Mode -ne "replicate") {
    $GuestCollectAt = [math]::Max(1, $DropAt + 4)
}
$wsUrl = "ws://127.0.0.1:$Port/ws"
$env:THREE_SKIES_WS_URL = $wsUrl

function Test-Server {
    try {
        $response = Invoke-WebRequest -Uri "http://127.0.0.1:$Port/health" -UseBasicParsing -TimeoutSec 2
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
    Write-Host ("Starting local server on :{0} (DATABASE_URL empty, grace {1}s) ..." -f $Port, $GraceSeconds)
    $env:PORT = "$Port"
    $env:DATABASE_URL = ""
    $env:THREE_SKIES_WS_GRACE_SECONDS = "$GraceSeconds"
    Start-Process -FilePath "go" -ArgumentList @("run", ".") `
        -WorkingDirectory (Join-Path $root "server") `
        -RedirectStandardOutput "$env:TEMP\ts_coins_$Port.out.log" `
        -RedirectStandardError "$env:TEMP\ts_coins_$Port.err.log" `
        -WindowStyle Hidden | Out-Null
    for ($i = 0; $i -lt 40; $i++) {
        Start-Sleep -Seconds 1
        if (Test-Server) { break }
    }
    if (-not (Test-Server)) { throw "local server did not start on :$Port" }
}

function Start-Probe([string]$Role, [int]$PlayerId, [string]$Name, [int]$Class, [int]$Team, [double]$CollectAt) {
    $json = Join-Path $outDir ("{0}_{1}.json" -f $Tag, $Role)
    $log = Join-Path $outDir ("{0}_{1}.log" -f $Tag, $Role)
    $args = @(
        "--path", ".", "--fixed-fps", "60", "tools/CoinReplProbe.tscn", "--",
        "--mode=$Mode", "--role=$Role", "--pid=$PlayerId", "--name=$Name",
        "--class=$Class", "--team=$Team",
        "--ws=$wsUrl",
        "--seconds=$Seconds", "--move-at=3", "--drop-at=$DropAt",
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

$timeoutSeconds = 35 + $Seconds + 45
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
foreach ($roleName in @("host", "guestA", "guestB")) {
    $log = Join-Path $outDir ("{0}_{1}.log" -f $Tag, $roleName)
    if (-not (Test-Path $log)) {
        Write-Host ("{0}: NO LOG" -f $roleName)
        $failures++
        continue
    }
    $content = Get-Content $log -Raw
    if ($content -match "NET_COIN_RESULT=") {
        $line = ($content -split "`n" | Where-Object { $_ -match "NET_COIN_RESULT=" } | Select-Object -Last 1)
        Write-Host ("{0}: {1}" -f $roleName, $line.Trim())
    } else {
        $line = ($content -split "`n" | Where-Object { $_ -match "NET_COIN|COIN_MIGRATE|SCRIPT ERROR|ERROR:" } | Select-Object -Last 5)
        Write-Host ("{0}: NO RESULT. {1}" -f $roleName, ($line -join " | "))
        $failures++
    }
}

$serverLog = "$env:TEMP\ts_coins_$Port.err.log"
if (Test-Path $serverLog) {
    Write-Host "Server log: $serverLog"
}

function Read-Report([string]$Path) {
    if (-not (Test-Path $Path)) { return $null }
    return (Get-Content $Path -Raw | ConvertFrom-Json)
}

function Ids-Key($Report) {
    if ($null -eq $Report -or $null -eq $Report.compare_ids) { return "" }
    return (@($Report.compare_ids) -join ",")
}

function Fmt-Coin([double]$Value) {
    return $Value.ToString("0.00", [System.Globalization.CultureInfo]::InvariantCulture)
}

if ($Mode -ne "replicate") {
    $reports = @{
        host = Read-Report (Join-Path $outDir ("{0}_host.json" -f $Tag))
        guestA = Read-Report (Join-Path $outDir ("{0}_guestA.json" -f $Tag))
        guestB = Read-Report (Join-Path $outDir ("{0}_guestB.json" -f $Tag))
    }
    $reasons = New-Object System.Collections.Generic.List[string]
    $newHost = $null
    foreach ($entry in $reports.GetEnumerator()) {
        if ($null -ne $entry.Value -and $entry.Value.compare_became_host -eq $true) {
            $newHost = $entry.Value
            $newHostRole = $entry.Key
            break
        }
    }
    if ($null -eq $newHost) {
        $reasons.Add("no report became_host at compare")
    } else {
        if ([int]$newHost.compare_dup -ne 0) {
            $reasons.Add("new host duplicate ids")
        }
        $maxAdopted = 0
        if ($null -ne $newHost.adopted_ids -and @($newHost.adopted_ids).Count -gt 0) {
            $maxAdopted = [int](($newHost.adopted_ids | Measure-Object -Maximum).Maximum)
        }
        if ([int]$newHost.next_id_at_adoption -le $maxAdopted) {
            $reasons.Add("new host ids did not continue")
        }
        if ([int]$newHost.compare_picks_after -le 0) {
            $reasons.Add("no pickups after migration")
        }
        foreach ($entry in $reports.GetEnumerator()) {
            $r = $entry.Value
            if ($null -eq $r) { $reasons.Add("missing report $($entry.Key)"); continue }
            if ([int]$r.dup_sample_count -ne 0) { $reasons.Add("$($entry.Key) duplicate samples") }
            if ([int]$r.net_dup_snapshots -ne 0) { $reasons.Add("$($entry.Key) duplicate snapshots") }
            if ($r.coin_sync -ne $true) { $reasons.Add("$($entry.Key) coin_sync=false") }
        }
        $others = @()
        foreach ($entry in $reports.GetEnumerator()) {
            if ($entry.Key -ne $newHostRole) { $others += $entry.Value }
        }
        foreach ($r in $others) {
            if ($null -eq $r) { continue }
            if ($Mode -eq "migrate" -and $r.role -eq "host" -and $r.left_at_drop -eq $true) { continue }
            if ([int]$r.compare_n -ne [int]$newHost.compare_n) {
                $reasons.Add("$($r.role) n=$($r.compare_n) != new host n=$($newHost.compare_n)")
            }
            if ([math]::Abs([double]$r.compare_cs - [double]$newHost.compare_cs) -gt 0.01) {
                $reasons.Add("$($r.role) checksum differs")
            }
            if ((Ids-Key $r) -ne (Ids-Key $newHost)) {
                $reasons.Add("$($r.role) ids differ")
            }
            if ([int]$r.compare_picks_after -ne [int]$newHost.compare_picks_after) {
                $reasons.Add("$($r.role) picks after=$($r.compare_picks_after) != $($newHost.compare_picks_after)")
            }
            $netNames = @()
            if ($null -ne $r.net_sources) { $netNames = @($r.net_sources.PSObject.Properties.Name) }
            if ($netNames -notcontains "$($newHost.live_peer_id)") {
                $reasons.Add("$($r.role) never received coin_state from new host $($newHost.live_peer_id)")
            }
        }
        $oldHost = $reports["host"]
        if ($Mode -eq "reconnect") {
            if ($null -eq $oldHost -or $oldHost.resumed_ok -ne $true) {
                $reasons.Add("old host did not resume")
            } else {
                if ([int]$oldHost.gold_at_resume -ne [int]$oldHost.gold_at_drop) {
                    $reasons.Add("gold changed during disconnect $($oldHost.gold_at_drop)->$($oldHost.gold_at_resume)")
                }
                if ($oldHost.compare_network_host -eq $true) {
                    $reasons.Add("old host resumed but is still host")
                }
                if ([int]$oldHost.resumed_host_id -ne [int]$newHost.live_peer_id) {
                    $reasons.Add("old host resumed with host=$($oldHost.resumed_host_id), want $($newHost.live_peer_id)")
                }
                if ([int]$oldHost.compare_remote_nodes -ne [int]$oldHost.compare_n) {
                    $reasons.Add("old host has local+remote lists ($($oldHost.compare_remote_nodes)/$($oldHost.compare_n))")
                }
                $goldExpected = [int]$oldHost.gold_at_resume + [int]$oldHost.compare_credit_after_resume_value
                if ([int]$oldHost.compare_gold -ne $goldExpected) {
                    $reasons.Add("old host gold $($oldHost.compare_gold) != $goldExpected (duplicate/lost credit)")
                }
                if ([int]$oldHost.compare_picks_after -ne [int]$newHost.compare_picks_after) {
                    $reasons.Add("old host picks after=$($oldHost.compare_picks_after) != $($newHost.compare_picks_after)")
                }
            }
        } else {
            if ($null -eq $oldHost -or $oldHost.left_at_drop -ne $true) {
                $reasons.Add("old host did not leave")
            }
        }
    }
    $verdict = if ($reasons.Count -eq 0) { "PASS" } else { "FAIL" }
    $summary = @()
    foreach ($entry in @(@("host", $reports["host"]), @("guestA", $reports["guestA"]), @("guestB", $reports["guestB"]))) {
        $r = $entry[1]
        if ($null -eq $r) { $summary += ("{0}(missing)" -f $entry[0]); continue }
        $n = if ($r.left_at_drop -eq $true) { $r.end_n } else { $r.compare_n }
        $cs = if ($r.left_at_drop -eq $true) { $r.end_cs } else { $r.compare_cs }
        $picks = if ($r.left_at_drop -eq $true) { $r.host_pickup_total } else { $r.compare_picks_after }
        $gold = if ($r.left_at_drop -eq $true) { $r.gold_at_drop } else { $r.compare_gold }
        $summary += ("{0}(n={1},cs={2},picks={3},dup={4},gold={5},host={6},resumed={7},left={8},adopted={9},next_id={10})" -f `
            $entry[0], $n, (Fmt-Coin $cs), $picks, $r.compare_dup, $gold,
            $r.compare_network_host, $r.resumed_ok, $r.left_at_drop, $r.adopted_n, $r.next_id_at_adoption)
    }
    Write-Host ("COIN_MIGRATE_RESULT mode={0} {1} new_host={2} {3} reasons={4}" -f `
        $Mode, $verdict, $(if ($null -ne $newHost) { $newHostRole } else { "none" }), ($summary -join " "), ($reasons -join "; "))
    if ($reasons.Count -gt 0) { $failures += $reasons.Count }
} elseif ($Verify) {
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
Write-Host ("COIN_REPL_SUMMARY mode={0} failures={1} out={2}" -f $Mode, $failures, $outDir)
if ($failures -gt 0) { exit 1 }
exit 0
