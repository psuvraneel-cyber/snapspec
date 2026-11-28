# SnapSpec tools benchmark – 21 Nov 2026

SnapSpec: Photo & PDF Tools (`com.suvraneel.snapspec`, commit `5ca8c7c`) compared with local industry reference tools. Every number below was produced in this run and is stored under `docs/benchmark/evidence/`. File names in square brackets point to that folder. Labels: **[FACT]** means measured or quoted. **[ASSESSMENT]** means my judgement, with the facts it rests on cited.

---

## 1. Summary

| | |
|---|---|
| **Overall score** | **71.6 / 100** (mean of 19 tools) [40_scores/scores.csv] |
| **Verification coverage** | 1715 / 1900 points = **90.3 %** (the score is a lower bound; unverified criteria score 0) |
| Above standard | 1 – Signature cleaner |
| At standard | 8 – PDF to images, OCR + searchable PDF, Redact, Unlock, Passport photo, Convert & resize, Resize to KB, Straighten |
| Below standard | 7 – Compress PDF, Merge, Split, Organise, Images to PDF, Fill & sign, Watermark |
| Not determined | 3 – Scan document, Remove background, Studio presets (core metric not verifiable here) |

| Tool | Score | Gates | Quality | Parity | Robust | Perf | Privacy | Verdict |
|---|---|---|---|---|---|---|---|---|
| Compress PDF | 69.2 | 30 | 6.2 | 15 | 8 | 0 | 10 | Below |
| Merge PDFs | 76.3 | 30 | 8.3 | 10 | 8 | 10 | 10 | Below |
| Split & extract pages | 81.3 | 30 | 8.3 | 15 | 8 | 10 | 10 | Below |
| Organise pages | 81.3 | 30 | 8.3 | 15 | 8 | 10 | 10 | Below |
| PDF to images | 75.2 | 30 | 11.7 | 7.5 | 6 | 10 | 10 | At |
| Images to PDF | 58.0 | **0** | 22.9 | 11.2 | 8.9 | 5 | 10 | Below |
| Scan document | 14.0 | 0* | 0* | 10 | 0* | 0* | 4 | Not determined |
| Fill & sign | 67.5 | 30 | 8.3 | 11.2 | 8 | 0 | 10 | Below |
| Extract text (OCR) + searchable PDF | 78.5 | 30 | 12.5 | 10 | 6 | 10 | 10 | At |
| Redact PDF | 79.7 | 30 | 16.7 | 15 | 8 | 0* | 10 | At |
| Watermark & page numbers | 61.3 | 30 | 8.3 | 5 | 8 | 0 | 10 | Below |
| Unlock PDF | 96.0 | 30 | 25 | 15 | 6 | 10 | 10 | At |
| Passport & visa photo | 74.2 | 30 | 16.7 | 7.5 | 10 | 0 | 10 | At |
| Convert & resize images | 87.0 | 30 | 25 | 10 | 10 | 5 | **7** | At |
| Resize photo to KB | 86.9 | 30 | 24.4 | 7.5 | 10 | 5 | 10 | At |
| Remove background | 57.5 | 30 | 0* | 7.5 | 10 | 0* | 10 | Not determined |
| Straighten a photo | 82.5 | 30 | 25 | 7.5 | 10 | 0 | 10 | At |
| Signature cleaner | 85.0 | 30 | 25 | 0* | 10 | 10 | 10 | Above |
| Studio portal presets | 48.9 | 30 | 0* | 0* | 8.9 | 0* | 10 | Not determined |

\* = not verified (0 points; see §6). The full arithmetic, with the basis for every point, is in [40_scores/score_detail.md].

**Verdict rule** [ASSESSMENT]:
- **Below:** a gate failed, or quality scored under 10/25 (on average more than 10 % worse than the reference).
- **Above:** gates pass, quality is 25/25, and SnapSpec measurably beats the reference on a primary metric.
- **At:** everything else.
- **Not determined:** the gate or quality criterion could not be measured.

Merge, Split and Organise are "Below" only on the quality criterion: their text and order are exact, but they drop document features and carry size overhead relative to qpdf (§4.2).

### Top 10 gaps

| # | Gap | Tool | Evidence |
|---|---|---|---|
| 1 | **[FACT]** Compress PDF rasterises vector PDFs. A 5-page, 5,943 B vector PDF grows to 99,089–653,636 B, and selectable characters fall from 3,904 to 0. Ghostscript /ebook gives 6,145 B, keeps all 3,904 characters and has SSIM 0.9988. | Compress PDF | 10_compress/compress_metrics.csv |
| 2 | **[FACT]** **Privacy leak:** "Convert & resize" to JPG with no size limit keeps the source's GPS position and camera Make in EXIF (`photo_12mp_exif6_gps__jpg_s0_kb0.jpg`: GPS = True, Make = BenchmarkCam). It is 1 of 168 image outputs checked, and the only leak. | Convert | 30_cross/privacy_exif.csv, 18_convert/convert_metrics.csv |
| 3 | **[FACT]** Images to PDF doesn't flatten transparency. Fully transparent pixels show their hidden RGB (corner [36,120,24]; it should be white), giving SSIM 0.6357 against the white-flattened source. Gate failed. | Images to PDF | 13_images_to_pdf/images_to_pdf_metrics.csv |
| 4 | **[FACT]** Watermark & page numbers redraws every page as an image: 5,943 B becomes 1,594,824 B (268×), and selectable text drops from 5/5 pages to 0. A vector overlay (qpdf `--overlay`) gives 9,053 B (1.52×) and keeps text on 5/5 pages. | Watermark | 14_stamp/stamp_metrics.csv |
| 5 | **[FACT]** Merge, Split and Organise drop AcroForm fields, the outline (bookmarks), Title/Author and PDF/A identification, all of which qpdf keeps. Example: organising rich_features.pdf keeps 2 of 8 features that qpdf keeps. Links and annotations are kept. | Merge/Split/Organise | 11_merge_split/merge_split_metrics.csv |
| 6 | **[FACT]** At tight targets, Compress PDF on scans reports success but the output is unreadable: Tesseract CER is 0.7984 (scan_5 @100 KB), 1.0 (scan_20 @100 KB) and 0.711 (scan_20 @300 KB), against 0.0 on the originals. A warning is shown. | Compress PDF | 10_compress/compress_metrics.csv |
| 7 | **[FACT]** A truncated PDF is reported as *"This PDF is password-protected. Remove the password first."* by every PDF tool, and `needsPassword()` returns true for a JPEG renamed .pdf and for an empty file. | All PDF tools | 30_cross/robustness.csv |
| 8 | **[FACT]** Fill & sign flattens the signed page to a 200 DPI JPEG: 5,943 B becomes 292,162 B (49×) and that page's selectable text drops to 0. | Fill & sign | 14_stamp/stamp_metrics.csv |
| 9 | **[FACT]** Speed against references on the same host: compress 15.1× Ghostscript; straighten 184× OpenCV; watermark 4,609 ms vs 20 ms; passport 532 ms vs 32 ms (PIL). | several | 10_compress, 21_perspective, 14_stamp, 17_id_photo |
| 10 | **[FACT]** On the emulator, face-based guides put the head top 17.6–21.0 % of head height away from the true top on all 7 detected synthetic portraits (limit ±5 %). The synthetic heads have no hair, which inflates this error [ASSESSMENT]. | Passport photo | 17_id_photo/face_guides_device.csv |

---

## 2. Method

### Environment [FACT] [00_setup/]
- **Host:** 13th Gen Intel Core i5-13420H, 15.7 GB RAM, Windows 11 Home 10.0.26300 [00_setup/reference_tools.txt].
- **Flutter** 3.41.6, **Dart** 3.11.4 [00_setup/flutter_version.txt].
- **Baseline:** `flutter analyze --fatal-infos` found no issues and `flutter test` passed 215/215 before any benchmark work [00_setup/flutter_analyze.txt, flutter_test.txt]. Git tree clean at `5ca8c7c` [00_setup/git_status.txt, git_log.txt].
- **Device:** Android emulator `Antigravity_Test`, `sdk_gphone64_x86_64`, Android 14, Google Play services 23.18.18 (outdated for subject segmentation, see §6) [20_device/device_info.txt]. No physical phone was available.
- **Reference tools** [00_setup/reference_tools.txt]:
  - PDF: Ghostscript 10.08.0, qpdf 12.4.2, Poppler 26.09.0 (pdftoppm, pdftotext, pdfinfo, pdfimages)
  - OCR: Tesseract 5.4.0 (eng)
  - Images: ImageMagick 7.1.2-36 (reads HEIC but cannot write it), ExifTool 13.64, libjpeg-turbo 3.2.1 `cjpeg` (mozjpeg is not packaged for winget, so it is the JPEG reference)
  - Python 3.14.6 with numpy 2.4.1, scikit-image 0.26.0, opencv-python 5.1.0.95, pikepdf 10.18.2, jiwer 4.0.0, img2pdf 0.6.3, reportlab 5.1.0, rembg 2.0.87 (u2net)
- Installed with your consent in chat (winget, the signed Artifex Ghostscript installer, pip --user, the rembg u2net model).

### How SnapSpec was run
- **Off-device:** Dart tests in `test/benchmark/` call the real engines (`PdfTools`, `PdfShrinker`, `SearchablePdf`, `ImageConverter`, `ShrinkEngine`, `IdPhotoMaker`, `Perspective`, `Cutout`, `ImageQuality`, `ComplianceChecker`) with pdfrx's pure-Dart PDFium. Each test runs in its own process: `tool/benchmark/run_dart.sh`, with logs in 02_runs/.
- **Compress PDF:** pages are rasterised at 150 DPI to PNG through PDFium, as the app's `PdfRasterizer` does (the app uses the platform PDFium/PdfRenderer through `printing`), then passed to `PdfShrinker.shrinkPagesToPdf` with minKb = 1.
- **Watermark stamps:** `StampRenderer` needs `dart:ui`, so the watermark and page-number PNGs are package:image stand-ins. They don't affect the flattening measurement, but the page-number centring value isn't representative.
- **On-device:** `test/benchmark/device/device_bench.dart` is copied into `integration_test/` only for the run (`tool/benchmark/run_device.sh`). It runs ML Kit OCR, face detection and subject segmentation plus engine timings, and prints JSON lines [20_device/device_results.jsonl].
- **Metrics:** `tool/benchmark/run_post.py` runs the reference tools and writes the metric CSVs. `tool/benchmark/score.py` applies the rubric. Every external command is logged in [commands.log].

### Corpus [FACT] [01_corpus/manifest.json, corpus_check.txt]
`python -P tool/benchmark/make_corpus.py` regenerates all 61 inputs deterministically. Everything is synthetic, with no photos of people.
- **Vector PDFs:** 1, 5, 20 and 100 pages in A4 and Letter, with known text.
- **Rich PDF:** 3 outline entries, URI and GoTo links, text annotations, 2 AcroForm fields, and Title/Author/Subject.
- **PDF/A-1b:** produced by Ghostscript; pdfaid 1B, not veraPDF-validated.
- **Embedded fonts:** é ü € and a CJK line (Microsoft YaHei subset).
- **Scanned PDFs:** 5 and 20 pages at 300 DPI, with shadow, 0.6° skew, blur, noise and JPEG artefacts, plus ground truth.
- **Encrypted PDFs:** RC4-40, RC4-128, AES-128, AES-256 and owner-only.
- **Damaged files:** truncated, broken xref, zero pages, a JPEG renamed .pdf.
- **Photos of documents:** 3 at 4000×3000 with known corners and the flat page.
- **Signatures:** 3 at 3000×2000 on shaded grey paper, with ink masks.
- **Conversion images:** 12 MP JPEG with EXIF orientation 6 and GPS, 16-bit PNG, transparent PNG, CMYK and sRGB colour charts, progressive JPEG, WebP, GIF.
- **Background removal:** 10 cut-out composites over busy backgrounds, with ground-truth masks.
- **Passport portraits:** 9 synthetic ellipse-head portraits (light, dark and busy backgrounds; sizes and offsets).
- **OCR:** phone-like text photos at 8, 11 and 16 pt.
- **Not generated:** HEIC (no local encoder) and Display-P3 (no offline P3 ICC generator).

**Python note:** run Python as `python -P`. The repo's `coverage/` folder otherwise shadows Python's `coverage` module and breaks rembg/numba.

---

## 3. Scoring rules (as specified; applied by `tool/benchmark/score.py`)

- **Gates (30):** all-or-nothing. Where the brief gave no explicit gate, the gate is the tool's core correctness, as defined in each section.
- **Quality vs reference (25):** the gap against the reference is scored ≤2 % → 25, ≤5 % → 18, ≤10 % → 10, worse → 0. When a tool has several sub-metrics, their scores are averaged.
- **Feature parity (15):** the share of features documented on competitors' official pages (read 21 Nov 2026) that SnapSpec has [03_docs/official_pages_2026-11-21.md].
- **Robustness (10):** the share of bad inputs that get a clear, correct message or are repaired. Misleading messages count as failures.
- **Performance (10):** ≤2× reference → 10, ≤4× → 5, slower → 0. All on the same host unless stated.
- **Privacy (10):** no uploads 4 + metadata stripped 3 + temp files cleaned 3.

---

## 4. Per-tool results

### 4.1 Compress PDF — 69.2, Below standard
- **Cases:** vec_5_a4, vec_20_a4, scan_5 and scan_20, each at 100 KB, 300 KB and 1 MB targets.
- **References:** Ghostscript `/ebook` and `/screen`; `qpdf --recompress-flate --object-streams=generate` (lossless).

| Input | Tool | Bytes | Under target | SSIM@150 (p1–3) | Selectable chars | Tesseract CER p1 |
|---|---|---|---|---|---|---|
| vec_5_a4 | original | 5,943 | | 1.0 | 3,904 | |
| vec_5_a4 | gs /ebook | 6,145 | | 0.9988 | 3,904 | |
| vec_5_a4 | SnapSpec @100 KB | 99,089 | ✓ | 0.9457 | 0 | |
| vec_5_a4 | SnapSpec @1 MB | 653,636 | ✓ | 0.9799 | 0 | |
| vec_20_a4 | gs /ebook | 16,452 | | 0.9987 | 15,457 | |
| vec_20_a4 | SnapSpec @300 KB | 219,071 | ✓ | 0.9337 | 0 | |
| scan_5 | original | 4,849,502 | | 1.0 | 0 | 0.0 |
| scan_5 | gs /screen | 209,049 | | 0.8444 | 0 | 0.0118 |
| scan_5 | gs /ebook | 626,981 | | 0.8752 | 0 | 0.0 |
| scan_5 | SnapSpec @100 KB | 86,656 | ✓ | 0.8332 | 0 | 0.7984 |
| scan_5 | SnapSpec @300 KB | 296,726 | ✓ | 0.8767 | 0 | 0.0 |
| scan_5 | SnapSpec @1 MB | 997,793 | ✓ | 0.9053 | 0 | 0.0 |
| scan_20 | gs /screen | 835,514 | | 0.8443 | 0 | 0.0161 |
| scan_20 | SnapSpec @300 KB | 209,169 | ✓ | 0.8129 | 0 | 0.711 |
| scan_20 | SnapSpec @1 MB | 1,029,475 | ✓ | 0.8746 | 0 | 0.0 |

[10_compress/compress_metrics.csv]. The scan SSIM ceiling is low because the corpus noise is high.

- **Gate** [FACT]: 12/12 outputs under target and qpdf-valid → **30**.
- **Quality** [FACT]: 6.2 = mean of 12 cases.
  - All 6 vector cases score 0: text is lost, while gs fits every target at 6–16 KB.
  - Scans at a fitting reference: SnapSpec beats gs on SSIM at equal-or-smaller size (scan_5 @300 KB: 0.8767 vs 0.8444; @1 MB: 0.9053 vs 0.8752; scan_20 @1 MB: 0.8746 vs 0.8443) → 25 each.
  - Scans at 100 KB, and scan_20 at 300 KB: no gs preset fits and SnapSpec's output is unreadable → 0.
- [ASSESSMENT] For scanned input, SnapSpec's "fewer pixels before ugly JPEG" strategy is better than Ghostscript's presets at the same size. For born-digital PDFs, rasterising is the wrong tool: Ghostscript keeps vector text at 1/15th to 1/100th of the size.
- **Parity** 15/15 (strength control documented by Smallpdf and iLovePDF; SnapSpec uses a KB target). **Robustness** 8 (truncated file → misleading "password-protected").
- **Performance:** 0. SnapSpec rasterise + shrink at 1 MB is a median 15.1× gs /ebook (e.g. scan_5: 4,439 + 3,227 ms vs gs 915 ms). **Privacy** 10.
- [FACT] Run 1 of this test stalled for more than 15 min at 0 % CPU while rasterising scan_20 in the host PDFium. A standalone rerun completed in 26.7 s [02_runs/scan20_stall_note.txt]. I treat this as a host-harness artefact [ASSESSMENT], since the app uses `printing` on device.
- **Top gap / fix:** detect born-digital pages (text objects present) and try a lossless or structural path first (qpdf-style object-stream recompression, image-only downsampling), rasterising only image pages. Expected effect: vector PDFs stay ≤ their original size with text kept (gs reference: 6,145 B with 3,904 characters).

### 4.2 Merge PDFs — 76.3 · Split & extract — 81.3 · Organise pages — 81.3 (all Below standard on quality)

| Case | Tool | Pages ok | Text per page = source | Bytes | ms | Outline | Links | Text annots | AcroForm | Title | PDF/A |
|---|---|---|---|---|---|---|---|---|---|---|---|
| merge_2 | SnapSpec | 10/10 | ✓ | 12,957 | 6 | | | | | | |
| merge_2 | qpdf | 10/10 | ✓ | 9,108 | 20 | | | | | | |
| merge_10 (66 p) | SnapSpec | 66/66 | ✓ | 5,020,606 | 63 | 0 | 6 | 3 | **0** | – | – |
| merge_10 | qpdf | 66/66 | ✓ | 4,973,629 | 54 | 0 | 6 | 3 | 2 | – | – |
| split 1-3,5,8- of 100 | SnapSpec | 97/97 | ✓ | 124,037 | 12 | | | | | **–** | |
| split | qpdf | 97/97 | ✓ | 81,436 | 47 | | | | | ✓ | |
| organize_rich (3,1,2; rot 90/0/180) | SnapSpec | 3/3, rotation ✓ | ✓ | 8,972 | 3 | **0** | 6 | 3 | **0** | **–** | |
| organize_rich | qpdf | 3/3, rotation ✓ | ✓ | 9,794 | 31 | 3 | 6 | 3 | 2 | ✓ | |
| organize_pdfa | SnapSpec | 2/2 | ✓ | 14,405 | 3 | | | | | – | **–** |
| organize_pdfa | qpdf | 2/2 | ✓ | 10,381 | 20 | | | | | ✓ | 1B |

[11_merge_split/merge_split_metrics.csv]. For organize_vec20 (15 pages, mixed rotations), exact text order differs on 5 rotated pages for **both** SnapSpec and qpdf, because pdftotext reads rotated pages in a different order. The per-page word multisets match exactly for both.

- **Gates** 30 each [FACT].
- **Quality** 8.3 each: text identical (25); median size overhead vs qpdf +22 % / +52 % / +39 % (0); features kept relative to qpdf 4/6 / 0/1 / 2/8 (0).
- **Performance** 10 each (e.g. 20-page merge 10 ms vs qpdf 16 ms; qpdf includes process start).
- **Parity:** merge 2/3 (deleting pages while merging is missing), split 3/3, organise 2/2.
- **Robustness** 8: truncated file → misleading message.
- **Fix:** carry over `/AcroForm` (merge fields), the outline and the Info dictionary when assembling with pdfrx, or post-process with a qpdf-like copy. Expected effect: feature retention matches qpdf (8/8 on rich_features). Recompressing or de-duplicating objects would recover the +22–52 % size overhead.

### 4.3 PDF to images — 75.2, At standard
- [FACT] Pixel size equals page × DPI exactly on 9/9 cases (A4, Letter and the font PDF at 100/150/300 DPI). pdftoppm sizes differ by up to +1 px through its own rounding.
- [FACT] The poster page (2000×1500 mm) is capped at 4000×3000 at every DPI, as documented (`maxRenderSide`). pdftoppm would produce 23,622×17,717 at 300 DPI.
- **SSIM against pdftoppm's PNG:** SnapSpec 0.9494 / 0.9808 / 0.9896 (A4 at 100/150/300), while pdftoppm's own q90 JPEG scores 0.9982 / 0.9988 / 0.9993. CJK/embedded-font page: 0.9955–0.9979 vs 0.9997–0.9999. The CJK glyphs render (no missing-glyph boxes) [ASSESSMENT from SSIM ≥ 0.995].
- **JPEG bytes at q90:** SnapSpec is 11–55 % larger than pdftoppm [12_render/render_metrics.csv].
- **Quality** 11.7: SSIM sub-score 23.4, size 0. [ASSESSMENT] package:image's encoder and PDFium's anti-aliasing account for the gap.
- **Parity** 2/4 (extracting embedded images and batching several PDFs are missing).
- **Robustness** 6: truncated → misleading; a zero-page PDF returns an empty list with no message.
- **Performance** 10 (median 1.58× pdftoppm).
- **Fix:** encode with 4:2:0 chroma, or use platform JPEG encoding, to cut 11–55 % of the size.

### 4.4 Images to PDF — 58.0, Below standard (gate failed)
- [FACT] Page sizes exact (A4 595.28×841.89, Letter 612×792). EXIF orientation 6 is honoured (portrait 2480×3307 image at 300 ppi). Images are capped at 300 DPI as designed.
- [FACT] **Transparency is not flattened:** transparent.png → corner [36,120,24], SSIM 0.6357 [13_images_to_pdf/images_to_pdf_metrics.csv]. Cause [ASSESSMENT]: `PdfTools.imagesToPdf` calls `ImageQuality.rgb8()`, which drops alpha, whereas `ImageConverter` composites onto white first.
- [FACT] Embedded-image SSIM vs source is 0.9443–0.9999 (img2pdf is lossless). CMYK JPEG converts correctly: chart mean ΔE76 = 0.49. img2pdf embeds DeviceCMYK, and Poppler renders that at ΔE76 18.83.
- [FACT] Size: 12 MP photo → 854,651 B vs img2pdf 1,525,997 B. Time: 1,946 ms vs 487 ms (img2pdf doesn't re-encode) → perf 5.
- **Parity** 3/4 (margins are missing).
- **Fix:** composite alpha onto white before `rgb8` (≈5 lines, the same code as `ImageConverter`). Expected effect: corner 255,255,255, the gate passes, and the score rises to ≈88.

### 4.5 Scan document — 14.0, Not determined
- The ML Kit document scanner is a Google Play services activity that cannot be driven headlessly. Edge detection, corner error and readability were not measured.
- Parity 4/6 from official docs and the code: edge detection, multi-page (20), OCR (separate tool) and reorder are present. Filters can't be verified; cloud sync is absent by design.
- The scanner's output goes through Images to PDF, so §4.4 (including the transparency defect, which doesn't affect camera JPEGs) applies.

### 4.6 Fill & sign — 67.5, Below standard
- [FACT] Requested stamp (0.55, 0.80, 0.30 × 0.08) landed at (0.5504, 0.8005, 0.2998 × 0.0798): maximum error 0.0005 of the page. Page sizes unchanged; pages 1, 3, 4 and 5 keep identical text.
- [FACT] The signed page becomes a 200 ppi JPEG: 0 selectable characters, file 5,943 → 292,162 B (49×), 474 ms vs qpdf `--overlay` 20 ms [14_stamp/stamp_metrics.csv].
- **Quality** 8.3 (placement 25, text 0, size 0). Flattening is deliberate ("so the signature can't be lifted off") [ASSESSMENT: that's a valid design choice, but it costs searchable text on signed pages].
- **Parity** 3/4: draw, type and initials present; uploading a signature image is missing. The signature is visual only, with no certificate signing. Acrobat's page was unavailable.
- **Fix:** offer "keep text" (stamp as a vector image overlay) as the default, with flattening as an option.

### 4.7 Extract text (OCR) + searchable PDF — 78.5, At standard

| Image | Tesseract 5 CER | ML Kit CER (emulator) | ML Kit median ms |
|---|---|---|---|
| phone 8 pt | 0.0 | 0.0 | 1,162 |
| phone 11 pt | 0.0 | 0.0 | 1,551 |
| phone 16 pt | 0.0 | 0.0208 | 1,316 |
| scan p1–p5 | 0.0, 0.0, 0.0, 0.0, 0.0013 | 0.0, 0.0013, 0.0013, 0.0, 0.0026 | 1,628–1,780 |

[16_ocr/ocr_accuracy.csv, 20_device/device_results.jsonl]

- **Searchable PDF builder** (fed Tesseract's line boxes, so the builder is measured independently of the recogniser) [FACT] [16_ocr/searchable_pdf_metrics.csv]:
  - pdftotext returns the recognised text exactly (CER 0, 5/5 pages).
  - The text layer is invisible: SSIM 1.0 between the page and the page with its text objects stripped.
  - Line-box IoU against the OCR boxes is 0.80.
  - Size 5,488,139 B vs Tesseract's own PDF 4,865,121 B (+12.8 %).
  - `latin1Safe` replaces non-Latin characters: "Café €5 “quoted” 中文 Ελληνικά" → `Café EUR5 "quoted" ?? ????????` [build CSV / ocr__searchable_build.csv].
- **Quality** 12.5 (accuracy 25, invisibility 25, size 0, alignment 0).
- **Performance** 10: 10 pages in 14,820 ms on the x86_64 emulator vs Tesseract 8,691 ms on the host [ASSESSMENT: comparable hardware, since the emulator runs on the same CPU].
- ocrmypdf is not installed, so Tesseract's PDF renderer is the reference.
- **Parity** 2/3: iLovePDF documents 50+ languages; SnapSpec is Latin only.
- **Fix:** scale the invisible text with the font's actual glyph width (or use Tz) to raise box IoU above 0.9, and pass page JPEGs through instead of re-encoding them.

### 4.8 Redact PDF — 79.7, At standard
- [FACT] The redacted string `CONFIDENTIAL-1000` is absent from pdftotext and from the decompressed raw bytes (`qpdf --qdf --object-streams=disable` + byte search). Unredacted pages keep their strings. Subject/Title metadata isn't carried into the output. The redacted page's 2 link annotations are removed (6 → 4).
- [FACT] On scans, the box region's mean luma is 0.0, page 1 holds 1 image, and other pages' images are untouched.
- [FACT] Cost: the whole redacted page is flattened, so its non-redacted text goes from 75 characters to 0, and the file grows from 10,113 to 139,646 B.
- **Gate** passes → 30. **Quality** 16.7 (the comparison against true object-level redaction is unverified: no local Acrobat). **Performance** not verified (no local reference).
- **Fix:** remove only the text and image content inside the boxes (object-level redaction) to keep the rest of the page searchable.

### 4.9 Watermark & page numbers — 61.3, Below standard
- [FACT] 268× size (5,943 → 1,594,824 B), text kept on 0/5 pages, 4,609 ms. A vector overlay gives 1.52×, keeps text on 5/5 pages and takes 20 ms.
- **Parity** 3/9 against iLovePDF (image watermark, position, rotation, page range and number position are missing).
- **Fix:** draw the watermark and numbers as vector text (a pdf-package overlay), which removes the flattening. Expected effect: ~1.5× size with text kept.

### 4.10 Unlock PDF — 96.0, At standard
- [FACT] RC4-40, RC4-128, AES-128 and AES-256 all unlock with the right password. Outputs aren't encrypted (`qpdf --show-encryption`), and their text equals `qpdf --decrypt`.
- [FACT] A wrong or empty password gives "That password isn't right…" in ≤7 ms, with no retry loop.
- [FACT] An owner-password-only file reports `needsPassword = false`, and `unlock()` returns an unrestricted copy for *any* password string. qpdf likewise decrypts it with an empty password [15_unlock/unlock_metrics.csv].
- **Robustness** 6: `needsPassword()` is true for a JPEG or empty file.
- AES-256: 11 ms vs qpdf 45 ms.

### 4.11 Passport & visa photo — 74.2, At standard
- [FACT] 41/41 generated photos:
  - exact pixel size (600², 700×900, 1200×1680)
  - head-height ratio inside the official range (e.g. US 0.5933 within 0.5000–0.6875; UK 0.6989 within 0.6444–0.7556)
  - centred within 0.11 %
  - print sheet 1800×1200 at 300 DPI with 6/8/3 photos
  - dark and busy backgrounds flagged on 10/10
  - a too-large head is refused (4 specs) [17_id_photo/id_photo_metrics.csv]
- [FACT] Face pixels match a plain PIL crop+Lanczos resize at 45–50 dB PSNR (minimum 31.29 dB on the busy-stripe background). There are no edits beyond resampling.
- [FACT] On the emulator, ML Kit found 7/9 synthetic faces. With the app's bounding-box rule, head-top error is 17.6–21.0 % and chin error 5.4–8.3 % of head height, so 0/9 fall within ±5 %. The guides are draggable [17_id_photo/face_guides_device.csv]. The contour path wasn't captured.
- **Official specs re-read 21 Nov 2026:**
  - UK, Canada and India match the app (e.g. UK "between 29mm and 34mm high"; India "Minimum 10 KB" / "Maximum 1 MB").
  - US (fam.state.gov TLS error) and Australia (timeout): Not verified [03_docs].
- **Parity** 2/4: compliance check and print sheet present. Background replacement is absent *by design* (UK/CA/AU reject altered photos); 5 specs vs PhotoAiD's "dozens".
- **Performance** 0 (532 ms vs PIL 32 ms).
- **Fix:** test the guide offsets on consented real photos. The 0.28 head-top factor is likely too small for real heads with hair [ASSESSMENT].

### 4.12 Convert & resize images — 87.0, At standard
- [FACT] All JPG outputs meet their limits (e.g. 100 KB → 102,086 B ≤ 102,400). None are enlarged; aspect error ≤0.1 %. EXIF orientation 6 is applied (3000×4000 out). Transparency is flattened to white (corner 255,255,255). The 16-bit PNG, WebP, GIF and progressive JPEG decode.
- [FACT] SSIM at equal bytes vs `cjpeg` on the same pixels: gaps 0.01–1.41 % over 16 cases (worst: progressive.jpg no-limit, 0.9862 vs 0.9993). CMYK chart ΔE76 0.49; ImageMagick and PIL both give 0.0.
- [FACT] **GPS + Make EXIF survive** the default JPG path (no limit, no resize). The resized, KB-limited and PNG paths strip them [30_cross/privacy_exif.csv] → privacy 7/10.
- **HEIC:** off-device, package:image can't decode it and gives the message *"x.heic" isn't an image SnapSpec can open…*. On-device decoding was not verified because there was no HEIC encoder.
- 12 MP JPG takes 1,106 ms vs magick 326 ms (perf 5).
- **Fix (High):** rebuild the image without EXIF (`ImageQuality.rgb8` or `exif.clear()`) before `encodeJpg` in the no-limit path.

### 4.13 Resize photo to KB — 86.9, At standard
- [FACT] 12/12 cases land inside their KB window (e.g. 20–100 KB → 101,013 B). The whole picture is kept (aspect error ≤0.1 %), with quality 61–77 and pixels reduced where needed.
- [FACT] SSIM gap vs cjpeg at the same pixels and bytes is 0.12–2.36 %.
- [FACT] ImageMagick `jpeg:extent=100kb` keeps 4000×3000 at 92,751 B in 1,949 ms. SnapSpec reduces to 994×745 in 4,603 ms (perf 5) [18_convert/resize_kb_metrics.csv].

### 4.14 Remove background — 57.5, Not determined
- [FACT] Given a known mask, `Cutout` reproduces it exactly: IoU 1.0 and boundary-F 1.0 on 10/10. PNG alpha is correct; white backgrounds average 255.
- [FACT] ML Kit subject segmentation didn't run on the emulator: *"Waiting for the subject segmentation optional module to be downloaded"* on 10/10, with Play services 23.18.18. Mask quality and timing are not verified.
- rembg (u2net, local) as a reference only: mean IoU 0.918, with 0.59–0.69 on thin "lamp" shapes; 381 ms per image on the host [19_cutout/cutout_metrics.csv].
- **Parity** 1/2: batch is missing.

### 4.15 Straighten a photo — 82.5, At standard
- [FACT] SSIM against the flat ground-truth page: SnapSpec 0.9877–0.9901 vs OpenCV warpPerspective 0.9882–0.9911 (within 0.10 %). SnapSpec vs OpenCV: 0.9982–0.9986.
- [FACT] Residual corner error by ECC homography: 1.29–1.44 px.
- [FACT] Crossed, tiny, outside and collinear corners are refused with messages.
- **Performance** 0: 1,286–1,584 ms vs OpenCV 6–8 ms (184×) [21_perspective/perspective_metrics.csv].
- **Parity** 1/2: no automatic edge detection.

### 4.16 Signature cleaner — 85.0, Above standard
- [FACT] On 3 signatures:
  - paper std-dev goes from 13.5 to 0.0, with mean 255
  - ink recall is 0.9981–0.9985, against ImageMagick `-lat 60x60-8%` at 0.9664–0.9817
  - false ink is 0
  - all ink falls inside the crop (the crop box IoU of 0.70 reflects the deliberate margin)
  - the 140×60, 10–20 KB custom preset passes `ComplianceChecker` 3/3
- 464 ms vs 592 ms [22_signature/signature_metrics.csv].
- Parity: Not verified (no competitor documents an equivalent).

### 4.17 Studio portal presets — 48.9, Not determined
- [FACT] All 156 shipped presets produce files that pass `ComplianceChecker` (px, KB, DPI, format), using the portrait, signature or 2-page scan input as appropriate [22_signature/presets_compliance.csv, presets_summary.csv].
- Quality, parity and performance have no comparable reference → Not verified.

---

## 5. Cross-cutting results

**Robustness** [30_cross/robustness.csv]
- 82 bad-input runs: **0 hangs and 0 crashes**. Every error type is a user-facing exception.
- Broken-xref PDFs are repaired by PDFium: page count 5 and usable outputs.
- Misleading messages:
  - truncated PDF → "password-protected" (all 10 PDF operations)
  - `needsPassword()` = true for a JPEG or an empty file
  - `renderPages` on a zero-page PDF returns an empty list silently
  - `PdfShrinker` given a JPEG renamed .pdf compresses it as an image (by design for image uploads)

**Performance** (host, median of 3) [30_cross/reference_perf.csv, harness CSVs]

| Case | SnapSpec host | SnapSpec emulator | Reference |
|---|---|---|---|
| 20-page merge | 10 ms | 30 ms (107/30/31) | qpdf 16 ms |
| 100-page split (1-3,5,8-) | 12 ms | 30 ms | qpdf 47–52 ms |
| 12 MP → JPG | 1,106 ms | 2,684 ms | magick 326 ms |
| 10-page OCR | – | 14,820 ms (ML Kit) | Tesseract 8,691 ms (host) |
| Passport (US) | 532 ms | 1,122 ms | PIL 32 ms |

**Privacy**
- **Uploads:** static scan of `lib/core/{pdf,photo,utils}` and `ml_services.dart` found no network code [30_cross/static_network_scan.txt]. On-device per-UID traffic couldn't be attributed, because the test app is uninstalled after `flutter test` and the UID lookup came back empty [20_device/app_uid.txt, netstats_*.txt] → on-device traffic Not verified.
- **Temp files:** ML Kit temp files (`snapspec_ocr.jpg`, `snapspec_cutout.jpg`) are deleted after use. The only cache file left was the benchmark's own `face.jpg` [20_device/device_results.jsonl].
- **GPS in outputs:** 1 leak in 168 image outputs (Convert, no-limit JPG).

**Accessibility/UX screenshots:** not taken (§6).

---

## 6. Not verified (0 points; reason)

- **Scan document:** gates, quality, robustness and performance. The ML Kit scanner is a Play-services activity that can't be automated headlessly.
- **Remove background:** ML Kit mask quality and timing. The emulator's Play services 23.18.18 never downloaded the segmentation module.
- **Studio presets:** quality, parity and performance. There is no reference pipeline or competitor.
- **Signature cleaner:** parity. No competitor documents the feature.
- **Redact:** quality against object-level redaction, and performance. There is no local Acrobat-class redaction tool, and Acrobat's help page returned 403.
- **Competitor pages unavailable:** Microsoft Lens (404, then timeout), Adobe Acrobat Fill & Sign (404/403), Adobe redaction (403).
- **Official specs:** US (TLS error) and Australia (timeout) could not be re-read.
- **Not generated:** HEIC conversion (no HEIC encoder; this ImageMagick build is read-only) and Display-P3 colour handling (no offline P3 profile).
- **On-device:** network traffic (UID unavailable after uninstall), and face-guide accuracy on real faces (no consented operator photo).
- **Accessibility/UX screenshots** of each screen were not captured, for time.
- **mozjpeg:** not available; libjpeg-turbo `cjpeg` was used instead. **ocrmypdf:** not installed; Tesseract's PDF renderer was used instead.

---

## 7. Prioritised fix list

| Priority | Tool | Measured gap | Fix | Expected improvement |
|---|---|---|---|---|
| **Critical** | Compress PDF | Vector PDFs 17–110× larger, text 3,904 → 0 chars | Detect text pages and keep them vector (lossless restructure plus image downsampling); rasterise only image pages | Vector output ≤ original size with text kept (gs: 6,145 B and 3,904 chars); quality score 6 → ~19 |
| **High** | Convert & resize | GPS + Make EXIF kept in the no-limit JPG path | Strip EXIF before `encodeJpg` in every path; add a regression test with exiftool-equivalent parsing | Privacy 7 → 10; no location leak |
| **High** | Images to PDF | Transparency → hidden RGB (SSIM 0.6357) | Composite onto white before `rgb8` | Gate passes; 58 → ~88 |
| **High** | Watermark | 268× size, text lost on 5/5 pages | Draw watermark and numbers as vector overlays | ~1.5× size, text kept; quality 8 → ~25, perf 0 → 10 |
| **High** | Compress PDF | "Success" at CER 0.71–1.0 at tight targets | Block or strongly confirm when estimated quality < 40 or scale < 0.6, or offer the nearest readable size | No unreadable "successful" outputs |
| Medium | Merge/Split/Organise | AcroForm, outline, Info and PDF/A dropped; +22–52 % size | Copy AcroForm, outline and Info when assembling; dedupe resources | Feature retention 2/8 → 8/8; quality 8 → ~25 |
| Medium | All PDF tools | Truncated → "password-protected"; `needsPassword` true for non-PDFs | Check the `%PDF` header and `%%EOF`/xref before the password path; map PDFium errors precisely | Robustness 6–8 → 10 |
| Medium | Fill & sign / Redact | Whole-page flattening (49× / 13.8×, page text lost) | Vector stamp option; object-level redaction inside the boxes | Text kept on signed and redacted pages |
| Medium | OCR | Text-layer box IoU 0.80; PDF +12.8 % | Glyph-width-aware horizontal scaling; reuse source JPEGs | IoU > 0.9; size ≈ Tesseract |
| Medium | Passport | Device head-top guide 18–21 % off on synthetic heads | Calibrate the 0.28 factor on consented real photos | Guides within ±5 % |
| Medium | PDF to images | JPEG 11–55 % larger than pdftoppm | 4:2:0 chroma / platform encoder | Size parity |

---

## 8. Claims ledger (number → evidence file → producing command)

| Claim | Evidence | Command |
|---|---|---|
| Baseline 215 tests pass, analyze clean | 00_setup/flutter_test.txt, flutter_analyze.txt | `flutter test`; `flutter analyze --fatal-infos` |
| Tool versions, host hardware | 00_setup/reference_tools.txt | `--version` loop in setup (§2) |
| Corpus validity, encryption, EXIF, PDF/A, rich features | 01_corpus/corpus_check.txt, manifest.json | `python -P tool/benchmark/make_corpus.py`; `qpdf --check`, `exiftool`, pikepdf |
| Compress sizes, SSIM, chars, CER, timings | 10_compress/compress_metrics.csv; 02_runs/harness_csv/compress__compress.csv | `run_dart.sh` (test 01); `run_post.py compress` (gswin64c, qpdf, pdftoppm, pdftotext, tesseract) |
| scan_20 stall and standalone timings | 02_runs/scan20_stall_note.txt, dart_pdf_bench_run1_stalled.log | diagnostic flutter test (deleted after use) |
| Merge/split/organise pages, text, sizes, features, ms | 11_merge_split/merge_split_metrics.csv | test 02; `run_post.py merge` (qpdf --pages/--split-pages, pikepdf) |
| Render dims, SSIM, JPEG bytes, cap | 12_render/render_metrics.csv | test 03; `run_post.py render` (pdftoppm) |
| Images-to-PDF sizes, SSIM, ΔE, transparency, img2pdf | 13_images_to_pdf/images_to_pdf_metrics.csv | test 04; `run_post.py images_to_pdf` (pdfinfo, pdfimages, img2pdf, magick) |
| Fill & sign placement, redact checks, watermark size/text | 14_stamp/stamp_metrics.csv | test 05; `run_post.py stamp` (pdftoppm, qpdf --qdf, qpdf --overlay) |
| Unlock variants, messages, timings | 15_unlock/unlock_metrics.csv | test 09; `run_post.py unlock` (qpdf --decrypt/--show-encryption) |
| OCR CER/WER (Tesseract, ML Kit), searchable-PDF metrics | 16_ocr/ocr_accuracy.csv, searchable_pdf_metrics.csv; 20_device/device_results.jsonl | `run_pre.py`; test 06; `run_device.sh`; `run_post.py ocr` |
| Passport ratios, centring, PSNR, sheet, PIL timing | 17_id_photo/id_photo_metrics.csv | test 10; `run_post.py id_photo` |
| Face-guide errors (device) | 17_id_photo/face_guides_device.csv | `run_device.sh`; `run_post.py face` |
| Convert limits, EXIF, SSIM vs cjpeg, ΔE, timings | 18_convert/convert_metrics.csv | test 11; `run_post.py convert` (exiftool, cjpeg, magick) |
| Resize-to-KB window, SSIM vs cjpeg, magick extent | 18_convert/resize_kb_metrics.csv | test 11b; `run_post.py convert` |
| Cut-out IoU/boundary-F, rembg, ML Kit error | 19_cutout/cutout_metrics.csv; build/benchmark/cutout/rembg_masks/timing.json | `run_pre.py` (rembg); test 12; `run_device.sh`; `run_post.py cutout` |
| Straighten SSIM, corner error, invalid corners | 21_perspective/perspective_metrics.csv | test 13; `run_post.py perspective` (OpenCV) |
| Signature uniformity, recall, crop, compliance; 156/156 presets | 22_signature/signature_metrics.csv, presets_compliance.csv, presets_summary.csv | test 14; `run_post.py signature` (magick -lat, cjpeg) |
| Robustness outcomes | 30_cross/robustness.csv | tests 15 (both files); `run_post.py cross` |
| Reference timings | 30_cross/reference_perf.csv | `run_post.py cross` |
| GPS/EXIF in 168 outputs | 30_cross/privacy_exif.csv | `run_post.py cross` (exiftool) |
| No network code in engines | 30_cross/static_network_scan.txt | `grep -rlE "HttpClient|package:http/|…" lib/core/... ml_services.dart` |
| Device model, Android, Play services; device timings | 20_device/device_info.txt, device_results.jsonl, device_run.log | `bash tool/benchmark/run_device.sh emulator-5554` |
| Competitor features and official spec quotes | 03_docs/official_pages_2026-11-21.md | read-only page fetches on 21 Nov 2026 (URLs listed) |
| All scores, coverage | 40_scores/scores.csv, score_detail.md | `python -P tool/benchmark/score.py` |
| Final analyze/test | 50_selfcheck/flutter_analyze.txt, flutter_test.txt | `flutter analyze --fatal-infos`; `flutter test` |

Every external command run by `run_post.py` is appended verbatim to `commands.log` (git-ignored). A committed copy is at [commands_log.txt].

### Evidence index
`00_setup` environment · `01_corpus` manifest + validation · `02_runs` harness logs, raw harness CSVs, pre/post logs · `03_docs` official pages · `10`–`22` per-tool metrics · `20_device` emulator run · `30_cross` robustness/perf/privacy · `40_scores` scoring · `50_selfcheck` final checks.

### How to reproduce
```
source tool/benchmark/env.sh
python -P tool/benchmark/make_corpus.py
python -P tool/benchmark/run_pre.py
bash tool/benchmark/run_dart.sh
bash tool/benchmark/run_device.sh          # emulator or phone attached
python -P tool/benchmark/run_post.py
python -P tool/benchmark/score.py
```
The benchmark tests skip themselves unless `SNAPSPEC_BENCH=1` is set and the corpus exists, so the normal `flutter test` suite is unaffected.

---

## 9. Final self-check

| Check | Result |
|---|---|
| Every number has an evidence file | ✓ All report numbers come from the CSV/log files listed in §8. Competitor *quality* is claimed only where a local reference tool was run (Ghostscript, qpdf, Poppler, Tesseract, ImageMagick, cjpeg, img2pdf, OpenCV, rembg). Commercial apps are compared on documented features only. |
| No file uploaded anywhere | ✓ No corpus or output file was sent to any service. Network use was limited to reading public documentation pages, downloading reference tools you approved (winget, the signed Ghostscript installer, pip) and the rembg u2net model. |
| No third-party photos | ✓ All portraits and composites are synthetic (PIL drawings). No operator photo was used, so no consent was needed. |
| App code untouched | ✓ `git status` shows only untracked `docs/benchmark/`, `test/benchmark/`, `tool/benchmark/` [50_selfcheck/git_status_before_commit.txt]. `git diff --stat` on tracked files is empty [50_selfcheck/git_diff_stat.txt]. The temporary `integration_test/` copy was removed after the device run. |
| key.properties / keystore | ✓ Never opened, printed or copied. No app bundle was built; only the debug APK that `flutter test -d` builds for the integration run. |
| `flutter analyze --fatal-infos` | ✓ No issues found [50_selfcheck/flutter_analyze.txt]. |
| Existing `flutter test` suite | ✓ All tests passed: 215 passed, and the 2 benchmark files skip themselves without `SNAPSPEC_BENCH=1` [50_selfcheck/flutter_test.txt]. |

---

## 10. Addendum – after fixing the two quick defects (same day)

Everything above is the baseline at `5ca8c7c` and stays unchanged. Two defects were then fixed in the app:

- `ImageQuality.rgb8()` now composites transparent pixels onto white instead of dropping alpha, and always removes EXIF.
- `ImageConverter` strips EXIF before encoding on every path.

`test/tools/metadata_alpha_test.dart` adds 11 regression tests. 7 of them failed on the unfixed code and all pass after the fix.

**[FACT]** The full suite passes (226 tests) and `flutter analyze --fatal-infos` is clean.

**Re-measurement** with the same harness (benchmark tests 04 and 11, then `run_post.py images_to_pdf convert cross` and `score.py`), stored separately in [60_after_fix/]:

| Check | Before | After | Evidence |
|---|---|---|---|
| Convert, no-limit JPG: GPS / Make in EXIF | GPS ✓, Make BenchmarkCam | none | 60_after_fix/convert_nolimit_exif.txt, privacy_exif.csv |
| Image outputs with GPS (of 168) | 1 | 0 | 60_after_fix/privacy_exif.csv |
| **New finding:** Images to PDF, JPEGs embedded in the PDF carrying GPS | 12 MP photo at "Same as image" page size carried GPS + Make (also any image not downscaled, at any page size: regression tests a4/letter/fitImage failed before) | 0 embedded JPEGs with GPS | 60_after_fix/images_to_pdf_embedded_exif.csv |
| Images to PDF, transparent PNG corner / SSIM | [36,120,24] / 0.6357 | [255,255,255] / 0.9941 | 60_after_fix/images_to_pdf_metrics.csv |

**Score changes** [60_after_fix/scores.csv, score_detail.md]:
- **Overall:** 71.6 → **73.1**.
- **Images to PDF:** 58.0 → **83.0**, Below → **At standard**. The gate now passes. Its performance sub-score fell from 5 to 0 because of reference-timing noise: SnapSpec went from 1,946 to 1,663 ms, but the single img2pdf reference run measured 350 ms instead of 487 ms.
- **Convert & resize:** 87.0 → **90.0** (privacy 7 → 10).
- Coverage is unchanged at 90.3 %.

---

## 11. Addendum – damaged-file messages fixed (gap #7)

**Fix:** `PdfTools` now treats a PDFium "password" error as a real password problem only when the file genuinely declares `/Encrypt` and still ends with `%%EOF`. Everything else gets *"This PDF could not be read. It may be damaged or incomplete."* `needsPassword()` now checks the `%PDF-` header first, so a JPEG or an empty file gets *"This file is not a PDF."* `test/tools/damaged_pdf_test.dart` adds 15 tests: 11 failed on the old code and all pass now. The 4 guard tests confirm real password protection is still recognised.

**[FACT]** The full suite passes (241 tests) and `flutter analyze --fatal-infos` is clean.

**Re-measurement** (benchmark tests 09 and 15, then `run_post.py unlock cross` and `score.py`, cumulative with §10) [61_fix_damaged/]:

| Check | Before | After |
|---|---|---|
| Truncated PDF message (all 10 PDF operations) | "…is password-protected…" | "…could not be read. It may be damaged or incomplete." |
| `needsPassword()` on JPEG / empty file | `true` | "This file is not a PDF." |
| Damaged or non-PDF inputs mentioning a password | 10+ | 0 of 82 runs; 0 hangs |
| RC4-40/RC4-128/AES-128/AES-256 unlock, text = qpdf | ✓ | ✓ (unchanged) |

**Score changes:**
- **Overall:** 73.1 → **74.2**.
- **Robustness:** 8 → 10 for Compress, Merge, Split, Organise, Fill & sign, Redact and Watermark; 6 → 8 for PDF to images and OCR.
- **Unlock PDF:** 96 → **100**.
- **Still open in robustness:** `renderPages` on a zero-page PDF returns an empty list without a message, which is why PDF to images and OCR are at 8, not 10.

---

## 12. Addendum – Watermark & page numbers drawn as vector text (gap #4)

**Fix:** a new `PdfTools.watermarkPages()` adds the watermark and page numbers as real text objects on top of each existing page, through PDFium's page-editing API.
- It reaches PDFium via pdfrx's native document handle and runs on pdfrx's PDFium worker isolate.
- The look matches before: a diagonal bold watermark, 5–60 % opacity, "Page n of N" or "n" at the bottom centre.
- It handles page rotation (0/90/180/270°), and the result is saved with pdfrx's `encodePdf`.
- Pages are no longer redrawn as images. `WatermarkPdfScreen` uses this path for Latin (WinAnsi) watermark text.
- Text in other scripts (e.g. Hindi) still needs the phone's fonts, so it keeps the old image path, and the screen says so.
- `pdfium_dart` and `ffi`, already transitive dependencies of pdfrx at the same versions, are now declared in `pubspec.yaml`; `pubspec.lock` versions are unchanged.

**Tests:** `test/tools/vector_watermark_test.dart` adds 9 tests: text kept, watermark faint but visible, numbers bottom-centre on portrait, landscape and 90/180/270°-rotated pages, and Latin-only input. `tier2_screens_test.dart` adds 2 assertions to an existing test plus 1 new test: page text is kept with no image warning, and the Hindi fallback works and warns.

**[FACT]** The full suite passes (251 tests) and `flutter analyze --fatal-infos` is clean.

**Re-measurement** (benchmark test 05, then `run_post.py stamp` and `score.py`, cumulative with §10–11) [62_fix_watermark/]:

| 5-page vector PDF | Before | After | qpdf `--overlay` (reference) |
|---|---|---|---|
| Output bytes (×input) | 1,594,824 (268×) | 9,762 (1.64×) | 9,053 (1.52×) |
| Pages with original text kept | 0/5 | 5/5 | 5/5 |
| Time | 4,609 ms | 4 ms | 27 ms |
| Page number centre (x / width) | – | 0.497 | 0.501 |

**[FACT]** rich_features.pdf, watermarked: outline 3/3, links 6/6, text annotations 3/3, AcroForm fields 2/2, Title/Author kept; `qpdf --check` passes. The page numbers are selectable text ("Page 1 of 3") [62_fix_watermark/watermark_rich_features.txt].

**Scoring correction:** `score.py` had hard-coded 0 for the watermark's text-kept and size sub-scores. They are now computed from the metrics. The baseline is unchanged: 0/5 pages and 268× still score 0, and the overall is still 71.6.

**Score changes:**
- **Watermark & page numbers:** 61.3 → **85.0**, Below → **At standard** (quality 8.3 → 20, performance 0 → 10).
- **Overall:** 74.2 → **75.2**.
- **Still open for this tool:** image watermarks, position, rotation and page-range options (parity 3/9).

### 12.1 On-device check (Android emulator)

`tool/benchmark/run_device_watermark.sh` runs `test/benchmark/device/watermark_device.dart` against the app's real Android PDFium (`pdfrxFlutterInitialize`). The device was `sdk_gphone64_x86_64`, Android 14 [63_watermark_device/device_info.txt]. **[FACT]** 4/4 tests passed [63_watermark_device/device_run.log, device_results.jsonl]:

| Check | Result |
|---|---|
| 3-page PDF: body text, watermark and "Page n of 3" all extractable on every page | ✓ 3/3; 2,912 → 5,631 B; 301 ms |
| Watermark faint but visible | 6,829 grey pixels in the centre band, 0 near-black |
| Page number bottom centre at 0°/90°/180°/270° | centre x 0.499 on all four, nothing stray elsewhere |
| Bookmarks kept; 5 more jobs in a row; pdfrx still renders afterwards | outline 3 → 3; render OK |

The emulator was started as a detached process. Launched from the shell job, it shut down during the first 136-second APK build.

---

## 13. Addendum – Merge, Split and Organise keep document features (gap #5)

**Cause:** pages were copied into a brand-new empty document, so the source's catalog was lost: bookmarks, AcroForm, Info title/author and XMP (PDF/A id). pdfrx's own in-place page shuffle (`doc.pages = …`) isn't usable for this: its setter renumbers pages before the arranger reads their source position, so reordering within one document has no effect (the existing `pdf_tools_test.dart` caught this).

**Fix:** a new `PdfTools._rearrange()` arranges pages *inside* the source document with PDFium on pdfrx's worker isolate, then saves it with `encodePdf`:
1. Delete the unused pages.
2. Move the kept original page objects into order, so bookmarks and links still point at them.
3. Import only repeated pages and pages from other files.
4. Set rotation.

- **Organise and Split** work on (a fresh copy of) the source.
- **Merge** imports the other files into the first one.
- **Fill & sign and Redact** deliberately keep building a new empty document, so redaction still doesn't carry title/subject metadata over.

**Tests:** `test/tools/pdf_features_test.dart` adds 10 tests. 5 of them failed on the old code and all pass now. **[FACT]** The full suite passes (261 tests) and `flutter analyze --fatal-infos` is clean.

**Re-measurement** (benchmark test 02, `run_post.py merge`, `score.py`, cumulative with §10–12) [64_fix_page_features/]:

| Case | Before (SnapSpec) | After (SnapSpec) | qpdf |
|---|---|---|---|
| organize_rich: outline / links / annots / fields / title | 0 / 6 / 3 / 0 / – | 3 / 6 / 3 / 2 / ✓ | 3 / 6 / 3 / 2 / ✓ |
| organize_pdfa: PDF/A id | – | 1B | 1B |
| split 1-3,5,8-: title; bytes | –; 124,037 | ✓; 93,935 | ✓; 81,436 |
| merge_rich (rich file first): outline / fields / title | 0 / 0 / – | 3 / 2 / ✓ | 0 / 2 / – |
| merge_10 (rich file 4th): AcroForm fields | 0 | 0 | 2 |

**Score changes:**
- **Organise:** 83.3 → **100**.
- **Split:** 83.3 → **91.7**, Below → At standard.
- **Merge** stays **78.3, Below standard** (quality 8.3). AcroForm fields from the 2nd and later files are not merged into the form, because PDFium has no public API for that. Repeated resources are also not shared (merging one file 4 times: 24,628 vs qpdf 8,185 B; median overhead +18 %).
- **Overall:** 75.2 → **76.5**.

**Known limitation:** in a split part, bookmarks for pages that went to the other part are kept but point at no page. PDFium has no public API to delete bookmarks.

**On-device check** (`tool/benchmark/run_device_pages.sh`, Android 14 emulator) [65_pages_device/]: 1/1 passed. Organise order and bookmarks were correct (Chapter 1 → p2, Chapter 2 → p3, Chapter 3 → p1), the form was kept through organise, split and merge, and split and merge bookmarks were correct.

---

## 14. Verification pass on fixes #2–#6 (same day)

Re-checked whether each fix covers every code path, not just the benchmarked one.

**Residual defects found and fixed:**
- **#3 transparency was still broken in 5 tools.** `prepareJpeg()` is the input step of Passport photo, OCR, Remove background and Straighten, and it dropped alpha. `Cutout` dropped it too. A transparent PNG showed its hidden colour (36,120,24). Both now use `ImageQuality.rgb8()`.
- **#2 EXIF:** `prepareJpeg()` re-encoded the photo's EXIF (GPS, Make) into its intermediate JPEG. That file is never saved as an output, but OCR writes it to the cache for ML Kit (deleted after use). It is now stripped.
- **#4 watermark:** typed punctuation (’ “ ” – — € … • ™) was sent to the image fallback. The PDF standard fonts' WinAnsi encoding covers these, and PDFium draws and extracts them exactly, so they now use vector text.
- **#4 watermark:** the 60-page limit (a leftover from page flattening) now applies only to the non-Latin image fallback. A 70-page PDF works.

**New tests:**
- `test/tools/all_engines_privacy_alpha_test.dart` runs a GPS-tagged JPEG and a transparent PNG through all 14 image engines/outputs. That is 28 checks; 3 failed before this pass.
- Punctuation watermark test and 70-page screen test.
- **[FACT]** Full suite 291 passed; analyze clean.

**On device** (Android 14 emulator):
- **#6:** Compress PDF / Studio PDF slots read PDFs through the `printing` plugin, not PdfTools. For truncated, non-PDF and empty files they report *"Could not read this PDF (file not in PDF format or corrupted)…"*, with no password claim [66_rasterizer_device/].
- The watermark (4/4) and page-feature (1/1) device checks pass again on the latest code [63_watermark_device/, 65_pages_device/].

**Corrections to earlier claims:**
- **PDF/A:** the corpus PDF/A file has PDF/A identification (pdfaid 1B) but no `/OutputIntents`. Ghostscript was run without an ICC profile, so the file was never truly conformant. The benchmark therefore shows that SnapSpec (and qpdf) *preserve the PDF/A identification exactly*, not that conformance survives.
- **Merge:** merging a PDF/A file with ordinary PDFs keeps the first file's PDF/A claim on a result that may no longer conform.

**Still not fixed, by design or limitation:**
- **#4:** watermarks in non-Latin scripts (e.g. Hindi) still flatten pages; the app warns.
- **#5:** Merge doesn't merge AcroForm fields from the 2nd and later files.
- **#5:** in split parts, bookmarks to pages in the other part don't go anywhere.
- **#5:** Merge doesn't share repeated resources (median +18 % size vs qpdf).
- **#5:** the PDF/A claim caveat above.

---

## 15. Addendum – Compress PDF keeps text (gap #1)

**Fix:** a new `lib/core/pdf/pdf_compressor.dart` (`PdfCompressor`) shrinks a PDF *in place*. It downsamples the pictures inside and re-saves them as JPEG, stepping through resolution caps (100/85/72/60/50 % of the target DPI, never below 72 DPI unless memory requires it) and JPEG quality, until the file fits. Text, vector graphics, fonts, links, bookmarks and forms are untouched. All work runs on pdfrx's PDFium worker isolate, on in-memory copies.

**Safety rules:**
- **Skipped pictures:** pictures with transparency (they'd turn black), 1-bit images, tiny pictures, pictures inside form XObjects, and pictures shared across pages (replacing them would duplicate them).
- **Only real savings:** a picture is only replaced if its JPEG is ≥10 % smaller.
- **Render check:** after each build, the changed pages are rendered from both files. Each replaced picture's area must match, and **the rest of the page must be unchanged**. Otherwise that picture or page is excluded and the file rebuilt. This caught PDFium silently dropping inline images when it rewrites a page, and alpha masks that `FPDFPageObj_HasTransparency` misses.
- **Text check:** the text of every page must be identical to the original (PDFium text extraction), otherwise the result is discarded.
- **Padding:** files below the minimum size are padded with a valid incremental update (a padding stream plus a new xref section and trailer with `/Prev`), instead of being rasterised.
- **Memory:** a 40-megapixel picture budget, so big PDFs can't exhaust a phone's memory.

**Studio PDF slots (Compress PDF and portal presets):**
- A single uploaded PDF goes through `PdfCompressor` first.
- If it returns null (the limit can't be reached with text kept), pages are rebuilt as images as before, with a warning that the text is no longer selectable.
- **Existing bug fixed:** that path read at most 20 pages, so longer PDFs silently lost pages. It now stops with a clear message.

**Correction to the original finding:** the benchmark harness called the page-image compressor directly. It bypassed the Studio's existing "already fits → keep as is" rule, so the "under-target vector PDF" rows overstated the problem. In the app, a small text PDF was rasterised only when below the minimum size (default 50 KB) or above the maximum. The harness now mirrors the app exactly.

**Tests:**
- `test/tools/pdf_compressor_test.dart` (18 tests): unchanged when inside the window; valid padding; shrink with text, pages and links kept; transparent picture kept; shared picture not duplicated; page with an inline image never regenerated; rotated pages (90/180/270°); offset page box; memory budget; impossible target → null; clear messages for non-PDF/empty/damaged/encrypted.
- `honest_claims_test.dart`: the new note, plus an end-to-end Studio run.
- **[FACT]** The full suite passes (311 tests); analyze clean. The compressor tests passed 3/3 consecutive runs, and 12 back-to-back compressions completed without a stall.

**Re-measurement** (benchmark test 01 following the Studio logic, then `run_post.py compress`) [67_fix_compress/]:

| Case | Before | After | Ghostscript |
|---|---|---|---|
| Vector 5 p, inside window | rasterised (harness artefact, see above) | kept as is, 3,904 chars | 6,144 B /ebook |
| Vector 5 p, min 50 KB (app default) | rasterised + padded, 0 chars | padded 115,207 B, **3,904 chars kept** | – |
| scan_5 @100 KB | CER 0.7984 | **CER 0.0366** (75 DPI, q20) | doesn't fit |
| scan_5 @300 KB | SSIM 0.8767, CER 0.0 | SSIM 0.8752, CER 0.0013 | 209 KB: 0.8444, CER 0.0118 |
| scan_20 @1 MB | SSIM 0.8746 | SSIM 0.8664, CER 0.0013 | 836 KB: 0.8443, CER 0.0161 |
| scan_20 @100/300 KB | CER 1.0 / 0.711 | same (falls back to page images) | doesn't fit |
| mixed (16.6 MB) @4 MB | – | 2.25 MB, text kept, SSIM 0.9932 | – |
| mixed @≤1 MB | – | falls back to page images | **184 KB with text kept** |

All outputs pass `qpdf --check` and meet their window.

**On device** (Android 14 emulator) [68_compress_device/], 4/4 passed:
- a 16.9 MB photo PDF → 282,601 B with identical text in 3.8 s;
- a Studio run keeps the text and passes compliance;
- a 25-page PDF that must fall back shows the 20-page message instead of losing pages;
- pdfrx's large-file `openData` did **not** stall on Android (15 × 16.9 MB opens, 0.65–0.98 s each). The stall seen in the harness is specific to the Windows desktop build, which the app doesn't ship on. The harness and tests now open big PDFs fully in memory.

**Score:** Compress PDF 69.2 → **81.7, At standard** (quality 6.2 → 16.7). **Overall 76.5 → 77.1.**

**Remaining limitations:**
- Pages containing inline images are never touched.
- Pictures inside form XObjects can't be replaced; PDFium doesn't rewrite form contents. PDFs built that way fall back to page images where Ghostscript still keeps the text (mixed @≤1 MB above).
- Speed is 0/10 against Ghostscript (e.g. scan_5 @1 MB 8.4 s vs 0.8 s on the host).
- Very tight targets on many-page scans remain unreadable with either method.

---

## 16. Release build check and shared-picture fix

**Release check** [69_release_apk/RESULTS.md]: a release APK (R8 minify, test ads only, x86_64) was driven through the real UI on the Android 14 emulator.
- Compress, Watermark, Organise and Convert outputs were verified from saved files; no crashes.
- It found one compressor gap: a picture stored once and drawn on several pages blocked the text-keeping path.
- It found two outdated UI texts.

**Fix** [70_fix_shared_pictures/RESULTS.md]:
- Shared pictures are now replaced on all their pages when the copies together are smaller than the stored original.
- The same 7.2 MB file now compresses to 297.7 KB with text, bookmarks and title kept in the release build (before: page images, text lost).
- The other 18 benchmark compress cases are unchanged.
- **Full suite 313 passed.**

**Not covered:** a real phone, an arm64 build, and the tools not changed in this work.

---

## 17. Addendum – remaining quality gaps closed (29 Nov 2026)

Details and numbers: [73_quality_gaps/RESULTS.md]. Overall **77.1 → 79.8**.

- **Compress PDF 81.7 → 93.8:** pictures are now replaced as stored PDF objects, so pictures inside form XObjects and pages with inline images are handled (large inline images are first moved out into image objects). A lossless compaction is tried first. About 3× faster, with quality calibrated to the size limit. mixed.pdf, which used to fall back to page images, now gives 310 KB with text kept.
- **Merge / Split / Organise:** a new document clean-up step (`lib/core/pdf/pdf_tidy.dart`, on a small PDF object reader/writer `pdf_objects.dart`) keeps every merged file's form fields and bookmarks and drops a PDF/A claim that no longer holds. It removes bookmarks to pages that went to another part, and writes compact files. Merge size vs qpdf went from +18 % to −5 % median. Each result is checked against PDFium's output before use.
- **Fill & sign 67.5 → 94.2, Watermark:** both are laid on top of the page as a new layer (`pdf_overlay.dart`); pages are never regenerated, so text and inline images are kept. Non-Latin watermarks no longer flatten pages.
- **PDF to images 75.2 → 87.7:** 4:2:0 JPEG and a clear message for PDFs without pages.
- **Unchanged by choice:** Redact still flattens redacted pages.

