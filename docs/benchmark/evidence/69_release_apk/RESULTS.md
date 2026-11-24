# Release APK check – 24 Nov 2026

**Build:** `flutter build apk --release --target-platform android-x64 --android-project-arg ADMOB_APP_ID=ca-app-pub-3940256099942544~3347511713`
- R8 minify and resource shrinking on; 77.4 MB; not debuggable.
- Contains `lib/x86_64/libpdfium.so`.
- Manifest AdMob ID is Google's test ID, and Dart ad units are test units (no `ENV=prod`) [apk_inspection.txt, build_release_apk.log].

**Device:** Android 14 emulator (sdk_gphone64_x86_64). Every tool was driven through the real UI and the system file picker. Each save went through the rewarded test ad and the system save dialog.

| Tool | Input | Result | Evidence |
|---|---|---|---|
| Compress PDF (50–300 KB) | report_with_photo.pdf, 7.2 MB, one 7 MB photo shared by all 3 pages | 295.5 KB, valid, 3 pages. **Fell back to page images** (text not selectable, warning shown): the compressor skips pictures shared across pages | 01_compress_result.png, out_compress_report_with_photo.pdf |
| Compress PDF (50–300 KB) | scan_5.pdf, 4.6 MB | **Text-keeping path**: 298.0 KB, all checks pass, no warning, 33.6 s | 02_compress_scan_kept.png |
| Watermark & page numbers | rich_features.pdf | 9.9 → 11.6 KB, text on all pages, watermark + "Page n of 3" selectable; outline 3, links 6, notes 3, fields 2, title/author kept | out_watermark_rich.pdf |
| Organise pages | rich_features.pdf: remove p2, rotate p1 90°, move p3 to top | order p3, p1 (90°); outline 3, fields 2, title/author kept | out_organise_rich.pdf |
| Convert & resize images | 12 MP JPEG with GPS + Make, orientation 6 | 3000×4000, **no GPS, no Make**, orientation applied | convert_exif.txt |

**Crashes:** none. The app process stayed alive from launch to the end, and logcat has 0 FATAL / Flutter errors [logcat_crashes.txt].

**Found:**
1. **Compressor:** a large picture shared across pages blocks the text-keeping path.
2. **Outdated copy:** the Compress screen intro says "Scans and PDFs are rebuilt to fit", and the upload card says "Up to 20 pages". Both are outdated for a single PDF.
