param(
    [double]$Seconds = 10,
    [double]$Control = 4,
    [double]$DenySeconds = 4,
    [string]$Tag = ""
)

# Runner for tools/attack_deny_probe.gd: "client hammers a target the server
# refuses". Starts a local Go server on :8090 (empty DATABASE_URL = dev), runs
# one headless client, prints its RESULT line and the server-side denial count.
#
#   powershell -File tools/run_attack_deny.ps1
#
# PASS: control_intents >= 1 (auto attack really fires), deny_intents 1..2
# (refusal memory caps a server-refused target), base_intents <= 2 (a shielded
# target is not attacked at all).

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
Set-Location $root

$outDir = Join-Path $root "docs\qa-attack-deny"
New-Item -ItemType Directory -Force -Path $outDir | Out-Null
if ([string]::IsNullOrWhiteSpace($Tag)) { $Tag = Get-Date -Format "yyyyMMdd-HHmmss" }

$log = Join-Path $outDir ("{0}.log" -f $Tag)
$json = Join-Path $outDir ("{0}.json" -f $Tag)

function Test-Server {
    try {
        $response = Invoke-WebRequest -Uri "http://127.0.0.1:8090/health" -UseBasicParsing -TimeoutSec 2
        return $response.StatusCode -eq 200
    } catch {
        return $false
    }
}

$startedServer = $null
if (-not (Test-Server)) {
    Write-Host "Starting local server on :8090 ..."
    $env:PORT = "8090"
    $env:DATABASE_URL = ""
    $startedServer = Start-Process -FilePath "go" -ArgumentList @("run", ".") `
        -WorkingDirectory (Join-Path $root "server") `
        -RedirectStandardOutput "$env:TEMP\ts_attack_deny_server.out.log" `
        -RedirectStandardError "$env:TEMP\ts_attack_deny_server.err.log" `
        -WindowStyle Hidden -PassThru
    for ($i = 0; $i -lt 40; $i++) {
        Start-Sleep -Seconds 1
        if (Test-Server) { break }
    }
    if (-not (Test-Server)) { throw "local server did not start on :8090" }
}

$godotArgs = @(
    "--headless", "--path", ".", "tools/AttackDenyProbe.tscn", "--",
    "--ws=ws://127.0.0.1:8090/ws",
    "--seconds=$Seconds", "--control=$Control", "--deny-seconds=$DenySeconds",
    "--out=$json"
)
Write-Host ("Running: godot_console {0}" -f ($godotArgs -join " "))
# Godot prints asset UID warnings on stderr; with ErrorActionPreference=Stop
# PowerShell would treat those as a failed command and abort the run.
$ErrorActionPreference = "Continue"
& godot_console @godotArgs *> $log
$probeExit = $LASTEXITCODE
$ErrorActionPreference = "Stop"

$content = Get-Content $log -Raw
$resultLine = ($content -split "`n" | Where-Object { $_ -match "ATTACK_DENY_RESULT" } | Select-Object -Last 1)
if ($resultLine) {
    Write-Host $resultLine.Trim()
} else {
    Write-Host "No ATTACK_DENY_RESULT line. Last lines:"
    ($content -split "`n" | Where-Object { $_ -match "SCRIPT ERROR|ATTACK_DENY|ERROR" } | Select-Object -Last 10) | ForEach-Object { Write-Host $_ }
}

$serverErr = "$env:TEMP\ts_attack_deny_server.err.log"
if (Test-Path $serverErr) {
    $denied = ([regex]::Matches((Get-Content $serverErr -Raw), "attack denied .* reason=base_shield")).Count
    Write-Host ("server base_shield denials (all clients): {0}" -f $denied)
}

if ($startedServer -and -not $startedServer.HasExited) {
    Write-Host "Stopping the server this run started"
    Stop-Process -Id $startedServer.Id -Force -ErrorAction SilentlyContinue
    # `go run` leaves the compiled child listening on :8090 after the wrapper
    # dies, so the next run would silently reuse it (and its old log). Stop the
    # listener too when it was started by this run.
    try {
        $listeners = Get-NetTCPConnection -LocalPort 8090 -State Listen -ErrorAction Stop
        foreach ($listener in $listeners) {
            Stop-Process -Id $listener.OwningProcess -Force -ErrorAction SilentlyContinue
        }
    } catch { }
}

Write-Host ("log: {0}" -f $log)
if ($probeExit -eq 0 -and $resultLine -match "ATTACK_DENY_RESULT=PASS") { exit 0 }
exit 1
