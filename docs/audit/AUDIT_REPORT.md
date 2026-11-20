# SnapSpec: Photo & PDF Tools — Independent Audit Report

**Target:** `C:\Document Shrink\document_shrinking_starter` (`com.suvraneel.snapspec`, Dart package `document_shrinking`, `v1.0.0+1`)  
**Audit date:** 18 November 2026  
**Scope:** Read-only end-to-end engineering, UX, accessibility, security/privacy, AdMob, legal, and Google Play readiness review.

---

## 1. Summary

- **App Quality Score (Score 1):** **77 / 100** (**Good**; band: `75–89`)
  - **Verification coverage:** **99%** (`99 / 100` rubric points directly verified; `1` point unverified for on-device startup/processing timing).
- **Play Store Readiness Score (Score 2):** **48 / 100** (`48 / 70` Repo + `0 / 30` Owner/Console; **0 / 6** blockers failed)
  - **Verification coverage:** **62%** (`62 / 100` rubric points directly verified; `30` Owner/Console + `4` R8 release build + `4` on-device crash/ANR unverified).
  - **Verdict:** **Ready for Internal testing** (subject to running a release AAB build and smoke-testing R8 output on a device). **Not ready for Closed testing or Production** until R8 ProGuard rules, transitive `FOREGROUND_SERVICE` permission, store listing assets (copy + screenshots), and all `9` Owner/Console items are completed.

### Top 5 Risks

| Rank | Finding ID | Risk | Severity | Evidence |
|---|---|---|---|---|
| 1 | `AUD-A4` | Blanket `-dontwarn **` in `proguard-rules.pro` masks missing R8 keep rules; release AAB/R8 runtime behavior is unverified. | High | `android/app/proguard-rules.pro:29`; `docs/audit/evidence/07_debug_build.txt` (debug only) |
| 2 | `AUD-J1` | Merged manifest requests `FOREGROUND_SERVICE` and `WAKE_LOCK` (from `androidx.work:work-runtime:2.7.0`) despite the app running no foreground service — risks Google Play targetSdk 36 foreground-service review rejection. | High | `docs/audit/evidence/11_merged_manifest_debug.xml:84-85`; `docs/audit/evidence/17_permission_origins.txt:66-79` |
| 3 | `AUD-D1` | `0 / 156` (`0%`) portal presets carry `source_url` or `last_verified`, and the top `3` `(w, h, min, max, format)` tuples repeat `68` times (`43.6%`), indicating unverified template data for high-stakes exam applications. | High | `docs/audit/evidence/12_presets.txt:26-33` |
| 4 | `AUD-K1` | No phone screenshots (`0`) and no Play Store listing copy (`0`) exist in the repo, and all `9` Owner/Console items (`30` points) remain unverified. | High | `docs/audit/evidence/15_static_audit.txt:214-215` |
| 5 | `AUD-A1` | `3` unused direct dependencies (`flutter_image_compress`, `image_cropper`, `in_app_review`), `1` dead-code-only dependency (`flutter_secure_storage`), and `1` unused dev dependency (`build_runner`) bloat the binary, leave dead `UCropActivity`/`PlayCoreDialogWrapperActivity` in the manifest, and pull in `4` discontinued transitive packages. | Medium | `docs/audit/evidence/15_static_audit.txt:1-19`; `docs/audit/evidence/05_outdated.txt:42,52,88-89,100-107`; `docs/audit/evidence/11_merged_manifest_debug.xml:114-117,432-436` |

---

## 2. Method

### Executed in this session (evidence saved under `docs/audit/evidence/`)
1. **Toolchain & build health:** `flutter --version` (`00_flutter_version.txt`), `flutter pub get` (`01_pub_get.txt`), `flutter analyze --fatal-infos` (`02_analyze.txt`), `dart format --output=none --set-exit-if-changed lib test tool` (`03_format.txt`), `flutter test --coverage` (`04_test.txt`), `flutter pub outdated` (`05_outdated.txt`), `flutter pub deps --style=compact` (`06_deps.txt`), `flutter build apk --debug --target-platform android-x64` under JDK `17` (`07_debug_build.txt`).
2. **Git & signing hygiene:** `git log --oneline -n 30` (`08_git_log.txt`), `git status --short --ignored` (`09_git_status.txt`), `git check-ignore -v` on `android/key.properties` and `android/upload-keystore.jks` (`15_static_audit.txt:187-191`) without opening or printing `android/key.properties`.
3. **Static & data scripts:** `coverage/lcov.info` parser (`10_coverage.txt`), merged debug manifest & merger blame report (`11_merged_manifest_debug.xml`, `16_manifest_merger_report.txt`, `17_permission_origins.txt`), `portal_specs_v1.json` structural/orientation/clustering script (`12_presets.txt`), WCAG `2.1` contrast calculator across all `3` palettes (`13_contrast.txt`), static code/dependency/secrets/store-asset audit (`15_static_audit.txt`, `19_colors_and_disposal.txt`).
4. **Live public URL checks:** Read-only HTTP GET of `privacy.html`, `terms.html`, `disclaimer.html`, and `app-ads.txt` (`14_urls.txt`).
5. **Temporary engine probe tests:** Ran `4` probe tests in `test/zz_audit_engine_probe_test.dart` (`18_probe_tests.txt`), then deleted the probe file.

### Not run (and why)
- **Release AAB build (`scripts/build_release.ps1` / `flutter build appbundle`):** Not run per audit safety rule (requires explicit user confirmation in chat). Release AAB size, release signing of an output artifact, and R8 runtime behavior are marked **Not verified**.
- **Optional Android emulator visual & runtime verification (Section H):** Not run (device-dependent criteria — on-device startup timing, live share-intent flow, live test-ad rendering, live airplane-mode toggle, and emulator screenshots — are marked **Not verified**).
- **Owner / Play Console / AdMob Console checks:** Not accessible without account login; all `9` console items are marked **Owner action – unverified**.

---

## 3. Findings (Areas A–M)

### Area A — Build Health & Dependencies
- **Inspected:** `pubspec.yaml`, `android/app/build.gradle.kts`, `android/app/proguard-rules.pro`, `.github/workflows/ci_release.yml`, `00_flutter_version.txt`–`07_debug_build.txt`, `10_coverage.txt`, `15_static_audit.txt`.

| ID | Severity | Area | Type | Evidence | Impact | Recommended fix |
|---|---|---|---|---|---|---|
| `AUD-A1` | Medium | A | **[FACT]** | `docs/audit/evidence/15_static_audit.txt:5,7,14,17`: `flutter_image_compress imports_in_lib=0`, `image_cropper imports_in_lib=0`, `in_app_review imports_in_lib=0`; `flutter_secure_storage imports_in_lib=1` (only in dead `lib/core/security/auth_service.dart:1`). `android/app/src/main/AndroidManifest.xml:23-26` still declares `com.yalantis.ucrop.UCropActivity`. | Adds unnecessary APK bloat, native plugins, and manifest components (`UCropActivity`, `PlayCoreDialogWrapperActivity`). | Remove unused deps from `pubspec.yaml`, remove `UCropActivity` from `AndroidManifest.xml`, and remove `flutter_image_compress` rules from `proguard-rules.pro`. |
| `AUD-A2` | Medium | A | **[FACT]** | `docs/audit/evidence/05_outdated.txt:42,52,88-89,100-107`: `4` discontinued transitive packages (`flutter_secure_storage_macos`, `js`, `build_resolvers`, `build_runner_core`). `pubspec.yaml:39`: `build_runner: ^2.4.13` has no codegen targets. | Discontinued transitive packages receive no security or compatibility updates. | Remove `flutter_secure_storage` (with dead `AuthService`) and unused `build_runner` dev dependency. |
| `AUD-A3` | Medium | A | **[FACT]** | `.github/workflows/ci_release.yml:16`: `flutter-version: '3.27.x'` and line `22`: `dart format --output=none --set-exit-if-changed .`. Local toolchain is Flutter `3.41.6` / Dart `3.11.4` (`00_flutter_version.txt:1,4`), and code uses Flutter `3.32+` `RadioGroup` (`settings_screen.dart:66`) and `DropdownButtonFormField.initialValue` (`quick_tool_screen.dart:155`). | **[ASSESSMENT]** GitHub Actions CI would fail to compile on Flutter `3.27.x` because `RadioGroup` and `initialValue` did not exist in `3.27.x`. | Update `.github/workflows/ci_release.yml` to Flutter `3.41.x` and limit format check to `lib test tool`. |
| `AUD-A4` | High | A | **[FACT]** | `android/app/proguard-rules.pro:29`: `-dontwarn **` and lines `11-14`: unused `flutter_image_compress` keep rules. `android/app/build.gradle.kts:84-85`: `isMinifyEnabled = true`, `isShrinkResources = true`. | **[ASSESSMENT]** Blanket `-dontwarn **` silences all R8 missing-class diagnostics at build time, risking runtime crashes in release builds. | Remove `-dontwarn **`, keep only targeted third-party rules, and test a release build on a device. |
| `AUD-A5` | Info | A | **[FACT]** | `02_analyze.txt:67`: `No issues found!`; `03_format.txt:1`: `Formatted 54 files (0 changed)`; `04_test.txt` tail: `00:22 +73: All tests passed!`; `07_debug_build.txt:2`: `√ Built build\app\outputs\flutter-apk\app-debug.apk` (`109.09 MB` debug x64 APK, `15_static_audit.txt:216`). | Core build, static analysis, formatting, and unit/widget test gates are healthy. | None. |

### Area B — Architecture & Code Quality
- **Inspected:** All files in `lib/`, `HANDOFF.md`, `15_static_audit.txt`, `19_colors_and_disposal.txt`.

| ID | Severity | Area | Type | Evidence | Impact | Recommended fix |
|---|---|---|---|---|---|---|
| `AUD-B1` | Medium | B | **[FACT]** | `docs/audit/evidence/15_static_audit.txt:21-51`: `AuthService` (`lib/core/security/auth_service.dart:16`), `AuthSession` (`:4`), `AuditLogger` (`lib/core/logging/audit_logger.dart:5`), `UserPreference` (`lib/models/document_models.dart:179`), and `AuditLog` (`:201`) are never referenced by any active feature screen (only by `shrink_engine_test.dart` or `DocumentRepository` dead fields). None are listed in `HANDOFF.md`. `supabase/migrations/001_initial_schema.sql` is an unused starter artifact. | Dead code increases maintenance overhead, drags in `flutter_secure_storage`, and creates confusion between `HANDOFF.md` and `lib/`. | Delete unused `auth_service.dart`, `audit_logger.dart`, `AuditLog`, `UserPreference`, and `supabase/` (or explicitly document as archived). |
| `AUD-B2` | Low | B | **[FACT]** | `docs/audit/evidence/15_static_audit.txt:55-56`: `lib/features/studio_editor/studio_editor_screen.dart` is `914` lines and `lib/features/home/home_screen.dart` is `796` lines (both `> 700` lines). | Large single files mix multiple private widgets and business logic, making reviews harder. | Extract sub-widgets (`_SpecCard`, `_ContinueSection`, `_PopularGrid`, etc.) into feature-local `widgets/` files. |
| `AUD-B3` | Low | B | **[FACT]** | `docs/audit/evidence/15_static_audit.txt:98-108`: `_shortSlot` is duplicated in `home_screen.dart:418` and `studio_editor_screen.dart:688`; DD-MM-YYYY date formatting is duplicated in `studio_editor_screen.dart:81,778` and `vault_history_screen.dart:24`. | Formatting changes must be updated in multiple places. | Extract shared formatting helpers into `lib/core/utils/`. |
| `AUD-B4` | Medium | B | **[FACT]** | `docs/audit/evidence/15_static_audit.txt:120,122-123`: `home_screen.dart:42-44` and `home_search_screen.dart:84` catch `loadVault()` errors with `catch (_) {}`; `pdf_shrinker.dart:95` catches per-page decode errors silently (`decoded = null`) and only throws if zero pages decode (`:124`). | **[ASSESSMENT]** If Vault loading fails on a user's phone, Vault/Continue progress silently appears empty; if 1 of 5 uploaded images in a PDF is corrupt, it is silently dropped from the output PDF. | Surface a non-blocking banner/SnackBar when Vault fails to load and reject or warn on unreadable PDF pages. |
| `AUD-B5` | Low | B | **[FACT]** | `docs/audit/evidence/19_colors_and_disposal.txt:9-33`: All widget `TextEditingController`, `AnimationController`, `Timer.periodic`, `BannerAd`, and `DocumentRepository` instances are disposed; `GoogleAdService` (`lib/core/ads/ad_service.dart:56,59-60`) has `_readyNotifier`, `_rewarded`, and `_interstitial` with no `dispose()` wired to `ref.onDispose`. | Negligible in production (app-lifetime provider), minor leak in tests that instantiate `GoogleAdService`. | Add `dispose()` to `GoogleAdService` and hook `ref.onDispose` in `adServiceProvider`. |

### Area C — Core Engine Correctness
- **Inspected:** `lib/core/utils/*`, `lib/core/security/file_validator.dart`, `test/engine/shrink_engine_test.dart`, `test/audit/critical_fixes_test.dart`, `test/audit/honest_claims_test.dart`, `test/audit/regression_audit_test.dart`, `18_probe_tests.txt`.

| Capability | Status | Evidence |
|---|---|---|
| Image cover crop preserves aspect | **Verified** | `test/audit/critical_fixes_test.dart:31-51` (`CRIT-1`, passed in `04_test.txt`) |
| Image contain mode keeps full signature | **Verified** | `test/audit/critical_fixes_test.dart:53-72` (`CRIT-1`, passed in `04_test.txt`) |
| Exact px + KB window + JFIF DPI + padding ≤ max | **Verified** | `shrink_engine_test.dart:151-220,261-276`, `honest_claims_test.dart:50-65`, `regression_audit_test.dart:60-107` (`04_test.txt`) |
| Name strip below photo + Unicode + equal font size | **Verified** | `critical_fixes_test.dart:75-133` (`CRIT-2`, `CRIT-3`), `honest_claims_test.dart:148-176` (`HONEST-5`) (`04_test.txt`) |
| PDF multi-page + min-KB padding + keep-original + encrypted rejection | **Verified** | `critical_fixes_test.dart:135-160` (`CRIT-4`), `honest_claims_test.dart:82-114` (`HONEST-1`, `HONEST-2`), `regression_audit_test.dart:179-217` (`REG-06`), `shrink_engine_test.dart:222-258` (`04_test.txt`) |
| PDF 20-page cap & `PdfRasterizer` encrypted rejection | **Verified** | `18_probe_tests.txt` (`PROBE-1`, `PROBE-2`; note platform PDF rasterization via `Printing.raster` is not runnable in headless host tests — `pdf_rasterizer.dart` coverage `0.00%` in `10_coverage.txt:19`) |
| `ComplianceChecker` catches wrong px, non-JPEG, fake PDF, page count | **Verified** | `honest_claims_test.dart:67-89` (`04_test.txt`), `18_probe_tests.txt` (`PROBE-3`) |
| File validation: 25 MB limit, magic bytes, filename sanitization | **Verified** | `shrink_engine_test.dart:58-129` (`TC-1.3`), `regression_audit_test.dart:236-263` (`REG-08`) (`04_test.txt`) |

| ID | Severity | Area | Type | Evidence | Impact | Recommended fix |
|---|---|---|---|---|---|---|
| `AUD-C1` | Info | C | **[FACT]** | `docs/audit/evidence/10_coverage.txt:19`: `0.00% (0/9) lib/core/utils/pdf_rasterizer.dart`. `lib/core/utils/pdf_rasterizer.dart:28` calls `Printing.raster(...)` (native platform plugin). | Native PDF-to-PNG rasterization is not exercised by unit tests and requires an Android integration/device test. | Add an integration test or mockable rasterizer adapter to verify multi-page PDF rasterization on Android. |

### Area D — Preset Data Quality (`assets/presets/portal_specs_v1.json`)
- **Inspected:** `assets/presets/portal_specs_v1.json`, `12_presets.txt`.

| ID | Severity | Area | Type | Evidence | Impact | Recommended fix |
|---|---|---|---|---|---|---|
| `AUD-D1` | High | D | **[FACT]** | `docs/audit/evidence/12_presets.txt:1-2,26-39`: `156` presets across `52` distinct portals (`Exams`: `78`, `Banking`: `40`, `University`: `24`, `Govt_ID`: `14`); `0` duplicates, `0` `min >= max`, `0` non-positive dims, `0` implausible DPI (`150, 200, 300`), `0` landscape photo exceptions (`51` photo slots: `44` portrait, `7` square). However, `0 / 156` have `source_url` and `0 / 156` have `last_verified`. Top `3` repeated tuples account for `68 / 156` (`43.6%`) presets (`26x` `1240x1754 \| 50-300 KB \| PDF`, `21x` `413x531 \| 20-50 KB \| JPG`, `21x` `472x236 \| 10-20 KB \| JPG`). | **[ASSESSMENT]** Structural hygiene is clean, and the app honestly warns users (`studio_editor_screen.dart:763`, `verification_report_screen.dart:371`), but unverified template numbers risk rejected exam uploads and poor Play Store reviews. | Verify at least the popular portals against current official notifications and populate `source_url` and `last_verified` in `portal_specs_v1.json`. |

### Area E — UI / UX & Visual Polish
- **Inspected:** All `9` feature screen files, `lib/core/theme/tokens.dart`, `lib/core/widgets/*`, `lib/core/ads/reward_gate.dart`, `DESIGN.md`, `19_colors_and_disposal.txt`.
- **Per-screen summary (`[FACT]`):**
  - **BootScreen & Offline screen (`internet_gate.dart`):** Navy `#001559` splash continuation, fade-in wordmark + progress bar; Offline screen uses theme canvas, icon badge, clear explanation, and `Try again` CTA.
  - **Home (`home_screen.dart`):** Gradient header, search pill, privacy line, `HomeSkeleton` loading state, conditional Continue card with progress ring, 2-column Popular portals grid with `Hero` monograms + `Pressable`, inline banner, Quick tools pill rail, Category list, and Legal footer.
  - **Search (`home_search_screen.dart`):** `SnapAppBar`, optional pick-mode banner, pill search field, horizontal category `ChoiceChip`s, `ListSkeleton`, `EmptyState` with `Clear search`, anchored bottom banner.
  - **Portal checklist (`portal_screen.dart`):** `SnapAppBar`, `Hero` monogram, progress bar, slot cards (`Start`/`Redo`), defensive `EmptyState`, non-affiliation note, anchored banner.
  - **Studio (`studio_editor_screen.dart`):** `SnapAppBar` with portal short-name subtitle, `_SpecCard` with verification notice, upload zone / multi-page list (`20`-page cap), PDF selectable-text / keep-original note, Name+Date slate & Clean White Paper switches, anchored CTA bar with blocking hint & live processing step labels, zero ads.
  - **Result (`verification_report_screen.dart`):** `SnapAppBar`, animated `_ResultHero` with measured before/after stats, preview card, per-check rows from `ComplianceChecker`, inline banner inside scroll area, fixed Save/Share/Vault-only bottom bar.
  - **Vault (`vault_history_screen.dart`):** `SnapAppBar` with live file-count subtitle, `EmptyState` with `Fit your first document` Home CTA, version cards with status icon + share/delete buttons + confirmation dialog, inline banner.
  - **Settings (`settings_screen.dart`):** `SnapAppBar`, Display card (`Appearance` `RadioGroup<ThemeMode>` + `High contrast` switch), Privacy card (including conditional UMP `Privacy choices`), About & legal card (disclaimer dialog, Privacy, Terms, Contact, Open-source licences).
  - **Quick tools (`quick_tool_screen.dart`):** `SnapAppBar`, numeric form with validation (`minKb < maxKb`), DPI dropdown, Continue CTA.
  - **Reward sheet (`reward_gate.dart`):** Scrollable bottom sheet with clear opt-in (`Watch ad` / `Not now`).

| ID | Severity | Area | Type | Evidence | Impact | Recommended fix |
|---|---|---|---|---|---|---|
| `AUD-E1` | Low | E | **[FACT]** | `docs/audit/evidence/19_colors_and_disposal.txt:1-8`: `5` hard-coded `Color(0x...)` values in `lib/features/`: `3` intentional navy splash values in `internet_gate.dart:125,168,178`, plus `home_screen.dart:203` (`shadowColor: const Color(0x401E293B)`) and `home_screen.dart:450` (`c.highContrast ? const Color(0xFFD1D5DB) : c.primaryWash`). Also `lib/core/widgets/skeleton.dart:40` hard-codes `const Color(0xFFD1D5DB)` in high contrast. | Minor departure from "all colours via `AppColors.of(context)`" rule. | Move the search shadow and high-contrast track/skeleton colours into `AppColors` tokens. |
| `AUD-E2` | Info | E | **[FACT]** | `DESIGN.md:49,55-58,65` specifies an interactive aspect-ratio cropper, split-slider zoomable comparison view, and `ComboPack` banner; current UI uses automatic aspect-safe crop/contain, static preview, and Portal checklists (`home_screen.dart`, `studio_editor_screen.dart`, `verification_report_screen.dart`). | `DESIGN.md` is stale relative to the shipped portal-first UI (see `AUD-M1`). | Update `DESIGN.md` to reflect the implemented Stitch Variant B portal-first design. |

### Area F — Accessibility
- **Inspected:** `lib/core/theme/app_palette.dart`, `13_contrast.txt`, `15_static_audit.txt:169-174`, `test/ui/screens_smoke_test.dart`, `test/ui/phase2_test.dart`.

| ID | Severity | Area | Type | Evidence | Impact | Recommended fix |
|---|---|---|---|---|---|---|
| `AUD-F1` | Medium | F | **[FACT]** | `docs/audit/evidence/13_contrast.txt:11,21,71`: In `AppColors.standard`, `warning` (`#B45309`) on `warningWash` (`#FDEBD3`) and `tint.amber` (`#B45309` on `#FDEBD3`) both measure `4.30:1` (`< 4.5:1` WCAG AA normal text). All pairs in `AppColors.dark` (min `6.60:1`) and `AppColors.highContrastLight` (min `9.37:1`) pass `>= 4.5:1`. | Warning hero headline (`verification_report_screen.dart:548`) and amber portal monogram (`home_screen.dart:293`) fall `0.20` below WCAG AA in light mode. | Darken `AppColors.standard.warning` and `TintKey.amber.ink` slightly (e.g., `#9A3412` on `#FDEBD3` ≥ `5.5:1`). |
| `AUD-F2` | Medium | F | **[FACT]** | `test/ui/screens_smoke_test.dart:286-317` runs `androidTapTargetGuideline`, `labeledTapTargetGuideline`, `textContrastGuideline`, and `200%` text scaling on `HomeShell` (`1` screen); `test/ui/phase2_test.dart:317-319,437-447` adds dark `textContrastGuideline` on `HomeShell` and `androidTapTargetGuideline` on `SettingsScreen` (`2` screens total). | Guideline tests cover `2` screens (`< 3`) and `200%` text scaling covers `1` screen (`< 2`); Studio, Portal, Result, Search, Vault, and QuickTools lack automated guideline/200% tests. | Expand accessibility guideline and `200%` text-scale widget tests to cover Portal, Studio, Result, Vault, and Search. |
| `AUD-F3` | Info | F | **[FACT]** | `docs/audit/evidence/15_static_audit.txt:169-174`: All `5 / 5` `IconButton` widgets in `lib/` have explicit `tooltip` labels. | Screen readers announce every icon-only button clearly. | None. |

### Area G — Performance & Reliability
- **Inspected:** `lib/main.dart`, `lib/features/gate/internet_gate.dart`, `lib/features/home/home_screen.dart`, `lib/core/utils/*`, `18_probe_tests.txt`, `19_colors_and_disposal.txt`.

| ID | Severity | Area | Type | Evidence | Impact | Recommended fix |
|---|---|---|---|---|---|---|
| `AUD-G1` | Medium | G | **[FACT]** | `lib/features/studio_editor/studio_editor_screen.dart:140-144,164-170,277-291`: `_uploads` holds up to `20` raw files (`25 MB` max each via `FileInputValidator.maxAllowedBytes`), and PDF processing builds `List<Uint8List> pages` of rasterized PNGs simultaneously in RAM before passing to `Isolate.run()`. `lib/core/utils/slate_renderer.dart:13-102` runs synchronously on the UI isolate (`dart:ui`). | **[ASSESSMENT]** Multi-page uploads of large camera photos or dense PDFs on low-RAM (`2–4 GB`) Android devices risk OOM kills. | Downscale/stream pages sequentially to temp files or cap combined upload bytes across pages; document peak RAM limits. |
| `AUD-G2` | Info | G | **[FACT]** | `docs/audit/evidence/18_probe_tests.txt`: Host-VM benchmark measured `577 ms` for `1200x1600 -> 413x531` photo (`27.5 KB`) and `495 ms` for `3`-page PDF (`74.6 KB`). On-device Android startup and processing timings were **Not verified** (no emulator run). | Host-VM timings cannot substitute for Android device benchmarks. | Measure cold-start and shrink latency on a real mid-range Android phone before production rollout. |

### Area H — Optional Device Verification
- **Status:** **Not verified — emulator run skipped.** No emulator screenshots, live share-intent test, live test-ad load, or airplane-mode toggle were captured in this session.

### Area I — Monetisation & AdMob Policy Compliance
- **Inspected:** `lib/core/ads/*`, `config/admob.prod.json`, `config/app-ads.txt`, `android/app/build.gradle.kts`, `11_merged_manifest_debug.xml`, `14_urls.txt`, `15_static_audit.txt:176-185`.

| ID | Severity | Area | Type | Evidence | Impact | Recommended fix |
|---|---|---|---|---|---|---|
| `AUD-I1` | Info | I | **[FACT]** | `15_static_audit.txt:176-185`: `AdBannerSlot` appears in `5` locations: Home (`home_screen.dart:121`, inline), Search (`home_search_screen.dart:113`, anchored), Portal (`portal_screen.dart:41`, anchored), Vault (`vault_history_screen.dart:131`, inline), Result (`verification_report_screen.dart:359`, inline inside `ListView`, separated from bottom-bar Save/Share). `0` ads in `studio_editor_screen.dart`. Rewarded ads use opt-in `RewardGate` (`reward_gate.dart:26-72`) with `unlockedNoAd` fallback (`admob_controller.dart:64-74`), offline block, `1` ad per file, and Vault re-share gating (`vault_history_screen.dart:31-35`). Interstitial cap is `1` per `2` exports + `90 s` cooldown (`admob_controller.dart:12-13,44-55`), triggered only on leaving Result after export (`verification_report_screen.dart:255-261`). UMP consent + `DELAY_APP_MEASUREMENT_INIT=true` (`AndroidManifest.xml:18-20`) + `Privacy choices` (`settings_screen.dart:111-128`). `app-ads.txt` is live (`14_urls.txt:37-40`: `200 OK`, `google.com, pub-4491880979711157, DIRECT, f08c47fec0942fa0`). | Technical AdMob/UMP implementation is well-structured and adheres to opt-in rewarded, fair no-fill, and non-intrusive placement best practices. | Keep as-is; add test device ID before testing production builds. |
| `AUD-I2` | Low | I | **[ASSESSMENT]** | Based on `reward_gate.dart:26-72`, `verification_report_screen.dart:158-216`, `vault_history_screen.dart:31-35`: every Save/Share of a new file requires watching a rewarded ad (with a clear opt-in modal, `"Not now"` dismissal, and free no-fill fallback). From training knowledge – verify against Google AdMob Rewarded Ads policy: rewarded ads are designed as opt-in value exchanges, and requiring one with an explicit opt-in dialog and free no-fill fallback is commonly accepted, though strict gating of *every* core utility export carries moderate user-friction / review-scrutiny risk if reviewers perceive the choice as coercive. | Could trigger user complaints (low ratings) or reviewer questions during AdMob review. | Monitor AdMob review and user feedback; ensure the `"Keep in Vault only"` free path and `"Not now"` button remain prominent. |

### Area J — Privacy & Security
- **Inspected:** `11_merged_manifest_debug.xml`, `16_manifest_merger_report.txt`, `17_permission_origins.txt`, `MainActivity.kt`, `share_intake.dart`, `vault_store.dart`, `verification_report_screen.dart`, `vault_history_screen.dart`, `website/snapspec/privacy.html`, `15_static_audit.txt:187-209`.
- **Merged manifest permissions (`11_merged_manifest_debug.xml` + `17_permission_origins.txt`):**
  1. `android.permission.INTERNET` — app manifest (`:3`); needed for AdMob & connectivity gate.
  2. `android.permission.ACCESS_NETWORK_STATE` — app manifest (`:4`) + `play-services-ads-api:25.5.0`; needed for AdMob.
  3. `android.permission.WRITE_EXTERNAL_STORAGE` (`maxSdkVersion="29"`) — app manifest (`:6`); scoped legacy Gallery save via `gal` on Android ≤ 10.
  4. `com.google.android.gms.permission.AD_ID` — `play-services-ads-api:25.5.0`; needed for AdMob advertising ID.
  5. `android.permission.ACCESS_ADSERVICES_AD_ID`, `ACCESS_ADSERVICES_ATTRIBUTION`, `ACCESS_ADSERVICES_TOPICS` — `play-services-ads-api:25.5.0`; Android Privacy Sandbox AdServices permissions added by Google Mobile Ads SDK.
  6. `android.permission.WAKE_LOCK` — `play-services-measurement-sdk-api:20.1.2` + `androidx.work:work-runtime:2.7.0`.
  7. `android.permission.FOREGROUND_SERVICE` — `androidx.work:work-runtime:2.7.0` (pulled in transitively by AdMob SDK).
  8. `com.suvraneel.snapspec.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` — `androidx.core:core:1.18.0` (standard AndroidX signature permission).
  *(Note: `RECEIVE_BOOT_COMPLETED` from `work-runtime` was already rejected by `play-services-ads-api` manifest merge rules, `17_permission_origins.txt:59-65`.)*

| ID | Severity | Area | Type | Evidence | Impact | Recommended fix |
|---|---|---|---|---|---|---|
| `AUD-J1` | High | J | **[FACT]** | `11_merged_manifest_debug.xml:84-85` & `17_permission_origins.txt:66-79`: `android.permission.FOREGROUND_SERVICE` and `android.permission.WAKE_LOCK` are merged from `androidx.work:work-runtime:2.7.0` (and `play-services-measurement-sdk-api:20.1.2`). The app runs no foreground service. | **[ASSESSMENT]** On `targetSdk 36`, Play Console reviews apps requesting `FOREGROUND_SERVICE` (from training knowledge – verify against Google Play Foreground Service Permissions policy) and may require declaration or reject if unused. | Strip `FOREGROUND_SERVICE` with `tools:node="remove"` in `AndroidManifest.xml` (and verify AdMob SDK works cleanly on device) or document why `work-runtime` requires it. |
| `AUD-J2` | Low | J | **[FACT]** | `MainActivity.kt:65-88` only deletes `cacheDir/shared` on the *next* share and does not delete a partially written file if `total > MAX_BYTES` throws at line `83`; `lib/core/share_intake.dart:39-42` never deletes cached shared files after reading; `verification_report_screen.dart:202-204` and `vault_history_screen.dart:42-45` write share files to `getTemporaryDirectory()` and never delete them. | Sensitive ID/exam photos linger in app cache directories until OS cache eviction or uninstall. | Delete `target` in `catch` when `MAX_BYTES` is exceeded, delete `cacheDir/shared` after `ShareIntake._read`, and clean stale temp share files on startup. |
| `AUD-J3` | Low | J | **[FACT]** | `website/snapspec/privacy.html:33`: `"Settings: your display setting (high contrast) is stored on your device."` vs `lib/main.dart:146-163`: `settings.json` now stores both `high_contrast` and `theme_mode` (`system`/`light`/`dark`). | Minor factual mismatch (`1` mismatch) between live privacy policy and Phase 2 code. | Update `website/snapspec/privacy.html:33` to say `"your display settings (theme and high contrast)"` and redeploy `website/`. |
| `AUD-J4` | Info | J | **[FACT]** | `15_static_audit.txt:188-209`: `android/key.properties` and `android/upload-keystore.jks` are verified git-ignored (`android/.gitignore:14,16`); `0` real secrets found in repo scan (`4` benign template/Gradle lines); `website/` contains only `9` public static HTML/CSS/PNG/`app-ads.txt` files. | Good secret hygiene and clean static website repo. | None. |

### Area K — Legal & Google Play Policy Content
- **Inspected:** `lib/core/legal.dart`, `website/snapspec/{privacy,terms,disclaimer}.html`, `14_urls.txt`, `15_static_audit.txt:211-215`.

| ID | Severity | Area | Type | Evidence | Impact | Recommended fix |
|---|---|---|---|---|---|---|
| `AUD-K1` | High | K | **[FACT]** | `15_static_audit.txt:211-215`: `store_assets/play_icon_512.png` (`512x512 px`) and `store_assets/feature_graphic_1024x500.png` (`1024x500 px`) exist with exact Play Store dimensions, but there are `0` phone screenshot files and `0` prepared Play Store listing copy files in the repo. | Blocks Store listing upload and review (especially non-affiliation disclaimer verification in Play listing copy). | Capture ≥ `2` (ideally `4–8`) phone screenshots and draft `store_assets/play_listing.md` (title ≤ `30` chars, short ≤ `80`, full ≤ `4000` with explicit non-affiliation disclaimer). |
| `AUD-K2` | Info | K | **[FACT]** | `14_urls.txt:1-36`: `privacy.html` (`200 OK`), `terms.html` (`200 OK`), `disclaimer.html` (`200 OK`). Non-affiliation disclaimer is shown in Home footer (`home_screen.dart:763`), Portal note (`portal_screen.dart:131`), Settings (`settings_screen.dart:133-157`), and `disclaimer.html:23`. `terms.html:58` states Indian governing law; `privacy.html:66` states not directed at children under `13`; `legal.dart:32-41` & `disclaimer.html:35-46` link `8` official HTTPS portal websites; contact `psuvraneel@gmail.com` appears on all pages. | Strong legal & government-information policy foundation. | Have a qualified legal reviewer check the policy text before Production launch. |

### Area L — Testing Quality
- **Inspected:** `04_test.txt`, `10_coverage.txt`, `15_static_audit.txt:218-229`.

| ID | Severity | Area | Type | Evidence | Impact | Recommended fix |
|---|---|---|---|---|---|---|
| `AUD-L1` | Low | L | **[FACT]** | `15_static_audit.txt:218-229`: `73` tests across `11` files (`shrink_engine_test.dart`: `13`, `phase2_test.dart`: `11`, `regression_audit_test.dart`: `9`, `screens_smoke_test.dart`: `9`, `honest_claims_test.dart`: `8`, `ads_and_online_test.dart`: `7`, `critical_fixes_test.dart`: `6`, `vault_persistence_test.dart`: `4`, `legal_test.dart`: `3`, `polish_test.dart`: `2`, `admob_config_test.dart`: `1`). Line coverage is `82.64%` (`2433 / 2944` lines in `10_coverage.txt:44`). However, `5` `Future.delayed` real-time polling sleeps exist (`screens_smoke_test.dart`: `3`; `phase2_test.dart`: `2`), and `ad_service.dart` (`8.18%`), `ad_banner.dart` (`18.03%`), `legal.dart` (`0.00%`), `pdf_rasterizer.dart` (`0.00%`) have low coverage (`10_coverage.txt:2-3,8,19`). | **[ASSESSMENT]** Polling with `Future.delayed` can become flaky under heavy CI CPU load; low coverage on `ad_service.dart`/`pdf_rasterizer.dart` leaves real platform glue untested. | Replace polling delays with injectable `Completer`/in-memory `SettingsStore` hooks where feasible and add device integration tests for `GoogleAdService` and `PdfRasterizer`. |

### Area M — Documentation & Process
- **Inspected:** `08_git_log.txt`, `09_git_status.txt`, `README.md`, `HANDOFF.md`, `DESIGN.md`, `GEMINI.md`.

| ID | Severity | Area | Type | Evidence | Impact | Recommended fix |
|---|---|---|---|---|---|---|
| `AUD-M1` | Low | M | **[FACT]** | `README.md:11,15-16,22` still references deleted/non-existent `isar_service.dart`, `app_{en,bn,hi}.arb`, `ComboPackScreen`, and `"4,000 ms offline fallback"` (actual timeout is `8 s` in `admob_controller.dart:11` and app is online-only). `GEMINI.md:9,28,33,38-39` references old package `com.suvraneel.documentshrinking`, Isar, Hindi/Bengali l10n, and Supabase cloud sync. `DESIGN.md:49,55-58,65` references unimplemented `ComboPack`, interactive cropper, and split-slider preview. `HANDOFF.md` is accurate for active modules (`73` tests, git status, Phase 2) but omits dead files `auth_service.dart` and `audit_logger.dart`. | Stale top-level docs mislead new contributors or agents reading `README.md`/`DESIGN.md`/`GEMINI.md`. | Rewrite `README.md` for SnapSpec as built and archive or remove legacy Stage 1–5 starter docs (`GEMINI.md`, old `DESIGN.md` sections). |
| `AUD-M2` | Info | M | **[FACT]** | `08_git_log.txt:1-7`: App is under git version control (`7` clean, atomic commits from `87a4363` baseline through Phase 2 `b088df1`). | Good commit discipline and traceability. | Push `main` commits to remote after resolving audit items. |

---

## 4. Score 1 — App Quality Score (100 points)

| # | Category (Max) | Criterion (Max) | Awarded | Evidence IDs / Source | Note |
|---|---|---|---:|---|---|
| 1 | Build health (10) | Analyzer clean (3) | 3 | `AUD-A5`, `02_analyze.txt:67` | `No issues found!` |
| | | Formatter clean (1) | 1 | `AUD-A5`, `03_format.txt:1` | `0 changed` |
| | | All tests pass (3) | 3 | `AUD-A5`, `04_test.txt` | `73 / 73` passed |
| | | Debug build succeeds (1) | 1 | `AUD-A5`, `07_debug_build.txt:2` | Debug x64 APK built |
| | | No unused deps (1; 0 if any) | 0 | `AUD-A1`, `15_static_audit.txt:5,7,17` | `3` direct unused + `1` dead-only + `build_runner` |
| | | No discontinued deps (1) | 0 | `AUD-A2`, `05_outdated.txt:100-107` | `4` discontinued transitive packages |
| 2 | Engine correctness (14) | Aspect crop (2) | 2 | `critical_fixes_test.dart:31-51` | Verified by `CRIT-1` |
| | | Contain mode (1) | 1 | `critical_fixes_test.dart:53-72` | Verified by `CRIT-1` |
| | | Exact px + KB window + DPI (3) | 3 | `shrink_engine_test.dart:151-220`, `honest_claims_test.dart:50-65`, `regression_audit_test.dart:83-107` | Verified |
| | | Slate below photo + Unicode (2) | 2 | `critical_fixes_test.dart:75-133`, `honest_claims_test.dart:148-176` | Verified by `CRIT-2`, `CRIT-3`, `HONEST-5` |
| | | PDF multi-page + min-KB (2) | 2 | `critical_fixes_test.dart:135-151`, `honest_claims_test.dart:82-89`, `shrink_engine_test.dart:222-258` | Verified |
| | | Keep-original PDF (1) | 1 | `honest_claims_test.dart:92-114` | Verified by `HONEST-2` |
| | | Compliance checker catches wrong px & fake PDF (2) | 2 | `honest_claims_test.dart:67-80`, `18_probe_tests.txt` (`PROBE-3`) | Verified |
| | | File validation limits (1) | 1 | `shrink_engine_test.dart:58-129`, `regression_audit_test.dart:236-263`, `18_probe_tests.txt` (`PROBE-1`, `PROBE-2`) | Verified |
| 3 | Code quality & architecture (10) | Clear layering matching HANDOFF (2) | 2 | `HANDOFF.md`, `15_static_audit.txt:54-96` | Clean `core/`/`features/`/`models/`/`l10n/` layering |
| | | No dead code (2; −1/dead class, min 0) | 0 | `AUD-B1`, `15_static_audit.txt:21-51` | `4` dead classes (`AuthService`, `AuthSession`, `AuditLogger`, `UserPreference`) |
| | | No swallowed exceptions hiding user-visible failures (2; −0.5 each) | 1 | `AUD-B4`, `15_static_audit.txt:120,122-123` | `−0.5` hidden `loadVault()` failures; `−0.5` silently dropped corrupt PDF pages |
| | | No file > 700 lines (1) | 0 | `AUD-B2`, `15_static_audit.txt:55-56` | `studio_editor_screen.dart` (`914`), `home_screen.dart` (`796`) |
| | | Consistent state management (1) | 1 | `lib/core/providers.dart`, `document_repository.dart` | Riverpod + `ListenableBuilder` |
| | | No duplicated helpers (1) | 0 | `AUD-B3`, `15_static_audit.txt:98-108` | `_shortSlot` & date formatters duplicated |
| | | Disposal of controllers/timers (1) | 1 | `AUD-B5`, `19_colors_and_disposal.txt` | All widget controllers/timers/ads disposed |
| 4 | Test quality (8) | Line coverage ≥ 70% (3) | 3 | `AUD-L1`, `10_coverage.txt:44` | `82.64%` (`2433 / 2944`) |
| | | Every screen has ≥ 1 widget test (2) | 2 | `04_test.txt`, `15_static_audit.txt:218-229` | All `10` screens/states covered |
| | | Critical flows tested (2) | 2 | `ADS-1..5`, `HONEST-4`, `VAULT-1..4` | Save/reward, offline, share-pick, vault persistence |
| | | No real-time sleeps in tests (1) | 0 | `AUD-L1`, `15_static_audit.txt:227,229` | `5` `Future.delayed` calls in `screens_smoke_test.dart` & `phase2_test.dart` |
| 5 | UI/UX & visual consistency (14) | Every screen has loading/empty/error state (3) | 3 | Area E inspection | Skeletons, `EmptyState`, SnackBars, validation |
| | | Consistent tokens (3) | 3 | `lib/core/theme/tokens.dart`, `main.dart` | `Space`, `Radii`, `AppText` applied everywhere |
| | | No hard-coded colours in features (2) | 0 | `AUD-E1`, `19_colors_and_disposal.txt:1-8` | `2` non-splash `Color(0x...)` in `home_screen.dart` (+ `3` splash) |
| | | Copy clear, no jargon/placeholder (2) | 2 | Area E inspection | Plain, honest English copy |
| | | Consistent headers (2) | 2 | `page_header.dart`, `phase2_test.dart` | `SnapAppBar` on all `7` secondary screens |
| | | Motion/feedback purposeful (2) | 2 | `main.dart`, `pressable.dart`, `home_screen.dart`, `verification_report_screen.dart` | Transitions, `Hero`, `Pressable`, haptics, progress animations |
| 6 | Accessibility (8) | Guideline tests pass & cover ≥ 3 screens (3) | 0 | `AUD-F2`, `screens_smoke_test.dart:286-300`, `phase2_test.dart:317-319,437-447` | Only `2` screens covered (`HomeShell`, `SettingsScreen`) |
| | | All token contrast pairs ≥ 4.5:1 (2; −0.5/pair) | 1 | `AUD-F1`, `13_contrast.txt:11,21,71` | `2` failing pairs (`4.30:1`) in `AppColors.standard`; `0` in dark/HC |
| | | Icon-only buttons labelled (1) | 1 | `AUD-F3`, `15_static_audit.txt:169-174` | `5 / 5` `IconButton`s have tooltips |
| | | 200% text-scale test on ≥ 2 screens (1) | 0 | `AUD-F2`, `screens_smoke_test.dart:302-317` | Only `1` screen (`HomeShell`) tested |
| | | High contrast/dark use theme colours everywhere (1) | 0 | `AUD-E1`, `19_colors_and_disposal.txt:7-8`, `skeleton.dart:40` | Hard-coded `#D1D5DB` and `#401E293B` remain |
| 7 | Performance & reliability (6) | Nothing blocks first frame (2) | 2 | `main.dart:29-39`, `internet_gate.dart:84`, `home_screen.dart:37-46` | Async seed & background ad init |
| | | Heavy image/PDF work off UI isolate (2) | 2 | `binary_kb_compressor.dart:101`, `pdf_shrinker.dart:67` | Both run inside `Isolate.run()` |
| | | Documented memory limits enforced (1) | 1 | `file_validator.dart:19`, `MainActivity.kt:106-107`, `pdf_rasterizer.dart:12`, `18_probe_tests.txt` | `25 MB` & `20` pages enforced |
| | | Measured startup/processing timing evidence (1) | 0 | `AUD-G2` | **Not verified** — no on-device Android timing run |
| 8 | Security & privacy (10) | Every permission justified (2) | 0 | `AUD-J1`, `11_merged_manifest_debug.xml:84-85`, `17_permission_origins.txt:66-79` | `FOREGROUND_SERVICE` & `WAKE_LOCK` from `work-runtime` unused by app |
| | | Exported intent input validated/limited (2) | 2 | `MainActivity.kt:70-88,106-107`, `studio_editor_screen.dart:112-125` | `20` files, `25 MB`, safe filename, magic-byte check |
| | | No secrets committed / signing ignored (2) | 2 | `AUD-J4`, `15_static_audit.txt:188-198` | Both signing files git-ignored; `0` secrets |
| | | Temp/cache files cleaned (1) | 0 | `AUD-J2`, `MainActivity.kt:65-88`, `verification_report_screen.dart:202-204` | Share temp files & failed oversized copies not cleaned |
| | | Privacy policy matches code (3; −1/mismatch) | 2 | `AUD-J3`, `website/snapspec/privacy.html:33`, `lib/main.dart:146-163` | `1` mismatch (`theme_mode` not listed alongside high contrast) |
| 9 | Monetisation & ad policy (10) | No ads in Studio / near Save-Share (2) | 2 | `AUD-I1`, `15_static_audit.txt:176-185` | Verified |
| | | Rewarded strictly opt-in + no-fill fallback (2) | 2 | `AUD-I1`, `reward_gate.dart`, `admob_controller.dart:64-74` | Verified by `ADS-2`, `ADS-3`, `TC-4.1` |
| | | Interstitial capped, not on open/exit (2) | 2 | `AUD-I1`, `admob_controller.dart:44-55`, `verification_report_screen.dart:255-261` | Verified by `ADS-6`, `TC-4.2` |
| | | UMP consent + privacy options (2) | 2 | `AUD-I1`, `ad_service.dart:74-90,198-211`, `AndroidManifest.xml:18-20` | Verified |
| | | Release real IDs, debug test IDs, guard present (2) | 2 | `AUD-I1`, `build.gradle.kts:32-39,79-83,138-150`, `11_merged_manifest_debug.xml:105-107`, `ADMOB-1`, `ADS-7` | Verified |
| 10 | Legal & content (5) | Non-affiliation disclaimer in app + web (2) | 2 | `AUD-K2`, `legal.dart`, `disclaimer.html`, `14_urls.txt:25-35` | Live HTTP `200` + `3` in-app locations |
| | | Privacy + terms live with contact (2) | 2 | `AUD-K2`, `14_urls.txt:1-24`, `privacy.html:80-82`, `terms.html:60-61` | Live HTTP `200` + contact email |
| | | Official sources linked (1) | 1 | `AUD-K2`, `legal.dart:32-41`, `disclaimer.html:35-46` | `8` official HTTPS portals |
| 11 | Data quality (5) | No structural errors in presets (2) | 2 | `AUD-D1`, `12_presets.txt:10-13` | `0` structural errors in `156` presets |
| | | Photo orientation sane (1) | 1 | `AUD-D1`, `12_presets.txt:17-24` | `0` landscape photo slots |
| | | Presets with source + `last_verified` (2) | 0 | `AUD-D1`, `12_presets.txt:26-27` | `0 / 156` (`0%`) |

**Arithmetic:** `8 + 14 + 5 + 7 + 12 + 2 + 5 + 6 + 10 + 5 + 3 = 77 / 100` (**Good**).  
**Verification coverage:** `99 / 100 = 99%` (`1` point unverified: Cat 7 on-device startup/processing timing).

---

## 5. Score 2 — Play Store Readiness Score (100 points)

### Blockers Check (any FAIL caps score at `49` and verdict `"Not ready"`)

| Blocker | Result | Evidence |
|---|---|---|
| Release signing configured (`key.properties` exists + git-ignored + Gradle config) | **PASS** | `15_static_audit.txt:188-191`; `android/app/build.gradle.kts:17-28,67-76,127-135` (`key.properties` never opened) |
| `targetSdk` meets Google Play minimum for new apps | **PASS** | `android/app/build.gradle.kts:58`, `11_merged_manifest_debug.xml:9`: `targetSdk = 36` (Android `16`; from training knowledge – verify: meets API `35` Aug 2025 & API `36` Aug 2026 Play minimums) |
| App builds (debug proxy; release artifact unverified) | **PASS** | `07_debug_build.txt:2` (`√ Built build\app\outputs\flutter-apk\app-debug.apk`) |
| Privacy policy URL live (HTTP `200`) | **PASS** | `14_urls.txt:1-3` (`200 OK`) |
| No ads/consent policy violation found in Section I | **PASS** | `AUD-I1` (opt-in rewarded, fair no-fill, UMP consent, `DELAY_APP_MEASUREMENT_INIT=true`, no Studio/Save-adjacent banners) |
| Data-safety-relevant behaviour disclosed in privacy policy | **PASS** | `website/snapspec/privacy.html:27-45` discloses on-device file processing & Google AdMob Ad ID/device/IP/diagnostic collection |

**Blockers failed:** `0 / 6` (no cap applied).

### Readiness Scoring Table

| Part | Item (Max) | Awarded | Evidence / Status |
|---|---|---:|---|
| Repo (70) | `targetSdk`/`compileSdk` current (6) | 6 | `build.gradle.kts:43,58`: `36` / `36` |
| | AAB-capable release config + signing guard (6) | 6 | `build.gradle.kts:67-99,127-151`; `15_static_audit.txt:188-191` |
| | `versionCode`/`versionName` set (3) | 3 | `pubspec.yaml:4` (`1.0.0+1`); `11_merged_manifest_debug.xml:4-5` |
| | R8/minify enabled with sane proguard rules (4) | 0 | `AUD-A4`: `proguard-rules.pro:29` has blanket `-dontwarn **`; release R8 build **Not verified** |
| | Adaptive icon + legacy icons present (4) | 4 | `mipmap-anydpi-v26/ic_launcher.xml`, `values/ic_launcher_background.xml`, all `5` densities present |
| | App label final (2) | 2 | `AndroidManifest.xml:9`: `SnapSpec: Photo & PDF Tools` |
| | Play icon `512×512` PNG in `store_assets/` (3) | 3 | `15_static_audit.txt:213`: `play_icon_512.png` (`512x512 px`) |
| | Feature graphic `1024×500` (3) | 3 | `15_static_audit.txt:212`: `feature_graphic_1024x500.png` (`1024x500 px`) |
| | Phone screenshots in repo (`>= 2`) (4) | 0 | `AUD-K1`, `15_static_audit.txt:214`: `0` files |
| | Store listing text prepared in repo (5) | 0 | `AUD-K1`, `15_static_audit.txt:215`: `0` files |
| | Privacy URL live (4) | 4 | `14_urls.txt:1-3`: HTTP `200 OK` |
| | Terms URL live (2) | 2 | `14_urls.txt:13-15`: HTTP `200 OK` |
| | `app-ads.txt` live + correct publisher (4) | 4 | `14_urls.txt:37-40`: HTTP `200 OK`, `pub-4491880979711157, DIRECT, f08c47fec0942fa0` |
| | Permissions minimal & justified (5) | 0 | `AUD-J1`, `17_permission_origins.txt:66-79`: transitive `FOREGROUND_SERVICE` & `WAKE_LOCK` |
| | No debug-only code paths in release (3) | 3 | `admob_controller.dart:10,18-19`; `build.gradle.kts:138-150` |
| | Crash/ANR risk review clean (4) | 0 | **Not verified** (no release R8 build or device run) + `AUD-G1` multi-page RAM risk |
| | AdMob real IDs wired (4) | 4 | `config/admob.prod.json`, `build.gradle.kts:33-39,83,138-150`, `ADMOB-1` |
| | Content suitable for `18+` audience setting (2) | 2 | Utility for exams/govt IDs; `privacy.html:66` (`not directed at children under 13`) |
| | License notices (OFL font) (2) | 2 | `assets/fonts/PlusJakartaSans/OFL.txt`, `main.dart:18-28`, `settings_screen.dart:177-185`, `phase2_test.dart` |
| Owner (30) | AdMob payment profile complete (5) | 0 | Owner action – unverified |
| | Own device registered as AdMob test device (3) | 0 | Owner action – unverified |
| | Data safety form completed (5) | 0 | Owner action – unverified |
| | Content rating questionnaire (3) | 0 | Owner action – unverified |
| | Target audience set (3) | 0 | Owner action – unverified |
| | Ads declaration (2) | 0 | Owner action – unverified |
| | Store listing + screenshots uploaded (4) | 0 | Owner action – unverified |
| | Internal test track created (2) | 0 | Owner action – unverified |
| | Closed test with `>= 12` testers for `14` days (3) | 0 | Owner action – unverified |

**Arithmetic:**  
- Repo subtotal: `6 + 6 + 3 + 0 + 4 + 2 + 3 + 3 + 0 + 0 + 4 + 2 + 4 + 0 + 3 + 0 + 4 + 2 + 2 = 48 / 70`  
- Owner/Console subtotal: `0 / 30`  
- **Play Store Readiness Score = `48 + 0 = 48 / 100`**  
- **Verification coverage:** `62 / 100 = 62%` (`38` points unverified: `30` Owner/Console + `4` R8 release build + `4` crash/ANR device review).

**Verdict:** **Ready for Internal testing** (after replacing `-dontwarn **` and verifying a release AAB build on a device).  
**Exact items preventing Closed testing & Production:**
1. Remove `-dontwarn **`, run `scripts/build_release.ps1`, and smoke-test the signed release build on a physical/emulated Android device (`AUD-A4`, `AUD-G1`).
2. Strip or justify `FOREGROUND_SERVICE` permission (`AUD-J1`) and remove unused plugins/activities (`AUD-A1`).
3. Create ≥ `2` phone screenshots and Play Store listing copy with the non-affiliation disclaimer (`AUD-K1`).
4. Complete all `9` Owner/Console items (`30` points) in AdMob and Google Play Console, including `>= 12` testers × `14` days for Closed testing (personal Play account).

---

## 6. Not Verified List

| Score & Criterion | Points | Reason Not Verified | What Is Needed to Verify |
|---|---:|---|---|
| Score 1, Cat 7: Measured startup/processing timing evidence | 1 | Emulator/device run skipped (Section H). Host-VM timing (`577 ms` photo, `495 ms` PDF) does not measure Android cold start or device CPU. | Run debug/profile/release APK on a real or emulated Android device and record cold-start and shrink timings. |
| Score 2, Repo: R8/minify + sane ProGuard rules (runtime output) | 4 | Release build not run per audit safety rule (also fails statically due to `-dontwarn **`). | Remove `-dontwarn **`, run `scripts/build_release.ps1`, inspect R8 mapping/warnings, and test the release AAB/APK on a device. |
| Score 2, Repo: Crash/ANR risk review clean | 4 | No release/device smoke run performed; multi-page memory stress (`20` pages) not measured on device. | Install release build on a `2–4 GB` RAM Android device/emulator and test boot, share intake, 20-page PDF, rewarded ad, and airplane-mode recovery. |
| Score 2, Owner/Console: All `9` console items | 30 | Requires owner login to AdMob and Google Play Console. | Owner completes each console checklist item and provides confirmation/screenshots. |

---

## 7. Prioritised Action Plan

### High Priority
1. **Fix ProGuard rules & verify release AAB on device (`AUD-A4`, `AUD-G1`)** — Remove `-dontwarn **` and unused `flutter_image_compress` rules from `proguard-rules.pro`, cap multi-page PDF peak RAM, run `scripts/build_release.ps1`, and smoke-test on Android (`+1` Score 1 timing, `+8` Score 2 R8 + crash/ANR).
2. **Audit/strip `FOREGROUND_SERVICE` & remove unused dependencies (`AUD-J1`, `AUD-A1`, `AUD-A2`)** — Remove `flutter_image_compress`, `image_cropper`, `in_app_review`, `flutter_secure_storage`, `build_runner`, dead `UCropActivity`, and test removing `FOREGROUND_SERVICE` via `tools:node="remove"` (`+4` Score 1: `2` build health + `2` permissions; `+5` Score 2 permissions).
3. **Prepare Play Store screenshots & listing copy (`AUD-K1`)** — Capture `4–8` phone screenshots (light & dark) and write `store_assets/play_listing.md` with the non-affiliation disclaimer (`+9` Score 2).
4. **Verify top portal presets against official notices (`AUD-D1`)** — Populate `source_url` and `last_verified` for at least `30%` (ideally `>= 80%`) of presets (`+1` to `+2` Score 1).
5. **Complete Owner/Console items** — AdMob payment profile, test device, Play Data safety, content rating, `18+` audience, ads declaration, upload listing/screenshots, Internal → Closed testing (`+30` Score 2).

### Medium Priority
6. **Expand accessibility guideline & `200%` text-scale tests + fix light amber contrast (`AUD-F1`, `AUD-F2`, `AUD-E1`)** — Darken `AppColors.standard.warning` & `TintKey.amber.ink` to `>= 4.5:1`, move remaining `2` hard-coded `Color(0x...)` in `home_screen.dart` + `skeleton.dart` into `AppColors`, and run guideline/`200%` tests on `>= 3` screens (`+8` Score 1: `6` accessibility + `2` UI/UX).
7. **Remove dead starter code & fix swallowed Vault/PDF errors (`AUD-B1`, `AUD-B4`)** — Delete `auth_service.dart`, `audit_logger.dart`, `AuditLog`, `UserPreference`, `supabase/`; show user notice on Vault load failure or corrupt PDF page (`+3` Score 1).
8. **Update CI workflow (`AUD-A3`)** — Bump `.github/workflows/ci_release.yml` to Flutter `3.41.x` and `dart format ... lib test tool`.
9. **Clean temporary share/cache files & update `privacy.html` (`AUD-J2`, `AUD-J3`)** — Clean `cacheDir/shared` & temp share outputs; mention theme preference in `website/snapspec/privacy.html:33` (`+2` Score 1).

### Low Priority
10. **Refactor oversized files, deduplicate helpers, remove test polling sleeps, refresh stale docs (`AUD-B2`, `AUD-B3`, `AUD-B5`, `AUD-L1`, `AUD-M1`)** — Split `studio_editor_screen.dart` (`914` lines) and `home_screen.dart` (`796` lines), share `_shortSlot`/date formatters, replace `Future.delayed` in tests, update `README.md`/`DESIGN.md` (`+3` Score 1).

---

## 8. Probe Tests

| File | Tests | Purpose | Result | Deleted? |
|---|---|---|---|---|
| `test/zz_audit_engine_probe_test.dart` | `PROBE-1`, `PROBE-2`, `PROBE-3`, `PROBE-4` | Verified `PdfRasterizer.maxPages == 20` & encrypted-PDF rejection; `StudioEditorScreen` 20-page upload cap with 25 inputs; `ComplianceChecker` rejecting non-JPEG bytes on a photo preset; host-VM timing benchmark (`577 ms` photo, `495 ms` 3-page PDF). | **4 / 4 passed** (`docs/audit/evidence/18_probe_tests.txt`) | **Yes — deleted** (`Test-Path` returned `False`) |

---

## 9. Appendix A — Claims Ledger

| Claim / Number | Value | Source |
|---|---|---|
| App version | `1.0.0+1` (`versionCode=1`, `versionName=1.0.0`) | `pubspec.yaml:4`; `docs/audit/evidence/11_merged_manifest_debug.xml:4-5` |
| Flutter / Dart version | `3.41.6` / `3.11.4` | `docs/audit/evidence/00_flutter_version.txt:1,4` |
| JDK version used for debug build | `17` (`jdk-17.0.18.8-hotspot`) | Setup environment (`$env:JAVA_HOME`); `android/app/build.gradle.kts:47-48` |
| Analyzer issues | `0` (`No issues found!`) | `docs/audit/evidence/02_analyze.txt:67` |
| Formatted files / changed | `54` files / `0` changed | `docs/audit/evidence/03_format.txt:1` |
| Total automated tests passing | `73` (`73 / 73` across `11` test files) | `docs/audit/evidence/04_test.txt` tail; `docs/audit/evidence/15_static_audit.txt:218-229` |
| Per-file test counts | `13, 11, 9, 9, 8, 7, 6, 4, 3, 2, 1` | `docs/audit/evidence/15_static_audit.txt:219-229` |
| Total line coverage | `82.64%` (`2433 / 2944` lines across `41` files) | `docs/audit/evidence/10_coverage.txt:44` |
| Uninstrumented files in `lib/` | `1` (`lib/core/theme/tokens.dart`, `104` lines) | `docs/audit/evidence/10_coverage.txt:45-46` |
| Low-coverage files (`ad_service`, `ad_banner`, `legal`, `pdf_rasterizer`) | `8.18%`, `18.03%`, `0.00%`, `0.00%` | `docs/audit/evidence/10_coverage.txt:2-3,8,19` |
| Unused direct runtime dependencies (`0` imports in `lib/`) | `3` (`flutter_image_compress`, `image_cropper`, `in_app_review`) | `docs/audit/evidence/15_static_audit.txt:5,7,17` |
| Dead-code-only direct dependency | `1` (`flutter_secure_storage`, `1` import in `auth_service.dart`) | `docs/audit/evidence/15_static_audit.txt:14`; `lib/core/security/auth_service.dart:1` |
| Unused dev dependency | `1` (`build_runner`) | `pubspec.yaml:39` |
| Discontinued transitive dependencies | `4` (`flutter_secure_storage_macos`, `js`, `build_resolvers`, `build_runner_core`) | `docs/audit/evidence/05_outdated.txt:42,52,88-89,100-107` |
| Android `minSdk` / `targetSdk` / `compileSdk` | `24` / `36` / `36` | `android/app/build.gradle.kts:43,57-58`; `11_merged_manifest_debug.xml:8-9` |
| CI configured Flutter version | `3.27.x` | `.github/workflows/ci_release.yml:16` |
| Debug x64 APK size | `114392413` bytes (`109.09 MB`) | `docs/audit/evidence/15_static_audit.txt:216` |
| Dead classes in `lib/` | `4` (`AuthService`, `AuthSession`, `AuditLogger`, `UserPreference`) + `AuditLog` | `docs/audit/evidence/15_static_audit.txt:21-51` |
| Files exceeding `700` lines | `2` (`studio_editor_screen.dart`: `914`; `home_screen.dart`: `796`) | `docs/audit/evidence/15_static_audit.txt:55-56` |
| Hard-coded `Color(0x...)` in `lib/features/` | `5` total (`3` in `BootScreen`, `2` in `home_screen.dart`) | `docs/audit/evidence/19_colors_and_disposal.txt:1-8` |
| `IconButton` widgets & tooltip coverage | `5 / 5` labelled | `docs/audit/evidence/15_static_audit.txt:169-174` |
| `AdBannerSlot` placements | `5` (`0` in Studio) | `docs/audit/evidence/15_static_audit.txt:176-185` |
| Interstitial frequency cap | `1` per `2` exports, `90 s` cooldown; `8 s` ad load timeout | `lib/core/ads/admob_controller.dart:11-13` |
| Memory / intake caps | `25 MB` max file, `20` max pages / shared files | `lib/core/security/file_validator.dart:19`; `MainActivity.kt:106-107`; `lib/core/utils/pdf_rasterizer.dart:12` |
| Total presets / distinct portals | `156` presets / `52` portals | `docs/audit/evidence/12_presets.txt:1-2` |
| Per-category preset counts | `Exams: 78`, `Banking: 40`, `University: 24`, `Govt_ID: 14` | `docs/audit/evidence/12_presets.txt:4-8` |
| Preset structural error counts | `0` duplicates, `0` `min>=max`, `0` non-positive dims, `0` implausible DPI (`150, 200, 300`) | `docs/audit/evidence/12_presets.txt:10-14` |
| Photo slot orientation counts | `51` photo slots (`44` portrait, `7` square, `0` landscape `h<w`) | `docs/audit/evidence/12_presets.txt:17-24` |
| Presets with `source_url` / `last_verified` | `0 / 156` (`0%`) / `0 / 156` (`0%`) | `docs/audit/evidence/12_presets.txt:26-27` |
| Top 3 repeated preset tuples | `26x` PDF `1240x1754 50-300 KB`, `21x` JPG `413x531 20-50 KB`, `21x` JPG `472x236 10-20 KB` (`68 / 156` = `43.6%`) | `docs/audit/evidence/12_presets.txt:29-33` |
| Failing WCAG AA (`< 4.5:1`) palette pairs | `2` (`AppColors.standard`: `warning` on `warningWash` = `4.30:1`, `tint.amber` = `4.30:1`; `0.20` below `4.5:1`); `0` in dark (min `6.60:1`) and HC (min `9.37:1`) | `docs/audit/evidence/13_contrast.txt:11,21,32,58,71` |
| Screens with guideline / `200%` text-scale tests | `2` (`HomeShell`, `SettingsScreen`) / `1` (`HomeShell`) | `test/ui/screens_smoke_test.dart:286-317`; `test/ui/phase2_test.dart:317-319,437-447` |
| Live URL HTTP status & sizes | `privacy.html`: `200 OK` (`5878` B); `terms.html`: `200 OK` (`4579` B); `disclaimer.html`: `200 OK` (`3439` B); `app-ads.txt`: `200 OK` (`59` B) | `docs/audit/evidence/14_urls.txt:1-42` |
| Official portal links | `8` HTTPS websites | `lib/core/legal.dart:32-41`; `website/snapspec/disclaimer.html:35-46` |
| Store assets & gaps | `play_icon_512.png`: `512x512 px`; `feature_graphic_1024x500.png`: `1024x500 px`; `0` screenshots; `0` listing copy files | `docs/audit/evidence/15_static_audit.txt:211-215` |
| Launcher icon densities | `5` densities (`mdpi`–`xxxhdpi`) + `mipmap-anydpi-v26` | `android/app/src/main/res/mipmap-*` inspection |
| Website repo file count | `9` public static files | `docs/audit/evidence/15_static_audit.txt:200-209` |
| Real secrets found in repo scan | `0` (`4` benign template/Gradle matches) | `docs/audit/evidence/15_static_audit.txt:193-198` |
| Privacy policy mismatches | `1` (`privacy.html:33` omits `theme_mode`) | `website/snapspec/privacy.html:33`; `lib/main.dart:146-163` |
| Real-time `Future.delayed` calls in tests | `5` (`3` in `screens_smoke_test.dart`, `2` in `phase2_test.dart`) | `docs/audit/evidence/15_static_audit.txt:227,229` |
| Probe test results & host-VM timings | `4 / 4` passed; `577 ms` photo (`27.5 KB`), `495 ms` `3`-page PDF (`74.6 KB`) | `docs/audit/evidence/18_probe_tests.txt` |
| Git commits on `main` | `7` (`87a4363`..`b088df1`) | `docs/audit/evidence/08_git_log.txt:1-7` |
| Score 1 / Verification coverage | `77 / 100` (`Good`) / `99%` (`99 / 100`) | Section 4 arithmetic (`8+14+5+7+12+2+5+6+10+5+3=77`) |
| Score 2 / Blockers failed / Verification coverage | `48 / 100` (`48 / 70` Repo + `0 / 30` Owner) / `0 / 6` / `62%` (`62 / 100`) | Section 5 arithmetic (`6+6+3+0+4+2+3+3+0+0+4+2+4+0+3+0+4+2+2=48`; `62+38=100`) |

---

## 10. Appendix B — Evidence Index (`docs/audit/evidence/`)

| File | Contents |
|---|---|
| `00_flutter_version.txt` | Output of `flutter --version` |
| `01_pub_get.txt` | Output of `flutter pub get` |
| `02_analyze.txt` | Output of `flutter analyze --fatal-infos` |
| `03_format.txt` | Output of `dart format --output=none --set-exit-if-changed lib test tool` |
| `04_test.txt` | Full output of `flutter test --coverage` (`73` tests) |
| `05_outdated.txt` | Output of `flutter pub outdated` (including `4` discontinued transitive packages) |
| `06_deps.txt` | Output of `flutter pub deps --style=compact` |
| `07_debug_build.txt` | Output of `flutter build apk --debug --target-platform android-x64` |
| `08_git_log.txt` | Output of `git log --oneline -n 30` |
| `09_git_status.txt` | Output of `git status --short --ignored` (baseline before report creation) |
| `10_coverage.txt` | Parsed `coverage/lcov.info` total & per-file line coverage |
| `11_merged_manifest_debug.xml` | Merged debug `AndroidManifest.xml` from Gradle intermediates |
| `12_presets.txt` | Structural, orientation, verification, and tuple-clustering audit of `portal_specs_v1.json` |
| `13_contrast.txt` | Computed WCAG `2.1` contrast ratios for `standard`, `dark`, and `highContrastLight` palettes |
| `14_urls.txt` | Live HTTP GET status codes and headers/first lines for `privacy.html`, `terms.html`, `disclaimer.html`, `app-ads.txt` |
| `15_static_audit.txt` | Dependency imports, dead classes, file line counts, duplicate helpers, swallowed catches, tooltips, `AdBannerSlot`, `git check-ignore`, secrets scan, `website/` listing, store asset PNG dimensions, test counts & delays |
| `16_manifest_merger_report.txt` | Full Gradle `manifest-merger-debug-report.txt` |
| `17_permission_origins.txt` | Extracted `uses-permission#` blame entries from `16_manifest_merger_report.txt` |
| `18_probe_tests.txt` | Output of the `4` temporary probe tests (`test/zz_audit_engine_probe_test.dart`) before deletion |
| `19_colors_and_disposal.txt` | Exact hard-coded `Color(0x...)` scan in `lib/features/` and controller/timer/notifier disposal audit |

---

## Final Self-Check

- [x] **Every number in the report appears in the Claims Ledger with a real source.**
- [x] **No sentence states a device result, timing, or test outcome that was not observed.** (Section H emulator/device run and release AAB build are explicitly marked **Not verified**.)
- [x] **No existing project file was modified** (`git status --short` shows only `docs/audit/` additions):
  ```text
  ?? docs/audit/
  ```
- [x] **All `test/zz_audit_*` probe files deleted** (`test/zz_audit_engine_probe_test.dart` removed immediately after run; `Get-ChildItem -Path test -Recurse -Filter "zz_audit_*"` returned `0` files).
- [x] **`android/key.properties` was never opened or printed.**
- [x] **Both scores' arithmetic re-added and verified** (Score 1: `8+14+5+7+12+2+5+6+10+5+3 = 77`; Score 2: `6+6+3+0+4+2+3+3+0+0+4+2+4+0+3+0+4+2+2 = 48`, Owner `0`, total `48`).
