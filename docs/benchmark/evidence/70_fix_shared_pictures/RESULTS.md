# Shared pictures in Compress PDF + copy fixes – 27 Nov 2026

**Problem (found in the release check, 69_release_apk):** a PDF whose 7 MB photo is stored once and drawn on all 3 pages fell back to page images. PdfCompressor skipped every picture used more than once.

**Fix:**
- A stored picture used on several pages is replaced on all of them or on none, and only if the copies together are ≥10 % smaller than the one original.
- The size estimate counts the original once.
- A render-check failure on any copy leaves the whole group alone.
- Identical copies are decoded once and count once against the memory budget.

| Check | Before | After |
|---|---|---|
| report_with_photo.pdf, 50–300 KB, host | null → page images | 304,886 B, text kept, q52 @150 DPI, 1.8 s |
| Same file, release APK on the emulator | 295.5 KB, page images, text lost, 58 s | 297.7 KB, all checks pass, text on all 3 pages, 3 bookmarks + title kept, 9.5 s [01_compress_shared_photo_release.png, out_compress_shared_photo.pdf] |
| Benchmark compress cases (18) | – | identical to 67_fix_compress [harness_compress.csv] |

**Copy:**
- Compress intro: "Scans and PDFs are rebuilt to fit." → "A PDF keeps its text when shrinking its pictures is enough; photos and scans are rebuilt to fit."
- Upload card: "Up to 20 pages." → "Up to 20 photos; a PDF may have more pages." Both verified in the release build.

**Tests:** 2 new compressor tests (one big photo shared by every page; a shared picture where copies wouldn't save space); the old shared-logo test now checks no growth and text kept instead of the old rule. **Full suite: 313 passed; analyze clean.** No crash lines in logcat.
