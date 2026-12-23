# SnapSpec Pre-Production Audit & Go/No-Go Review (`1.0.2+5`)

- **App:** SnapSpec: Photo & PDF Tools (`com.suvraneel.snapspec`, Flutter package `document_shrinking`)
- **Audited Ref:** `HEAD` = `3b9ddd3d3d5348e074cee4ae9474f3ded9abe818` (`3b9ddd3`, `1.0.2+5`)
- **Closed-Testing Baseline:** `bb734ff` (`1.0.1+4`)
- **Audit Date:** 21 Dec 2026
- **Mode:** Strictly read-only audit (no changes to `lib/`, `test/`, `android/`, `ios/`, `assets/`, `config/`, `scripts/`, `tool/`, `store_assets/`, or `pubspec.yaml`; no release bundle build executed; `android/key.properties` and `*.jks` were never opened or inspected).

---

## 1. Executive Summary & Go/No-Go Verdict

| Metric | Value | Source |
|---|---|---|
| **Verdict** | **`HOLD — RE-TEST IN CLOSED TRACK FIRST`** (`HOLD — SOAK TEST 1.0.2+5 IN CLOSED TRACK FIRST`) | Section 9 rubric (`61 < 75` + unsoak-tested delta + unverified physical-device flows) |
| **Production Readiness Score** | **61 / 100** | Fixed rubric breakdown (Section 5.9) |
| **Verification Coverage** | **75.8%** (25 / 33 sub-checks verified this session; 8 `Not verified`) | Section 5.9 |
| **Findings Count** | **3 P0 · 8 P1 · 8 P2** | Sections 2–4 |
| **16 KB Page Size (64-bit `.so` in `1.0.2+5` AAB)** | **PASS — 12 / 12 compliant** (`arm64-v8a` & `x86_64`) | `13_elf_16kb_check.txt` |
| **Play Billing Library Version** | **PASS — `9.1.0`** (exceeds Aug 31, 2026 min `8.0.0`) | `11b_key_android_deps.txt` |
| **Zero-Upload Engine Check** | **PASS — 0 network imports/calls** in PDF/photo/utils/security | `20_ads_network_l10n_grep.txt` |

### Explicit Promotion Recommendation: `1.0.1+4` vs. `1.0.2+5`
- `[FACT]` Closed testing shipped on `bb734ff` (`1.0.1+4`), while `HEAD` (`3b9ddd3`, `1.0.2+5`) contains **62 changed files, +7,401 insertions, −2,290 deletions** (`03_post_closed_test_diff.txt`), including native Play In-App Updates (`PlayUpdateController.kt`), a PDFium serialization change (`runSerialized` + `PdfDocument.openData`), custom presets, adaptive layout components, and major rewrites of 9 core screens.
- `[FACT]` Every device test recorded in the repo ran on an Android 14 `x86_64` emulator (`sdk_gphone64_x86_64`, Play Services `23.18.18`), leaving ML Kit Document Scanner, Subject Segmentation, Face Detection guides, Fill & Sign touch drawing, live Play Billing/RevenueCat purchases, and Play In-App Updates unverified on physical hardware (`27_delta_and_device_gaps.txt`).
- `[ASSESSMENT]` **Do NOT push `1.0.2+5` straight to Production, and do NOT click "Apply for production" until P0-2 and P0-3 are resolved.** Fix P1-1 through P1-6 (in particular the update cold-start race/lifecycle bugs, `bundleRelease` guards, Hindi toggle honesty, test timeouts, and Play Console Data Safety/listing updates), bump to `1.0.3+6` (or `1.0.2+6`), **soak it in Closed Testing with real testers and physical-device verification**, then apply for Production access. Promoting `1.0.1+4` is only viable after completing physical-device verification (P0-2) and Play Console Data Safety/listing updates (P0-3) — and even then, `1.0.2+5` must not bypass Closed Testing before shipping to Production.

---

## 2. P0 Production Blockers

### P0-1 — Massive Unsoak-Tested Post-Closed-Testing Delta (`bb734ff` → `3b9ddd3`)
- `[FACT]` `git diff --stat bb734ff..HEAD` reports `62 files changed, 7401 insertions(+), 2290 deletions(-)` (`03_post_closed_test_diff.txt`). Of those, `48 files changed, 5690 insertions(+), 2285 deletions(-)` are inside `lib/` (`27_delta_and_device_gaps.txt`), plus new native Android code (`PlayUpdateController.kt`, 207 lines; `MainActivity.kt`, +11 lines; `android/app/build.gradle.kts`, +4 lines).
- `[FACT]` Key high-risk changes never soaked with closed testers include: `PlayUpdateController.kt` + `lib/core/update/app_update_service.dart` (414 lines), `lib/core/pdf/pdf_tools.dart` (`runSerialized` + `PdfDocument.openData`), `lib/core/photo/platform_decode.dart`, `lib/core/database/document_repository.dart`, `lib/features/home_search/custom_preset_dialog.dart`, `lib/features/home/widgets/goal_picker_banner.dart`, `lib/features/portal/spec_card_share.dart`, and large rewrites of `studio_editor_screen.dart` (685 changed lines), `settings_screen.dart` (512), `vault_history_screen.dart` (437), `fill_sign_screen.dart` (436), `verification_report_screen.dart` (408), `portal_screen.dart` (380), `redact_pdf_screen.dart` (310), `pro_screen.dart` (275), and `home_shell.dart` (171).
- `[ASSESSMENT]` Impact: Shipping 7.4K+ lines of unsoaked native/PDF/UI changes straight past Closed Testing into Production risks crashes, regressions in Google Play's first production review, and negative launch ratings. **Fix:** Fix P1-1–P1-6, publish the new bundle to Closed Testing for a short soak (3–7 days) with active tester feedback before applying for Production.

### P0-2 — Zero Physical-Device Verification for Play Services, Billing & Touch Flows
- `[FACT]` All 5 `device_info.txt` files under `docs/benchmark/evidence/` record `sdk_gphone64_x86_64`, Android `14`, `x86_64`, Play Services `versionName=23.18.18 (190800-535401451)`. `docs/closed_testing_checklist.md:42,61,67,75,77`, `HANDOFF.md:64,69-70`, and `docs/benchmark/evidence/71_pro_and_ads/RESULTS.md:32-36` explicitly record these flows as untested on a real phone / Play Console.
- `[FACT]` Unverified on physical hardware:
  1. **Scan document** (`google_mlkit_document_scanner:0.5.0` / `play-services-mlkit-document-scanner:16.0.0`)
  2. **Remove background** (`google_mlkit_subject_segmentation:0.1.0` / `play-services-mlkit-subject-segmentation:16.0.0-beta1` dynamic module download)
  3. **Passport & visa photo face guides** (`google_mlkit_face_detection:0.14.0` / `face-detection:16.1.7`)
  4. **Fill & sign** hand-drawn touch signature & pinch/zoom (`lib/features/tools/fill_sign_screen.dart`)
  5. **Live Play Billing / RevenueCat** (`snapspec_pro`, `monthly`/`yearly`, 7-day trial, acknowledgement, restore after reinstall, cancel/lapse)
  6. **Play In-App Updates** (flexible & immediate flows via Internal App Sharing)
  7. **Android 15/16 runtime behavior** (16 KB page-size runtime, edge-to-edge 3-button & gesture nav bars, predictive back)
- `[ASSESSMENT]` Policy/crash impact: Google Play **Minimum Functionality / Broken Functionality** rejections and immediate 1-star reviews if ML Kit fails or Play Billing fails to load/acknowledge on real user phones. **Fix:** Complete the checklist in Section 6.1 on a real Android phone (with current Google Play services + licence tester account + Internal App Sharing).

### P0-3 — Stale & Incomplete Play Console Data Safety / Store Listing Drafts
- `[FACT]` `docs/play_console_answers.md:1,7` still reads `# Play Console answers for SnapSpec 1.0.0 (prepared 29 Nov 2026)` and `Version 1.0.0 (1)`. Line 13 cites `updated 29 Nov 2026` while live `privacy.html:23` reads `Effective date: 4 December 2026`.
- `[FACT]` `docs/play_console_answers.md:34` contains the unresolved note `— **confirm on the ML Kit privacy page**`, and line 36 contains `— **confirm against RevenueCat's Data safety guide** before submitting`. It also does not mention Google Play In-App Updates (`com.google.android.play:app-update:2.1.0`) anywhere in the document.
- `[FACT]` `store_assets/play_listing.md:1,58,60` still reads `# Google Play listing – SnapSpec 1.0.0`, `## What's new in 1.0.0 (max 500)`, and `"First release: private PDF and photo tools..."`.
- `[ASSESSMENT]` Policy impact: Google Play **User Data / Data Safety Policy** — inaccurate or unconfirmed SDK data-collection disclosures (ML Kit diagnostics, RevenueCat anonymous ID & purchase history, Play Core) trigger Play Console rejections or enforcement actions. **Fix:** Confirm both Data Safety vendor pages, update `docs/play_console_answers.md` to `1.0.2+5` (or the next soaked version), and update `store_assets/play_listing.md` release notes before submitting.

*(Note on 16 KB compliance: NOT a P0 blocker. All 12/12 64-bit `.so` libraries in `build/app/outputs/bundle/release/app-release.aab` pass `>= 16 KB` ELF `LOAD` alignment; see Section 4.)*

---

## 3. P1 High-Priority Issues

### P1-1 — Play In-App Updates Cold-Start Race & Lost Dismissal Persistence
- `[FACT]` `lib/main.dart:307-334` loads `dismissed_update_version` asynchronously inside `_restoreSettings()`, while `lib/features/home/home_shell.dart:48-52` invokes `AppUpdateCoordinator.checkAndPrompt(context, ref)` unconditionally in `initState`'s `addPostFrameCallback`:
  ```dart
  // lib/features/home/home_shell.dart:48-52
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) {
      AppUpdateCoordinator.checkAndPrompt(context, ref);
    }
  });
  ```
- `[FACT]` `lib/core/providers.dart:33` defaults `dismissedUpdateVersionProvider` to `null`. When `checkAndPrompt` reads it at `lib/core/update/app_update_service.dart:371` before `_restoreSettings()` finishes, a previously dismissed update version is treated as not dismissed and re-prompts. Furthermore, `lib/main.dart:375-379` gates saving behind `ref.read(settingsRestoredProvider)`, so tapping **Later** before `_restoreSettings()` completes does not persist the dismissal to disk.
- `[FACT]` `test/unit/app_update_test.dart` mounts a bare `HomeShell` without `DocumentShrinkingApp` or delayed `SettingsStoreBase`, so this race is untested.
- **Fix:** Wait until `settingsRestoredProvider` is `true` (e.g., via `ref.listenManual` in `HomeShell` or checking `settingsRestoredProvider` before calling `checkAndPrompt` when `!userInitiated`), and add a widget test with a delayed `SettingsStoreBase`.

### P1-2 — Play In-App Updates Resume Spam, Static `BuildContext` Listener & Native Listener Leak
- `[FACT]` `lib/features/home/home_shell.dart:55-60` calls `checkAndPrompt` on every `AppLifecycleState.resumed` with no cooldown/throttle or route check:
  ```dart
  // lib/features/home/home_shell.dart:55-60
  if (state == AppLifecycleState.resumed && mounted) {
    AppUpdateCoordinator.checkAndPrompt(context, ref);
  }
  ```
  Returning from system file pickers, camera, share sheets, external legal links, or AdMob interstitial/rewarded ads triggers repeated Play Core IPC calls (`manager.appUpdateInfo`) and can pop an update dialog over unrelated tasks.
- `[FACT]` `lib/core/update/app_update_service.dart:283-294` cancels any prior subscription and binds a static `_sub` to the caller's `BuildContext`. Note accurately: in the current tree, `SettingsScreen` is mounted inside `HomeShell`'s `IndexedStack` (`lib/features/home/home_shell.dart:293`), so switching tabs does *not* unmount `SettingsScreen`, **but** invoking `checkAndPrompt` from Settings overwrites `HomeShell`'s listener with `SettingsScreen`'s context — if `SettingsScreen` is ever pushed/disposed or unmounted during a download, the `context.mounted` check (`line 289`) silently drops the Restart snackbar.
- `[FACT]` `android/app/src/main/kotlin/com/suvraneel/snapspec/PlayUpdateController.kt:110-128` calls `registerListener()` before `startUpdateFlowForResult(...)`, but does **not** call `unregisterListener()` if `started == false` (`line 121-124`) or if `startUpdateFlowForResult` throws (`line 125-128`).
- **Fix:** Throttle automatic `checkAndPrompt` (e.g., max once per 6–24 hours on resume, skip when a picker/ad/editor route is active), keep the status listener bound to `HomeShell` or a global `GlobalKey<ScaffoldMessengerState>` on `MaterialApp`, and call `unregisterListener()` in the failure/`catch` branches of `PlayUpdateController.kt:121-128`.

### P1-3 — Missing `bundleRelease` Guards for `REVENUECAT_ANDROID_KEY` and `SNAPSPEC_DEMO_PLANS`
- `[FACT]` `android/app/build.gradle.kts:130-154` blocks `bundleRelease` only when `!hasReleaseKey`, `admobRealAppId == null`, or `"ENV=prod" !in defines`:
  ```kotlin
  // android/app/build.gradle.kts:146-152
  if (admobRealAppId == null || "ENV=prod" !in defines) {
      throw GradleException(...)
  }
  ```
- `[FACT]` It does **not** check: (1) `REVENUECAT_ANDROID_KEY` present and non-empty in `dart-defines`, or (2) `SNAPSPEC_DEMO_PLANS=true` absent.
- `[FACT]` Failure mode (`lib/main.dart:61-66`): Running `flutter build appbundle --release --dart-define-from-file=config/admob.prod.json` without `config/revenuecat.json` succeeds silently and falls back to `PlayBillingService()` (losing RevenueCat offerings, remote `highlight`, and dashboard analytics). Passing `--dart-define=SNAPSPEC_DEMO_PLANS=true` succeeds and ships `DemoBillingService()` (sample ₹ prices; tapping buy fails with `"this is a demo build"`).
- **Fix:** Extend `gradle.taskGraph.whenReady` in `android/app/build.gradle.kts` to reject `bundleRelease` if `defines.none { it.startsWith("REVENUECAT_ANDROID_KEY=") && it.substringAfter("=").isNotBlank() }` or if `"SNAPSPEC_DEMO_PLANS=true" in defines`.

### P1-4 — `flutter test --coverage` Exits `1` (`+443 ~2 -6`) on Windows
- `[FACT]` Running the exact CI command `flutter test --coverage` (`08_test.txt`, `.github/workflows/ci_release.yml:37`) produced **`443 passed, 2 skipped, 6 failed` (exit 1)**; line coverage is **`78.14%`** (`10,725 / 13,725` lines across 104 files; `08b_coverage_summary.txt`).
- `[FACT]` Failures:
  1. `test/engine/shrink_engine_test.dart:233` (`TC-2.4`): `Expected: a value less than <1800>`, `Actual: <1854>` (wall-clock timing flake under parallel coverage load).
  2. 5 tests in `test/tools/pdf_tidy_test.dart`: `TimeoutException after 0:00:30.000000` inside `dart:isolate _RawReceivePort._handleMessage`.
- `[FACT]` Re-running `flutter test test/tools/pdf_tidy_test.dart` standalone (no `--coverage`) passed **`17 / 17` in 2 seconds** (`08c_pdf_tidy_solo.txt`), indicating parallel/coverage isolate contention rather than a functional deadlock in `PdfTidy`/`PdfTools.runSerialized`.
- **Fix:** Replace or relax the brittle wall-clock assertion in `shrink_engine_test.dart:233` (move strict timing checks behind `SNAPSPEC_BENCH=1`), add `@Timeout(Duration(seconds: 60))` or `-j 1` only for heavy PDFium isolate tests if needed, and verify `flutter test --coverage` exits `0` on both Windows and GitHub Actions Linux CI.

### P1-5 — Incomplete Hindi Localization Behind Prominent First-Run & Settings Toggles
- `[FACT]` `lib/l10n/app_en.arb` and `lib/l10n/app_hi.arb` each contain **24 keys** (0 missing, 0 extra), of which **7 are unused** in `lib/` (`appTitle`, `searchHint`, `addNameDopSlate`, `shrinkAndVerify`, `compliancePassed`, `saveToVault`, `savedSuccess`) — only **17 keys** are referenced (`22_l10n_audit_clean.txt`).
- `[FACT]` Across **49 UI Dart files** (`lib/features/**/*.dart` + `lib/core/update/app_update_service.dart`), only **8** call `AppLocalizations.of(context)`; **41 files (83.7%) have zero localization**, with **~333 hardcoded English UI string literals** (conservative regex count; excludes many snackbars/dialogs/ternaries). Even the **Tools** bottom-nav label is hardcoded (`lib/features/home/home_shell.dart:280`: `const toolsLabel = 'Tools';`).
- `[FACT]` Despite this, **both** the first-run Home card (`lib/features/home/widgets/goal_picker_banner.dart:118-130`) and Settings (`lib/features/settings/settings_screen.dart:191-205`) expose a `हिन्दी` chip with no Beta/Partial label.
- `[ASSESSMENT]` High Play Store UX/rating risk: Hindi-speaking users tap `हिन्दी` during onboarding and encounter an ~85%+ English UI (including Tools, Studio, Pro paywall, Update dialog, Privacy Promise, and errors). **Fix (choose one before production):** (a) hide the `हिन्दी` toggle until core user-facing screens are translated (recommended for fast launch), (b) label it `हिन्दी (Partial / Beta)` and explain that tools/legal remain English, or (c) complete full Hindi ARB translation before launch.

### P1-6 — Privacy Policy, UMP Refresh, Cache Clear, & Official URL Inconsistencies
- `[FACT]` `lib/features/settings/settings_screen.dart:103-121`: `FutureBuilder<bool>(future: ads.privacyOptionsRequired(), ...)` creates a new future on every rebuild and never listens to `ads.ready`. If an EEA/UK user opens Settings before UMP consent finishes, **Privacy choices** stays hidden until an unrelated rebuild occurs.
- `[FACT]` `live_privacy.html:58` states `"Internet, network state | To load ads and check that you are online."` — omits Play In-App Updates, Google Play Billing, and RevenueCat. `live_privacy.html` does not mention Play In-App Updates anywhere.
- `[FACT]` `live_privacy.html:36` states shared-in files `"are copied to the app's cache only long enough to read them and are then deleted."` While `ShareIntake._read` (`lib/core/share_intake.dart:46,56`) deletes files promptly on normal completion, if the app is killed mid-read, `MainActivity.kt:118-125` only prunes `cacheDir/shared` directories older than 10 minutes on the *next* inbound share — and `SettingsScreen`'s **Clear temporary cache** (`settings_screen.dart:276`) calls `TempFiles.purgeShareDir()`, which deletes `cacheDir/share` (outbound), **not** `cacheDir/shared` (inbound).
- `[FACT]` Official Protean (NSDL) URL mismatch: `lib/core/legal.dart:38` uses `https://onlineservices.proteantech.in`, whereas `live_disclaimer.html:43` uses `https://tinpan.proteantech.in`.
- **Fix:** Cache the `privacyOptionsRequired()` future and refresh when `ads.ready` notifies; update `privacy.html` (and `SettingsScreen` cache clearer to also purge `cacheDir/shared`); verify and align the Protean URL across `legal.dart` and `disclaimer.html`.

### P1-7 — Missing Unsaved-Work `PopScope` Guards Under Android 16 Predictive Back
- `[FACT]` `android/app/src/main/AndroidManifest.xml:18` sets `android:enableOnBackInvokedCallback="true"` with `targetSdk = 36`.
- `[FACT]` `git grep PopScope lib/` (`22_l10n_and_insets_audit.txt`, `24_post_closed_test_screens_scan.txt`) shows **only `ProcessingScreen`** (`lib/features/pro/processing_screen.dart:214`) uses `PopScope`. `StudioEditorScreen`, `FillSignScreen` (hand-drawn signatures/stamps), and `RedactPdfScreen` (drawn redaction boxes) have zero back-navigation confirmation.
- **Fix:** Add `PopScope(canPop: !_hasUnsavedWork, ...)` with a discard confirmation dialog on `FillSignScreen`, `RedactPdfScreen`, and `StudioEditorScreen` (when files/edits are queued).

### P1-8 — `ACTION_VIEW` `file://` URI Scheme Confused-Deputy Hardening
- `[FACT]` `android/app/src/main/AndroidManifest.xml:65-71` accepts `scheme="file"` for `application/pdf` alongside `scheme="content"`. `MainActivity.kt:136` opens URIs with `contentResolver.openInputStream(uri)` without rejecting `file://` paths inside SnapSpec's own `applicationInfo.dataDir` (or checking canonical paths).
- `[ASSESSMENT]` On modern Android `file://` URIs are mostly blocked across apps by `FileUriExposedException`, but a malicious caller could still craft a `file://` intent targeting SnapSpec's internal directories. **Fix:** Remove `android:scheme="file"` if not strictly required (or reject `uri.scheme == "file"` when canonical path resolves under `applicationInfo.dataDir` / `filesDir` / `cacheDir`).

---

## 4. P2 Polish & Tech Debt

- **P2-1 — Deprecated Play Core API & `dispose()` Safety:** `PlayUpdateController.kt:115` calls deprecated `startUpdateFlowForResult(info, activity, options, requestCode)` under `app-update:2.1.0` + `compileSdk 36`; migrate to `ActivityResultLauncher` overload. Guard `pendingResult?.success(false)` in `dispose()` (`line 181`) against detached/closed messenger exceptions.
- **P2-2 — Dual Billing Plugins & Amazon Store Manifest Bloat:** `pubspec.yaml:21-22,38` keeps `in_app_purchase` + `in_app_purchase_android` alongside `purchases_flutter: ^12.1.0`. Both resolve to `com.android.billingclient:billing:9.1.0` (`11b_key_android_deps.txt`), so there is no version conflict, but `purchases-hybrid-common:21.3.0` transitively pulls `com.revenuecat.purchases:purchases-store-amazon:11.5.0` — merging `ProxyAmazonBillingActivity` and `SimulatedStoreErrorDialogActivity` into the Play Store AAB manifest (`15_aab_manifest_check.txt`). Verify whether `PlayBillingService` fallback is still desired; if not, drop `in_app_purchase*` in a later cleanup to trim code/APK surface.
- **P2-3 — Minor AdMob Interstitial Exception/Timeout Disposal:** `lib/core/ads/ad_service.dart:261-264` calls `await ad.show()` without `try/catch` disposal, and its 90 s timeout (`line 264`) returns `true` without calling `ad.dispose()` (unlike `showRewarded()` at lines 214-225).
- **P2-4 — Minor Pro Pricing / Disclosure Nuances:** `lib/features/pro/pro_pricing.dart:56,101` counts `P1M` as 30 days (exact for `P7D`, approximate for calendar months); `lib/core/billing/revenuecat_billing_service.dart:143-144` maps `productAlreadyPurchasedError` directly to `PurchaseState.active` without calling `restorePurchases()`; `lib/features/pro/pro_screen.dart:514-515` states `"Everything works without the internet."` without referencing the 14-day offline verification window (`lib/core/monetization/entitlement.dart:25`).
- **P2-5 — `CustomPresetDialog` Validation & Narrow Scaling:** `lib/features/home_search/custom_preset_dialog.dart:74` silently clamps `maxSizeKb: maxKb < minKb ? minKb : maxKb` instead of displaying a validator error. The 3-column `Width`/`Height`/`DPI` row (`lines 205-245`) should be checked visually at 200% text scale on 320 dp devices.
- **P2-6 — Empty `ADMOB_TEST_DEVICE_IDS` in Prod Config:** `config/admob.prod.json:7` sets `"ADMOB_TEST_DEVICE_IDS": ""`. Register the owner's physical test device ID in AdMob Console (or pass at build time during live-ad testing) to prevent invalid traffic policy violations.
- **P2-7 — Stale Docs, Unused ARB Keys, & Leftover Crash Logs:** `HANDOFF.md` is stale: claims `427 passing` (HEAD has 451 total: `443 + 2 + 6`), line 35 claims `ToolOutputScreen` Save/Share is behind a rewarded ad (actually completely ad-free; `tool_output_screen.dart:1-478`), line 83 cites a `21 Nov 2026` manifest. Seven ARB keys are unused (`22_l10n_audit_clean.txt`). Root `android/` contains git-ignored JVM crash logs (`hs_err_pid62368.log`, `replay_pid56656.log`, `replay_pid62368.log`; `01_git_status.txt`).
- **P2-8 — Unverified Presets & Beta/Aging Transitive SDKs:** `assets/presets/portal_specs_v1.json` has 151 presets (16 verified, 135 unverified, 0 structural errors; `21_presets_audit.txt`). Four SSC photo slots (`ssc_mts_photo`, `ssc_gd_photo`, `ssc_je_photo`, `ssc_cpo_photo`) remain unverified after CGL/CHSL moved to live capture (`docs/presets_verification.md:112`). `google_mlkit_subject_segmentation:0.1.0` pulls `play-services-mlkit-subject-segmentation:16.0.0-beta1` (beta), and `play-services-ads:25.5.0` pulls `androidx.work:work-runtime:2.7.0`.

---

## 5. Section-by-Section Findings (Sections 1–8) & Rubric

### Section 1 — Post-Closed-Testing Delta Risk (`bb734ff` → `3b9ddd3`)
- `[FACT]` `62 files changed, 7401 insertions(+), 2290 deletions(-)` (`03_post_closed_test_diff.txt`), including 4 new Dart/Kotlin production modules (`PlayUpdateController.kt`, `app_update_service.dart`, `fullscreen_preview.dart`, `responsive_layout.dart`, `goal_picker_banner.dart`, `custom_preset_dialog.dart`, `spec_card_share.dart`), `PdfTools.runSerialized` + `PdfDocument.openData`, `DocumentRepository` custom presets + `renameDocument`, `PlatformDecode` non-JPEG/PNG normalization, and rewrites of 9 major screens.
- `[FACT]` Positive: `PdfTools.runSerialized` fixes zone handling properly (`lib/core/pdf/pdf_tools.dart:426-448` in diff `25_core_delta_diff.txt`), `FullscreenPreviewDialog` wraps cleanly in `SafeArea`, `SpecCardShare` includes `Legal.shortDisclaimer` in both PNG card and shared text (`spec_card_share.dart:40,161`), and `PortalScreen` hides `Share portal pack` until 2+ files exist.
- `[FACT]` Gaps introduced/exposed: P1-1, P1-2, P1-5 (`GoalPickerBanner` Hindi chip), P1-7 (no `PopScope` on rewritten editors), P2-5 (`CustomPresetDialog` silent clamp), P2-8 (`_saveCustomPresets` fires on every Vault change).
- **Risk Call:** Cannot go straight to Production. Soak in Closed Testing first (see P0-1).

### Section 2 — Play In-App Updates & Cold-Start Race Audit
- **Cold-start race:** Confirmed (**P1-1**). `HomeShell.initState` (`home_shell.dart:48-52`) races `DocumentShrinkingApp._restoreSettings()` (`main.dart:307-334`); `dismissedUpdateVersionProvider` defaults to `null` (`providers.dart:33`), and `main.dart:375-379` refuses to save dismissals until `settingsRestoredProvider == true`.
- **Lifecycle / mounted-context bug:** Partially confirmed with nuance (**P1-2**). `_attachStatusListener` (`app_update_service.dart:283-294`) captures caller `BuildContext` in a static `_sub` and cancels `HomeShell`'s listener when called from `SettingsScreen`. Because `SettingsScreen` sits inside `IndexedStack` (`home_shell.dart:293`), tab-switching doesn't unmount it, so snackbar loss only occurs if disposed/reused outside `IndexedStack`.
- **Resume spam:** Confirmed (**P1-2**). `home_shell.dart:55-60` calls `checkAndPrompt` on every `AppLifecycleState.resumed` (pickers, camera, ads, share sheets).
- **Native Play Core & R8 safety:** R8 verified SAFE (`18_r8_and_billing_graph.txt`: `missing_rules.txt` absent, `PlayUpdateController` mapped to `b4.c`, `snapspec/update` present in `base/dex/classes.dex`). Deprecation confirmed (**P2-1**), `registerListener()` leak on failure/throw confirmed (**P1-2**).

### Section 3 — Release Build Guards, Signing, & Dual-Billing Audit
- **Missing `bundleRelease` guards:** Confirmed (**P1-3**). `android/app/build.gradle.kts:130-154` misses `REVENUECAT_ANDROID_KEY` and `SNAPSPEC_DEMO_PLANS` checks. Note `scripts/build_release.ps1:10-15,26` does check file existence for `config/revenuecat.json` and passes both JSONs, so direct `flutter build appbundle --release` without the script is the gap.
- **Dual billing plugins:** `in_app_purchase_android:0.5.0` declares `com.android.billingclient:billing:8.0.0`, which Gradle upgrades to **`9.1.0`** alongside `purchases:11.5.0` (`11b_key_android_deps.txt`, `18_r8_and_billing_graph.txt`). Satisfies Google Play's Aug 31, 2026 minimum (`8.0.0`; `9.x` supported through Aug 2028). Only `RevenueCatBillingService` OR `PlayBillingService` is instantiated at runtime (`main.dart:61-66`), so there are no competing runtime listeners, though `purchases-store-amazon:11.5.0` adds unused manifest activities (**P2-2**).
- **Subscription & RevenueCat edge cases:** `entitlementId = 'pro'`, `proProductId = 'snapspec_pro'`, `monthly`/`yearly`, free trial phase, `highlight` metadata, `restore()`, 14-day `offlineTrust` (`entitlement.dart:25`), and `_ready = null` retry (`revenuecat_billing_service.dart:49`) all verified. `ProScreen` includes billing frequency, auto-renewal, trial end date & post-trial price, cancellation wording, `Restore purchases`, `Terms`, `Privacy policy`, and `https://play.google.com/store/account/subscriptions?sku=snapspec_pro&package=com.suvraneel.snapspec` (`pro_screen.dart:19-21,172-185,288-305`). Minor issues noted in **P2-4**.
- **Repo secret hygiene:** Clean (`17_secret_hygiene.txt`). No keystores, `key.properties`, private keys, `AIza...`, or `sk_...` tracked anywhere in git history. Only public IDs/keys live in `config/admob.prod.json`, `config/app-ads.txt`, and `config/revenuecat.json`. `android/.gitignore` ignores `key.properties`, `**/*.keystore`, and `**/*.jks`. `ADMOB_TEST_DEVICE_IDS` is empty (**P2-6**).

### Section 4 — Android 15/16 (`targetSdk 36`), 16 KB Page Size, & Native Binary Audit
- **16 KB page size compliance (`13_elf_16kb_check.txt`, `14_zipalign_16kb.txt`):**
  - Inspected `build/app/outputs/bundle/release/app-release.aab` (`96,526,319` B, `1.0.2+5`, built 17 Dec 2026, signed with `META-INF/UPLOAD.RSA`, bundletool `1.18.1`, `extractNativeLibs=false`).
  - **18 `.so` entries** (6 per ABI): **12 / 12 64-bit libraries PASS (`>= 16 KB`)**:
    - `arm64-v8a` & `x86_64`: `libapp.so` (`0x10000`), `libflutter.so` (`0x10000`), `libdartjni.so` (`0x4000`), `libface_detector_v2_jni.so` (`0x4000`), `libmlkit_google_ocr_pipeline.so` (`0x4000`), `libpdfium.so` (`0x4000`).
    - `armeabi-v7a` (32-bit, outside 64-bit 16 KB requirement): 3 libs `0x4000`/`0x10000`, 3 libs `0x1000` (`libface_detector_v2_jni.so`, `libmlkit_google_ocr_pipeline.so`, `libpdfium.so`).
  - `zipalign -c -P 16 4` exited `0` on both `app-release.apk` (stale `1.0.0+3`, `104,743,930` B) and `app-debug.apk` (stale `1.0.1+4`, `251,600,295` B).
  - Runtime test on a 16 KB page-size emulator/device: **`Not verified — no 16 KB emulator/device executed this session`**.
- **Edge-to-edge & Predictive Back:** `SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge)` set at `lib/main.dart:49`; `SafeArea` / `AdaptiveBottomBar` applied across `HomeHeader`, `AdBannerSlot`, `FullscreenPreviewDialog`, `ProcessingScreen`, `ProScreen`, `StudioEditorScreen`, `ToolOutputScreen`, `ToolScaffold`, `VerificationReportScreen`, and bottom sheets (`22_l10n_and_insets_audit.txt`). Predictive back enabled (`enableOnBackInvokedCallback="true"`), but unsaved-work `PopScope` guards are missing (**P1-7**).
- **Merged release permissions (`19_aab_deep_manifest.txt`, `26_aab_storage_and_exported.txt`, `manifest-merger-release-report.txt`):** `INTERNET`, `ACCESS_NETWORK_STATE`, `WRITE_EXTERNAL_STORAGE` (`maxSdkVersion="29"` confirmed in AAB proto bytes), `com.android.vending.BILLING`, `com.google.android.gms.permission.AD_ID`, `ACCESS_ADSERVICES_AD_ID`, `ACCESS_ADSERVICES_ATTRIBUTION`, `ACCESS_ADSERVICES_TOPICS`, `WAKE_LOCK`, `com.suvraneel.snapspec.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION`. **NO** `CAMERA`, **NO** `READ_MEDIA_IMAGES`, **NO** `READ_EXTERNAL_STORAGE`, **NO** `FOREGROUND_SERVICE` (rejected via `tools:node="remove"`), **NO** `RECEIVE_BOOT_COMPLETED` (rejected by `play-services-ads-api:25.5.0`).
- **Share-intake security (`MainActivity.kt`):** Enforces `MAX_FILES = 20`, `MAX_BYTES = 25 MB`, regex-sanitized filenames (`[^A-Za-z0-9._-]`, max 80 chars), UUID batch isolation in `cacheDir/shared`. `ACTION_VIEW` accepts `file://` (**P1-8**); cleanup gap noted in **P1-6**.

### Section 5 — AdMob Policy & Monetization Guardrails
- **Ad placements (`20_ads_network_l10n_grep.txt`):** `AdBannerSlot` appears on **exactly 6 screens**: `home_screen.dart:131` (inline), `home_search_screen.dart:158` (anchored; hidden when keyboard open or picker mode), `portal_screen.dart:260` (anchored), `processing_screen.dart:332` (anchored; gated behind `interstitialDone`), `tools_screen.dart:222` (anchored; gated by `widget.isActive`), `vault_history_screen.dart:425` (inline). **Zero ads** in `StudioEditorScreen`, any `lib/features/tools/*_screen.dart`, `ToolOutputScreen`, `VerificationReportScreen`, `ProScreen`, `SettingsScreen`, or `PrivacyPromiseScreen`.
- **Interstitial/Rewarded rules:** `ProcessingScreen` renders real content (file preview, label, progress stage, Cancel button), enforces `interstitialCooldown = Duration(seconds: 90)` (`admob_controller.dart:12`), sets cooldown on rewarded show too (`ad_service.dart:200`), and times out safely at 90 s (minor leak noted in **P2-3**).
- **UMP Consent & Pro gating:** `DELAY_APP_MEASUREMENT_INIT = true` verified in AAB manifest (`15_aab_manifest_check.txt`). `InternetGate._maybeStartAds()` waits for `settingsRestoredProvider && !isProProvider` (`internet_gate.dart:107-112`). `main.dart:390-393` calls `setEnabled(!isPro)` immediately on change. `SettingsScreen` `Privacy choices` refresh gap noted in **P1-6**.
- **`app-ads.txt`:** `https://psuvraneel-cyber.github.io/app-ads.txt` returned HTTP `200`, `59` bytes (`12_live_urls_status.txt`), exact line: `google.com, pub-4491880979711157, DIRECT, f08c47fec0942fa0` — exact match to `config/app-ads.txt` and publisher ID in `config/admob.prod.json`. Play Console **Store settings → Website** field: **`Not verified — Play Console not accessible in this session`**.

### Section 6 — Localization Completeness & UX Consistency
- **Counts (`22_l10n_audit_clean.txt`):** `app_en.arb`: 24 keys; `app_hi.arb`: 24 keys (17 used, 7 unused); 8/49 UI files call `AppLocalizations.of(context)`; 41/49 (83.7%) unlocalized; ~333 hardcoded English literals.
- **Recommendation:** Hide the `हिन्दी` toggle from both `GoalPickerBanner` and `SettingsScreen` until all core user-facing flows (Home, Tools, Studio, Pro, Update dialog, Privacy Promise, error messages) are localized — or clearly label it `हिन्दी (Partial / Beta)`. See **P1-5**.
- **Adaptive / A11y / Dark / High Contrast:** `ResponsiveLayout` (`NavigationRail`, `AdaptiveTwoPane`, `AdaptiveBottomBar`, `AdaptiveCenter`) is implemented cleanly with automated tests (`polish_adapt_test.dart`, `phase1_growth_tools_test.dart`). Physical-device verification of 200% text scaling, dark mode, high contrast, and TalkBack on `3b9ddd3` screens is **`Not verified — no physical device in this session`**.

### Section 7 — Privacy, Legal, Data Safety & Government Non-Affiliation Sync
- **Live HTTP checks (`12_live_urls_status.txt`):**
  - `https://psuvraneel-cyber.github.io/snapspec/privacy.html` → HTTP `200`, `9,003` B (effective 4 Dec 2026)
  - `https://psuvraneel-cyber.github.io/snapspec/terms.html` → HTTP `200`, `5,683` B (effective 4 Dec 2026)
  - `https://psuvraneel-cyber.github.io/snapspec/disclaimer.html` → HTTP `200`, `3,448` B
- **4-way sync gaps:** See **P0-3** (`play_console_answers.md` & `play_listing.md` stale + 2 unresolved confirmations) and **P1-6** (`privacy.html` Play Core/Billing/cache wording, Protean URL mismatch).
- **Zero-upload claim:** Verified in source — **0** HTTP/socket/network imports across `lib/core/pdf/`, `lib/core/photo/`, `lib/core/utils/`, `lib/core/security/` (`20_ads_network_l10n_grep.txt`). Network-capable SDKs in release deps: Google Mobile Ads (`25.5.0`), UMP (`4.0.0`), Play Billing (`9.1.0`), RevenueCat (`11.5.0`), Play App Update (`2.1.0`), ML Kit / Firebase DataTransport (`11b_key_android_deps.txt`, `manifest-merger-release-report.txt`).
- **Government non-affiliation & presets:** `Legal.shortDisclaimer` / `fullDisclaimer` displayed on `LegalFooter` (`home_screen.dart:152`), `PortalScreen:415`, `SettingsScreen:291,298`, `IdPhotoScreen:350`, `SpecCardShare:40,161`, and `play_listing.md:51`. `assets/presets/portal_specs_v1.json` (`21_presets_audit.txt`): **151 presets**, **51 portals** (`Exams`: 81, `Banking`: 40, `University`: 18, `Govt_ID`: 12; `JPG`: 116, `PDF`: 35), **16 verified** (with HTTPS `source_url`), **135 unverified**, **0 duplicate IDs**, **0 invalid KB/px/DPI ranges**. See **P2-5** & **P2-8**.

### Section 8 — Physical-Device & Closed-Testing-to-Production Gaps
- Features with **zero physical-device evidence** (`27_delta_and_device_gaps.txt`):
  1. Scan document (ML Kit Document Scanner)
  2. Remove background (ML Kit Subject Segmentation `16.0.0-beta1`)
  3. Passport & visa photo face detection guides (ML Kit Face Detection)
  4. Fill & sign hand-drawn signature on touch screen
  5. Live Play Billing / RevenueCat 7-day trial, purchase, acknowledge, restore on reinstall, cancel/lapse (licence tester)
  6. Play In-App Updates flexible + immediate flows (Internal App Sharing)
  7. `1.0.2+5` post-closed-testing UI & PDF engine changes (Studio, Redact, Vault, VerificationReport, CustomPresetDialog, GoalPickerBanner, SpecCardShare, ResponsiveLayout)
  8. Runtime 16 KB page-size image & Android 15/16 edge-to-edge/predictive-back hardware check

### Section 9 — Fixed Scoring Rubric Breakdown (100 Points)

| # | Category | Max | Score | Verified / Total Sub-Checks | Key Reason for Deductions |
|---|---|---:|---:|---:|---|
| 1 | Build, Analyzer, Formatting & Tests | 12 | **9** | 3 / 4 | `analyze`, `format`, `ci_release.yml` pass; `flutter test --coverage` failed (`+443 ~2 -6`, exit 1); Linux CI run not executed |
| 2 | Release Signing, Billing & Build Guards | 14 | **9** | 4 / 5 | PBL `9.1.0` & secret hygiene pass; missing `REVENUECAT_ANDROID_KEY` & `SNAPSPEC_DEMO_PLANS` guards (P1-3); minor RC/P1M/dual-plugin items; live Play Billing `Not verified` |
| 3 | Android 15/16 (`targetSdk 36`) & 16 KB Alignment | 14 | **11** | 4 / 5 | 12/12 64-bit `.so` 16 KB aligned, minimal permissions, R8 clean; missing editor `PopScope` guards (P1-7); 16 KB & nav-bar runtime `Not verified` |
| 4 | Play In-App Updates & Core Reliability | 12 | **4** | 3 / 4 | Cold-start race (P1-1), resume spam + static `BuildContext` + listener leak (P1-2), `file://` URI (P1-8); Play Update runtime `Not verified` |
| 5 | AdMob Policy & Consent Compliance | 12 | **9** | 4 / 5 | Zero ads in editors/output, cooldown, `DELAY_APP_MEASUREMENT_INIT`, live `app-ads.txt` match; `SettingsScreen` UMP `FutureBuilder` (P1-6), empty test-device IDs (P2-6), Play Console Website URL `Not verified` |
| 6 | Privacy, Data Safety & Government Policy | 14 | **10** | 4 / 4 | Zero-upload engines & live legal HTTP 200 pass; stale `play_console_answers.md` with 2 unresolved items (P0-3); `privacy.html` & Protean URL mismatches (P1-6) |
| 7 | UX, Accessibility & Localization Polish | 10 | **5** | 2 / 3 | Half-localized Hindi toggle on Home onboarding & Settings (P1-5); `CustomPresetDialog` clamp (P2-5); device 200%/dark/TalkBack `Not verified` |
| 8 | Store Listing & Production Application Readiness | 12 | **4** | 1 / 3 | `listing_lengths.dart` passes; stale `play_listing.md` & `play_console_answers.md` (P0-3); no `1.0.2+5` soak (P0-1); physical-device checks `Not verified` (P0-2) |
| | **TOTAL** | **100** | **61** | **25 / 33 (75.8%)** | **`HOLD — RE-TEST IN CLOSED TRACK FIRST`** |

---

## 6. Owner Action Plan & Google Play Production Application Prep

### 6.1 Pre-Soak Code Fixes (Target `1.0.3+6` or `1.0.2+6`)
1. **Fix P1-1 & P1-2 (Updates):** Gate automatic `checkAndPrompt` on `settingsRestoredProvider == true`, throttle resume checks, move status listener to `HomeShell` / global `ScaffoldMessengerKey`, unregister listener on `startUpdateFlowForResult` failure/throw.
2. **Fix P1-3 (Build Guards):** Add `REVENUECAT_ANDROID_KEY` non-empty and `!SNAPSPEC_DEMO_PLANS` checks to `android/app/build.gradle.kts` `bundleRelease` guard.
3. **Fix P1-4 (Tests):** Relax/gate `shrink_engine_test.dart:233` wall-clock check and confirm `flutter test --coverage` exits `0`.
4. **Fix P1-5 (Hindi):** Hide the `हिन्दी` toggle from `GoalPickerBanner` & `SettingsScreen` (or label `Partial / Beta`). Localize `Tools` bottom-nav label if keeping Hindi.
5. **Fix P1-6, P1-7, P1-8:** Cache/listen `ads.ready` for `Privacy choices` in `SettingsScreen`; purge `cacheDir/shared` on Clear cache; align Protean URL; update `privacy.html` for Play In-App Updates/Billing/RevenueCat; add `PopScope` discard prompts on `FillSignScreen`, `RedactPdfScreen`, `StudioEditorScreen`; tighten `ACTION_VIEW` `file://` handling.
6. **Fix P0-3 (Docs):** Verify ML Kit & RevenueCat Data Safety vendor guides; update `docs/play_console_answers.md` and `store_assets/play_listing.md` (`What's new`) to the exact build version being submitted.

### 6.2 Physical-Device & Play Console Verification Checklist
- [ ] Run the **new build** on a physical Android phone with current Google Play services (and optionally a 16 KB Android 15/16 emulator image).
- [ ] Verify **Scan document** (edge detection + PDF output), **Remove background** (Play services module download + transparent/white PNG), **Passport & visa photo** (face detection guides land accurately), and **Fill & sign** (finger-drawn signature, pinch-zoom, text remains selectable/flattened as expected).
- [ ] Upload to **Internal Testing / Internal App Sharing** and test **Play In-App Updates** (push version N, install, publish N+1, verify update dialog → Later stays dismissed across cold start → Settings Check → Flexible download → Restart snackbar).
- [ ] Add licence tester email in Play Console → verify **SnapSpec Pro** (`snapspec_pro`): `yearly` 7-day trial, `monthly` purchase, ads vanish immediately, offline Pro works, reinstall + `Restore purchases`, cancel in Play Store.
- [ ] Register test phone ID in AdMob / `ADMOB_TEST_DEVICE_IDS` during ad verification; verify Play Console **Store settings → Website** is `https://psuvraneel-cyber.github.io` (root serves `/app-ads.txt`).
- [ ] Confirm **App content → Data safety** matches ML Kit, RevenueCat, AdMob, Play Billing, and Play In-App Updates disclosures.
- [ ] Push `1.0.2+6` / `1.0.3+6` to **Closed Testing** for a short soak (3–7 days) with tester feedback + zero Play Vitals crash/ANR spikes, **then** click **Apply for production**.

### 6.3 Factual Bullet Points for Google Play's Production Access Questionnaire
*(Grounded strictly in verified repo/git history; owner should fill in tester count, survey/feedback summary, and real post-soak results before submitting.)*
- Closed testing ran starting from commit `bb734ff` (`1.0.1+4`) after completing automated checks (`flutter analyze --fatal-infos`, formatting, listing limits, and 400+ unit/widget/PDFium tests), R8 release builds, and emulator functional/monetization benchmarks (`docs/benchmark/evidence/69_release_apk`–`74_release_check`).
- Feedback and follow-up engineering after `1.0.1+4` produced `1.0.2+5` (`3b9ddd3`, 62 files, +7,401 / −2,290 lines) adding Google Play In-App Updates, adaptive tablet/compact layouts, fullscreen Before/After & PDF preview, custom portal specs, shareable checklist cards, PDFium call serialization, and refined Studio/Fill & Sign/Redact/Vault/Settings screens.
- Pre-production independent audit (`61/100`, `docs/audit/PRE_PRODUCTION_AUDIT_REPORT.md`) verified 16 KB page-size alignment for all 12/12 64-bit native `.so` libraries, Play Billing Library `9.1.0`, zero network calls in PDF/photo engines, live `app-ads.txt` and legal pages (HTTP 200), and minimal release permissions (`CAMERA`, `READ_MEDIA_IMAGES`, `FOREGROUND_SERVICE`, `RECEIVE_BOOT_COMPLETED` absent).
- *[Owner to add real tester numbers, days active, crash/ANR rate from Play Vitals, and outcomes of the real-phone ML Kit / Play Billing / In-App Update soak on the fixed build.]*

---

## Appendix A: Claims Ledger

| Claim / Number | Exact Source |
|---|---|
| Flutter `3.41.6` stable, Dart `3.11.4` | `docs/audit/preprod_evidence/00_flutter_version.txt` |
| `HEAD` = `3b9ddd3d3d5348e074cee4ae9474f3ded9abe818` | `git rev-parse HEAD` (Turn 1) |
| Post-closed-test diff: `62 files changed, 7401 insertions(+), 2290 deletions(-)` | `03_post_closed_test_diff.txt` & `git diff --shortstat bb734ff..HEAD` |
| `lib/` diff: `48 files changed, 5690 insertions(+), 2285 deletions(-)` | `27_delta_and_device_gaps.txt` |
| `flutter pub get`: exit `0` | `00_exit_codes_part1.txt`, `04_pub_get.txt` |
| `flutter analyze --fatal-infos`: `No issues found!`, exit `0` | `05_analyze.txt`, `00_exit_codes_part1.txt` |
| `dart format`: `Formatted 159 files (0 changed)`, exit `0` | `06_format.txt`, `00_exit_codes_part1.txt` |
| Dart file counts: `lib=105`, `test=52`, `tool=2` (total `159`), `*_test.dart` = `44` | PowerShell `Get-ChildItem` checks |
| `tool/listing_lengths.dart`: `27/30`, `80/80`, `2710/4000`, `231/500`, exit `0` | `07_listing_lengths.txt`, `00_exit_codes_part1.txt` |
| `flutter test --coverage`: `+443 ~2 -6`, exit `1` (`TC-2.4` `1854` ms vs `<1800`; 5 `pdf_tidy_test.dart` 30s timeouts) | `08_test.txt` |
| `flutter test test/tools/pdf_tidy_test.dart` solo: `17 / 17` passed in `2 s`, exit `0` | `08c_pdf_tidy_solo.txt` |
| Line coverage: `78.14%` (`10,725 / 13,725` lines across `104` files) | `08b_coverage_summary.txt` |
| `app-release.aab` (`1.0.2+5`): `96,526,319` B, 481 entries, `18` `.so` (`6` per ABI), `12/12` 64-bit `>= 16 KB` | `13_elf_16kb_check.txt`, `15_aab_manifest_check.txt` |
| `app-release.apk` (stale `1.0.0+3`): `104,743,930` B, `14` `.so`, `zipalign -c -P 16 4` exit `0` | `13_elf_16kb_check.txt`, `14_zipalign_16kb.txt` |
| `app-debug.apk` (stale `1.0.1+4`): `251,600,295` B, `zipalign -c -P 16 4` exit `0` | `14_zipalign_16kb.txt` |
| Key Android deps: `billing:9.1.0`, `app-update:2.1.0`, `play-services-ads:25.5.0`, `user-messaging-platform:4.0.0`, `purchases:11.5.0`, `purchases-store-amazon:11.5.0`, `subject-segmentation:16.0.0-beta1`, `work-runtime:2.7.0` | `11b_key_android_deps.txt` |
| R8 `missing_rules.txt`: absent; `PlayUpdateController -> b4.c`; `snapspec/update` in `base/dex/classes.dex` | `18_r8_and_billing_graph.txt`, `19_aab_deep_manifest.txt` |
| Live URLs: `app-ads.txt` (`200`, `59` B), `privacy.html` (`200`, `9,003` B), `terms.html` (`200`, `5,683` B), `disclaimer.html` (`200`, `3,448` B) | `12_live_urls_status.txt` |
| Localization: `app_en.arb` = `24` keys, `app_hi.arb` = `24` keys (`17` used, `7` unused), `8/49` UI files localized, `~333` hardcoded literals | `22_l10n_audit_clean.txt` |
| Presets: `151` total, `51` portals (`Exams: 81`, `Banking: 40`, `University: 18`, `Govt_ID: 12`; `JPG: 116`, `PDF: 35`), `16` verified, `135` unverified, `0` dup IDs, `0` issues | `21_presets_audit.txt` |
| Network calls in `lib/core/pdf`, `photo`, `utils`, `security`: `0` | `20_ads_network_l10n_grep.txt` |
| Tracked secrets in git history: `0` (only `android/key.properties.example`) | `17_secret_hygiene.txt` |
| Probe tests left in `test/`: `0` | `Get-ChildItem test -Filter zz_preprod_*` |
| Score `61 / 100`, Verification Coverage `75.8%` (`25 / 33`) | Section 9 arithmetic |

---

## Appendix B: Evidence Index & Probe Tests Run/Deleted

All evidence saved under `docs/audit/preprod_evidence/`:
- `00_flutter_version.txt`, `00_exit_codes_part1.txt` — Toolchain and baseline exit codes
- `01_git_status.txt`, `02_git_log.txt`, `03_post_closed_test_diff.txt` — Git state and `bb734ff..HEAD` delta
- `04_pub_get.txt`, `05_analyze.txt`, `06_format.txt`, `07_listing_lengths.txt` — Static gates
- `08_test.txt`, `08b_coverage_summary.txt`, `08c_pdf_tidy_solo.txt` — Test suite, lcov coverage, solo re-run
- `09_outdated.txt`, `10_deps.txt` — Dart package versions and dependency tree
- `11_android_release_deps.txt`, `11b_key_android_deps.txt` — Gradle `releaseRuntimeClasspath` resolution
- `12_live_urls_status.txt`, `live_app_ads.txt`, `live_privacy.html`, `live_terms.html`, `live_disclaimer.html` — Live public URL snapshots
- `13_elf_16kb_check.txt`, `14_zipalign_16kb.txt` — ELF 16 KB `LOAD` alignment and `zipalign -P 16` checks
- `15_aab_manifest_check.txt`, `16_merged_manifest_summary.txt`, `19_aab_deep_manifest.txt`, `26_aab_storage_and_exported.txt` — AAB manifest, permissions, DEX & metadata inspection
- `17_secret_hygiene.txt` — Git history and tracked-file secret scan
- `18_r8_and_billing_graph.txt` — R8 mapping/usage/configuration and BillingClient origin tree
- `20_ads_network_l10n_grep.txt`, `22_l10n_audit_clean.txt`, `22_l10n_and_insets_audit.txt` — Ad placement, engine network scan, l10n & inset/back scans
- `21_presets_audit.txt` — `portal_specs_v1.json` validation
- `23_existing_device_evidence.txt`, `24_post_closed_test_screens_scan.txt`, `25_core_delta_diff.txt`, `27_delta_and_device_gaps.txt` — Prior device evidence inventory & post-closed-test diff scans

**Temporary Probe Tests:** None created (`test/zz_preprod_*` count = `0`).
