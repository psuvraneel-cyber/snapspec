---
name: release-aab-rollout
description: Validates Android API 36 AAB release packaging, keystore signing, and Play Console staged rollout health checks.
---
# Release AAB Packaging & Rollback Skill
1. Run `bash scripts/verify_release_aab.sh` to validate `pubspec.yaml` version, environment flags, and `.github/workflows/ci_release.yml`.
2. Monitor staged rollout (`5% -> 20% -> 50% -> 100%`) and trigger instant rollback if Crash-Free Sessions < `99.2%` or ANR > `0.35%`.
