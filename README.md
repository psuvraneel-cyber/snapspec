# SnapSpec: Photo & PDF Tools

Private PDF and photo tools for Android (Flutter). Every tool works on the phone;
nothing the user opens is uploaded. The free version shows Google AdMob ads;
SnapSpec Pro (Google Play subscription) removes them. The app opens offline.

Package: `com.suvraneel.snapspec` · Version 1.0.0+3 (`1.0.0`) · English only.

## Features

- **Tools tab (on-device, searchable):**
  - PDF: scan document (ML Kit document scanner), images to PDF (with rotate & custom KB limit), merge (reorder controls & size warnings), split & extract (tap-to-toggle page chips), organise pages (duplicate, rotate, reorder with cached thumbnails), PDF to images (JPG or crisp PNG, tap page chips), fill & sign (zoomable canvas, undo/redo, signature reuse, image signature, ink color), extract text (OCR with page thumbnails, editable text, non-Latin warnings) and searchable PDF, redact (drag or search-and-mark text via PDFium), watermark & page numbers (live preview, tiled/diagonal, grey/blue/red), unlock PDF (open password & owner-restriction removal), compress PDF. Merge/split/organise use PDFium (pdfrx) and keep text selectable.
  - Photos: passport & visa photos (US, UK, Canada, Australia, India e-Visa; rules from official pages, see `docs/id_photo_sources.md`, tilt detection & guide reset), convert & resize images (HEIC to JPG, custom px & KB limits), remove background (ML Kit subject segmentation; transparent, white, light grey, sky blue; warns not for passports), straighten a photo (auto edge detection, 90° rotation, magnified corner loupe), resize photo to KB, signature cleaner.
- **Studio, Result & Vault:**
  - Studio includes interactive crop/rotate with optional portal-aspect locking, PDF page reordering, date picker + live Name/DOP strip preview, and pre-ad encrypted PDF checks.
  - Result provides zoomable Before/After comparison, multi-page PDF inspection, and 1-tap return to Studio on failed checks.
  - Vault supports plain-English slot titles, search & Photos/PDFs filters, lazy thumbnails, and fullscreen viewer / Redo in Studio / Save / Share / Delete actions.
- **Forms with exact size rules:** 151 exam/ID portal presets (16 verified against
  official notices, `docs/presets_verification.md`), image and PDF engines that hit
  pixel/KB/DPI windows and re-check the output.
- **Privacy-first:** Home leads with a privacy card and a plain-English Privacy
  promise screen; ads and ML Kit statistics are disclosed honestly.
- Vault on the device, share-in from other apps, light/dark/high-contrast themes,
  WCAG AA contrast, 48 dp targets, 200% text tested.
- Monetization: Free tools give 3 ad-free uses a month (shared by all of them); after that a short ad plays on a processing screen while each file is made. Premium tools (Remove background, Passport photo, Fill & sign, Redact, Watermark, Unlock, Organise, OCR) need one opt-in rewarded ad per file, watched before the file is made. SnapSpec Pro (Google Play subscription `snapspec_pro`: base plans `monthly` and `yearly`, with a free-trial offer on yearly) removes all ads, unlocks every tool and works offline. Google UMP consent; Save/Share is never behind an ad.

## Architecture

See [`HANDOFF.md`](HANDOFF.md) for the full map. In short:

- `lib/core/utils/` – shrink engines (`binary_kb_compressor.dart`,
  `image_quality.dart`, `pdf_shrinker.dart`, `pdf_rasterizer.dart`), compliance
  checks, formatters, temp files.
- `lib/core/ads/` – AdMob service, banner slot, reward gate.
- `lib/core/database/` – Vault repository and file store.
- `lib/features/` – screens (home, portal, search, studio, result, vault,
  settings, quick tools, internet gate).
- State: Riverpod providers; theme via the `AppColors` ThemeExtension and tokens
  in `lib/core/theme/tokens.dart`.

## Setup

- Flutter **3.41.x** stable, Dart 3.x
- **JDK 17** (Android Studio's bundled Java 25 breaks the Gradle CLI)
- `flutter pub get`

## Everyday commands

```powershell
flutter analyze --fatal-infos
```

```powershell
dart format --output=none --set-exit-if-changed lib test tool
```

```powershell
flutter test
```

```powershell
flutter build apk --debug --target-platform android-x64
```

Debug builds use Google's test ad units.

## Release

```powershell
powershell -ExecutionPolicy Bypass -File scripts\build_release.ps1
```

Builds the signed Play bundle with production AdMob IDs (`config/admob.prod.json`,
`ENV=prod`). Requires `android/key.properties` and the upload keystore, which are
not in version control.

## Legal

- Privacy policy: https://psuvraneel-cyber.github.io/snapspec/privacy.html
- Terms: https://psuvraneel-cyber.github.io/snapspec/terms.html
- Disclaimer and official sources: https://psuvraneel-cyber.github.io/snapspec/disclaimer.html

SnapSpec is not affiliated with any government body or exam authority.
