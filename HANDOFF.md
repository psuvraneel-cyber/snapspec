# SnapSpec – Handoff (21 Nov 2026)

Private PDF & photo tools for Android (Flutter). Every tool runs on the phone and nothing the user opens is uploaded. Also fits photos, signatures and PDFs to exam / ID portal rules (px, KB window, DPI). Monetised with Google AdMob (internet required).

- **App name:** SnapSpec: Photo & PDF Tools · **Package:** `com.suvraneel.snapspec` (Dart package is still `document_shrinking` – imports use `package:document_shrinking/...`; do not rename) · **Version** 1.0.0+1 · English only.
- **Toolchain:** Flutter 3.41.x stable, Dart 3.11, **JDK 17** (`C:\Program Files\Microsoft\jdk-17.0.18.8-hotspot`; Android Studio's Java 25 breaks the Gradle CLI). Windows shows "enable Developer Mode" for plugin symlinks – Android builds work anyway.
- **Quality gates (21 Nov 2026):** `flutter analyze --fatal-infos` clean · `dart format` clean · `flutter test` = **215 passing** · debug and R8 release APKs build.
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

**Output:** every tool ends on `ToolOutputScreen` – Save (Gallery for images, file picker for others) and Share (multi-file) behind **one rewarded ad per result** (`RewardGate`), inline banner, capped interstitial on leave. No ads inside editors.

**Portal flow (unchanged):** Portal checklist → Studio → Result (re-checks px/KB/DPI from the file itself) → Vault.

## 2. Architecture map

| Path | What it is |
|---|---|
| `main.dart` | App, themes, `InternetGate`, settings restore, OFL licence; sets `PdfTools.initializer = pdfrxFlutterInitialize` |
| `core/pdf/` | `pdf_tools.dart` (PDFium via pdfrx 2.4.5: open/merge/split/organize/render/thumbnail/imagesToPdf/stampPages/needsPassword/unlock, `PdfToolException`), `page_ranges.dart`, `searchable_pdf.dart` |
| `core/photo/` | `id_photo.dart` (specs, `computeCrop`, `checkBackground`, `make`), `image_converter.dart`, `perspective.dart`, `cutout.dart`, `prepare.dart` (`prepareJpeg`: EXIF-free JPEG so ML Kit and pixel code agree), `platform_decode.dart` |
| `core/utils/` | `binary_kb_compressor.dart` (ShrinkEngine incl. `keepShape`), `image_quality.dart`, `pdf_shrinker.dart`, `pdf_rasterizer.dart`, `compliance_checker.dart`, `dpi_header_patcher.dart`, `formatters.dart`, `temp_files.dart` (`writeForShare`, `writeManyForShare`) |
| `core/ads/`, `core/database/`, `core/settings_store.dart`, `core/legal.dart`, `core/share_intake.dart`, `core/theme/`, `core/widgets/` | as before (AdMob service/banner/reward gate, Vault store, settings, legal URLs, share-in channel, `AppColors` + tokens, shared widgets) |
| `features/tools/` | `tools_screen.dart` (`pdfTools`, `photoTools` lists), one screen per tool, `tool_output_screen.dart`, `ml_services.dart` (`mlKitOcr`, `mlKitSegment` – injectable), `stamp_renderer.dart`, `widgets/tool_common.dart` (`ToolScaffold`, `ToolPickers`, `PickedFile`, `ToolOutput`, `PdfPageThumb`, `ToolLimits`, `formatBytes`) |
| `features/privacy/privacy_promise_screen.dart` | plain-English promise; must stay true to code and policy (ads use advertising ID; ML Kit may send anonymous stats) |
| `features/home/` | shell (4 tabs, share-intake routing), Home + `widgets/` (`home_header`, `popular_tools` incl. `PrivacyCard`, `continue_section`, `popular_grid`, `category_list`, `legal_footer`) |
| `features/` other | `home_search`, `portal`, `studio_editor`, `verification_report`, `vault_history`, `settings` (Privacy first), `quick_tools`, `gate` |
| `models/` | `portal_preset.dart` (`flexibleSize`, `sourceUrl`, `lastVerified`), `portal_group.dart`, `document_models.dart`, `input_file.dart` |

Assets: `assets/presets/portal_specs_v1.json` (151 presets, 16 verified – `docs/presets_verification.md`), icons, Plus Jakarta Sans.

## 3. Tests

`test/tools/` – PDF tools on real PDFium (`pdfrxInitialize`), page ranges, ID photo geometry/outputs per country, converter, Tier 2 engines (perspective, cutout, unlock with the real RC4 fixture `test/fixtures/locked_secret.pdf`, redaction removes text, searchable PDF text extractable but invisible), every tool screen end to end, accessibility (tap targets, labels, contrast) and 200 % text on all new screens. `test/ui/rebrand_test.dart` – Home order, Privacy promise disclosures, All tools, search, Settings order, boot tagline. Plus the earlier engine, audit and UI suites.

## 4. Device check (emulator, R8 release APK, test ads)

Verified: Home rebrand, Tools tab, Merge via the system picker (PDFium on Android, thumbnails), OCR on PDF pages (ML Kit read "Beta page 1/2/3" exactly), searchable PDF + .txt, Unlock (encrypted fixture). Earlier session: launch, portal → Studio → Result, rewarded ad → Gallery save, share-in from Files, privacy link, banners.
**Not verified on a device:** document scanner and background removal (need current Google Play services – the emulator's is out of date), passport face detection. **Test these on a real phone before release.**

## 5. Open items

- **Real-phone test** of Scan document, Remove background, Passport photo face guides, and the compression fixes.
- **Benchmark vs industry tools:** run `TOOLS_BENCHMARK_PROMPT.md` (local reference tools only, no uploads) → `docs/benchmark/BENCHMARK_REPORT.md`.
- **App size (owner decision):** release APK with arm64 + x86_64 ≈ 77 MB; per-ABI download ≈ 50 MB (ML Kit OCR ~10.6 MB + face ~8 MB + PDFium ~6 MB per ABI). Switching OCR and face detection to Play-services (unbundled) variants saves ~19 MB per ABI but needs a real-phone test.
- **SnapSpec Pro / Play Billing:** built (branch `feature/pro-and-ads`). Free tools give 3 ad-free uses a month (shared by all of them); after that a short ad plays on a processing screen while each file is made. Premium tools (Remove background, Passport photo, Fill & sign, Redact, Watermark, Unlock, Organise, OCR) need one opt-in rewarded ad per file, watched before the file is made. SnapSpec Pro (Google Play subscription `snapspec_pro`: base plans `monthly` and `yearly`, with a free-trial offer on yearly) removes all ads, unlocks every tool and works offline. Owner must create the subscription and base plans in Play Console, set local prices, and test purchases with licence testers on an internal-testing build.
- **Not buildable yet:** adding a password to a PDF (no open-source encryption writer for Flutter).
- **Data:** second pass done (29 Nov 2026): 2 more verified, 5 removed (no such upload), 17 still unverified – see `docs/presets_verification.md`. Other SSC photo slots (MTS, GD, JE, CPO) may also be live-capture now.
- **Docs:** `DESIGN.md` still describes the pre-tools Home – update it to the privacy-first layout and Tools tab.
- Audit leftovers: Task 13 three-run cold-start median (one emulator run: 3794 ms).

**User-only tasks:** AdMob payment profile + register own phone as test device · back up the keystore off this PC and change its password (then update `key.properties`) · Play Console: Data safety (advertising ID shared with Google for ads; files not collected), content rating, audience 18+, ads declaration, upload listing text (`store_assets/play_listing.md`) and screenshots (`store_assets/screenshots/` – retake to show the new Home/Tools) · build `scripts/build_release.ps1` → Internal testing → Closed testing (≥ 12 testers × 14 days) → production · link the Play listing in AdMob after launch · legal review of privacy/terms.

## 6. Permissions (merged release manifest, 21 Nov 2026)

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

Key docs: `README.md`, `DESIGN.md` (needs update), `docs/audit/AUDIT_REPORT.md`, `docs/audit/FIX_REPORT.md`, `docs/presets_verification.md`, `docs/id_photo_sources.md`, `store_assets/play_listing.md`, `TOOLS_BENCHMARK_PROMPT.md`.
