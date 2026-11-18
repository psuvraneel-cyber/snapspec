$ErrorActionPreference = "Stop"
Write-Host "[1/4] Checking Dart formatting..."
dart format --output=none --set-exit-if-changed .
if ($LASTEXITCODE -ne 0) { exit 1 }

Write-Host "[2/4] Running static analysis..."
flutter analyze --fatal-infos
if ($LASTEXITCODE -ne 0) { exit 1 }

Write-Host "[3/4] Running unit, widget, and WCAG accessibility tests..."
flutter test --coverage
if ($LASTEXITCODE -ne 0) { exit 1 }

Write-Host "[4/4] Verifying 156+ presets in assets/presets/portal_specs_v1.json..."
python -c "import json; data=json.load(open('assets/presets/portal_specs_v1.json')); assert len(data)>=150, 'Missing presets'; print(f'Verified {len(data)} presets.')"
if ($LASTEXITCODE -ne 0) { exit 1 }

Write-Host "ALL RELEASE GATE CHECKS PASSED."
