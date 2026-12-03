# Builds the Play Store bundle with REAL AdMob ads.
#   powershell -ExecutionPolicy Bypass -File scripts\build_release.ps1
# Needs: android\key.properties (upload key) and config\admob.prod.json.
$ErrorActionPreference = "Stop"
Set-Location (Join-Path $PSScriptRoot "..")

if (-not (Test-Path "android\key.properties") -and -not $env:ANDROID_KEYSTORE_PATH) {
    Write-Error "Missing android\key.properties (see android\key.properties.example)."
}
if (-not (Test-Path "config\revenuecat.json")) {
    Write-Error "Missing config\revenuecat.json with the RevenueCat public Android key."
}
if (-not (Test-Path "config\admob.prod.json")) {
    Write-Error "Missing config\admob.prod.json with your real AdMob IDs."
}

Write-Host "[1/3] Analyzing..."
flutter analyze --fatal-infos
if ($LASTEXITCODE -ne 0) { exit 1 }

Write-Host "[2/3] Testing..."
flutter test
if ($LASTEXITCODE -ne 0) { exit 1 }

Write-Host "[3/3] Building release bundle with real ads and RevenueCat..."
flutter build appbundle --release --dart-define-from-file=config/admob.prod.json --dart-define-from-file=config/revenuecat.json
if ($LASTEXITCODE -ne 0) { exit 1 }

Write-Host "Done: build\app\outputs\bundle\release\app-release.aab (real AdMob ads)."
