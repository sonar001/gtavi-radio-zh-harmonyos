$ErrorActionPreference = 'Stop'
$project = Split-Path $PSScriptRoot -Parent
Push-Location $project
try {
    . "$PSScriptRoot\Check-HarmonyEnvironment.ps1"
    python tools/prepare_radio.py
    if ($LASTEXITCODE) { throw 'Radio pack preparation failed' }
    python tools/prepare_police.py
    if ($LASTEXITCODE) { throw 'Police pack preparation failed' }
    & "$studio\tools\ohpm\bin\ohpm.bat" install
    if ($LASTEXITCODE) { throw 'OHPM failed' }
    & $node $hvigor --mode project -p product=default -p buildMode=debug assembleApp --no-daemon
    if ($LASTEXITCODE) { throw 'HAP build failed' }
} finally {
    Pop-Location
}



