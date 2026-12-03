param(
    [int]$Seconds = 40,
    [int]$LeaveAtSeconds = 16
)

# 3-client gate for fix/skel-gear: joins one match on the local server :8104,
# samples every bot, saves screenshots, and the caller greps the logs for
# SCRIPT ERROR / Parse Error. Uses the existing SideSkinProbe harness.
$root = "C:\myGames3D\three-skies-wt-skelgear"
$outDir = Join-Path $root "docs\qa-skelgear\net3"
New-Item -ItemType Directory -Force -Path $outDir | Out-Null
$stamp = Get-Date -Format "HHmmss"

function Start-Probe([string]$Role, [int]$PlayerId, [string]$Name, [int]$Class, [int]$Team, [int]$Skin) {
    $json = Join-Path $outDir ("{0}_{1}.json" -f $stamp, $Role)
    $log = Join-Path $outDir ("{0}_{1}.log" -f $stamp, $Role)
    $probeArgs = @(
        "--fixed-fps", "60",
        "--path", ".", "tools/SideSkinProbe.tscn", "--",
        "--role=$Role", "--pid=$PlayerId", "--name=$Name",
        "--class=$Class", "--team=$Team", "--skin=$Skin",
        "--ws=ws://127.0.0.1:8104/ws",
        "--leave-at=$LeaveAtSeconds", "--seconds=$Seconds",
        "--out=$json", "--tag=$stamp-$Role"
    )
    Write-Host ("Launching {0}: {1}" -f $Role, ($probeArgs -join " "))
    return Start-Process -FilePath "godot_console" -ArgumentList $probeArgs `
        -WorkingDirectory $root -PassThru -WindowStyle Minimized `
        -RedirectStandardOutput $log -RedirectStandardError ("{0}.err.log" -f $log)
}

$hostProc = Start-Probe "host" 301 "SkelHost" 0 0 0
Start-Sleep -Seconds 3
$guestA = Start-Probe "guestA" 302 "SkelGuestA" 2 0 0
Start-Sleep -Seconds 2
$guestB = Start-Probe "guestB" 303 "SkelGuestB" 1 0 0

$deadline = (Get-Date).AddSeconds($Seconds + 90)
while ((Get-Date) -lt $deadline) {
    $alive = 0
    foreach ($p in @($hostProc, $guestA, $guestB)) { if ($p -and -not $p.HasExited) { $alive++ } }
    if ($alive -eq 0) { break }
    Start-Sleep -Seconds 3
}
foreach ($p in @($hostProc, $guestA, $guestB)) {
    if ($p -and -not $p.HasExited) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }
}
Start-Sleep -Seconds 2
Write-Host ("NET3 stamp={0} out={1}" -f $stamp, $outDir)
