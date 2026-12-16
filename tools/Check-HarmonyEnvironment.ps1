param(
    [string]$StudioPath = 'D:\Tools\Huawei\DevEco Studio'
)

$ErrorActionPreference = 'Stop'
$studio = (Resolve-Path -LiteralPath $StudioPath).Path
$env:DEVECO_HOME = $studio
$env:DEVECO_SDK_HOME = Join-Path $studio 'sdk'
$env:JAVA_HOME = Join-Path $studio 'jbr'
$nodeDirectory = Join-Path $studio 'tools\node'
$hdcDirectory = Join-Path $env:DEVECO_SDK_HOME 'default\openharmony\toolchains'
$env:Path = "$nodeDirectory;$env:JAVA_HOME\bin;$hdcDirectory;$env:Path"

function Invoke-VersionCheck {
    param([string]$Name, [string]$Executable, [string[]]$CommandArguments)

    $version = & $Executable @CommandArguments
    if ($LASTEXITCODE -ne 0) {
        throw "$Name version check failed with exit code $LASTEXITCODE."
    }
    Write-Output "$Name $version"
}

$sdkManifest = Get-Content -LiteralPath "$env:DEVECO_SDK_HOME\default\sdk-pkg.json" -Raw |
    ConvertFrom-Json
Write-Output "HarmonyOS SDK $($sdkManifest.data.version) ($($sdkManifest.data.releaseType))"

$node = Join-Path $nodeDirectory 'node.exe'
$hvigor = Join-Path $studio 'tools\hvigor\bin\hvigorw.js'
Invoke-VersionCheck -Name 'Node.js' -Executable $node -CommandArguments @('--version')
# Hvigor creates logs in its working directory even for a version check.
$logDirectory = Join-Path $env:LOCALAPPDATA 'GTAVI-Harmony\environment-check'
New-Item -ItemType Directory -Path $logDirectory -Force | Out-Null
Push-Location -LiteralPath $logDirectory
try {
    Invoke-VersionCheck -Name 'Hvigor' -Executable $node -CommandArguments @($hvigor, '--version')
} finally {
    Pop-Location
}
Invoke-VersionCheck -Name 'OHPM' -Executable "$studio\tools\ohpm\bin\ohpm.bat" -CommandArguments @('--version')
Invoke-VersionCheck -Name 'HDC' -Executable "$hdcDirectory\hdc.exe" -CommandArguments @('-v')
