# SnapSpec: Photo & PDF Tools

Android app (Flutter) that fits photos, signatures and PDFs to the exact rules of
online application portals: pixel size, KB window, DPI and format. All processing
happens on the phone; files are never uploaded. The app is free and shows Google
AdMob ads, so it needs an internet connection.

Package: `com.suvraneel.snapspec` · Version 1.0.0 · English only.

## Features

- **Portal-first flow:** pick a portal (156 catalogue presets), see its document
  checklist, fit each slot, keep results in the on-device Vault.
- **Image engine:** aspect-safe crop (photos) or fit (signatures), area-average
  downscaling, paper clean-up that flattens shadows and crops to the ink,
  binary search for the KB window, JFIF DPI patching, lossless padding up to the
  minimum size, optional name/date strip.
- **PDF engine:** combine photos, scans and PDFs (up to 20 pages, 60 MB), keep an
  already-fitting PDF untouched, otherwise rebuild pages, preferring lower
  resolution over heavy JPEG compression, with a scanner look for photographed
  pages.
- **Honest results:** the Result screen re-reads the output file itself (format,
  pixels, KB, DPI, PDF structure) and lists quality warnings (heavy compression,
  image filling only part of the box, unreadable pages).
- Share files into the app from other apps; Save to Gallery / Files; Share.
- Light, dark and high-contrast themes; WCAG AA contrast; 48 dp touch targets.
- Ads: banners away from Studio and Save/Share, an opt-in rewarded ad per saved
  file, a capped interstitial; Google UMP consent.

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
