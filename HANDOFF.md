# SnapSpec – Handoff (21 Nov 2026)

Flutter Android app that fits photos, signatures and PDFs to Indian exam / govt-ID portal rules (px, KB window, DPI), processed on-device, monetised with Google AdMob.

- **App name:** SnapSpec: Photo & PDF Tools
- **Package / applicationId:** `com.suvraneel.snapspec` (Dart package name in pubspec is still `document_shrinking` – imports use `package:document_shrinking/...`; that is fine, do not rename)
- **Flutter:** 3.41.x stable, Dart 3.x, **JDK 17** (`C:\Program Files\Microsoft\jdk-17.0.18.8-hotspot`; Android Studio's bundled JBR is Java 25 and breaks Gradle CLI)
- **State of quality gates:** `flutter analyze --fatal-infos` clean · `dart format` clean · `flutter test` = **215 passing** · debug APK builds (`android-x64`).
- **Version control:** initialized on `main` and published to private GitHub repo `psuvraneel-cyber/snapspec`. `website/` is ignored (`/website/`) because it is its own separate GitHub Pages repo; `android/key.properties` and `*.jks` are ignored by `android/.gitignore`.

---

## 1. Architecture map (lib/)

| Path | What it is |
|---|---|
| `main.dart` | `DocumentShrinkingApp` – theme (`buildAppTheme` for light, dark, and high contrast), edge-to-edge, `InternetGate` wraps navigator via `MaterialApp.builder`, restores high-contrast and `theme_mode` settings, registers Plus Jakarta Sans OFL licence |
| `core/providers.dart` | `documentRepositoryProvider`, `highContrastProvider`, `themeModeProvider` |
| `core/theme/app_palette.dart` | **`AppColors` ThemeExtension** (`standard`, `dark`, `highContrastLight`, with `onPrimary`/`isDark`) – read with `AppColors.of(context)`; `Tint`/`TintKey`; `AppType.numbers` (Plus Jakarta Sans tabular figures) |
| `core/theme/tokens.dart` | Design tokens: `Space` (`xs`–`xxxl`), `Radii` (`sm`–`pill` + `BorderRadius` getters), `Elevations`, `AppText` type scale mapped into `ThemeData.textTheme` |
| `core/ads/ad_service.dart` | `AdService` interface, `GoogleAdService` (UMP consent → MobileAds init, preload rewarded/interstitial, `ready` ValueListenable), `NoAdService` (tests), `connectivityCheckProvider`, `adServiceProvider` |
| `core/ads/admob_controller.dart` | Unit IDs via `--dart-define` (test IDs unless `ENV=prod`), interstitial cap (1 per 2 exports, 90 s), `decide()` rewarded-unlock rule, `testDeviceIds` |
| `core/ads/ad_banner.dart` | `AdBannerSlot` (anchored / inline adaptive banner; hides until ready / on failure) |
| `core/ads/reward_gate.dart` | Opt-in "Watch a short ad" bottom sheet → rewarded ad → unlock decision |
| `core/database/document_repository.dart` + `vault_store.dart` | Vault persisted as files + `index.json` in app documents; `markUnlocked`, `isSlotDone`, ChangeNotifier |
| `core/settings_store.dart` | `SettingsStoreBase`; `SettingsStore` = `settings.json` (`high_contrast`, `theme_mode`: `'system'\|'light'\|'dark'`); `MemorySettingsStore` for tests |
| `core/legal.dart` | Legal URLs, short/full non-affiliation disclaimer, official sources, `Legal.open()` (url_launcher) |
| `core/share_intake.dart` | MethodChannel `snapspec/share` – files shared from other apps (native side in `MainActivity.kt`) |
| `core/utils/` | `binary_kb_compressor.dart` (ShrinkEngine: paper clean-up + ink crop, crop/contain, slate below photo, binary-search KB with 4:2:0 fallback, DPI, padding, `qualityWarnings`), `image_quality.dart` (area-average resize + unsharp, `cleanDocument`, `inkBounds`, grey detection), `pdf_shrinker.dart` (multi-page; lowers resolution before quality; grey pages; scanner look; `skippedPages`; min-KB padding via Info dict), `pdf_rasterizer.dart` (printing, ≤ 200 DPI), `slate_renderer.dart`, `compliance_checker.dart` (re-reads output), `dpi_header_patcher.dart`, `formatters.dart`, `temp_files.dart` (share files in `<temp>/share/`, purged at start and before each share) |
| `core/widgets/` | `skeleton.dart` (`SkeletonBox`, `HomeSkeleton`, `ListSkeleton`), `pressable.dart` (press-scale), `page_header.dart` (`SnapAppBar`), `empty_state.dart` (`EmptyState`) |
| `features/gate/internet_gate.dart` | `BootScreen` (continues splash), offline screen, background ad init, cross-fade |
| `features/home/` | `home_shell.dart` (NavigationBar Home/Vault/Settings, share-intake routing), `home_screen.dart` + `widgets/` (header, Continue card, Popular portals, Quick tools, categories, legal footer) |
| `features/portal/portal_screen.dart` | Portal checklist (Hero badge, progress, slots, anchored banner) |
| `features/home_search/home_search_screen.dart` | Search/browse + **pick mode** (`onPick`) used for shared files |
| `features/studio_editor/` | `studio_editor_screen.dart` + `widgets/` (spec card, source buttons, upload list, option cards). Upload (camera/gallery/files, multi-page PDF slots up to 60 MB total, keep-original PDF), options (name strip, paper clean-up, scanner look), step labels. **No ads here (policy).** |
| `features/verification_report/verification_report_screen.dart` | `_ResultHero` (animated badge + "3.0 MB → 22.0 KB · 413 × 531 px"), checks, Save (Gallery / SAF PDF) + Share behind rewarded gate, auto-Vault, interstitial on leave |
| `features/vault_history/`, `features/settings/`, `features/quick_tools/` | Vault (share gated if not unlocked, delete), Settings (high contrast, privacy, consent, About & legal), custom-size tools |
| `models/` | `portal_preset.dart` (has optional `sourceUrl`/`lastVerified`), `portal_group.dart` (short names, monograms, tints), `document_models.dart` (`exportUnlocked`), `input_file.dart` |
| `l10n/` | English only (`app_en.arb`); Hindi/Bengali were removed on purpose |

Assets: `assets/presets/portal_specs_v1.json` (156 presets, **unverified template data**), `assets/icon/app_icon.png` (1024 source), `assets/icon/splash_art.png`, `assets/fonts/PlusJakartaSans/` (static TTFs 400–800 + `OFL.txt`).
Tooling: `tool/generate_icons.dart` (adaptive icon, splash icons, store art), `scripts/build_release.ps1`.
Docs: `docs/phase2_plan.md`.

## 2. Done (all verified)

- Engine fixes: aspect-safe crop/contain, slate below photo, Unicode slate, PDF input rasterised, PDF min-KB, real compliance checks (no self-reported values).
- Portal-first UI (Stitch "Bold & Warm" Variant B), theme-aware colours + persisted high contrast, redesigned Studio/Result.
- Persistent Vault, share-to-app (native), multi-page PDF, keep-original PDF, Save/Share split.
- **Ads (internet required):** banners (Home inline, Search/Portal anchored, Vault inline, Result inline), rewarded ad on every save/share (1 ad per file, no-fill fallback, offline blocked), capped interstitial on leaving Result, UMP consent + Privacy choices, test-device support. Verified on emulator with Google test ads.
- **Real AdMob:** account under the user's Google account (payment country India). App ID `ca-app-pub-4491880979711157~7614988795`; units in `config/admob.prod.json` (banner `/7840998319`, interstitial `/6582263671`, rewarded `/4820083302`). Release builds use real IDs, debug uses test IDs; Gradle refuses a Play bundle without `ENV=prod` + real App ID.
- **Signing:** `android/upload-keystore.jks` + `android/key.properties` (alias `upload`), verified. Upload cert SHA-256 `18:56:A5:60:99:12:74:D0:F7:62:05:08:C4:42:57:AF:00:2E:CD:06:38:C2:03:B9:E7:C3:67:48:6F:BC:A5:25`.
- **Legal (live):** https://psuvraneel-cyber.github.io/snapspec/{privacy,terms,disclaimer}.html and https://psuvraneel-cyber.github.io/app-ads.txt. Source in `website/` (own git repo → `psuvraneel-cyber/psuvraneel-cyber.github.io`). In-app disclaimer: Home footer, portal note, Settings → About & legal.
- Adaptive icon (bg `#001559`), Play icon 512 + feature graphic in `store_assets/`.
- **Polish pass 1:** branded splash (Android 12+ `values-v31` + legacy), `BootScreen` continuing splash, ads init no longer blocks launch, skeletons, edge-to-edge + status-bar icon colours, FadeForwards page transitions, Hero portal badge, press-scale tiles, animated progress ring, haptics, Result hero stats, Studio step labels.
- **Polish pass 2 (Phase 2):** bundled Plus Jakarta Sans static TTFs (400–800, 630 KB raw) + SIL OFL registered via `LicenseRegistry` & Settings → Open-source licences (`slate_renderer.dart` kept on system font for Unicode Indic names); design tokens (`Space`, `Radii`, `Elevations`, `AppText`) applied across all screens (0 raw `fontSize:` in `lib/features/`); shared `SnapAppBar` across all 7 secondary screens; `EmptyState` for Vault (with "Fit your first document" Home tab CTA), Search (with "Clear search"), and Portal (defensive); full dark mode (`AppColors.dark`, WCAG AA ≥ 4.5:1 verified across every token pair) with `themeModeProvider`, persisted `theme_mode` in `settings.json`, Settings → Display Appearance `RadioGroup<ThemeMode>` (System default / Light / Dark), and High contrast override. Covered by 11 new tests in `test/ui/phase2_test.dart`.

## 3. Open items

All 18 audit fix tasks are done or reported in `docs/audit/FIX_REPORT.md` (App Quality 77 → 97, Play Store Readiness 48 → 70, Ready for Internal testing). Remaining: Task 13 3-run timing median; 24 in-scope presets unverified (`docs/presets_verification.md`); decide on SSC photo slots (SSC 2026 uses live photo capture); test the new compression on a physical phone.

Product next steps discussed: Pro tier (Play Billing), premium PDF/image tools, global presets (US/UK/CA/AU/Schengen, "under X MB"), interactive crop/rotate, zoomable before/after.

**User-only tasks:**
1. AdMob → **Fix it** (payment profile: name, address, tax). Add own phone in AdMob → Settings → Test devices.
2. Back up `upload-keystore.jks` + password off this PC; consider changing the password (`keytool -storepasswd`), then update both lines of `key.properties`.
3. Play Console: privacy URL above; developer website `https://psuvraneel-cyber.github.io`; Ads = yes; Data safety (device/other IDs → advertising ID shared with Google for ads; files not collected); content rating; target audience 18+; listing (include non-affiliation disclaimer); screenshots.
4. Build: `powershell -ExecutionPolicy Bypass -File scripts\build_release.ps1` → upload AAB to Internal testing → Closed testing (personal accounts: 12+ testers for 14 days) → production.
5. After live: AdMob → app settings → App store details → link listing (starts AdMob review). Real ads are limited until approved.
6. Have the privacy policy/terms reviewed by a qualified person; verify preset specs against official notices (fill `source_url` + `last_verified` in the JSON → app then shows "Checked against the official notice").

## 4. Gotchas

- **Tests:** real-isolate waits go through `test/helpers/pump.dart` `pumpUntilFound`; settings tests use `MemorySettingsStore`. Always override `adServiceProvider` with `NoAdService()` and `connectivityCheckProvider` with `() async => true` (see `test/ui/screens_smoke_test.dart` `createTestApp`). Anything with an indeterminate progress indicator or repeating animation (BootScreen, SkeletonBox, processing spinner) will make `pumpAndSettle` time out if left on screen; pump past `InternetGate.minBootTime` (700 ms).
- Use `AppColors.of(context)` for every colour – never hard-code hex in widgets (high contrast depends on it).
- AdMob policy: no ads in Studio or next to Save/Share; rewarded must stay opt-in; interstitial cap stays.
- Emulator on this PC: start with `-gpu swiftshader_indirect -memory 2048`; build the APK **before** starting the emulator (16 GB RAM, OOM otherwise); screenshots via `adb shell screencap -p /data/local/tmp/a.png` (don't save into /sdcard – it lands in the Gallery).
- `flutter gen-l10n` after editing `app_en.arb`. Fonts must be bundled locally (no runtime downloads – app must not fetch fonts at launch).

## 5. Permissions (merged debug manifest, 20 Nov 2026)

| Permission | Origin | Why |
|---|---|---|
| INTERNET, ACCESS_NETWORK_STATE | app | ads need the internet; connectivity gate |
| WRITE_EXTERNAL_STORAGE (maxSdk 29) | app | Gallery save on Android 10 and older |
| com.google.android.gms.permission.AD_ID | Google Mobile Ads | advertising ID for ads (declare in Play Data safety) |
| ACCESS_ADSERVICES_AD_ID / _ATTRIBUTION / _TOPICS | Google Mobile Ads | Android Privacy Sandbox ad APIs |
| WAKE_LOCK | WorkManager via Google Mobile Ads | background ad / measurement jobs |
| `com.suvraneel.snapspec.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` | AndroidX core | internal, signature-level |
| FOREGROUND_SERVICE | WorkManager | **removed** with `tools:node="remove"`; the app never starts one |

Evidence: `docs/audit/fix_evidence/final_debug_permissions.txt`. The release manifest should match; re-check it on the next release build.

## Audit & fixes (20 Nov 2026)
- Independent audit: `docs/audit/AUDIT_REPORT.md` — App Quality 77/100, Play Store Readiness 48/100. Main facts, test count (73) and score arithmetic were re-checked independently and are correct.
- Correction: AUD-J1 (`FOREGROUND_SERVICE` from WorkManager via Google Mobile Ads) is Low/Medium, not High — `SystemForegroundService` declares no `foregroundServiceType`.
- Next step: run `FIX_AUDIT_ANTIGRAVITY_PROMPT.md` (18 tasks, re-score at the end → `docs/audit/FIX_REPORT.md`).
- Antigravity stopped after Task 2 (per user). Claude finished Tasks 2–12 and 17 plus a compression rewrite (commits `97f453d`..HEAD). Compression: area-average resize, real paper clean-up with ink crop, PDF resolution-before-quality, quality warnings on the Result screen; regression tests `test/engine/image_quality_test.dart`.

## Tools and rebrand (21 Nov 2026)

- **Tier 1:** Tools tab (`lib/features/tools/`), PDF engine on PDFium (`lib/core/pdf/pdf_tools.dart`, pdfrx 2.4.5; app sets `PdfTools.initializer = pdfrxFlutterInitialize`, tests use `pdfrxInitialize`), page ranges, ID photos (`lib/core/photo/id_photo.dart`), converter, shared `ToolOutputScreen` (one rewarded ad per result).
- **Tier 2:** OCR + searchable PDF (`searchable_pdf.dart`, ML Kit text recognition), redact / watermark / page numbers (flatten via `PdfTools.stampPages`), unlock (`PdfTools.unlock`), background removal (`cutout.dart`, ML Kit subject segmentation from Play services), straighten (`perspective.dart`). ML calls are injected (`ml_services.dart`) so screens are tested with fake results.
- **Not buildable yet:** adding a password to a PDF (no open-source encryption writer).
- **Rebrand:** privacy-first Home (header, `PrivacyCard`, `PopularToolsGrid`, forms moved below), `PrivacyPromiseScreen`, Settings lists Privacy first, search finds tools, boot tagline "Private PDF & photo tools", Play listing rewritten.
- **Website:** `website/snapspec/index.html` and `privacy.html` updated for the new features **locally – not pushed yet** (needs the owner's OK).
- **Size:** release APK ~54 MB with all ABIs (ML Kit face + text models, PDFium); Play bundles deliver one ABI.
- **Tests:** `test/tools/` (engines on real PDFium, encrypted fixture `test/fixtures/locked_secret.pdf`, every screen end to end, accessibility), `test/ui/rebrand_test.dart`. `.gitattributes` marks binaries so fixtures stay byte-exact.
- **Device check (emulator, release APK with R8):** verified Home rebrand, Tools tab, Merge (PDFium), OCR on PDF pages (ML Kit read 'Beta page 1-3' exactly), searchable PDF + txt, Unlock. Not verified on a device: document scanner and background removal (need current Google Play services; the emulator's is out of date) and passport face detection. Test these on a real phone before release.
- **R8:** `proguard-rules.pro` has specific `-dontwarn` lines for ML Kit's optional script models. Release manifest has no CAMERA permission (`docs/audit/fix_evidence/final_release_permissions.txt`).
- **Size option (owner decision):** switching ML Kit text recognition and face detection to the Play-services (unbundled) variants would save ~19 MB per ABI; models then download on first use.
