param(
    [int]$Seconds = 26,
    [string]$Tag = ""
)

# 3-client in-match check for the skin scale fix (tools/skin_scale_net_probe.gd).
#
# Starts a local Go server on :8103 with DATABASE_URL="" (in-memory), then runs
#   host    - warrior, owns the bot bodies (network_bots)
#   guestA  - fairy, renders every other body as a RemotePlayer
#   guestB  - mage,   renders every other body as a RemotePlayer
#
# PASS: every measured body (local hero, RemotePlayer puppet, host bot) is
# within 2 cm of the local hero's body, one left/right screenshot is saved per
# role, 0 SCRIPT ERROR / Parse Error in the client logs.
#
#   powershell -File tools/run_skin_scale_net.ps1 -Tag run1

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
Set-Location $root

$port = 8103
$outDir = Join-Path $root "docs\qa-scale"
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
    Start-Process -FilePath "go" -ArgumentList @("run", ".") `
        -WorkingDirectory (Join-Path $root "server") `
        -RedirectStandardOutput "$env:TEMP\ts_scale_server.out.log" `
        -RedirectStandardError "$env:TEMP\ts_scale_server.err.log" `
        -WindowStyle Hidden | Out-Null
    for ($i = 0; $i -lt 60; $i++) {
        Start-Sleep -Seconds 1
        if (Test-Server) { break }
    }
    if (-not (Test-Server)) { throw "local server did not start on :$port" }
}

function Start-Probe([string]$Role, [int]$PlayerId, [string]$Name, [int]$Class, [int]$Team) {
    $json = Join-Path $outDir ("net_{0}_{1}.json" -f $Tag, $Role)
    $log = Join-Path $outDir ("net_{0}_{1}.log" -f $Tag, $Role)
    $probeArgs = @(
        "--fixed-fps", "60",
        "--path", ".", "tools/SkinScaleNetProbe.tscn", "--",
        "--role=$Role", "--pid=$PlayerId", "--name=$Name",
        "--class=$Class", "--team=$Team",
        "--ws=ws://127.0.0.1:$port/ws",
        "--seconds=$Seconds",
        "--out=$json", "--tag=$Tag-$Role"
    )
    Write-Host ("Launching {0}: {1}" -f $Role, ($probeArgs -join " "))
    return Start-Process -FilePath "godot_console" -ArgumentList $probeArgs `
        -WorkingDirectory $root -PassThru -WindowStyle Minimized `
        -RedirectStandardOutput $log -RedirectStandardError ("{0}.err.log" -f $log)
}

$hostProcess = Start-Probe "host" 501 "ScaleHost" 0 0
Start-Sleep -Seconds 3
$guestA = Start-Probe "guestA" 502 "ScaleGuestA" 2 1
Start-Sleep -Seconds 2
$guestB = Start-Probe "guestB" 503 "ScaleGuestB" 1 0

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

$measured = 0
foreach ($role in @("host", "guestA", "guestB")) {
    $path = Join-Path $outDir ("net_{0}_{1}.json" -f $Tag, $role)
    if (-not (Test-Path $path)) {
        Add-Failure "$role has no JSON"
        continue
    }
    $doc = Get-Content $path -Raw | ConvertFrom-Json
    if (($doc.failures | Measure-Object).Count -gt 0) {
        Add-Failure ("{0}: {1}" -f $role, ($doc.failures -join "; "))
    }
    $bodies = 0
    foreach ($entry in $doc.entries) {
        if ([string]$entry.who -ne "local") { $bodies++ }
    }
    if ($bodies -lt 1) { Add-Failure "$role measured no remote/bot body" }
    $measured += $bodies
    if (($doc.screenshots | Measure-Object).Count -lt 1) {
        Add-Failure "$role saved no screenshot"
    } else {
        foreach ($shot in $doc.screenshots) {
            $shotPath = Join-Path $outDir $shot.file
            if (-not (Test-Path $shotPath)) {
                Add-Failure ("{0} screenshot missing: {1}" -f $role, $shot.file)
            } elseif ((Get-Item $shotPath).Length -lt 20000) {
                Add-Failure ("{0} screenshot too small" -f $role)
            }
        }
    }
    $localHeight = 0.0
    foreach ($entry in $doc.entries) {
        if ([string]$entry.who -eq "local") { $localHeight = [double]$entry.height }
    }
    Write-Host ("{0}: local={1:N3} bodies={2} host={3}" -f $role, $localHeight, $bodies, $doc.host)
}

$scriptErrors = 0
foreach ($file in (Get-ChildItem $outDir -Filter ("net_{0}_*.log" -f $Tag) -ErrorAction SilentlyContinue)) {
    # Both streams count: Godot prints SCRIPT ERROR / Parse Error to stderr.
    $content = Get-Content $file.FullName -Raw
    $count = ([regex]::Matches($content, "SCRIPT ERROR|Parse Error")).Count
    if ($count -gt 0) {
        $scriptErrors += $count
        Add-Failure ("{0}: {1} script errors" -f $file.Name, $count)
    }
    if ($file.Name -notmatch "\.err\.log$" -and $content -notmatch "SKIN_SCALE_NET_RESULT=PASS") {
        $line = ($content -split "`n" | Where-Object { $_ -match "SKIN_SCALE_NET_RESULT|SKIN_SCALE_NET body" } | Select-Object -Last 3)
        Add-Failure ("{0}: no PASS. {1}" -f $file.Name, ($line -join " | "))
    }
}

Write-Host ""
Write-Host ("SKIN_SCALE_NET_SUMMARY tag={0} bodies={1} script_errors={2} failures={3}" -f `
    $Tag, $measured, $scriptErrors, $failures.Count)
if ($failures.Count -gt 0) { exit 1 }
exit 0
