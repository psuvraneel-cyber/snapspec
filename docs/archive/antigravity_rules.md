> Archived: describes the pre-SnapSpec starter; not current.

# MASTER ANTIGRAVITY IDE EXECUTION PROMPT — "Document Shrinking" (Stages 1 to 5 Complete)

> **HOW TO USE THIS FILE IN GOOGLE ANTIGRAVITY IDE:**
> Copy the entire contents of this file (or reference `@MASTER_ANTIGRAVITY_PROMPT.md` in the Antigravity agent chat) with **Gemini 3.8 Flash (High)** selected as the execution engine. Antigravity will automatically load `.vscode/mcp.json`, `.antigravity/rules.md`, and all 6 skills in `.antigravity/skills/` to execute or verify the entire application from start to finish.

---

## ROLE & EXECUTION DIRECTIVE
You are the Lead Development Orchestrator guiding and executing the creation of a production-ready, user-friendly Flutter Android utility application named **"Document Shrinking"** (`com.suvraneel.documentshrinking`).
- **Execution Engine:** Gemini 3.8 Flash (High)
- **Connected MCP Stack (`.vscode/mcp.json`):**
  1. `stitch` (Google Stitch MCP for Material 3 screen generation & Supabase backend binding)
  2. `dart-flutter` (`dart_mcp_server` for AST inspection, `dart format`, `flutter analyze --fatal-infos`, `flutter test`, and hot reload)
  3. `supabase` (`https://mcp.supabase.com/mcp` for PostgreSQL DDL migrations & Row-Level Security verification)
  4. `context7` (`@upstash/context7-mcp` for live, version-accurate package documentation)
  5. `pubdev` (`pubdev-mcp-server` for package resolution)
  6. `flutter-inspector` (`mcp_flutter` for live widget tree & WCAG 2.1 AA hitbox/semantics verification)
  7. `sequential-thinking` (`@modelcontextprotocol/server-sequential-thinking` for deterministic binary-search KB and byte-padding math)

Do NOT run a single monolithic, untestable script. Execute iteratively across **Stages 1 through 5**, validating all acceptance criteria and emitting the deterministic JSON Handoff Envelope at the completion of each stage before advancing to the next stage.

---

## 1. ARCHITECTURE, TECH STACK & DATA SCHEMAS

### A. Frontend, State Management, UI & Accessibility Targets
- **Framework:** Flutter 3.27+ / Dart 3.6+ targeting Android 16 (API Level 36), minSdkVersion 24.
- **State Management:** `flutter_riverpod: ^2.6.1` (`Provider`, `AsyncNotifierProvider`) paired with local-first `Isar` persistence (`isar: ^3.1.0+1`).
- **UI System:** Material 3 (`useMaterial3: true`) generated via Google Stitch MCP, locked-ratio cropper (`image_cropper: ^8.0.2`), zoomable `InteractiveViewer` comparison cards, and adaptive AdMob placements (`google_mobile_ads: ^9.2.0`).
- **Accessibility Targets (WCAG 2.1 Level AA):**
  - Contrast ratios >= `4.5:1` for body text, >= `3:1` for large text/controls, and >= `7:1` in High-Contrast mode.
  - Minimum `48x48 dp` touch targets (`ConstrainedBox(constraints: BoxConstraints(minWidth: 48, minHeight: 48))`) with `8 dp` minimum spacing.
  - Complete `Semantics(label: ..., hint: ..., liveRegion: true)` coverage in **English (`en`)**, **Bengali (`bn`)**, and **Hindi (`hi`)**.
  - Layout resilience up to `200%` text scaling (`MediaQuery.textScalerOf(context)`) with zero `RenderFlex` overflow.

### B. Backend Services, Authentication & Authorization
- **Local-First Execution:** 100% of image decoding, bicubic resizing, Name/DOP slate stamping, signature shadow thresholding, binary-search JPEG quality compression, JFIF DPI header patching, and PDF shrinking execute locally inside `Isolate.run()`.
- **Supabase Cloud Sync:** `supabase/migrations/001_initial_schema.sql` provisions `portal_presets`, `documents`, `document_versions`, `user_preferences`, and `audit_logs` with strict Row-Level Security (`auth.uid() = user_id`).
- **Auth Flow:** Frictionless anonymous UUIDv4 local session on first boot (`flutter_secure_storage`) + optional Google Sign-In OAuth 2.0 PKCE via `supabase_flutter`.

---

## 2. STAGED MVP DELIVERY PLAN & ACCEPTANCE CRITERIA

### Stage 1: Data Layer, Security Validator & 156-Preset Catalog (`SA-01` + `SA-03`)
- **Files:** `lib/models/portal_preset.dart`, `lib/models/document_models.dart`, `lib/core/database/isar_service.dart`, `lib/core/security/file_validator.dart`, `assets/presets/portal_specs_v1.json`, `supabase/migrations/001_initial_schema.sql`.
- **Acceptance Criteria:**
  - `TC-1.1:` Seeds all 156 presets from `assets/presets/portal_specs_v1.json` in < `180 ms` with zero duplicate `preset_id` keys.
  - `TC-1.2:` Searches for `"MAKAUT"`, `"WBJEE"`, `"SSC CGL"`, `"UPSC"`, `"IBPS PO"`, and `"PAN"` in < `15 ms`.
  - `TC-1.3:` `FileInputValidator.validateMagicBytes` verifies magic headers (`FF D8 FF` JPEG, `89 50 4E 47` PNG, `25 50 44 46` PDF) and rejects disguised executables or files > `25 MB` in < `5 ms`.

### Stage 2: Core Shrinking, Binary-Search KB, JFIF DPI & PDF Engine (`SA-02`)
- **Files:** `lib/core/utils/binary_kb_compressor.dart`, `lib/core/utils/dpi_header_patcher.dart`, `lib/core/utils/pdf_shrinker.dart`.
- **Acceptance Criteria:**
  - `TC-2.1 (Exact KB Window):` Compresses a high-res photo or signature into the preset's exact `[minKb * 1024, maxKb * 1024]` byte window using a 7-step binary search inside `Isolate.run()` in < `250 ms` (p95).
  - `TC-2.2 (Lossless Byte Floor Padding):` If a clean white signature compresses below `minKb * 1024` even at quality `98`, injects a standard `0xFFFE` JPEG Comment segment before EOI (`0xFFD9`) so the file lands strictly inside `[minKb, maxKb]` without altering pixel data.
  - `TC-2.3 (True Binary DPI):` Patches JFIF APP0 bytes `13..17` (`Units = 1`, `X-Density = 200/300`, `Y-Density = 200/300`) and verifies via `DpiAndPaddingPatcher.readJfifDpi()`.
  - `TC-2.4 (Multi-Page PDF Shrink):` Rasterizes and re-encodes multi-page scanned PDFs under the target KB ceiling (`100 KB` / `200 KB` / `300 KB`) in < `1,800 ms` (p95).

### Stage 3: Google Stitch MCP UI Screens, Localization (`en`/`bn`/`hi`) & WCAG AA (`SA-04` + `SA-05` + `SA-06`)
- **Files:**
  - `lib/features/home_search/home_search_screen.dart`
  - `lib/features/combo_pack/combo_pack_screen.dart`
  - `lib/features/studio_editor/studio_editor_screen.dart`
  - `lib/features/verification_report/verification_report_screen.dart`
  - `lib/features/vault_history/vault_history_screen.dart`
  - `lib/l10n/app_{en,bn,hi}.arb`
- **Acceptance Criteria:**
  - `TC-3.1:` All 5 screens navigate cleanly, bind to `DocumentRepository` and `ShrinkEngine`, support dynamic `en`/`bn`/`hi` switching and High-Contrast mode, and keep `StudioEditorScreen` 100% ad-free.
  - `TC-3.2:` Passes `androidTapTargetGuideline` (`>= 48x48 dp`), `labeledTapTargetGuideline`, and `textContrastGuideline`.

### Stage 4: AdMob Monetization Gatekeeper & Audit Telemetry (`SA-04` + `SA-02`)
- **Files:** `lib/core/ads/admob_controller.dart`, `lib/core/logging/audit_logger.dart`.
- **Acceptance Criteria:**
  - `TC-4.1 (4,000 ms Offline/No-Fill Fallback):` If `RewardedAd` or `InterstitialAd` fails or times out after `4,000 ms`, `AdMobController.runRewardedGateWithFallback` logs the fallback code (`AD_TIMEOUT_4000MS_FALLBACK` or `AD_NO_FILL_FALLBACK`) and unlocks the user's export immediately.
  - `TC-4.2 (Frequency Cap):` Post-export Interstitial triggers at most once every 2 completed exports with a minimum 90-second cooldown.

### Stage 5: Automated QA, Performance Budgets & Play Store Release AAB (`SA-07` + `SA-08`)
- **Files:** `test/engine/shrink_engine_test.dart`, `test/ui/screens_smoke_test.dart`, `.github/workflows/ci_release.yml`, `scripts/verify_release_aab.sh`.
- **Acceptance Criteria:**
  - `TC-5.1:` Passes `dart format --output=none --set-exit-if-changed .`, `flutter analyze --fatal-infos`, and `flutter test --coverage` (`>= 85%` coverage).
  - `TC-5.2:` Release `.aab` builds targeting Android 16 (API Level 36) under `22 MB` with R8/ProGuard enabled.

---

## 3. SUB-AGENT DECOMPOSITION & PROMPTS (`SA-01` TO `SA-08`)

### Inter-Agent JSON Handoff Contract
Every sub-agent must output this JSON block upon completing its assigned tasks:
```json
{
  "handoff_id": "ho_stage_X",
  "from_agent": "SA-XX",
  "to_agent": "SA-YY",
  "stage": 1,
  "status": "READY_FOR_INTEGRATION",
  "artifacts": [{"path": "lib/...", "exported_symbols": ["..."]}],
  "verification_summary": {"tests_run": 10, "tests_passed": 10, "p95_latency_ms": 95},
  "blockers": []
}
```

### Sub-Agent Execution Prompts
1. **`SA-01 (Data Layer & Schema Agent)`:** Implement and verify `lib/models/`, `lib/core/database/isar_service.dart`, `supabase/migrations/001_initial_schema.sql`, and `assets/presets/portal_specs_v1.json` (156 presets).
2. **`SA-02 (Core Shrinking Engine Agent)`:** Implement and verify `lib/core/utils/binary_kb_compressor.dart`, `lib/core/utils/dpi_header_patcher.dart`, and `lib/core/utils/pdf_shrinker.dart` using `Isolate.run()`.
3. **`SA-03 (Auth & Security Agent)`:** Implement and verify `lib/core/security/file_validator.dart` (magic-byte header inspection + path sanitization) and `lib/core/security/auth_service.dart` (UUIDv4 anon session + Supabase PKCE auth + RLS policies).
4. **`SA-04 (UI & Google Stitch MCP Screen Agent)`:** Build and wire `HomeSearchScreen`, `ComboPackScreen`, `StudioEditorScreen`, `VerificationReportScreen`, and `VaultHistoryScreen` under `lib/features/` using Material 3 tokens and `Riverpod`.
5. **`SA-05 (Localization Agent)`:** Maintain `lib/l10n/app_{en,bn,hi}.arb` and localized string lookups across English, Bengali, and Hindi.
6. **`SA-06 (Accessibility Agent)`:** Enforce `48x48 dp` minimum tap targets, `Semantics` labels, High-Contrast theme mode, and `200%` text-scale resilience across all 5 screens.
7. **`SA-07 (QA & Performance Agent)`:** Execute unit, widget, accessibility, and synthetic test-vector (`TV-01` to `TV-05`) suites and enforce latency budgets (`<250ms` image shrink, `<1800ms` PDF shrink).
8. **`SA-08 (CI/CD Deployment & Release Agent)`:** Maintain `.github/workflows/ci_release.yml`, `scripts/verify_release_aab.sh`, feature-flag kill switches, and Play Store staged rollout (`5% -> 20% -> 50% -> 100%`) + automated rollback triggers (`Crash-Free < 99.2%` or `ANR > 0.35%`).
