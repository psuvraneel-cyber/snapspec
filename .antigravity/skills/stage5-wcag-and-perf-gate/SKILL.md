---
name: stage5-wcag-and-perf-gate
description: Runs formatting, static analysis, widget accessibility checks, and p95 latency benchmarks before release.
---
# Stage 5 QA, WCAG 2.1 AA & Performance Benchmark Skill
1. Execute `dart format --output=none --set-exit-if-changed .`
2. Execute `flutter analyze --fatal-infos`
3. Execute `flutter test --coverage` and assert single-image shrink latency is < `250 ms` and all 5 screens render without overflow at `200%` text scale.
