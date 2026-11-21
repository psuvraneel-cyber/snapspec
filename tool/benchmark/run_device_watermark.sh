#!/usr/bin/env bash
# On-device check of the vector watermark (PdfTools.watermarkPages).
# Copies test/benchmark/device/watermark_device.dart into integration_test/
# for the run (flutter only targets devices there) and removes it afterwards.
set -u
cd "$(dirname "$0")/../.."
EV=docs/benchmark/evidence/63_watermark_device; mkdir -p "$EV"
DEV=${1:-$(adb devices | awk 'NR>1 && $2=="device"{print $1; exit}')}
{ adb -s "$DEV" shell getprop ro.product.model; adb -s "$DEV" shell getprop ro.build.version.release;
  adb -s "$DEV" shell getprop ro.product.cpu.abi; } > "$EV/device_info.txt" 2>&1
CREATED=0; [ -d integration_test ] || { mkdir integration_test; CREATED=1; }
cp test/benchmark/device/watermark_device.dart integration_test/watermark_device_test.dart
flutter test integration_test/watermark_device_test.dart -d "$DEV" -r expanded > "$EV/device_run.log" 2>&1; echo "exit $?" >> "$EV/device_run.log"
grep -o 'BENCH_RESULT .*' "$EV/device_run.log" | sed 's/^BENCH_RESULT //' > "$EV/device_results.jsonl"
rm -f integration_test/watermark_device_test.dart; [ $CREATED = 1 ] && rmdir integration_test
tail -3 "$EV/device_run.log"
