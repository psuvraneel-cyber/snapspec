#!/usr/bin/env bash
# Runs each benchmark test in its own flutter process (a host PDFium stall
# then only affects one test). Logs go to docs/benchmark/evidence/02_runs/.
cd "$(dirname "$0")/../.."
L=docs/benchmark/evidence/02_runs; mkdir -p $L
export SNAPSPEC_BENCH=1
run() { # file name-prefix
  local log="$L/dart_${2}.log"
  timeout 2400 flutter test "test/benchmark/$1" --tags benchmark --plain-name "$2" -r expanded > "$log" 2>&1
  echo "exit $?" >> "$log"; echo "$2: $(tail -2 "$log" | head -1 | cut -c1-120)"
}
for t in "01 compress" "02 merge" "03 PDF to images" "04 images to PDF" "05 fill" "09 unlock" "06 searchable" "15 robustness: PDF"; do run pdf_bench_test.dart "$t"; done
for t in "11 convert" "11b resize" "10 passport" "13 straighten" "12 remove" "14 signature" "15 robustness: photo"; do run photo_bench_test.dart "$t"; done
