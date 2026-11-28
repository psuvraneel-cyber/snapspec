# Release APK check of the new PDF code (29 Nov 2026)

Release APK (x86_64, R8, Google test ads) built from `feature/quality-gaps`
(bb06099), run on the Android 14 emulator, driven with tool/benchmark/adb_ui.py.

| Check | Result |
|---|---|
| Merge rich_features.pdf (2 form fields, 3 bookmarks) + mixed.pdf (15.9 MB, 1 field, 4 bookmarks) | 2.9 s; 7 pages; **3 form fields, all 7 bookmarks**; compact object streams; `qpdf --check` clean (merged_device.pdf) |
| Compress mixed.pdf (forms XObject picture, inline image, CMYK, 1-bit) to 50–300 KB | 5.7 s; **15.9 MB → 284.6 KB**; text on all 4 pages, 4 bookmarks and the form field kept; `qpdf --check` clean (compress_mixed_device.pdf); before this work the same file fell back to page images |
| Free-use counter | 3 → 2 after the merge, as expected |
| Crashes | none |

Fill & sign / watermark overlays were not driven on the device (drawing a
signature by adb is unreliable); they share the Dart writer exercised above
and are covered by test/tools/pdf_overlay_test.dart.
