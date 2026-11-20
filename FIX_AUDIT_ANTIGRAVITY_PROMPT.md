# Fix the Audit Findings – Implementation Prompt (Antigravity · Gemini 3.8 Flash, High)

Copy everything below the line into Antigravity as one task.

---

## ROLE
You are a senior Flutter/Android engineer fixing the findings of the independent audit in `docs/audit/AUDIT_REPORT.md` for **SnapSpec: Photo & PDF Tools** (`C:\Document Shrink\document_shrinking_starter`, package `com.suvraneel.snapspec`). Work in small, verified, committed steps. Plan first, implement, verify with evidence, then re-score.

## AUDIT STATUS (independently re-checked – treat as confirmed)
These audit facts were re-verified against the code: `-dontwarn **` at `android/app/proguard-rules.pro:29`; unused deps `flutter_image_compress`, `image_cropper`, `in_app_review` (0 imports), `flutter_secure_storage` used only by dead `auth_service.dart`, unused `build_runner`; `UCropActivity` still in `AndroidManifest.xml:24`; dead `AuthService`/`AuditLogger`/`AuditLog`/`UserPreference`; `studio_editor_screen.dart` 914 lines, `home_screen.dart` 796 lines; 3 hard-coded colours (`home_screen.dart:203,450`, `skeleton.dart:40`); 0/156 presets with `source_url`/`last_verified`; amber/warning contrast 4.30:1; CI pinned to Flutter `3.27.x`; privacy policy line 33 omits theme setting; 73 tests pass, analyzer clean.
**Correction to the audit:** `AUD-J1` is over-rated. `FOREGROUND_SERVICE` comes from `androidx.work:work-runtime:2.7.0` (pulled in by Google Mobile Ads), and `SystemForegroundService` declares **no** `foregroundServiceType`, so Play's foreground-service-type declaration is not triggered. Treat it as Low/Medium hygiene, fix it as described in Task 3, and do not describe it as a rejection blocker.

## RULES (non-negotiable)
1. **Evidence, not claims.** For every task, save command outputs to `docs/audit/fix_evidence/` and cite them. Never report a test count, size, timing, contrast ratio or score you did not produce in this session. If you can't verify something, write "Not verified – reason".
2. **Before starting:** `git status` must be clean except `docs/audit/`. Commit `docs/audit/` first: `git add docs/audit && git commit -m "Add independent audit report"`. Then run the baseline (save outputs): `flutter analyze --fatal-infos`, `dart format --output=none --set-exit-if-changed lib test tool`, `flutter test` → must show analyzer clean and `+73: All tests passed!`. If not, STOP and report.
3. **One commit per task**, message `Fix AUD-xx: <summary>`. Run analyze + format + test after every task; never commit a red state.
4. **Never open, print, copy or edit `android/key.properties` or `android/upload-keystore.jks`.** Never edit `config/admob.prod.json`, `config/app-ads.txt`, AdMob/signing logic in `android/app/build.gradle.kts` (you MAY only touch its proguard/R8 lines if Task 2 requires), `lib/core/legal.dart` URLs, the package name, or the vault storage format.
5. **Do not build or upload the Play bundle** (`scripts/build_release.ps1`, `flutter build appbundle`). For R8 verification build a release **APK without prod defines** (uses Google test ad units; see Task 2).
6. AdMob policy stays intact: no ads in Studio or beside Save/Share; rewarded stays opt-in via `RewardGate`; interstitial cap unchanged.
7. Every colour from `AppColors.of(context)`; English only; no `google_fonts`; touch targets ≥ 48 dp.
8. Widget tests must override `adServiceProvider` → `NoAdService()` and `connectivityCheckProvider` → `() async => true`. Don't leave repeating animations on screen when calling `pumpAndSettle`.
9. Do not weaken or delete existing assertions to make tests pass. Deleting a test is allowed **only** when it tests code you deleted as dead (list each in the commit message).

## PLAN FIRST
Write `docs/audit/fix_plan.md` (≤ 120 lines): each task below → finding IDs → files → tests to add → risk. Then implement in this order.

---

## TASK 1 – Remove unused dependencies & dead code (AUD-A1, AUD-A2, AUD-B1)
1. Confirm each with grep and save to `fix_evidence/t1_grep.txt`: `grep -rn "package:flutter_image_compress\|package:image_cropper\|package:in_app_review\|package:flutter_secure_storage" lib test`.
2. `pubspec.yaml`: remove `flutter_image_compress`, `image_cropper`, `in_app_review`, `flutter_secure_storage` (dependencies) and `build_runner` (dev_dependencies). Keep `printing`, `intl`, `crypto`, `uuid` (in use). `flutter pub get`.
3. `android/app/src/main/AndroidManifest.xml`: delete the `com.yalantis.ucrop.UCropActivity` `<activity>` block and its comment.
4. `android/app/proguard-rules.pro`: delete the three `flutter_image_compress` lines (11–14 region).
5. Delete dead code: `lib/core/security/auth_service.dart`, `lib/core/logging/audit_logger.dart` (and the empty folders). In `lib/models/document_models.dart` delete `UserPreference` and `AuditLog`; in `lib/core/database/document_repository.dart` delete `_auditLogs`, `recordAudit`, `_preference`, `preference`, `updatePreference` and their imports. Delete the `supabase/` folder (unused starter artifact).
6. Remove tests that only exercise deleted code (e.g. AuthService / AuditLogger cases in `test/engine/shrink_engine_test.dart`); list each removed test name in the commit message.
7. Verify: `flutter pub deps --style=compact` no longer lists the removed packages; debug build; merged manifest (`build/app/intermediates/merged_manifest/debug/.../AndroidManifest.xml`) no longer contains `UCropActivity` or `PlayCoreDialogWrapperActivity` (save grep output). Run `flutter pub outdated` and record whether any discontinued packages remain.

## TASK 2 – R8 rules without the blanket `-dontwarn **` (AUD-A4)
1. Delete `-dontwarn **` from `proguard-rules.pro`. Keep the existing Flutter keep rules and the targeted `com.google.android.play.core.**` `-dontwarn` lines.
2. Build a release APK with R8 but **test ad units** (no prod defines): `flutter build apk --release --target-platform android-x64` (save output). Release signing uses the existing config; do not inspect key files.
3. If R8 fails with missing classes, open `build/app/outputs/mapping/release/missing_rules.txt` (AGP generates it) and add only the **specific** `-dontwarn` lines it lists, each with a comment naming the library. Never re-add a wildcard `-dontwarn **` or `-dontwarn com.**`.
4. Confirm `build/app/outputs/mapping/release/mapping.txt` exists (needed for Play deobfuscation) and record the APK size from the build output.
5. Smoke-test that release APK on the emulator (Task 13 procedure): launch → boot screen → Home; open a portal → Studio → pick an image → Fit → Result → Save (rewarded **test** ad) → Gallery save; share an image into the app; Settings → Privacy policy link opens. Record each step as pass/fail with screenshots in `fix_evidence/screens/`. (Emulators are AdMob test devices; this APK uses Google test unit IDs anyway.)

## TASK 3 – Permission hygiene (AUD-J1, corrected severity)
1. In `AndroidManifest.xml` add `xmlns:tools="http://schemas.android.com/tools"` to `<manifest>` and:
   `<uses-permission android:name="android.permission.FOREGROUND_SERVICE" tools:node="remove" />` with a comment: "Pulled in by WorkManager via Google Mobile Ads; SnapSpec never starts a foreground service."
2. Keep `WAKE_LOCK` (used by Google Mobile Ads/measurement) – document why in a comment.
3. Rebuild (debug and the Task 2 release APK); save the merged-manifest permission list for both. `FOREGROUND_SERVICE` must be absent.
4. Re-run the rewarded + banner + interstitial flow on the emulator (release APK, test units) to confirm ads still load. If ads break, revert this task and record why.
5. Add a section "Permissions" to `HANDOFF.md`: each final permission → origin → reason.

## TASK 4 – CI workflow (AUD-A3)
Update `.github/workflows/ci_release.yml`: Flutter `3.41.x` stable; `actions/setup-java@v4` with Temurin 17; steps `flutter pub get`, `dart format --output=none --set-exit-if-changed lib test tool`, `flutter analyze --fatal-infos`, `flutter test --coverage`, `flutter build apk --debug`. No steps that need signing secrets or real AdMob IDs. Validate YAML syntax (e.g. `python -c "import yaml,sys;yaml.safe_load(open(sys.argv[1]))" .github/workflows/ci_release.yml` if Python+PyYAML is available; otherwise state not validated).

## TASK 5 – Split oversized files & shared helpers (AUD-B2, AUD-B3)
1. Create `lib/core/utils/formatters.dart` with `String shortSlotName(String slotName)` and `String formatDdMmYyyy(DateTime d)` (and `formatDdMmYyyyHhMm` for the Vault). Replace the duplicates in `home_screen.dart`, `studio_editor_screen.dart`, `vault_history_screen.dart`. Add unit tests in `test/unit/formatters_test.dart`.
2. Split `lib/features/home/home_screen.dart` into `lib/features/home/widgets/` (`home_header.dart`, `continue_section.dart`, `popular_grid.dart`, `quick_tools_rail.dart`, `category_list.dart`, `legal_footer.dart`) and `lib/features/studio_editor/studio_editor_screen.dart` into `lib/features/studio_editor/widgets/` (`spec_card.dart`, `source_buttons.dart`, `upload_list.dart`, `option_cards.dart`). Pure move/refactor: **no behaviour or visual change**. Make extracted widgets public with clear names.
3. Acceptance: every file in `lib/` ≤ 700 lines (save `wc -l` output); all existing tests pass unchanged.

## TASK 6 – No silent failures (AUD-B4)
1. `DocumentRepository.loadVault()`: on failure set `String? vaultLoadError` and `notifyListeners()` instead of throwing into an empty catch. In `HomeScreen` and `HomeSearchScreen` remove `catch (_) {}`; when `vaultLoadError != null`, show one non-blocking SnackBar: "Couldn't open your Vault. Saved files may be missing." (once per app run).
2. `PdfShrinker`: count pages that failed to decode and return `skippedPages` in `PdfShrinkResult`; carry it to `ShrinkResult` (new optional field) and show on the Result screen as a warning check row ("1 page couldn't be read and was left out") that makes `allPassed` false. Never drop pages silently.
3. Tests: repository with a store that throws → `vaultLoadError` set; PDF with one corrupt page → `skippedPages == 1` and Result shows the warning.

## TASK 7 – Ad service disposal (AUD-B5)
Add `void dispose()` to the `AdService` interface; implement in `GoogleAdService` (dispose `_rewarded`, `_interstitial`, `_readyNotifier`) and `NoAdService`. In `adServiceProvider` call `ref.onDispose(service.dispose)`. Add a unit test for `NoAdService().dispose()`.

## TASK 8 – Colour tokens & contrast (AUD-E1, AUD-F1)
1. Add to `AppColors` (all three palettes: `standard`, `dark`, `highContrastLight`): `Color shadow` (standard `0x401E293B`, dark `0x66000000`, HC `0x00000000`) and `Color trackMuted` (standard = `primaryWash`, dark = its `primaryWash`, HC `0xFFD1D5DB`). Replace `home_screen.dart:203` with `c.shadow`, `home_screen.dart:450` with `c.trackMuted`, `skeleton.dart:40` with `c.highContrast ? c.trackMuted : c.border` (or a dedicated `skeleton` token). The 3 BootScreen navy values are intentional (splash continuity): move them to a single `static const Color splashNavy` in `app_palette.dart` and reference it.
2. Standard palette: change `warning` and `TintKey.amber` ink from `#B45309` to a value with ≥ 4.5:1 on `#FDEBD3` (e.g. `#92400E` or `#9A3412`). Compute the ratio with a script and save it.
3. Extend the existing WCAG contrast unit test (`test/ui/phase2_test.dart`) so it asserts ≥ 4.5:1 for `warning`/`warningWash` and every tint ink/wash in **all** palettes; it must fail on the old value and pass on the new.
4. Acceptance: `grep -rn "Color(0x" lib/features lib/core/widgets` returns nothing (save output).

## TASK 9 – Accessibility test coverage (AUD-F2)
Add `test/ui/accessibility_test.dart` that, for **PortalScreen, StudioEditorScreen (photo slot with an initial file), VerificationReportScreen, VaultHistoryScreen (with one item), HomeSearchScreen**, in light mode runs `androidTapTargetGuideline`, `labeledTapTargetGuideline`, `textContrastGuideline`, and at `TextScaler.linear(2.0)` asserts `tester.takeException()` is null. Also run `textContrastGuideline` for Home and Result in dark mode. **Fix the app** for any failure found (do not skip screens). Record which guideline failed and what you changed.

## TASK 10 – Fewer real-time waits in tests (AUD-L1)
1. Introduce `abstract class SettingsStoreBase` (load/save) with the existing file-backed `SettingsStore` and a new `MemorySettingsStore` (synchronous futures). `DocumentShrinkingApp` accepts `SettingsStoreBase?`. Rewrite the high-contrast and theme-mode restart tests to use `MemorySettingsStore`, removing their `runAsync`/`Future.delayed` polling loops.
2. The Studio processing test runs real isolate work; keep a single shared helper `Future<void> pumpUntilFound(WidgetTester t, Finder f, {Duration timeout})` in `test/helpers/pump.dart` (runAsync + pump loop) and use it everywhere instead of ad-hoc loops. Document in the helper why real time is unavoidable there.
3. Report the number of `Future.delayed` occurrences in `test/` before and after (save grep output).

## TASK 11 – Temp & cache cleanup (AUD-J2)
1. `MainActivity.kt` `readShared`: wrap each copy so that on any exception (including the size cap) the partially written `target` file is deleted. 
2. `lib/core/share_intake.dart`: after reading each shared file into memory, delete it; after a batch, delete the `cache/shared` directory if empty.
3. Result and Vault "Share": write temporary share files into `getTemporaryDirectory()/share/` (create if missing). Add `TempFiles.purgeShareDir()` in `lib/core/utils/temp_files.dart`, called at app start (in `main` after binding init, unawaited, errors ignored with a debug log) and before each new share write.
4. Tests: unit-test `purgeShareDir` with an injected directory; widget/unit test that `ShareIntake` deletes files it read (inject a fake reader or test the file-deletion helper directly).

## TASK 12 – Memory guard for large multi-page jobs (AUD-G1)
1. In `StudioEditorScreen`, enforce a combined upload limit (`maxTotalBytes = 60 * 1024 * 1024`) across all pages; reject additions beyond it with a clear SnackBar ("That's too much for one PDF – keep it under 60 MB in total").
2. In `PdfRasterizer`, rasterise at `min(preset DPI, 150)` and stop at the page limit (already 20). 
3. Tests for the combined-limit rejection. Do not claim device memory figures you didn't measure.

## TASK 13 – Measured timings on the emulator (AUD-G2, optional but recommended)
Only if RAM allows. Build the APK **before** starting the emulator (`emulator -avd Antigravity_Test -gpu swiftshader_indirect -memory 2048`). Install the release APK from Task 2 and measure cold start 3 times with `adb shell am start -W -n com.suvraneel.snapspec/.MainActivity` after `adb shell am force-stop com.suvraneel.snapspec`; record `TotalTime` values and the median. State clearly that these are **emulator (software GPU) numbers, not a real device**. Screenshots via `adb shell screencap -p /data/local/tmp/x.png` + `adb pull` – never save to `/sdcard`. Stop the emulator afterwards.

## TASK 14 – Privacy policy matches the code (AUD-J3)
1. `website/snapspec/privacy.html`: change line 33 to "Settings: your display settings (theme and high contrast) are stored on your device." Update "Effective date" to today's date. Check every other factual sentence against the code again after Tasks 1–12 (e.g. permissions table: storage only on Android 10 and older; no FOREGROUND_SERVICE now) and fix any mismatch.
2. `website/` is its own git repo (GitHub Pages: `psuvraneel-cyber/psuvraneel-cyber.github.io`). Show `git -C website diff`, commit there (`Update privacy policy: display settings`) and push with `git -C website push`. Then fetch the live page (HTTP 200) and confirm the new sentence appears (save output). If you cannot push, leave the commit and report it.

## TASK 15 – Verify preset specs from official sources (AUD-D1)
Goal: real, cited data – **never invented**.
1. For these portals in `assets/presets/portal_specs_v1.json`: SSC CGL, SSC CHSL, UPSC Civil Services, IBPS PO, NTA NEET UG, NTA JEE Main, PAN (Protean), PAN (UTIITSL), Passport Seva. Use the browser to open the **official** site / latest official notification (PDF or page on `ssc.gov.in`, `upsc.gov.in`, `ibps.in`, `nta.ac.in`/`neet.nta.nic.in`/`jeemain.nta.nic.in`, `tinpan.proteantech.in`/`onlineservices.proteantech.in`, `pan.utiitsl.com`, `passportindia.gov.in`).
2. For each slot, record in `docs/presets_verification.md`: official URL, document title + date, the exact quoted requirement text (dimensions, KB range, format, DPI, name/date-on-photo rule), and whether our preset matches.
3. Only when the quoted official text supports the values: update the preset (if needed) and set `"source_url"` to that official URL and `"last_verified"` to today (`YYYY-MM-DD`). If a source is unreachable, ambiguous, or gives a range the preset can't represent, **leave `source_url`/`last_verified` empty** and explain in the doc. Do not mark third-party blogs as sources.
4. Add a test: every preset with `last_verified` has an `https://` `source_url` on an official domain from an allow-list, and the date is not in the future.
5. Report: number of presets verified / changed / left unverified, from the doc (claims must match the JSON).

## TASK 16 – Store listing copy & screenshots (AUD-K1)
1. Create `store_assets/play_listing.md` with: App name (≤ 30 chars, e.g. "SnapSpec: Photo & PDF Tools"), short description (≤ 80 chars), full description (≤ 4000 chars) that includes: what it does, on-device processing, ads + rewarded unlock disclosure, the **non-affiliation disclaimer** (same meaning as `Legal.shortDisclaimer`) and "Official sources: https://psuvraneel-cyber.github.io/snapspec/disclaimer.html", privacy URL, contact email. Add "What's new" for 1.0.0. Write a script that counts characters per field and save its output; all limits must pass.
2. Screenshots: on the emulator (debug or Task 2 release APK, test ads), capture **4–8** portrait phone screenshots at the emulator's native 1080×2400 into `store_assets/screenshots/` (`01_home.png` …): Home, Portal checklist, Studio with a file, Result hero, Vault, Settings (dark mode). Use only a synthetic, non-identifiable sample image (generate one, e.g. a plain silhouette or test pattern) – **never a real person's photo**. Avoid frames where a test-ad label covers key UI; do not edit or fake UI in images. Verify each file's pixel size with a script and save the output.

## TASK 17 – Documentation (AUD-M1, AUD-E2)
1. Rewrite `README.md` for SnapSpec as built: features, architecture overview (point to `HANDOFF.md`), setup (Flutter 3.41, JDK 17), commands (analyze/test/debug build), release process (`scripts/build_release.ps1`), legal links.
2. Move legacy starter docs that describe the old app (`GEMINI.md`, `MASTER_ANTIGRAVITY_PROMPT.md`, `.antigravity/rules.md` if stale) to `docs/archive/` with a one-line header "Archived: describes the pre-SnapSpec starter; not current."
3. Update `DESIGN.md` to the implemented design: portal-first Variant B, tokens (`Space`, `Radii`, `AppText`), palettes (light/dark/high contrast), components (SnapAppBar, EmptyState, Skeleton, Pressable, ResultHero, BootScreen). Remove unimplemented items (interactive cropper, split slider, ComboPack) or mark them "Future".
4. Update `HANDOFF.md`: new files, removed files, permissions section, test count, what remains.

## TASK 18 – Final verification & re-score
1. Run and save: `flutter analyze --fatal-infos`, `dart format --output=none --set-exit-if-changed lib test tool`, `flutter test --coverage` (report exact count), coverage % from `coverage/lcov.info`, `flutter build apk --debug --target-platform android-x64`, release APK from Task 2, merged release manifest permission list.
2. Write `docs/audit/FIX_REPORT.md`:
   - Table: finding ID → status (Fixed / Partially fixed / Not fixed / Owner action) → commit hash → evidence file.
   - Re-score **using exactly the rubric in `AUDIT_ANTIGRAVITY_PROMPT.md`** (Score 1 and Score 2), criterion by criterion with evidence and arithmetic, and show before (77 / 48) → after. Points stay 0 where not verified. Owner/console items remain 0 unless the user provides evidence.
   - "Not verified" list and remaining owner actions (AdMob payment profile, test device, Play Console forms, screenshots upload, internal/closed testing with ≥ 12 testers × 14 days, legal review).
   - Claims ledger for every number in the report.
3. Final `git status` must be clean; `git log --oneline` lists one commit per task. Confirm `android/key.properties` was never opened.

## OUT OF SCOPE (do not attempt)
AdMob payment profile, Play Console forms, uploading anything to Play, changing AdMob ad units, changing the rewarded-per-save business model, building/uploading the release **bundle**.
