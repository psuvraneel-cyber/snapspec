# SnapSpec – Handoff (21 Dec 2026)

Private PDF & photo tools for Android (Flutter). Every tool runs on the phone and nothing the user opens is uploaded. Also fits photos, signatures and PDFs to exam / ID portal rules (px, KB window, DPI). Monetised with Google AdMob and SnapSpec Pro (Google Play Billing via RevenueCat).

- **App name:** SnapSpec: Photo & PDF Tools · **Package:** `com.suvraneel.snapspec` (Dart package is still `document_shrinking` – imports use `package:document_shrinking/...`; do not rename) · **Version** 1.0.3+6 · English (Hindi ARB starter kept in repo; toggle hidden until all screens are localized).
- **Toolchain:** Flutter 3.41.x stable, Dart 3.11, **JDK 17** (`C:\Program Files\Microsoft\jdk-17.0.18.8-hotspot`; Android Studio's Java 25 breaks the Gradle CLI). Windows shows "enable Developer Mode" for plugin symlinks – Android builds work anyway.
- **Quality gates (12 Dec 2026):** `flutter analyze --fatal-infos` clean (`0 issues`) · `dart format` clean (149 files) · `flutter test` = **427 passing** (`2` opt-in `SNAPSPEC_BENCH=1` skips, 0 failures) · `tool/listing_lengths.dart` PASS · R8 release APK & debug APK build verification.
- **Git:** `main` on private repo `psuvraneel-cyber/snapspec` (pushed up to `976169d`; `c77eb85` = benchmark prompt, local only). `website/` is its own repo (`psuvraneel-cyber/psuvraneel-cyber.github.io`, GitHub Pages, pushed `86bbe41`). `android/key.properties` and `*.jks` are git-ignored. `.gitattributes` marks binaries (`*.pdf`, `*.png`, …) so fixtures stay byte-exact.

---

## 1. What the app does now

**Home (privacy-first):** "Private PDF & photo tools – Everything happens on your phone. Nothing is uploaded." → privacy card (opens **Privacy promise**) → Continue card → **Popular tools** (Scan, Passport & visa photo, Merge, Fill & sign, Compress PDF, Convert & resize) → inline banner → **Forms with exact size rules** (exam/ID portal presets) → categories → legal footer. Bottom nav: **Home · Tools · Vault · Settings**. Search finds tools and forms (never tools in "pick a form for a shared file" mode).

**Tools tab** (`lib/features/tools/`), all on-device:

| Tool | Engine | Notes |
|---|---|---|
| Scan document | ML Kit document scanner → Images to PDF | Play services; not device-verified yet |
| Images to PDF | `PdfTools.imagesToPdf` | A4 / US Letter (default in US/CA/MX/PH) / fit; optional size limit via `PdfShrinker` |
| Merge PDFs, Split & extract, Organise pages | `PdfTools.merge/split/organize` (PDFium) | pages copied as-is, text stays selectable; ranges via `PageRanges` |
| PDF to images | `PdfTools.renderPages` | 100/150/300 DPI, ≤ 50 pages per run, 4000 px cap |
| Fill & sign | `PdfTools.stampPages` + `stamp_renderer.dart` | signature pad, text, locale date, tick; stamped pages flattened (visual signature, not cryptographic) |
| Extract text (OCR) | `mlKitOcr` + `SearchablePdf` | Latin script; copy text, .txt (UTF-8 BOM), searchable PDF with invisible text layer |
| Redact PDF | `stampPages` with black boxes | redacted pages flattened → text really removed (tested) |
| Watermark & page numbers | `stampPages` | all pages flattened (warned), ≤ 60 pages |
| Unlock PDF | `PdfTools.unlock` | known password only; wrong password reported, never looped |
| Compress PDF / Resize photo to KB / Signature cleaner | `QuickToolScreen` → Studio | Resize-to-KB uses `FitMode.keepShape` (whole photo, lowers pixels only if quality < 60) |
| Passport & visa photo | `IdPhotoMaker` + ML Kit face detection | US, UK, Canada (printed), Australia, India e-Visa; rules from official pages (`docs/id_photo_sources.md`); crops/scales only, never edits face/background; 6 × 4 in print sheet at 300 DPI |
| Convert & resize images | `ImageConverter` + `PlatformDecode` | HEIC via the phone's decoder; JPG/PNG out; max side; 100 KB–5 MB limits |
| Remove background | `Cutout` + ML Kit subject segmentation | Play services model; transparent/white/grey; warns not for passports |
| Straighten a photo | `Perspective` | 4 draggable corners, projective warp, optional scanner look |

**Output:** every tool ends on `ToolOutputScreen` – Save (Gallery for images, file picker for others) and Share (multi-file) are completely ad-free (any ad ran in `JobGate` before the file was made). No ads inside editors.

**Portal flow (unchanged):** Portal checklist → Studio → Result (re-checks px/KB/DPI from the file itself) → Vault.

## 2. Architecture map

| Path | What it is |
|---|---|
| `main.dart` | App, themes, `InternetGate`, settings restore, OFL licence; sets `PdfTools.initializer = pdfrxFlutterInitialize` |
| `core/pdf/` | `pdf_tools.dart` (PDFium via pdfrx 2.4.5: open/merge/split/organize/render/thumbnail/imagesToPdf/stampPages/needsPassword/unlock, `PdfToolException`), `page_ranges.dart`, `searchable_pdf.dart` |
| `core/photo/` | `id_photo.dart` (specs, `computeCrop`, `checkBackground`, `make`), `image_converter.dart`, `perspective.dart`, `cutout.dart`, `prepare.dart` (`prepareJpeg`: EXIF-free JPEG so ML Kit and pixel code agree), `platform_decode.dart` |
| `core/utils/` | `binary_kb_compressor.dart` (ShrinkEngine incl. `keepShape`), `image_quality.dart`, `pdf_shrinker.dart`, `pdf_rasterizer.dart`, `compliance_checker.dart`, `dpi_header_patcher.dart`, `formatters.dart`, `temp_files.dart` (`writeForShare`, `writeManyForShare`) |
| `core/ads/`, `core/billing/`, `core/monetization/`, `core/database/`, `core/settings_store.dart`, `core/legal.dart`, `core/share_intake.dart`, `core/theme/`, `core/widgets/` | AdMob service/banner/reward gate, RevenueCat/Play Billing controller & offline cache, allowance/entitlement tiers, Vault store, settings, legal URLs, share-in channel, `AppColors` + tokens, shared widgets |
| `features/tools/` | `tools_screen.dart` (`pdfTools`, `photoTools` lists), one screen per tool, `tool_output_screen.dart`, `ml_services.dart` (`mlKitOcr`, `mlKitSegment` – injectable), `stamp_renderer.dart`, `widgets/tool_common.dart` (`ToolScaffold`, `ToolPickers`, `PickedFile`, `ToolOutput`, `PdfPageThumb`, `ToolLimits`, `formatBytes`) |
| `features/privacy/privacy_promise_screen.dart` | plain-English promise synced with `privacy.html` (ads use advertising ID; ML Kit may send anonymous stats; RevenueCat checks Pro with an anonymous ID) |
| `features/home/` | shell (4 tabs, share-intake routing), Home + `widgets/` (`home_header`, `popular_tools` incl. `PrivacyCard`, `continue_section`, `popular_grid`, `category_list`, `legal_footer`) |
| `features/pro/` | `ProScreen`, `JobGate`, `ProcessingScreen`, pricing & offline entitlement UI |
| `features/` other | `home_search`, `portal`, `studio_editor`, `verification_report`, `vault_history`, `settings` (Privacy first), `quick_tools`, `gate` |
| `models/` | `portal_preset.dart` (`flexibleSize`, `sourceUrl`, `lastVerified`), `portal_group.dart`, `document_models.dart`, `input_file.dart` |

Assets: `assets/presets/portal_specs_v1.json` (151 presets, 16 verified – `docs/presets_verification.md`), icons, Plus Jakarta Sans.

## 3. Tests

`test/tools/` – PDF tools on real PDFium (`pdfrxInitialize`), page ranges, ID photo geometry/outputs per country, converter, Tier 2 engines (perspective, cutout, unlock with the real RC4 fixture `test/fixtures/locked_secret.pdf`, redaction removes text, searchable PDF text extractable but invisible), every tool screen end to end, accessibility (tap targets, labels, contrast) and 200 % text on all new screens. `test/ui/rebrand_test.dart` – Home order, Privacy promise disclosures, All tools, search, Settings order, boot tagline. Plus the earlier engine, audit and UI suites.

## 4. Device check (emulator, R8 release APK, test ads)

Verified: Home rebrand, Tools tab, Merge via the system picker (PDFium on Android, thumbnails), OCR on PDF pages (ML Kit read "Beta page 1/2/3" exactly), searchable PDF + .txt, Unlock (encrypted fixture). Earlier session: launch, portal → Studio → Result, rewarded ad → Gallery save, share-in from Files, privacy link, banners.
**Not verified on a device:** document scanner and background removal (need current Google Play services – the emulator's is out of date), passport face detection. **Test these on a real phone before release.**

## 5. Open items

- **Real-phone verification before Play production promotion:**
  - Test **Scan document**, **Remove background**, and **Passport photo face guides** on a physical Android phone with current Google Play services.
  - Verify live Play Billing test purchase / restore with a licence tester on Closed/Internal Testing (`snapspec_pro`: `monthly` and `yearly` base plans).
- **App size (resolved for 1.0.0):** Kept bundled ML Kit models (`89,062,458` B release `android-x64` APK; ~50 MB/ABI Play delivery) so OCR and passport guides work 100% offline on first launch.
- **Not buildable yet:** adding a password to a PDF (no open-source encryption writer for Flutter).
- **Data:** second pass done (29 Nov 2026): 151 presets (16 verified — `docs/presets_verification.md`); kept unverified SSC photo slots with clear non-affiliation & catalogue disclaimer.
- **Completed before production (5 Dec 2026):**
  - Updated `DESIGN.md` and `README.md` to current architecture & preset counts (`151` presets, `16` verified).
  - Synced `PrivacyPromiseScreen` with `privacy.html` (RevenueCat disclosure) and guarded `OcrScreen`.
  - Refreshed Play Store screenshots (`store_assets/screenshots/01_home.png` through `06_settings_dark.png`, 1080×2400) on `Antigravity_Test`.
  - Performance pass: full-memory PDFium opening (eliminates Windows desktop timeouts), merged `renderPages`/`thumbnail` & `ImageConverter` isolates, sample-only scale selection in `PdfShrinker`, raw-buffer `Cutout`, isolate JSON preset seeding + O(1) lookup, concurrent Vault load, `VersionThumb` future caching + preview `cacheHeight`/`RepaintBoundary`.
  - Cold-start benchmark (`Antigravity_Test`, `am start -W -S` after `adb install -r`): baseline Run 1 = `4460 ms`, Run 2 = `1552 ms`, Run 3 = `1424 ms` (median `1552 ms`) -> post-opt Run 1 = `3581 ms` (-19.7% first launch), Run 2 = `1593 ms`, Run 3 = `1648 ms` (median `1648 ms`; + post-install settled launch `1491 ms`).

**User-only tasks:** AdMob payment profile + register own phone as test device · back up the keystore off this PC and change its password (then update `key.properties`) · commit & push `website/` updates (`privacy.html`, `disclaimer.html`) · upload new `app-release.aab` (`1.0.3+6`) and refreshed `store_assets/screenshots/` to Play Console, confirm Data safety / RevenueCat / ML Kit / Play In-App Updates declarations, verify Play Billing, Play In-App Updates & ML Kit tools on a real phone during Closed Testing, soak, then promote to Production · link the Play listing in AdMob after launch · legal review of privacy/terms.

## 6. Permissions (merged release manifest, 17 Dec 2026 AAB `1.0.2+5`)

INTERNET, ACCESS_NETWORK_STATE (app: ads, connectivity checks) · `com.android.vending.BILLING` (Play Billing Library, via in_app_purchase_android) · WRITE_EXTERNAL_STORAGE maxSdk 29 (app: Gallery save on Android ≤ 10) · `com.google.android.gms.permission.AD_ID`, ACCESS_ADSERVICES_AD_ID/ATTRIBUTION/TOPICS (Google Mobile Ads) · WAKE_LOCK (WorkManager via Mobile Ads) · `…DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` (AndroidX). **No CAMERA permission** (camera use goes through the system camera app / Google's scanner). FOREGROUND_SERVICE removed with `tools:node="remove"`. Evidence: `docs/audit/fix_evidence/final_release_permissions.txt`.

## 7. Gotchas

- **Never open `android/key.properties` or `*.jks`.** Don't build/upload the Play bundle without the owner's explicit OK.
- **AdMob policy:** no ads in editors (Studio, tool screens) or beside Save/Share. The processing screen must keep showing real content (the user's file, the current step), load its banner only after the interstitial was tried, and keep the 90 s interstitial cooldown; rewarded stays opt-in.
- **R8:** `proguard-rules.pro` has only specific `-dontwarn` lines (Play Core, ML Kit text recognition's optional Chinese/Devanagari/Japanese/Korean models). Never add wildcards; take new rules from `build/app/outputs/mapping/release/missing_rules.txt`.
- **pdfrx:** call `PdfTools.ensureInitialized()` (done inside every `PdfTools` method). Tests set `PdfTools.initializer = pdfrxInitialize` in `setUpAll`. Widget tests that hit PDFium or isolates need real time: use `test/helpers/pump.dart` `pumpUntilFound` / `tester.runAsync`.
- **Isolates:** never call `Isolate.run` with a closure defined inside a `State` method – it captures the widget context and fails ("object is unsendable"). Use a top-level function that receives only the bytes (see `prepareJpeg`).
- **Widget tests:** override `adServiceProvider` → `NoAdService()` and `connectivityCheckProvider` → `() async => true`; use a phone-sized surface (`physicalSize 1080×2400`, `devicePixelRatio 2.625`) and scroll with `scrollUntilVisible` + `ensureVisible` before tapping (lists build lazily); pump twice with a duration before contrast checks (button colour animations); don't leave spinners on screen with `pumpAndSettle`.
- **Scripted edits:** after `dart format`, anchors in multi-line strings may move – check every scripted replacement actually applied (one silently skipped edit broke Merge's initial files once; tests caught it).
- **Emulator on this PC (16 GB RAM):** build the APK first, then `emulator -avd Antigravity_Test -gpu host -memory 2048` (swiftshader crashed repeatedly; the emulator can still exit on its own – just restart). In Git Bash set `MSYS_NO_PATHCONV=1` before `adb` commands with `/sdcard/...` paths. Screenshots: `adb shell screencap -p /data/local/tmp/x.png` + `adb pull` (never into /sdcard). The emulator has an old `com.suvraneel.document_shrinking` install that also appears in share sheets.
- **Colours:** always `AppColors.of(context)`; no hex in widgets. **Copy:** English only; `flutter gen-l10n` after editing `app_en.arb`. Fonts are bundled (no runtime downloads).
- **Passport rules:** only use values read on official government pages; record them in `docs/id_photo_sources.md` and `IdPhotoSpecs`. Don't add background replacement for ID photos (offices reject altered photos).

## 8. History (short)

- 17–18 Nov: critical engine fixes, persistent Vault, signing, Stitch redesign, honest claims, ads/internet requirement, real AdMob, legal pages, adaptive icon, package rename, polish passes 1–2.
- 20 Nov: independent audit (77 / 48) → fixes (Antigravity Task 1, Claude the rest) → re-score **97 / 70, Ready for Internal testing** (`docs/audit/FIX_REPORT.md`); compression rewrite; Resize-to-KB fix.
- 21 Nov: Tier 1 tools, Tier 2 tools, privacy-first rebrand, website update (live), R8 rules, emulator check, benchmark prompt.
- 12 Dec: Major 4-phase reliability & UX overhaul:
  - **Engines:** PDFium-backed text-rect search (`PdfTools.findTextRects`), `LZWDecode`/`RunLengthDecode` stream decoding, inline image extraction hardening, stream deduplication & orphan catalog pruning on merge (`PdfTidy`), anisotropic `dpiX`/`dpiY` & classic-xref `padPdf` conversion (`PdfCompressor`), `ObjStm` structure compliance (`ComplianceChecker`), row-by-row area-averaging downscale & speck-trimming `inkBounds` (`ImageQuality`), EXIF/APP14 marker-walk JFIF density patching, palette-quantized PNG conversion, bilinear/decontaminated `Cutout`, and pure-Dart page corner detection (`Perspective.detectCorners`).
  - **Platform, billing & storage:** `armeabi-v7a` ABI support, `allowBackup=false`, PDF `ACTION_VIEW` & predictive back manifest support, serialized UUID share-batch intake (`MainActivity.kt` + `ShareIntake`), queued Vault/Repository writes + `SettingsStore` `.bak` recovery, `BillingService` re-emission & Settings restore fix, AdMob connectivity/reward-timeout/consent retry resilience.
  - **Core UI & Studio/Result/Vault/Settings:** Studio interactive crop/rotate (`_StudioCropDialog`), page reorder, DOP date picker + live Slate preview, pre-ad encrypted PDF validation; Result zoomable Before/After inspection, multi-page PDF previews (ad-free), and "Adjust in Studio"; Vault search/Filters, plain-English slot titles, lazy thumbnails, and bottom-sheet actions; QuickTool 1 KB default & quick KB chips; Tools tab live search + active-tab banner gating; Settings Storage card + cache clearing.
  - **Standalone tools & Output:** Shared `PdfThumbCache`, ToolOutput fullscreen viewer/rename/Vault save, Redact search-and-mark text, Fill & Sign zoom/undo/redo/signature reuse/image-sign/ink colors/48dp hit targets, Straighten auto-corners/rotate 90°/loupe, Watermark live preview/tiling/colors, OCR editable text & non-Latin warning, Organise duplicate page, Split & PDF-to-Images tap-to-toggle page chips, PDF-to-Images crisp PNG output, Convert/Images-to-PDF custom limits + rotation + Clear all, Remove Background sky-blue backdrop, Unlock owner-restriction removal, and share-intake routing into standalone tools (`42` new tests across Phases 1–4).

Key docs: `README.md`, `DESIGN.md`, `docs/audit/AUDIT_REPORT.md`, `docs/audit/FIX_REPORT.md`, `docs/presets_verification.md`, `docs/id_photo_sources.md`, `store_assets/play_listing.md`, `TOOLS_BENCHMARK_PROMPT.md`.
