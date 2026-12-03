param(
    [string]$Tag = "",
    [int]$Seconds = 34,
    [int]$LeaveAtSeconds = 15
)

# 3-client probe for the showcase bot skins (tools/bot_skin_net_probe.gd).
#
# Starts a local Go server on :8097 with DATABASE_URL="" (in-memory), then:
#   host    - joins first, owns the bots and their skins; hard-quits at
#             live+$LeaveAtSeconds so the host role moves to a guest.
#   guest_a - joins second, takes before/after screenshots.
#   guest_b - joins third, stays a guest, takes before/after screenshots.
#
# PASS: identical skin_id per bot id on all three clients, 1-2 premium bots,
# the surviving clients keep the same ids after host_changed, one Model holder
# per skinned puppet, screenshots written, 0 SCRIPT ERROR / Buffer payload full.
#
#   powershell -File tools/run_bot_skin_net.ps1 -Tag run1

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
Set-Location $root

$port = 8097
$outDir = Join-Path $root "docs\qa-botskins"
New-Item -ItemType Directory -Force -Path $outDir | Out-Null
if ([string]::IsNullOrWhiteSpace($Tag)) { $Tag = Get-Date -Format "HHmmss" }

function Test-Server {
    try {
        $response = Invoke-WebRequest -Uri "http://127.0.0.1:$port/health" -UseBasicParsing -TimeoutSec 2
        return $response.StatusCode -eq 200
    } catch {
        return $false
    }
}

if (Test-Server) {
    try {
        $connections = Get-NetTCPConnection -LocalPort $port -State Listen -ErrorAction Stop
        foreach ($connection in $connections) {
            Write-Host ("Stopping old server pid {0} on :{1}" -f $connection.OwningProcess, $port)
            Stop-Process -Id $connection.OwningProcess -Force -ErrorAction SilentlyContinue
        }
        Start-Sleep -Seconds 2
    } catch { }
}

if (-not (Test-Server)) {
    Write-Host "Starting local server on :$port (DATABASE_URL='') ..."
    $env:PORT = "$port"
    $env:DATABASE_URL = ""
    $env:THREE_SKIES_WS_GRACE_SECONDS = "8"
    Start-Process -FilePath "go" -ArgumentList @("run", ".") `
        -WorkingDirectory (Join-Path $root "server") `
        -RedirectStandardOutput "$env:TEMP\ts_botskin_server.out.log" `
        -RedirectStandardError "$env:TEMP\ts_botskin_server.err.log" `
        -WindowStyle Hidden | Out-Null
    for ($i = 0; $i -lt 60; $i++) {
        Start-Sleep -Seconds 1
        if (Test-Server) { break }
    }
    if (-not (Test-Server)) { throw "local server did not start on :$port" }
}

function Start-Probe([string]$Role, [int]$PlayerId, [string]$Name, [int]$Class, [int]$Team, [int]$RunSeconds) {
    $json = Join-Path $outDir ("{0}_{1}.json" -f $Tag, $Role)
    $log = Join-Path $outDir ("{0}_{1}.log" -f $Tag, $Role)
    $probeArgs = @(
        "--fixed-fps", "60",
        "--path", ".", "tools/BotSkinNetProbe.tscn", "--",
        "--role=$Role", "--pid=$PlayerId", "--name=$Name",
        "--class=$Class", "--team=$Team",
        "--ws=ws://127.0.0.1:$port/ws",
        "--leave-at=$LeaveAtSeconds", "--seconds=$RunSeconds",
        "--out=$json", "--tag=$Tag-$Role"
    )
    Write-Host ("Launching {0}: {1}" -f $Role, ($probeArgs -join " "))
    $process = Start-Process -FilePath "godot_console" -ArgumentList $probeArgs `
        -WorkingDirectory $root -PassThru -WindowStyle Minimized `
        -RedirectStandardOutput $log -RedirectStandardError ("{0}.err.log" -f $log)
    return $process
}

$hostProcess = Start-Probe "host" 201 "SkinHost" 0 0 $LeaveAtSeconds
Start-Sleep -Seconds 3
$guestA = Start-Probe "guestA" 202 "SkinGuestA" 1 1 $Seconds
Start-Sleep -Seconds 2
$guestB = Start-Probe "guestB" 203 "SkinGuestB" 2 0 $Seconds

$timeoutSeconds = 30 + $Seconds + 60
$deadline = (Get-Date).AddSeconds($timeoutSeconds)
while ((Get-Date) -lt $deadline) {
    $alive = 0
    foreach ($process in @($hostProcess, $guestA, $guestB)) {
        if ($process -and -not $process.HasExited) { $alive++ }
    }
    if ($alive -eq 0) { break }
    Start-Sleep -Seconds 3
}

foreach ($process in @($hostProcess, $guestA, $guestB)) {
    if ($process -and -not $process.HasExited) {
        Write-Host ("Probe pid {0} still running after {1}s, stopping" -f $process.Id, $timeoutSeconds)
        Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue
    }
}
Start-Sleep -Seconds 2

$failures = New-Object System.Collections.Generic.List[string]
function Add-Failure([string]$message) {
    $script:failures.Add($message)
    Write-Host ("FAIL: {0}" -f $message)
}

$docs = @{}
foreach ($role in @("host", "guestA", "guestB")) {
    $path = Join-Path $outDir ("{0}_{1}.json" -f $Tag, $role)
    if (-not (Test-Path $path)) {
        Add-Failure "$role has no JSON"
        continue
    }
    $docs[$role] = Get-Content $path -Raw | ConvertFrom-Json
}

if ($docs.ContainsKey("host") -and $docs.ContainsKey("guestA") -and $docs.ContainsKey("guestB")) {
    $hostSkins = $docs["host"].before.skins
    $hostPairs = @{}
    foreach ($property in $hostSkins.PSObject.Properties) {
        $hostPairs[[string]$property.Name] = [int]$property.Value
    }
    if ($hostPairs.Count -eq 0) { Add-Failure "host has no bot skins" }
    $premium = 0
    foreach ($value in $hostPairs.Values) { if ($value -gt 0 -and $value -ne 5) { $premium++ } }
    if ($premium -lt 1 -or $premium -gt 2) { Add-Failure "host premium count $premium, want 1..2" }
    Write-Host ("host skins: {0} (premium={1})" -f ($hostSkins | ConvertTo-Json -Compress), $premium)

    foreach ($role in @("guestA", "guestB")) {
        $doc = $docs[$role]
        $guestSkins = $doc.before.skins
        $guestPairs = @{}
        foreach ($property in $guestSkins.PSObject.Properties) {
            $guestPairs[[string]$property.Name] = [int]$property.Value
        }
        if ($guestPairs.Count -ne $hostPairs.Count) {
            Add-Failure ("{0} before has {1} bots, host has {2}" -f $role, $guestPairs.Count, $hostPairs.Count)
        }
        foreach ($botId in $hostPairs.Keys) {
            if (-not $guestPairs.ContainsKey($botId)) {
                Add-Failure ("{0} missing bot {1}" -f $role, $botId)
                continue
            }
            if ($guestPairs[$botId] -ne $hostPairs[$botId]) {
                Add-Failure ("{0} bot {1} skin {2} != host {3}" -f $role, $botId, $guestPairs[$botId], $hostPairs[$botId])
            }
        }
        $afterSkins = $doc.after.skins
        $afterPairs = @{}
        foreach ($property in $afterSkins.PSObject.Properties) {
            $afterPairs[[string]$property.Name] = [int]$property.Value
        }
        foreach ($botId in $hostPairs.Keys) {
            if (-not $afterPairs.ContainsKey($botId)) {
                # A bot can be replaced by a human only on the takeover path; here
                # every slot is a bot, so a missing id is the bug this checks.
                Add-Failure ("{0} lost bot {1} after migration" -f $role, $botId)
                continue
            }
            if ($afterPairs[$botId] -ne $hostPairs[$botId]) {
                Add-Failure ("{0} bot {1} skin changed after migration: {2} != {3}" -f $role, $botId, $afterPairs[$botId], $hostPairs[$botId])
            }
        }
        if (-not $doc.host_changed) { Add-Failure "$role never saw host_changed" }
        if (($doc.duplicates | Measure-Object).Count -gt 0) {
            Add-Failure ("{0} has duplicate bot bodies: {1}" -f $role, ($doc.duplicates -join ","))
        }
        foreach ($property in $doc.after.infos.PSObject.Properties) {
            $info = $property.Value
            if ([int]$info.skin_id -gt 0 -and [int]$info.model_holders -ne 1) {
                Add-Failure ("{0} bot {1} has {2} Model holders" -f $role, $property.Name, $info.model_holders)
            }
        }
        if (($doc.screenshots | Measure-Object).Count -lt 1) {
            Add-Failure "$role saved no screenshot"
        } else {
            foreach ($shot in $doc.screenshots) {
                $shotPath = Join-Path $outDir $shot.file
                if (-not (Test-Path $shotPath)) {
                    Add-Failure ("{0} screenshot missing: {1}" -f $role, $shot.file)
                } else {
                    $bytes = (Get-Item $shotPath).Length
                    if ($bytes -lt 20000) { Add-Failure ("{0} screenshot too small: {1} bytes" -f $role, $bytes) }
                }
            }
        }
        Write-Host ("{0}: before={1} after={2} host_changed={3} max_frame_all={4}ms max_frame_first_skin={5}ms shots={6}" -f `
            $role, ($guestSkins | ConvertTo-Json -Compress), ($afterSkins | ConvertTo-Json -Compress), `
            $doc.host_changed, $doc.max_frame_all_ms, $doc.max_frame_skin_window_ms, ($doc.screenshots | Measure-Object).Count)
    }
}

$bufferFull = 0
foreach ($file in (Get-ChildItem $outDir -Filter ("{0}_*.log" -f $Tag) -ErrorAction SilentlyContinue)) {
    $content = Get-Content $file.FullName -Raw
    $bufferFull += ([regex]::Matches($content, "Buffer payload full")).Count
    $scriptErrors = ([regex]::Matches($content, "SCRIPT ERROR|Parse Error")).Count
    if ($scriptErrors -gt 0) { Add-Failure ("{0}: {1} script errors" -f $file.Name, $scriptErrors) }
    if ($content -match "BOT_SKIN_NET_RESULT=FAIL") { Add-Failure ("{0}: probe reported FAIL" -f $file.Name) }
}
if ($bufferFull -gt 0) { Add-Failure "Buffer payload full x$bufferFull" }

Write-Host ""
Write-Host ("BOT_SKIN_SUMMARY tag={0} failures={1} buffer_payload_full={2}" -f $Tag, $failures.Count, $bufferFull)
if ($failures.Count -gt 0) { exit 1 }
exit 0
