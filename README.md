# Document Shrinking — Starter Flutter Repository (Stages 1 & 2 Pre-Loaded)

This repository is pre-configured for **Google Antigravity IDE** and **VS Code** using **Gemini 3.8 Flash (High)** and **Google Stitch MCP**.

## What Is Included Out-of-the-Box
- **`.vscode/mcp.json`**: Pre-configured MCP bindings for `dart-flutter` (`dart_mcp_server`), `supabase` (`https://mcp.supabase.com/mcp`), `context7`, `pubdev`, `flutter-inspector`, and `sequential-thinking`.
- **`.antigravity/rules.md` & `GEMINI.md`**: Stage-gated guardrails and copy-pasteable prompts for **Stage 3 (`SA-04`, `SA-05`, `SA-06`)**, **Stage 4 (`AdMob` & `Supabase` sync)**, and **Stage 5 (`QA` & `Play Store AAB`)**.
- **`.antigravity/skills/verify-portal-spec/SKILL.md`**: Custom workspace verification skill for checking JFIF binary DPI headers (`200`/`300` DPI) and `[minKb, maxKb]` byte windows.
- **`assets/presets/portal_specs_v1.json`**: **156 pre-loaded portal specifications** across Indian Competitive Exams (`SSC`, `UPSC`, `GATE`, `JEE`, `NEET`, `CAT`, `CLAT`, `RRB`), Banking (`IBPS`, `SBI`, `RBI`, `NABARD`, `LIC`), State & University Portals (`MAKAUT`, `WBJEE`, `WBPSC`, `SVMCM`, `DU`, `IGNOU`), and Government IDs (`PAN Protean NSDL`, `PAN UTIITSL`, `Passport Seva`, `Voter Form 6`, `Parivahan DL`, `US/Schengen Visa`).
- **Stage 1 & Stage 2 Production Dart Code**:
  - `lib/models/` & `lib/core/database/isar_service.dart`
  - `lib/core/security/file_validator.dart` (Magic-byte JPEG/PNG/PDF header validation & filename sanitization)
  - `lib/core/utils/binary_kb_compressor.dart` (7-step `Isolate.run()` binary search, Name/DOP slate stamper, signature shadow threshold filter)
  - `lib/core/utils/dpi_header_patcher.dart` (Binary JFIF APP0 `200`/`300` DPI injector + `0xFFFE` lossless JPEG comment byte padding)
  - `lib/core/ads/admob_controller.dart` (`google_mobile_ads: ^9.2.0` test/prod ID router with 4,000 ms offline fallback)
  - `lib/l10n/app_{en,bn,hi}.arb` (English, Bengali, and Hindi localization catalogs)
  - `test/engine/shrink_engine_test.dart` (Unit test suite for Stage 1, Stage 2, and Stage 4 fallbacks)

## Quickstart in Google Antigravity IDE / VS Code
1. Extract `document_shrinking_starter.zip` and open the folder in **Google Antigravity IDE**.
2. Run `flutter pub get` and `flutter test` in the integrated terminal to verify all Stage 1–2 tests pass.
3. Open `.antigravity/rules.md` and run the **Stage 3 Prompt** with **Google Stitch MCP** to generate the 5 full Material 3 screens (`HomeSearchScreen`, `ComboPackScreen`, `StudioEditorScreen`, `VerificationReportScreen`, `VaultHistoryScreen`).
