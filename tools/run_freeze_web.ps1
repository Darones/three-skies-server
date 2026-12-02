# Runs three web clients of the local freeze build (tools/freeze_web_cdp.mjs),
# one headless Chrome each, in the same room for $Seconds of live play.
#   powershell -File tools/run_freeze_web.ps1 -Seconds 180 -Tag web3
# Requires: Go server on :8090, static build server on :8081
# (python tools/serve_freeze_web.py 8081), build/web-freeze exported.

param(
    [int]$Seconds = 180,
    [string]$Tag = "",
    [switch]$Hosted
)
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
Set-Location $root
if ([string]::IsNullOrWhiteSpace($Tag)) { $Tag = "web-" + (Get-Date -Format "HHmmss") }
$outDir = Join-Path $root "docs\qa-freeze"
New-Item -ItemType Directory -Force -Path $outDir | Out-Null

function Start-Client([string]$Role, [int]$PlayerId, [string]$Name, [int]$Class, [int]$Team, [int]$Port) {
    $url = "http://127.0.0.1:8081/?role=$Role&pid=$PlayerId&name=$([uri]::EscapeDataString($Name))&class=$Class&team=$Team&ws=ws://127.0.0.1:8090/ws&seconds=$Seconds&hb=1"
    $log = Join-Path $outDir ("{0}_{1}.runner.log" -f $Tag, $Role)
    $args = @("tools/freeze_web_cdp.mjs", "--url", $url, "--tag", "$Tag-$Role", "--seconds", "$($Seconds + 70)", "--out", "docs/qa-freeze", "--port", "$Port")
    Write-Host ("Launching {0} -> {1}" -f $Role, $url)
    return Start-Process -FilePath "node" -ArgumentList $args -WorkingDirectory $root -PassThru `
        -WindowStyle Minimized -RedirectStandardOutput $log -RedirectStandardError ("{0}.err.log" -f $log)
}

$vk = Start-Client "vk" 131 "VK Web" 0 0 9711
Start-Sleep -Seconds 4
$ok = Start-Client "ok" 132 "OK Web" 1 1 9733
Start-Sleep -Seconds 4
$pikabu = Start-Client "pikabu" 133 "Pikabu Web" 2 0 9755

$deadline = (Get-Date).AddSeconds($Seconds + 200)
while ((Get-Date) -lt $deadline) {
    $alive = 0
    foreach ($p in @($vk, $ok, $pikabu)) { if ($p -and -not $p.HasExited) { $alive++ } }
    if ($alive -eq 0) { break }
    Start-Sleep -Seconds 3
}
foreach ($p in @($vk, $ok, $pikabu)) {
    if ($p -and -not $p.HasExited) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }
}
Start-Sleep -Seconds 2

$failures = 0
foreach ($role in @("vk", "ok", "pikabu")) {
    $json = Join-Path $outDir ("web_{0}-{1}.json" -f $Tag, $role)
    if (-not (Test-Path $json)) { Write-Host ("{0}: NO JSON" -f $role); $failures++; continue }
    $r = Get-Content $json -Raw | ConvertFrom-Json
    $res = if ($r.result) { "max_frame_ms=$($r.result.max_frame_ms) slow500=$($r.result.slow_frames_500) stalls=$($r.result.stall_frames_2000) live=$($r.result.live_msec)" } else { "NO RESULT" }
    $worst = if ($r.shader) { ($r.shader.blocks | Sort-Object ms -Descending | Select-Object -First 3 | ForEach-Object { "$($_.ms)ms@$($_.at)" }) -join ", " } else { "" }
    Write-Host ("{0}: hang={1} frames={2} shaderLinks={3} blockMs={4} worst=[{5}] {6}" -f `
        $role, [bool]$r.hang, $r.frameDeltas.max, $r.shader.links, $r.shader.linkBlockMs, $worst, $res)
    if ($r.result -eq $null -or $r.hang -ne $null) { $failures++ }
}
Write-Host ("FREEZE_WEB_SUMMARY tag={0} failures={1}" -f $Tag, $failures)
if ($failures -gt 0) { exit 1 }
exit 0
