# Audit Fix Plan – SnapSpec

Execution plan for addressing findings from `docs/audit/AUDIT_REPORT.md` following `FIX_AUDIT_ANTIGRAVITY_PROMPT.md`.

## Sequence & Task Breakdown

### Task 1: Remove Unused Dependencies & Dead Code
- Findings: AUD-A1, AUD-A2, AUD-B1
- Files: `pubspec.yaml`, `android/app/src/main/AndroidManifest.xml`, `android/app/proguard-rules.pro`, `lib/core/security/auth_service.dart`, `lib/core/logging/audit_logger.dart`, `lib/models/document_models.dart`, `lib/core/database/document_repository.dart`, `supabase/`, `test/engine/shrink_engine_test.dart`
- Tests: Remove dead tests; verify with `flutter pub deps --style=compact`, `flutter pub outdated`, merged manifest check.
- Risk: Low.

### Task 2: Targeted R8 Rules Without Blanket `-dontwarn **`
- Findings: AUD-A4
- Files: `android/app/proguard-rules.pro`
- Tests: Release APK build (`flutter build apk --release --target-platform android-x64`), inspect `missing_rules.txt`, verify `mapping.txt`, smoke test.
- Risk: Medium (R8 minification rules).

### Task 3: Permission Hygiene
- Findings: AUD-J1 (corrected severity: Low/Medium hygiene)
- Files: `android/app/src/main/AndroidManifest.xml`, `HANDOFF.md`
- Tests: Merged manifest check for absence of `FOREGROUND_SERVICE`; retain documented `WAKE_LOCK`; ad flow smoke test.
- Risk: Low.

### Task 4: CI Workflow Modernization
- Findings: AUD-A3
- Files: `.github/workflows/ci_release.yml`
- Tests: YAML syntax validation (Python PyYAML); check Flutter 3.41.x and Temurin 17.
- Risk: Low.

### Task 5: Split Oversized Files & Shared Helpers
- Findings: AUD-B2, AUD-B3
- Files: `lib/core/utils/formatters.dart`, `lib/features/home/home_screen.dart`, `lib/features/home/widgets/*`, `lib/features/studio_editor/studio_editor_screen.dart`, `lib/features/studio_editor/widgets/*`, `lib/features/vault/vault_history_screen.dart`
- Tests: `test/unit/formatters_test.dart`, existing tests unchanged, line count check (all ≤ 700 lines).
- Risk: Low (pure refactor, zero behavioral change).

### Task 6: No Silent Failures (Vault & PDF Shrinker)
- Findings: AUD-B4
- Files: `lib/core/database/document_repository.dart`, `lib/features/home/home_screen.dart`, `lib/features/home/home_search_screen.dart`, `lib/features/studio_editor/services/pdf_shrinker.dart`, `lib/features/studio_editor/models/shrink_result.dart`, `lib/features/verification/verification_report_screen.dart`
- Tests: `vaultLoadError` notification test; PDF corrupt page skipped warning row test.
- Risk: Low.

### Task 7: Ad Service Disposal Lifecycle
- Findings: AUD-B5
- Files: `lib/core/services/ad_service.dart`, `lib/core/providers.dart`
- Tests: Unit test for `NoAdService().dispose()`, provider disposal verification.
- Risk: Low.

### Task 8: Design Token Completion & Color Contrast
- Findings: AUD-E1, AUD-F1
- Files: `lib/core/theme/app_palette.dart`, `lib/core/theme/tokens.dart`, `lib/features/home/home_screen.dart`, `lib/core/widgets/skeleton.dart`, `test/ui/phase2_test.dart`
- Tests: Contrast script and extended WCAG unit test asserting ≥ 4.5:1 for warning/tint inks across all palettes.
- Risk: Low.

### Task 9: Accessibility Test Coverage
- Findings: AUD-F2
- Files: `test/ui/accessibility_test.dart`, affected screen widgets if fixes needed
- Tests: Guideline tests (tap target, labeled target, contrast) & 200% text scale on Portal, Studio, Verification, Vault, HomeSearch, dark mode on Home & Result.
- Risk: Medium.

### Task 10: Deterministic Fast Unit/Widget Tests
- Findings: AUD-L1
- Files: `lib/core/storage/settings_store.dart`, `lib/app.dart`, `test/helpers/pump.dart`, `test/ui/phase2_test.dart`
- Tests: `MemorySettingsStore` eliminates `runAsync` loops in setting tests; shared `pumpUntilFound`.
- Risk: Low.

### Task 11: Temporary File & Cache Cleanup
- Findings: AUD-J2
- Files: `android/app/src/main/kotlin/com/suvraneel/snapspec/MainActivity.kt`, `lib/core/share_intake.dart`, `lib/core/utils/temp_files.dart`, `lib/main.dart`, `lib/features/verification/verification_report_screen.dart`, `lib/features/vault/vault_history_screen.dart`
- Tests: Unit test `purgeShareDir`, test `ShareIntake` cleanup on success/failure.
- Risk: Low.

### Task 12: Memory Guard for Large Multi-Page Jobs
- Findings: AUD-G1
- Files: `lib/features/studio_editor/studio_editor_screen.dart`, `lib/features/studio_editor/services/pdf_rasterizer.dart`
- Tests: Test rejection of combined upload > 60 MB; DPI cap at 150.
- Risk: Low.

### Task 13: Measured Timings on Emulator
- Findings: AUD-G2
- Files: None (emulator execution)
- Tests: 3x cold start `am start -W` on release APK; report median; capture screenshots to `fix_evidence/screens/`.
- Risk: Low.

### Task 14: Privacy Policy Truth Alignment
- Findings: AUD-J3
- Files: `website/snapspec/privacy.html`
- Tests: `git -C website diff`, commit & push, fetch HTTP 200 and verify display settings clause.
- Risk: Low.

### Task 15: Preset Specification Verification
- Findings: AUD-D1
- Files: `assets/presets/portal_specs_v1.json`, `docs/presets_verification.md`, `test/unit/presets_verification_test.dart`
- Tests: Official source allow-list & verification date test.
- Risk: Medium.

### Task 16: Play Store Listing Copy & Synthetic Screenshots
- Findings: AUD-K1
- Files: `store_assets/play_listing.md`, `store_assets/screenshots/*.png`
- Tests: Character limit validation script; screenshot dimensions script (1080x2400).
- Risk: Low.

### Task 17: Project Documentation Alignment
- Findings: AUD-M1, AUD-E2
- Files: `README.md`, `DESIGN.md`, `HANDOFF.md`, `docs/archive/*`
- Tests: Static link & consistency review.
- Risk: Low.

### Task 18: Final Verification & Re-score
- Findings: Full audit re-evaluation
- Files: `docs/audit/FIX_REPORT.md`
- Tests: Full analyzer, formatter, test suite with coverage, debug APK, release APK, re-scoring.
- Risk: Low.
