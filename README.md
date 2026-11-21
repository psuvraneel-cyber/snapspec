# SnapSpec: Photo & PDF Tools

Private PDF and photo tools for Android (Flutter). Every tool works on the phone;
nothing the user opens is uploaded. The app is free and shows Google AdMob ads, so
it needs an internet connection.

Package: `com.suvraneel.snapspec` · Version 1.0.0 · English only.

## Features

- **Tools tab (on-device):**
  - PDF: scan document (ML Kit document scanner), images to PDF, merge, split &
    extract, organise pages, PDF to images, fill & sign, extract text (OCR) and
    searchable PDF, redact, watermark & page numbers, unlock PDF, compress PDF.
    Merge/split/organise use PDFium (pdfrx) and keep text selectable.
  - Photos: passport & visa photos (US, UK, Canada, Australia, India e-Visa; rules
    from official pages, see `docs/id_photo_sources.md`), convert & resize images
    (HEIC to JPG, KB/MB limits), remove background (ML Kit subject segmentation),
    straighten a photo, resize photo to KB, signature cleaner.
- **Forms with exact size rules:** 156 exam/ID portal presets (14 verified against
  official notices, `docs/presets_verification.md`), image and PDF engines that hit
  pixel/KB/DPI windows and re-check the output.
- **Privacy-first:** Home leads with a privacy card and a plain-English Privacy
  promise screen; ads and ML Kit statistics are disclosed honestly.
- Vault on the device, share-in from other apps, light/dark/high-contrast themes,
  WCAG AA contrast, 48 dp targets, 200% text tested.
- Ads: banners away from editors and Save/Share, one opt-in rewarded ad per saved
  result, capped interstitial, Google UMP consent.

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
