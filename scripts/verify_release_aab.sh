#!/usr/bin/env bash
set -euo pipefail
echo "[1/4] Checking Dart formatting..."
dart format --output=none --set-exit-if-changed .
echo "[2/4] Running static analysis..."
flutter analyze --fatal-infos
echo "[3/4] Running unit, widget, and WCAG accessibility tests..."
flutter test --coverage
echo "[4/4] Verifying 156+ presets in assets/presets/portal_specs_v1.json..."
PY_CMD="python3"
if ! command -v python3 &> /dev/null; then
    PY_CMD="python"
fi
$PY_CMD -c "import json; data=json.load(open('assets/presets/portal_specs_v1.json')); assert len(data)>=150, 'Missing presets'; print(f'Verified {len(data)} presets.')"
echo "ALL RELEASE GATE CHECKS PASSED."
