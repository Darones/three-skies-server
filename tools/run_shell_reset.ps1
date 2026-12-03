param(
    [int]$Port = 8102,
    [int]$Seconds = 40,
    [int]$WatchAfter = 12,
    [double]$LeaveAfterDeath = -1,
    [double]$LeaveAfterAttack = -1,
    [double]$FreezeAfterAttack = -1,
    [double]$FreezeFor = 4.0,
    [int]$HostSilence = 0,
    [switch]$NoWarp,
    [string]$Tag = ""
)

# Reproduction runner for tools/shell_reset_probe.gd (the "shell dies and comes
# back full HP, kill it twice" bug). Starts a local Go server when :$Port is not
# answering, then three real clients:
#   host   - joins first, owns the shell schedule, lands the killing blows.
#   guest1 - joins second.
#   guest2 - joins third.
#
#   powershell -File tools/run_shell_reset.ps1 -Tag before
#   powershell -File tools/run_shell_reset.ps1 -Tag after -NoWarp
#
# PASS: all three clients print SHELL_RESET_RESULT=PASS (one death, one
# shell_destroyed event, no full-HP shell inside the watch window).

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
Set-Location $root

$outDir = Join-Path $root "docs\qa-shellbug"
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
    Write-Host ("Starting local server on :{0} ..." -f $Port)
    $env:PORT = "$Port"
    $env:DATABASE_URL = ""
    if ($HostSilence -gt 0) {
        $env:THREE_SKIES_WS_HOST_SILENCE_SECONDS = "$HostSilence"
    } else {
        Remove-Item Env:\THREE_SKIES_WS_HOST_SILENCE_SECONDS -ErrorAction SilentlyContinue
    }
    Start-Process -FilePath "go" -ArgumentList @("run", ".") `
        -WorkingDirectory (Join-Path $root "server") `
        -RedirectStandardOutput "$env:TEMP\ts_shellreset_server.out.log" `
        -RedirectStandardError "$env:TEMP\ts_shellreset_server.err.log" `
        -WindowStyle Hidden | Out-Null
    for ($i = 0; $i -lt 40; $i++) {
        Start-Sleep -Seconds 1
        if (Test-Server) { break }
    }
    if (-not (Test-Server)) { throw ("local server did not start on :{0}" -f $Port) }
}

function Start-Probe([string]$Role, [int]$PlayerId, [string]$Name, [int]$Class, [int]$Team) {
    $json = Join-Path $outDir ("{0}_{1}.json" -f $Tag, $Role)
    $log = Join-Path $outDir ("{0}_{1}.log" -f $Tag, $Role)
    $probeArgs = @(
        "--path", ".", "tools/ShellResetProbe.tscn", "--",
        "--role=$Role", "--pid=$PlayerId", "--name=$Name",
        "--class=$Class", "--team=$Team",
        "--ws=ws://127.0.0.1:$Port/ws",
        "--seconds=$Seconds", "--watch-after=$WatchAfter",
        "--out=$json", "--tag=$Tag-$Role"
    )
    if (-not $NoWarp) { $probeArgs += "--warp" }
    if ($Role -eq "host" -and $LeaveAfterDeath -ge 0) {
        $probeArgs += "--leave-after-death=$LeaveAfterDeath"
    }
    if ($Role -eq "host" -and $LeaveAfterAttack -ge 0) {
        $probeArgs += "--leave-after-attack=$LeaveAfterAttack"
    }
    if ($Role -eq "host" -and $FreezeAfterAttack -ge 0) {
        $probeArgs += "--freeze-after-attack=$FreezeAfterAttack"
        $probeArgs += "--freeze-for=$FreezeFor"
    }
    Write-Host ("Launching {0}: {1}" -f $Role, ($probeArgs -join " "))
    $process = Start-Process -FilePath "godot_console" -ArgumentList $probeArgs `
        -WorkingDirectory $root -PassThru -WindowStyle Minimized `
        -RedirectStandardOutput $log -RedirectStandardError ("{0}.err.log" -f $log)
    return $process
}

$hostProcess = Start-Probe "host" 201 "ShellHost" 0 0
Start-Sleep -Seconds 3
$guest1 = Start-Probe "guest1" 202 "ShellGuest1" 1 1
Start-Sleep -Seconds 2
$guest2 = Start-Probe "guest2" 203 "ShellGuest2" 2 0

$timeoutSeconds = 30 + $Seconds + 60
$deadline = (Get-Date).AddSeconds($timeoutSeconds)
while ((Get-Date) -lt $deadline) {
    $alive = 0
    if ($hostProcess -and -not $hostProcess.HasExited) { $alive++ }
    if ($guest1 -and -not $guest1.HasExited) { $alive++ }
    if ($guest2 -and -not $guest2.HasExited) { $alive++ }
    if ($alive -eq 0) { break }
    Start-Sleep -Seconds 3
}

foreach ($process in @($hostProcess, $guest1, $guest2)) {
    if ($process -and -not $process.HasExited) {
        Write-Host ("Probe pid {0} still running after {1}s, stopping" -f $process.Id, $timeoutSeconds)
        Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue
    }
}

Start-Sleep -Seconds 2
$failures = 0
foreach ($role in @("host", "guest1", "guest2")) {
    $log = Join-Path $outDir ("{0}_{1}.log" -f $Tag, $role)
    if (-not (Test-Path $log)) {
        Write-Host ("MISSING log {0}" -f $log)
        $failures++
        continue
    }
    $result = Select-String -Path $log -Pattern "SHELL_RESET_RESULT=" | Select-Object -Last 1
    if (-not $result) {
        Write-Host ("NO RESULT in {0}" -f $log)
        $failures++
    } else {
        Write-Host $result.Line
        if ($result.Line -notmatch "SHELL_RESET_RESULT=PASS") { $failures++ }
    }
}

Write-Host ("SHELL_RESET_RUN role_failures={0} logs={1}" -f $failures, $outDir)
if ($failures -gt 0) { exit 1 }
