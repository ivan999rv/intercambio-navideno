param(
    [string]$NodeExe,
    [string]$NpmEntryPoint,
    [string]$FirebaseEntryPoint
)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
if (-not $NodeExe) {
    $portableNode = Join-Path $root '.dart_tool/toco-node22/node_modules/node/bin/node.exe'
    $NodeExe = if (Test-Path -LiteralPath $portableNode) { $portableNode } else { (Get-Command node.exe).Source }
}
$NodeExe = (Resolve-Path -LiteralPath $NodeExe).Path
$nodeVersion = & $NodeExe --version
if ($LASTEXITCODE -ne 0 -or $nodeVersion -notmatch '^v22\.') {
    throw 'Selecciona un node.exe de Node 22 mediante -NodeExe.'
}

function Find-EntryPoint([string]$command, [string]$relativePath) {
    foreach ($candidate in Get-Command $command -All -ErrorAction SilentlyContinue) {
        $path = Join-Path (Split-Path -Parent $candidate.Source) $relativePath
        if (Test-Path -LiteralPath $path -PathType Leaf) { return $path }
    }
    throw "No se pudo detectar $command. Indica su archivo JavaScript de entrada."
}

if (-not $NpmEntryPoint) {
    $NpmEntryPoint = Join-Path (Split-Path -Parent $NodeExe) 'node_modules/npm/bin/npm-cli.js'
    if (-not (Test-Path -LiteralPath $NpmEntryPoint -PathType Leaf)) {
        $NpmEntryPoint = Find-EntryPoint 'npm.cmd' 'node_modules/npm/bin/npm-cli.js'
    }
}
if (-not $FirebaseEntryPoint) {
    $FirebaseEntryPoint = Find-EntryPoint 'firebase.cmd' 'node_modules/firebase-tools/lib/bin/firebase.js'
}

$env:TOCO_DEPLOY_NODE_EXE = $NodeExe
$env:TOCO_DEPLOY_NPM_CLI = (Resolve-Path -LiteralPath $NpmEntryPoint).Path
$env:TOCO_DEPLOY_FIREBASE_CLI = (Resolve-Path -LiteralPath $FirebaseEntryPoint).Path

# A shim also covers the npm called by Firebase's Windows predeploy hook.
$bin = Join-Path $root '.dart_tool/toco-deploy-node22'
New-Item -ItemType Directory -Path $bin -Force | Out-Null
@'
@echo off
"%TOCO_DEPLOY_NODE_EXE%" "%TOCO_DEPLOY_NPM_CLI%" %*
'@ | Set-Content -LiteralPath (Join-Path $bin 'npm.cmd') -Encoding ascii
@'
@echo off
"%TOCO_DEPLOY_NODE_EXE%" "%TOCO_DEPLOY_FIREBASE_CLI%" %*
'@ | Set-Content -LiteralPath (Join-Path $bin 'firebase.cmd') -Encoding ascii
$env:Path = "$bin;$(Split-Path -Parent $NodeExe);$env:Path"

Write-Output "Node $nodeVersion. npm.cmd y firebase.cmd usan este ejecutable en este PowerShell."
