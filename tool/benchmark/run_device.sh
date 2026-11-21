#!/usr/bin/env bash
# On-device benchmark: copies test/benchmark/device/device_bench.dart into
# integration_test/ for the run (flutter only targets devices there), runs it
# on the first adb device, saves BENCH_RESULT lines + netstats, then removes
# the temporary integration_test/ copy again.
set -u
cd "$(dirname "$0")/../.."
EV=docs/benchmark/evidence/20_device; mkdir -p "$EV"
DEV=${1:-$(adb devices | awk 'NR>1 && $2=="device"{print $1; exit}')}
python -P tool/benchmark/make_device_data.py
{ adb -s "$DEV" shell getprop ro.product.model; adb -s "$DEV" shell getprop ro.build.version.release;
  adb -s "$DEV" shell getprop ro.product.cpu.abi; adb -s "$DEV" shell dumpsys package com.google.android.gms | grep -m1 versionName; } > "$EV/device_info.txt" 2>&1
CREATED=0; [ -d integration_test ] || { mkdir integration_test; CREATED=1; }
cp test/benchmark/device/device_bench.dart integration_test/device_bench_test.dart
sed -i "s#import 'corpus_data.g.dart';#import '../test/benchmark/device/corpus_data.g.dart';#" integration_test/device_bench_test.dart
adb -s "$DEV" shell dumpsys netstats detail > "$EV/netstats_before.txt" 2>&1
flutter test integration_test/device_bench_test.dart -d "$DEV" -r expanded > "$EV/device_run.log" 2>&1; echo "exit $?" >> "$EV/device_run.log"
adb -s "$DEV" shell dumpsys netstats detail > "$EV/netstats_after.txt" 2>&1
adb -s "$DEV" shell dumpsys package com.suvraneel.snapspec | grep -m1 userId= > "$EV/app_uid.txt" 2>&1
grep -o 'BENCH_RESULT .*' "$EV/device_run.log" | sed 's/^BENCH_RESULT //' > "$EV/device_results.jsonl"
rm -f integration_test/device_bench_test.dart; [ $CREATED = 1 ] && rmdir integration_test
wc -l "$EV/device_results.jsonl"; tail -3 "$EV/device_run.log"
