param(
    [Parameter(Mandatory = $true)]
    [string[]] $DeviceId
)

$ErrorActionPreference = 'Stop'
$package = 'com.example.app_integral_complete'
$root = Split-Path -Parent $PSScriptRoot
$apk = Join-Path $root 'build\app\outputs\flutter-apk\app-debug.apk'

foreach ($device in $DeviceId) {
    $state = & adb -s $device get-state
    if ($LASTEXITCODE -ne 0 -or $state -ne 'device') {
        throw "El dispositivo $device no esta disponible para ADB."
    }
}

Push-Location $root
try {
    $generatedAssets = Join-Path $root 'build\app\intermediates\flutter\debug\flutter_assets'
    if (Test-Path -LiteralPath $generatedAssets -PathType Container) {
        Get-ChildItem -LiteralPath $generatedAssets -File -Recurse -Force |
            Where-Object { $_.IsReadOnly } |
            ForEach-Object { $_.IsReadOnly = $false }
    }

    & flutter build apk --debug --no-pub --dart-define=STAFF_PILOT_ENABLED=true
    if ($LASTEXITCODE -ne 0) {
        throw 'Fallo la compilacion del APK con el piloto de personal.'
    }
    if (-not (Test-Path -LiteralPath $apk -PathType Leaf)) {
        throw "No se encontro el APK esperado: $apk"
    }

    $expectedHash = (Get-FileHash -LiteralPath $apk -Algorithm SHA256).Hash
    foreach ($device in $DeviceId) {
        & adb -s $device install -r $apk
        if ($LASTEXITCODE -ne 0) {
            throw "Fallo la instalacion en $device. No se desinstalo la app."
        }

        $packagePath = & adb -s $device shell pm path $package
        if ($LASTEXITCODE -ne 0 -or $packagePath -notmatch '^package:(.+base\.apk)\s*$') {
            throw "No se pudo identificar el APK instalado en $device."
        }
        $installedApk = $Matches[1].Trim()
        $hashOutput = & adb -s $device shell sha256sum $installedApk
        if ($LASTEXITCODE -ne 0 -or $hashOutput -notmatch '^([a-fA-F0-9]{64})\s') {
            throw "No se pudo calcular el hash del APK instalado en $device."
        }
        if ($Matches[1] -ne $expectedHash) {
            throw "El APK instalado en $device no coincide con el compilado."
        }
        Write-Host "Piloto instalado y verificado en $device (SHA-256 $expectedHash)."
    }
}
finally {
    Pop-Location
}
