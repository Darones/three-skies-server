param(
    [int]$Seconds = 34,
    [int]$LeaveAtSeconds = 15
)

# 3-client side-skin probe (tools/SideSkinProbe.tscn --role=...).
#
# Two rounds, each with a fresh match (the server balances classes, so a
# 3-client room ends up 2 Light + 1 Dark):
#   premium - guestA (Dark archer) wears premium skin 6 (skeleton rogue
#             replaces the free minion); guestB (Light mage) wears dark skin 7,
#             which must fall back to the human mage; host (Light warrior) has
#             no skin -> human.
#   minion  - guestA (Dark archer) has no skin -> free Skeleton-Minion with the
#             archer crossbow; guestB stays Light -> human mage.
#
# PASS: every bot's skin is on its own side, 1-2 premium bots per match (skin 5
# is the free Dark default, not premium), guests see the same skin_id AND
# model_path as the host before and after host migration, each client's own
# body matches its side, screenshots exist, 0 SCRIPT ERROR / Buffer payload full.

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
Set-Location $root

$port = 8097
$outDir = Join-Path $root "docs\qa-sideskins"
New-Item -ItemType Directory -Force -Path $outDir | Out-Null
$stamp = Get-Date -Format "HHmmss"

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
        -RedirectStandardOutput "$env:TEMP\ts_sideskin_server.out.log" `
        -RedirectStandardError "$env:TEMP\ts_sideskin_server.err.log" `
        -WindowStyle Hidden | Out-Null
    for ($i = 0; $i -lt 60; $i++) {
        Start-Sleep -Seconds 1
        if (Test-Server) { break }
    }
    if (-not (Test-Server)) { throw "local server did not start on :$port" }
}

function Start-Probe([string]$Tag, [string]$Role, [int]$PlayerId, [string]$Name, [int]$Class, [int]$Team, [int]$Skin, [int]$RunSeconds) {
    $json = Join-Path $outDir ("{0}_{1}.json" -f $Tag, $Role)
    $log = Join-Path $outDir ("{0}_{1}.log" -f $Tag, $Role)
    $probeArgs = @(
        "--fixed-fps", "60",
        "--path", ".", "tools/SideSkinProbe.tscn", "--",
        "--role=$Role", "--pid=$PlayerId", "--name=$Name",
        "--class=$Class", "--team=$Team", "--skin=$Skin",
        "--ws=ws://127.0.0.1:$port/ws",
        "--leave-at=$LeaveAtSeconds", "--seconds=$RunSeconds",
        "--out=$json", "--tag=$Tag-$Role"
    )
    Write-Host ("Launching {0}/{1}: {2}" -f $Tag, $Role, ($probeArgs -join " "))
    $process = Start-Process -FilePath "godot_console" -ArgumentList $probeArgs `
        -WorkingDirectory $root -PassThru -WindowStyle Minimized `
        -RedirectStandardOutput $log -RedirectStandardError ("{0}.err.log" -f $log)
    return $process
}

$failures = New-Object System.Collections.Generic.List[string]
function Add-Failure([string]$message) {
    $script:failures.Add($message)
    Write-Host ("FAIL: {0}" -f $message)
}

function Get-IntMap($obj) {
    $map = @{}
    if ($null -eq $obj) { return $map }
    foreach ($property in $obj.PSObject.Properties) {
        $map[[string]$property.Name] = [int]$property.Value
    }
    return $map
}

function Get-StringMap($obj) {
    $map = @{}
    if ($null -eq $obj) { return $map }
    foreach ($property in $obj.PSObject.Properties) {
        $map[[string]$property.Name] = [string]$property.Value
    }
    return $map
}

function Expected-SelfSkin([int]$Team, [int]$Equipped) {
    if ($Team -eq 1) {
        if ($Equipped -in @(4, 6, 7)) { return $Equipped }
        return 5
    }
    if ($Equipped -in @(1, 2, 3)) { return $Equipped }
    return 0
}

function Test-SideRule($doc, [string]$label) {
    $skins = Get-IntMap $doc.before.skins
    $teams = Get-IntMap $doc.before.teams
    foreach ($botId in $skins.Keys) {
        $skin = [int]$skins[$botId]
        if (-not $teams.ContainsKey($botId)) {
            Add-Failure ("{0}: bot {1} has no team" -f $label, $botId)
            continue
        }
        $team = [int]$teams[$botId]
        if ($skin -eq 5 -and $team -ne 1) {
            Add-Failure ("{0}: minion skin 5 on light bot {1}" -f $label, $botId)
        }
        if ($skin -in @(1, 2, 3) -and $team -ne 0) {
            Add-Failure ("{0}: light skin {2} on dark bot {1}" -f $label, $botId, $skin)
        }
        if ($skin -in @(4, 6, 7) -and $team -ne 1) {
            Add-Failure ("{0}: dark skin {2} on light bot {1}" -f $label, $botId, $skin)
        }
        if ($skin -eq 0 -and $team -eq 1) {
            Add-Failure ("{0}: dark bot {1} has no minion" -f $label, $botId)
        }
    }
}

function Run-Round([string]$Tag, [int]$GuestASkin, [int]$GuestBSkin) {
    Write-Host ""
    Write-Host ("===== ROUND {0}: guestA skin {1}, guestB skin {2} =====" -f $Tag, $GuestASkin, $GuestBSkin)
    $hostProcess = Start-Probe $Tag "host" 201 "SideHost" 0 0 0 $LeaveAtSeconds
    Start-Sleep -Seconds 3
    $guestA = Start-Probe $Tag "guestA" 202 "SideGuestA" 2 0 $GuestASkin $Seconds
    Start-Sleep -Seconds 2
    $guestB = Start-Probe $Tag "guestB" 203 "SideGuestB" 1 0 $GuestBSkin $Seconds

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

    $docs = @{}
    foreach ($role in @("host", "guestA", "guestB")) {
        $path = Join-Path $outDir ("{0}_{1}.json" -f $Tag, $role)
        if (-not (Test-Path $path)) {
            Add-Failure "$Tag/$role has no JSON"
            continue
        }
        $docs[$role] = Get-Content $path -Raw | ConvertFrom-Json
    }
    if (-not ($docs.ContainsKey("host") -and $docs.ContainsKey("guestA") -and $docs.ContainsKey("guestB"))) {
        return
    }

    $hostDoc = $docs["host"]
    $hostSkins = Get-IntMap $hostDoc.before.skins
    $hostModels = Get-StringMap $hostDoc.before.models
    if ($hostSkins.Count -eq 0) { Add-Failure "${Tag}: host has no bot skins" }
    $premium = 0
    foreach ($value in $hostSkins.Values) { if ($value -gt 0 -and $value -ne 5) { $premium++ } }
    if ($premium -lt 1 -or $premium -gt 2) {
        Add-Failure ("{0}: premium bots {1}, want 1..2" -f $Tag, $premium)
    }
    Write-Host ("{0} host skins: {1} (premium={2})" -f $Tag, ($hostDoc.before.skins | ConvertTo-Json -Compress), $premium)
    Test-SideRule $hostDoc "$Tag/host"

    # Each client's own body: dark default minion / premium, light human.
    foreach ($role in @("host", "guestA", "guestB")) {
        $doc = $docs[$role]
        $args = $doc.args
        $expectedSkin = Expected-SelfSkin ([int]$args.team) ([int]$args.equipped_skin)
        if ([int]$doc.self.skin -ne $expectedSkin) {
            Add-Failure ("{0}/{1}: self skin {2} != expected {3} (team {4}, equipped {5})" -f `
                $Tag, $role, $doc.self.skin, $expectedSkin, $args.team, $args.equipped_skin)
        }
        if ([string]$doc.self.model -ne [string]$args.expected_model) {
            Add-Failure ("{0}/{1}: self model {2} != expected {3}" -f `
                $Tag, $role, $doc.self.model, $args.expected_model)
        }
        Write-Host ("{0}/{1}: team={2} class={3} equipped={4} skin={5} model={6}" -f `
            $Tag, $role, $args.team, $args.class, $args.equipped_skin, $doc.self.skin, $doc.self.model)
    }

    foreach ($role in @("guestA", "guestB")) {
        $doc = $docs[$role]
        $guestSkins = Get-IntMap $doc.before.skins
        $guestModels = Get-StringMap $doc.before.models
        $afterSkins = Get-IntMap $doc.after.skins
        $afterModels = Get-StringMap $doc.after.models
        if ($guestSkins.Count -ne $hostSkins.Count) {
            Add-Failure ("{0}/{1}: before has {2} bots, host has {3}" -f $Tag, $role, $guestSkins.Count, $hostSkins.Count)
        }
        # Search/results cards: every client must relay and draw the same human
        # skins as the host, and the battle body must match the card id.
        $hostHumans = Get-IntMap $hostDoc.before.humans
        $guestHumans = Get-IntMap $doc.before.humans
        foreach ($humanId in $hostHumans.Keys) {
            if (-not $guestHumans.ContainsKey($humanId)) {
                Add-Failure ("{0}/{1}: missing player card {2}" -f $Tag, $role, $humanId)
                continue
            }
            if ($guestHumans[$humanId] -ne $hostHumans[$humanId]) {
                Add-Failure ("{0}/{1}: player {2} card skin {3} != host {4}" -f `
                    $Tag, $role, $humanId, $guestHumans[$humanId], $hostHumans[$humanId])
            }
        }
        $hostRoster = @{}
        foreach ($row in $hostDoc.before.roster) { $hostRoster[[string]$row.id] = $row }
        foreach ($row in $doc.before.roster) {
            $botId = [string]$row.id
            if (-not $hostRoster.ContainsKey($botId)) {
                Add-Failure ("{0}/{1}: roster missing id {2}" -f $Tag, $role, $botId)
                continue
            }
            if ([int]$row.effective_skin_id -ne [int]$hostRoster[$botId].effective_skin_id) {
                Add-Failure ("{0}/{1}: roster id {2} card skin {3} != host {4}" -f `
                    $Tag, $role, $botId, $row.effective_skin_id, $hostRoster[$botId].effective_skin_id)
            }
            if (-not [bool]$row.bot -and $guestHumans.ContainsKey([int]$row.id) -and `
                [int]$guestHumans[[int]$row.id] -ne [int]$row.effective_skin_id) {
                Add-Failure ("{0}/{1}: player {2} card {3} != battle {4}" -f `
                    $Tag, $role, $row.id, $row.effective_skin_id, $guestHumans[[int]$row.id])
            }
        }
        foreach ($botId in $hostSkins.Keys) {
            if (-not $guestSkins.ContainsKey($botId)) {
                Add-Failure ("{0}/{1}: missing bot {2}" -f $Tag, $role, $botId)
                continue
            }
            if ($guestSkins[$botId] -ne $hostSkins[$botId]) {
                Add-Failure ("{0}/{1}: bot {2} skin {3} != host {4}" -f `
                    $Tag, $role, $botId, $guestSkins[$botId], $hostSkins[$botId])
            }
            if ($guestModels.ContainsKey($botId) -and $hostModels.ContainsKey($botId) -and `
                $guestModels[$botId] -ne $hostModels[$botId]) {
                Add-Failure ("{0}/{1}: bot {2} model {3} != host {4}" -f `
                    $Tag, $role, $botId, $guestModels[$botId], $hostModels[$botId])
            }
            if (-not $afterSkins.ContainsKey($botId)) {
                Add-Failure ("{0}/{1}: lost bot {2} after migration" -f $Tag, $role, $botId)
                continue
            }
            if ($afterSkins[$botId] -ne $hostSkins[$botId]) {
                Add-Failure ("{0}/{1}: bot {2} skin changed after migration {3} != {4}" -f `
                    $Tag, $role, $botId, $afterSkins[$botId], $hostSkins[$botId])
            }
            if ($afterModels.ContainsKey($botId) -and $hostModels.ContainsKey($botId) -and `
                $afterModels[$botId] -ne $hostModels[$botId]) {
                Add-Failure ("{0}/{1}: bot {2} model changed after migration {3} != {4}" -f `
                    $Tag, $role, $botId, $afterModels[$botId], $hostModels[$botId])
            }
        }
        if (-not $doc.host_changed) { Add-Failure "$Tag/$role never saw host_changed" }
        if (($doc.duplicates | Measure-Object).Count -gt 0) {
            Add-Failure ("{0}/{1}: duplicate bot bodies" -f $Tag, $role)
        }
        foreach ($property in $doc.after.infos.PSObject.Properties) {
            $info = $property.Value
            if ([int]$info.skin_id -gt 0 -and [int]$info.model_holders -ne 1) {
                Add-Failure ("{0}/{1}: bot {2} has {3} Model holders" -f `
                    $Tag, $role, $property.Name, $info.model_holders)
            }
        }
        if (($doc.screenshots | Measure-Object).Count -lt 1) {
            Add-Failure "$Tag/$role saved no screenshot"
        } else {
            foreach ($shot in $doc.screenshots) {
                $shotPath = Join-Path $outDir $shot.file
                if (-not (Test-Path $shotPath)) {
                    Add-Failure ("{0}/{1}: screenshot missing {2}" -f $Tag, $role, $shot.file)
                } elseif ((Get-Item $shotPath).Length -lt 20000) {
                    Add-Failure ("{0}/{1}: screenshot too small {2}" -f $Tag, $role, $shot.file)
                }
            }
        }
        Write-Host ("{0}/{1}: before={2} after={3} host_changed={4} shots={5}" -f `
            $Tag, $role, ($doc.before.skins | ConvertTo-Json -Compress), `
            ($doc.after.skins | ConvertTo-Json -Compress), $doc.host_changed, `
            ($doc.screenshots | Measure-Object).Count)
    }

    foreach ($file in (Get-ChildItem $outDir -Filter ("{0}_*.log" -f $Tag) -ErrorAction SilentlyContinue)) {
        $content = Get-Content $file.FullName -Raw
        $scriptErrors = ([regex]::Matches($content, "SCRIPT ERROR|Parse Error")).Count
        if ($scriptErrors -gt 0) { Add-Failure ("{0}: {1} script errors" -f $file.Name, $scriptErrors) }
        if ($content -match "SIDE_SKIN_NET_RESULT=FAIL") { Add-Failure ("{0}: probe reported FAIL" -f $file.Name) }
        if ($content -match "Buffer payload full") { Add-Failure ("{0}: Buffer payload full" -f $file.Name) }
    }
}

$premiumTag = "$stamp-premium"
$minionTag = "$stamp-minion"
# Round 1: guestA is the Dark archer and wears premium 6 (skeleton rogue
# replaces the minion); guestB is Light and wears dark 7, which must fall back
# to the human mage. Host is Light with no skin. Server class balancing puts
# class 0 on Light, class 2 on Dark and the last class 1 on Light.
Run-Round $premiumTag 6 7
# Round 2: guestA is Dark with no skin -> free Skeleton-Minion (archer
# crossbow); guestB stays Light with no skin -> human mage.
Run-Round $minionTag 0 0

Write-Host ""
Write-Host ("SIDE_SKIN_SUMMARY stamp={0} failures={1}" -f $stamp, $failures.Count)
if ($failures.Count -gt 0) { exit 1 }
exit 0
