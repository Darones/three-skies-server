param(
    [ValidateSet("plain", "migrate")] [string]$Scenario = "plain",
    [int]$Seconds = 180,
    [int]$KillAt = 55,
    [string]$Tag = "",
    [ValidateSet("forward_plus", "gl_compatibility")] [string]$Renderer = "forward_plus"
)

# Freeze reproduction runner for tools/freeze_probe.gd.
#   plain   - three real clients fight in one room for $Seconds, nobody leaves.
#   migrate - the first client (room host, like the VK phone) hard-quits at
#             $KillAt seconds after live; the second client (the "OK" one) must
#             adopt six bots and keep rendering.
# Requires a local server on 127.0.0.1:8090 (no database needed for /ws).

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
Set-Location $root

$outDir = Join-Path $root "docs\qa-freeze"
New-Item -ItemType Directory -Force -Path $outDir | Out-Null
if ([string]::IsNullOrWhiteSpace($Tag)) { $Tag = "{0}-{1}" -f $Scenario, (Get-Date -Format "HHmmss") }

function Test-Server {
    try {
        $response = Invoke-WebRequest -Uri "http://127.0.0.1:8090/health" -UseBasicParsing -TimeoutSec 2
        return $response.StatusCode -eq 200
    } catch { return $false }
}
if (-not (Test-Server)) { throw "local server is not answering on 127.0.0.1:8090" }

function Start-Probe([string]$Role, [int]$PlayerId, [string]$Name, [int]$Class, [int]$Team) {
    $json = Join-Path $outDir ("{0}_{1}.json" -f $Tag, $Role)
    $log = Join-Path $outDir ("{0}_{1}.log" -f $Tag, $Role)
    $kill = 0
    if ($Scenario -eq "migrate" -and $Role -eq "vk") { $kill = $KillAt }
    $args = @(
        "--path", ".", "--rendering-method", $Renderer, "tools/FreezeProbe.tscn", "--",
        "--role=$Role", "--pid=$PlayerId", "--name=$Name",
        "--class=$Class", "--team=$Team",
        "--ws=ws://127.0.0.1:8090/ws",
        "--seconds=$Seconds", "--kill-at=$kill",
        "--hb", "--out=$json", "--tag=$Tag-$Role"
    )
    Write-Host ("Launching {0}: {1}" -f $Role, ($args -join " "))
    $process = Start-Process -FilePath "godot_console" -ArgumentList $args `
        -WorkingDirectory $root -PassThru -WindowStyle Minimized `
        -RedirectStandardOutput $log -RedirectStandardError ("{0}.err.log" -f $log)
    return $process
}

$vk = Start-Probe "vk" 101 "VK Mobile" 0 0
Start-Sleep -Seconds 3
$ok = Start-Probe "ok" 102 "OK Web" 1 1
Start-Sleep -Seconds 3
$pikabu = Start-Probe "pikabu" 103 "Pikabu Web" 2 0

$timeoutSeconds = 40 + $Seconds + 60
$deadline = (Get-Date).AddSeconds($timeoutSeconds)
while ((Get-Date) -lt $deadline) {
    $alive = 0
    foreach ($process in @($vk, $ok, $pikabu)) {
        if ($process -and -not $process.HasExited) { $alive++ }
    }
    if ($alive -eq 0) { break }
    Start-Sleep -Seconds 3
}

foreach ($process in @($vk, $ok, $pikabu)) {
    if ($process -and -not $process.HasExited) {
        Write-Host ("Probe pid {0} still running after {1}s, stopping" -f $process.Id, $timeoutSeconds)
        Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue
    }
}

Start-Sleep -Seconds 2
Write-Host ""
$failures = 0
$bufferFull = 0
foreach ($role in @("vk", "ok", "pikabu")) {
    $log = Join-Path $outDir ("{0}_{1}.log" -f $Tag, $role)
    if (-not (Test-Path $log)) { Write-Host ("{0}: NO LOG" -f $role); $failures++; continue }
    $content = Get-Content $log -Raw
    $slow = ([regex]::Matches($content, "\[HB\] SLOW")).Count
    $stalls = ([regex]::Matches($content, "\[HB\] WATCHDOG HANG")).Count
    $buffer = ([regex]::Matches($content, "Buffer payload full")).Count
    $bufferFull += $buffer
    $result = ($content -split "`n" | Where-Object { $_ -match "FREEZE_RESULT" } | Select-Object -Last 1)
    $maxLine = ($content -split "`n" | Where-Object { $_ -match "\[HB\] frame=" } | Select-Object -Last 1)
    if ($result) {
        Write-Host ("{0}: {1}" -f $role, $result.Trim())
    } else {
        Write-Host ("{0}: NO FREEZE_RESULT (hang or crash)" -f $role)
        $failures++
    }
    Write-Host ("   slow>={0}ms: {1}  watchdog_hang_lines: {2}  buffer_payload_full: {3}" -f 500, $slow, $stalls, $buffer)
    if ($maxLine) { Write-Host ("   last: {0}" -f $maxLine.Trim()) }
}
Write-Host ""
Write-Host ("FREEZE_SUMMARY scenario={0} tag={1} failures={2} buffer_payload_full={3}" -f $Scenario, $Tag, $failures, $bufferFull)
if ($failures -gt 0 -or $bufferFull -gt 0) { exit 1 }
exit 0
