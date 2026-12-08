param([switch]$Backend, [switch]$Notifications, [switch]$Registration)

$ErrorActionPreference = 'Stop'

$project = 'demo-toco-reglas'
$loopback = '127.0.0.1'
$ports = @{
    auth = 19099
    firestore = 18080
    hub = 14400
    logging = 14500
    websocket = 19150
}
if ($Backend -or $Notifications -or $Registration) {
    $Backend = $true
    $ports.functions = 15001
    $ports.eventarc = 19299
    $ports.tasks = 19499
}
$listeners = [Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties().GetActiveTcpListeners()
$occupied = @($listeners | Where-Object { $_.Port -in $ports.Values })
if ($occupied.Count -gt 0) {
    throw "Puertos reservados para las pruebas en uso: $($occupied.Port -join ', ')."
}

$locator = Join-Path ([IO.Path]::GetTempPath()) "hub-$project.json"
if (Test-Path -LiteralPath $locator) {
    $existing = Get-Content -Raw -LiteralPath $locator | ConvertFrom-Json
    if ($existing.pid -and (Get-Process -Id $existing.pid -ErrorAction SilentlyContinue)) {
        throw "El proyecto demo $project ya tiene un hub activo."
    }
}

$root = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$testName = if ($Registration) { 'registration_backend_test.mjs' } elseif ($Notifications) { 'notifications_backend_test.mjs' } elseif ($Backend) { 'draw_backend_test.mjs' } else { 'firestore_rules_test.mjs' }
$testFile = Join-Path $PSScriptRoot $testName
$firebase = Get-Command firebase.cmd -ErrorAction Stop
Get-Command node.exe -ErrorAction Stop | Out-Null
if ($Backend -and ((& node.exe --version) -notmatch '^v22\.')) {
    throw 'Las pruebas del backend requieren Node.js 22 en PATH.'
}

$scratchRoot = Join-Path $root '.dart_tool'
New-Item -ItemType Directory -Path $scratchRoot -Force | Out-Null
$scratchRoot = (Resolve-Path -LiteralPath $scratchRoot).Path
$scratchName = "firestore-rules-$([Guid]::NewGuid().ToString('N'))"
$scratch = Join-Path $scratchRoot $scratchName
New-Item -ItemType Directory -Path $scratch | Out-Null

$previousProject = $env:TOCO_TEST_PROJECT
$previousJavaHome = $env:JAVA_HOME
$previousPath = $env:Path

try {
    $java = Get-Command java.exe -ErrorAction SilentlyContinue
    if (-not $java) {
        $javaHome = $env:JAVA_HOME
        if (-not $javaHome -or -not (Test-Path -LiteralPath (Join-Path $javaHome 'bin/java.exe'))) {
            $javaHome = Join-Path $env:ProgramFiles 'Android/Android Studio/jbr'
        }
        $javaBin = Join-Path $javaHome 'bin'
        if (-not (Test-Path -LiteralPath (Join-Path $javaBin 'java.exe'))) {
            throw 'Java no está disponible. Usa el JDK con el que ejecutas Emulator Suite.'
        }
        $env:JAVA_HOME = $javaHome
        $env:Path = "$javaBin;$previousPath"
    }

    foreach ($file in @('firestore.rules', 'firestore.indexes.json')) {
        Copy-Item -LiteralPath (Join-Path $root $file) -Destination $scratch
    }

    $config = @{
        firestore = @{ rules = 'firestore.rules'; indexes = 'firestore.indexes.json' }
        emulators = @{
            auth = @{ host = $loopback; port = $ports.auth }
            firestore = @{ host = $loopback; port = $ports.firestore; websocketPort = $ports.websocket }
            hub = @{ host = $loopback; port = $ports.hub }
            logging = @{ host = $loopback; port = $ports.logging }
            ui = @{ enabled = $false }
        }
    }
    $only = 'auth,firestore'
    if ($Backend) {
        $backendRoot = Join-Path $root 'functions'
        $backendCopy = Join-Path $scratch 'functions'
        New-Item -ItemType Directory -Path $backendCopy | Out-Null
        $compiler = Join-Path $backendRoot 'node_modules/typescript/bin/tsc'
        $tsconfig = Join-Path $backendRoot 'tsconfig.json'
        & node.exe $compiler -p $tsconfig --outDir (Join-Path $backendCopy 'lib')
        if ($LASTEXITCODE -ne 0) { throw 'No se pudo compilar el backend aislado.' }
        foreach ($entry in @('package.json', 'node_modules')) {
            Copy-Item -LiteralPath (Join-Path $backendRoot $entry) -Destination $backendCopy -Recurse
        }
        $manifestPath = Join-Path $backendCopy 'package.json'
        $manifest = Get-Content -Raw -LiteralPath $manifestPath | ConvertFrom-Json
        $manifest.main = 'lib/local.js'
        [IO.File]::WriteAllText($manifestPath, ($manifest | ConvertTo-Json -Depth 8))
        if ($Registration) {
            [IO.File]::WriteAllText((Join-Path $backendCopy '.env.local'), 'TOCO_TEST_REGISTRATION=true')
        }
        $config.functions = @{ source = 'functions'; runtime = 'nodejs22' }
        $config.emulators.functions = @{ host = $loopback; port = $ports.functions }
        $config.emulators.eventarc = @{ host = $loopback; port = $ports.eventarc }
        $config.emulators.tasks = @{ host = $loopback; port = $ports.tasks }
        $only = 'auth,firestore,functions'
    }
    $configPath = Join-Path $scratch 'firebase.json'
    [IO.File]::WriteAllText($configPath, ($config | ConvertTo-Json -Depth 6))

    $env:TOCO_TEST_PROJECT = $project
    $testPath = $testFile.Replace('\', '/')
    Push-Location -LiteralPath $scratch
    try {
        & $firebase.Source emulators:exec --non-interactive --config $configPath --project $project --only $only "node --test `"$testPath`""
        $result = $LASTEXITCODE
    } finally {
        Pop-Location
    }

    if ($result -ne 0) {
        throw "La suite aislada terminó con código $result."
    }
} finally {
    $env:TOCO_TEST_PROJECT = $previousProject
    $env:JAVA_HOME = $previousJavaHome
    $env:Path = $previousPath
    $resolved = (Resolve-Path -LiteralPath $scratch).Path
    if ($resolved -eq (Join-Path $scratchRoot $scratchName)) {
        Remove-Item -LiteralPath $resolved -Recurse
    }
}
