# Tools Benchmark – Prompt (Antigravity · Gemini 3.8 Flash, High – or any coding agent)

Copy everything below the line into the agent as one task.

---

## ROLE AND MISSION

You are a senior QA engineer and imaging/PDF specialist. Benchmark **every PDF and image tool** in **SnapSpec: Photo & PDF Tools** (`C:\Document Shrink\document_shrinking_starter`, Flutter, package `com.suvraneel.snapspec`) against **industry-standard tools in the same category**. Decide, tool by tool, with measured evidence, whether SnapSpec's output is **at, above or below industry standard**, and give each tool a score out of 100 plus an overall score.

Deliverables:
1. A reproducible benchmark harness and test corpus (all files generated or openly licensed).
2. `docs/benchmark/BENCHMARK_REPORT.md` with results, scores, gaps and a prioritised fix list.
3. Raw evidence in `docs/benchmark/evidence/` (command outputs, metric CSVs, output files, screenshots).

## THE EVIDENCE RULES (most important – read twice)

1. **Measure, never guess.** Every number in the report (size, ratio, SSIM, CER, timing, pixel count, page count) must come from a command you ran in this task, saved under `docs/benchmark/evidence/`, and cited by file name.
2. **No invented competitor results.** You may only state a competitor's output quality if you produced it yourself with a local reference tool (listed below). For commercial apps (Adobe Acrobat/Scan, Microsoft Lens, iLovePDF, Smallpdf, CamScanner, Genius Scan, remove.bg, Photoroom, PhotoAiD, Persofoto), compare **features only**, from their **official documentation pages**, quoting the URL and the date you read it. If you can't read the page, write "Not verified – page unavailable".
3. **Unverifiable = 0 points** for that criterion, listed under "Not verified". The score is a lower bound. Report **verification coverage** (verified points ÷ total points).
4. **Label every statement** [FACT] (measured or quoted) or [ASSESSMENT] (your judgement, citing the facts it rests on).
5. **Claims ledger:** end the report with a table of every number → evidence file → command.

## HARD SAFETY, PRIVACY AND SCOPE RULES

- **Read-only on the app:** do not modify anything in `lib/`, `android/`, `assets/`, `config/`, `pubspec.yaml`, existing `test/` files or `website/`. Put new code only in `test/benchmark/` (Dart harness), `tool/benchmark/` (scripts) and `docs/benchmark/`.
- **Never open, print or copy** `android/key.properties` or any `*.jks`. Do not build or upload the release bundle (`scripts/build_release.ps1`, `flutter build appbundle`). A debug APK, or a release **APK** with test ads, is allowed for on-device checks.
- **No uploads.** SnapSpec's promise is "nothing is uploaded"; the benchmark must not upload any file to any online service, not even synthetic ones. Use only local reference tools.
- **No real people's photos.** Use synthetic faces, openly licensed images with a recorded licence and source URL, or photos of the operator **with the user's explicit consent in chat**. Never use photos of third parties.
- **Installing software:** check first which reference tools are installed and record their versions. **Ask the user in chat before installing anything.** If a tool isn't available and the user declines, mark the affected comparisons "Not verified – <tool> unavailable".
- Commit only `test/benchmark/`, `tool/benchmark/` and `docs/benchmark/`, with message prefix `Benchmark:`. Do not push.

## SETUP (run first, save every output under `docs/benchmark/evidence/00_setup/`)

1. `git status` (must be clean apart from untracked benchmark folders), `git log --oneline -5`, `flutter --version`, `flutter analyze --fatal-infos`, `flutter test` (record the pass count; if anything fails, STOP and report).
2. Inventory the tools **from the code, not from memory**: list every entry in `lib/features/tools/tools_screen.dart` (`pdfTools`, `photoTools`), plus the Studio portal flow (`lib/features/studio_editor/`), `QuickToolScreen` (Compress PDF, Resize photo to KB, Signature cleaner) and the engines in `lib/core/pdf/`, `lib/core/photo/`, `lib/core/utils/`. Expected (verify each): Scan document, Images to PDF, Merge PDFs, Split & extract pages, Organise pages, PDF to images, Fill & sign, Extract text (OCR) + searchable PDF, Redact PDF, Watermark & page numbers, Unlock PDF, Compress PDF, Passport & visa photo, Convert & resize images, Remove background, Straighten a photo, Resize photo to KB, Signature cleaner, Studio portal presets (photo/signature/PDF slots).
3. Reference tools – check `--version` for each and record: **Ghostscript** (`gswin64c`), **qpdf**, **Poppler** (`pdftotext`, `pdftoppm`, `pdfinfo`, `pdfimages`), **Tesseract 5** (with `eng` data), **ImageMagick 7** (`magick`, incl. `compare -metric SSIM/PSNR`), **libheif** (`heif-enc`/`heif-dec`) or ImageMagick with HEIC support, **exiftool**, **mozjpeg** (`cjpeg`) or **libjpeg-turbo**, **img2pdf** (Python), **Python 3** with `numpy`, `scikit-image`, `opencv-python`, `pikepdf`, `jiwer`. Write `00_setup/reference_tools.txt`.
4. How to run SnapSpec's engines off-device: write Dart benchmark tests in `test/benchmark/` that call the real engines (`PdfTools`, `SearchablePdf`, `ShrinkEngine`, `PdfShrinker`, `ImageConverter`, `IdPhotoMaker`, `Perspective`, `Cutout`, `ImageQuality`). Call `PdfTools.initializer = pdfrxInitialize; await PdfTools.ensureInitialized();` in `setUpAll` (see `test/tools/pdf_tools_test.dart`). Each benchmark writes its outputs to `build/benchmark/<tool>/` and a CSV row per case. Tag them `@Tags(['benchmark'])` and run with `flutter test test/benchmark --tags benchmark`.
5. ML Kit features (document scanner, OCR recognition, face detection, subject segmentation) **only run on Android**. Test them on a real phone (preferred; Play services current) or the emulator (`emulator -avd Antigravity_Test -gpu host -memory 2048`; build the APK before starting it; its Play services may be outdated – record that). For on-device OCR accuracy, write an `integration_test/ocr_benchmark_test.dart` that runs `mlKitOcr` on the corpus images and writes results to the app's documents directory, then `adb pull` them. If on-device runs aren't possible, mark those criteria "Not verified".

## TEST CORPUS (create in `tool/benchmark/corpus/`, script it, record how each file was made)

Generate everything with a script (`tool/benchmark/make_corpus.py`), so it's reproducible:
- **Vector PDFs:** 1, 5, 20, 100 pages of text (Letter and A4), with known text per page; one with links, bookmarks (outline), form fields (AcroForm), annotations and metadata (Title/Author); one PDF/A-1b; one with embedded fonts (non-Latin glyphs: é, ü, €, a CJK line).
- **Scanned PDFs:** pages rendered to 300 DPI images with noise, slight blur, JPEG artefacts and a grey/shadowed background, wrapped as image-only PDFs; ground-truth text saved alongside.
- **Encrypted PDFs (qpdf):** RC4-40, RC4-128, AES-128, AES-256 (R6), each with a user password; one with an owner password only (opens without a password, printing restricted).
- **Damaged PDFs:** truncated file, broken xref, zero pages, a JPEG renamed `.pdf`.
- **Photos of documents (synthetic):** a page composited onto a table at known corners (perspective), with uneven lighting; ground-truth corner coordinates saved.
- **Signatures/thumbs:** dark ink on grey, shadowed paper at 3000 × 2000.
- **Images for conversion:** 12 MP JPEG (with EXIF orientation 6 and **GPS EXIF tags**), 16-bit PNG, PNG with transparency, CMYK JPEG, progressive JPEG, WebP, GIF, **HEIC** (via `heif-enc` or ImageMagick; if unavailable mark HEIC "Not verified"), an sRGB vs Display-P3 tagged image.
- **Background removal:** synthetic composites (subject cut-out of known mask over a busy background), at least 10, with ground-truth masks; plus openly licensed product photos if available (record licence).
- **Passport photos:** synthetic portraits with known head top/chin (see `test/tools/id_photo_test.dart` pattern), at several head sizes and offsets; plain light, dark and busy backgrounds. Optionally one photo of the operator **only with consent**.
- **OCR text images:** the scanned-PDF pages above, plus phone-like photos of text at 3 font sizes (8, 11, 16 pt equivalent), Latin text only for scoring (ML Kit model is Latin).

## BENCHMARKS PER TOOL

For each tool: describe the cases, run SnapSpec and the reference tool(s) on the same inputs, record metrics in a CSV, check gates, then score. "Industry standard" means: **matches what a well-configured reference tool or leading app produces/offers for that task**. Use these definitions consistently.

Common metrics: **validity** (`qpdf --check` exit 0; `pdfinfo` reads it), **text preserved** (`pdftotext` output equals input text for unedited pages), **SSIM/PSNR** (ImageMagick `compare` or scikit-image, against the reference render at the same DPI), **CER/WER** (`jiwer`, against ground truth), **size** (bytes), **time** (median of 3 runs, off-device and on-device separately; state hardware).

### 1. Compress PDF (`PdfShrinker`, `QuickToolScreen(pdf)`)
- Cases: vector 5/20-page and scanned 5/20-page PDFs, targets 100 KB, 300 KB, 1 MB.
- Reference: Ghostscript `-dPDFSETTINGS=/ebook` and `/screen`; qpdf `--recompress-flate --object-streams=generate` (lossless baseline).
- Metrics: hit the target (yes/no), size, SSIM of page renders at 150 DPI vs original, Tesseract CER on compressed scans vs original, **text still selectable?** (SnapSpec rasterises pages – confirm and quantify what that costs vs Ghostscript, which keeps vector text).
- Gate: never exceeds the target when it reports success; output valid.

### 2. Merge, Split & extract, Organise (`PdfTools.merge/split/organize`)
- Cases: 2–10 files, 100-page split, ranges like `1-3, 5, 8-`, rotate/delete/reorder.
- Reference: qpdf `--pages`; pikepdf.
- Metrics: page count and order, `pdftotext` per page vs input, rotation values, size overhead vs qpdf output, **what is lost**: bookmarks, links, form fields, annotations, metadata, PDF/A status (`pdfinfo`, pikepdf inspection). Industry tools (qpdf, Acrobat) keep links/annotations and can keep bookmarks – record exactly what SnapSpec keeps.
- Gate: text and order exactly preserved; valid output.

### 3. PDF to images (`PdfTools.renderPages`)
- Reference: `pdftoppm -r 100/150/300 -jpeg`.
- Metrics: pixel dimensions = page size × DPI (±1 px), SSIM vs pdftoppm, JPEG size at equal visual quality, embedded-font/CJK rendering correctness, behaviour on huge pages (cap at 4000 px – document it).

### 4. Images to PDF (`PdfTools.imagesToPdf`) and Scan document (ML Kit + Images to PDF)
- Reference: `img2pdf` (lossless JPEG embedding); ImageMagick `magick in.jpg -page Letter out.pdf`.
- Metrics: page size (A4/Letter/fit) exact, orientation from EXIF, image DPI and SSIM of the embedded image vs source, size vs img2pdf, colour (CMYK input handled?), transparency handled (white background?), with/without size limit (limit met?).
- Scanner (device only): edge-detection success on synthetic table photos, corner error (px) where measurable, readability (Tesseract CER of output vs ground truth). Feature parity vs Microsoft Lens / Adobe Scan / Genius Scan (official docs): auto-capture, filters, multi-page, OCR, reorder.

### 5. Fill & sign (`PdfTools.stampPages` + `FillSignScreen`)
- Metrics: stamp placed at the requested fraction (±1 % of page), page size unchanged, untouched pages keep text, signed pages are images (record DPI and size increase), output valid.
- Feature parity vs Adobe Acrobat Fill & Sign / Smallpdf (docs): typed signature, image signature, initials, form-field filling, **cryptographic digital signatures** (SnapSpec: visual only – state it).

### 6. Extract text (OCR) and searchable PDF (`mlKitOcr`, `SearchablePdf`)
- Reference: Tesseract 5 (`tesseract img out -l eng`, and `ocrmypdf` if available for searchable PDFs).
- Metrics (device): CER/WER per image vs ground truth for ML Kit and Tesseract; searchable PDF: `pdftotext` text vs recognised text, **text-layer alignment** (`pdftotext -bbox` box IoU vs OCR boxes), text invisible (render shows no extra marks), size vs ocrmypdf output, non-Latin characters handling (replaced – document).
- Gate: searchable PDF opens, text is selectable and searchable.

### 7. Redact PDF (`RedactPdfScreen` → `stampPages`)
- Industry standard (Acrobat redaction): redacted content is **removed**, not covered; metadata can be sanitised.
- Checks: `pdftotext` contains no redacted strings; **raw-byte search** of the output (decompress with `qpdf --qdf --object-streams=disable` and grep) contains no redacted strings; images on other pages unaffected; **document metadata** (Title/Author/XMP) – does it leak? Record.
- Gate: redacted text unrecoverable by any of those methods.

### 8. Watermark & page numbers (`WatermarkPdfScreen`)
- Reference: qpdf `--overlay`/`--underlay`, or pikepdf stamping, which keep text vectors.
- Metrics: watermark visible and centred, page-number position/legibility, size increase, text selectable (SnapSpec flattens all pages – quantify the cost vs a vector overlay).

### 9. Unlock PDF (`PdfTools.unlock`)
- Cases: every encryption variant in the corpus; wrong password; owner-password-only PDF.
- Reference: `qpdf --password=… --decrypt`.
- Metrics: success per variant, output not encrypted (`qpdf --show-encryption`), text identical to qpdf's decrypted output, clear error on wrong password, no infinite retry (time-box 10 s).

### 10. Passport & visa photo (`IdPhotoMaker`, `IdPhotoScreen`)
- Ground truth: official specs in `docs/id_photo_sources.md` (US, UK, Canada, Australia, India e-Visa). Re-read each official page and confirm nothing changed; quote it.
- Metrics: output pixel size and aspect exact; head height ratio within the official range on every synthetic case; head centred (±2 %); print sheet 1800 × 1200 at 300 DPI with correct photo count and size (measure a printed-size photo = mm × 300 / 25.4 px); background check flags dark/busy backgrounds; **no edits to face/background** (pixel diff of the face region vs a plain crop/resize = only resampling error).
- Device: face detection places guides within ±5 % of true head top/chin on synthetic and consented photos.
- Feature parity vs PhotoAiD / Persofoto / Walgreens-style services (docs): countries covered, automatic compliance checks, background replacement (SnapSpec deliberately doesn't – state why), print sheets, price.

### 11. Convert & resize images (`ImageConverter`) and Resize photo to KB (`FitMode.keepShape`)
- Reference: **mozjpeg `cjpeg`** at the same file size; ImageMagick `-resize` with `-filter Lanczos`; Squoosh is web-based – **don't use it**.
- Metrics: at equal output size, SSIM of SnapSpec vs mozjpeg; limits met (100 KB, 1 MB, …); never enlarges; aspect kept; EXIF orientation applied; **EXIF/GPS metadata stripped from outputs** (`exiftool` – a privacy requirement; report any leak as High); transparency flattened to white for JPG; 16-bit/CMYK/P3 inputs: colour correct (ΔE on a colour chart if possible); HEIC decodes on device.
- Resize to KB: whole image kept, quality ≥ 60 or pixels reduced, KB window met.

### 12. Remove background (`Cutout`, ML Kit subject segmentation – device)
- Metrics: mask IoU and boundary F-score vs ground truth on synthetic composites; transparency correct in PNG; white/grey backgrounds correct; time on device.
- Reference: if `rembg` (open source, local) is installed, compare IoU – ask before installing (it downloads a model). Feature parity vs remove.bg / Photoroom (docs): edge refinement, hair detail, batch, resolution limits.

### 13. Straighten a photo (`Perspective`)
- Reference: OpenCV `getPerspectiveTransform` + `warpPerspective` with the same corners.
- Metrics: output size, SSIM vs OpenCV output, residual corner error after warp, handling of invalid corners (crossed, tiny, outside).

### 14. Signature cleaner and Studio portal presets (`ShrinkEngine`, `ImageQuality.cleanDocument`, `inkBounds`)
- Metrics: background uniformity (std-dev of paper pixels), ink preserved (stroke pixel recall vs ground-truth mask), crop tightness vs ink bounds, exact px/KB/DPI per preset (`ComplianceChecker`), compare with a reference pipeline (ImageMagick `-level`, `-trim`, mozjpeg) at the same size.

### 15. Cross-cutting
- **Robustness:** every tool on the damaged files – clear message, no crash, no hang (time-box 30 s).
- **Performance:** 20-page merge, 100-page split, 12 MP convert, 10-page OCR, passport photo – median of 3 on device (state model and Android version) and off-device.
- **Privacy:** confirm no network traffic during processing (device: compare `adb shell dumpsys netstats` before/after with ads disabled where possible, or use the Android Studio network inspector), temp files cleaned (`adb shell run-as` is not available on release builds – use a debug build), outputs carry no GPS EXIF.
- **Accessibility/UX parity:** for each tool, one screenshot of the screen and one of the output (`adb shell screencap -p /data/local/tmp/x.png` then `adb pull`; never save to `/sdcard`).

## SCORING (per tool, 100 points)

| Criterion | Points | Pass conditions |
|---|---:|---|
| Correctness gates | 30 | All gates for the tool pass (0 if any gate fails; list the failure) |
| Output quality vs reference | 25 | Within 2 % of the reference metric (SSIM, size at equal quality, CER) = 25; within 5 % = 18; within 10 % = 10; worse = 0. Where SnapSpec deliberately trades quality (e.g. flattening), score the measured result and explain. |
| Feature parity vs leading apps | 15 | From the documented feature matrix: share of core features present (proportional) |
| Robustness | 10 | Damaged/edge inputs handled with clear messages, no crash or hang |
| Performance | 10 | Median time ≤ 2× reference on comparable hardware = 10; ≤ 4× = 5; slower = 0 (state hardware) |
| Privacy | 10 | No uploads, metadata stripped where relevant, temp files cleaned |

Per tool, give: **score / 100**, a verdict (**Above standard / At standard / Below standard**), the top gap, and the fix that would close it. Overall score = mean of tool scores, plus verification coverage.

## REPORT – `docs/benchmark/BENCHMARK_REPORT.md`

1. **Summary:** overall score, coverage, tools above/at/below standard, top 10 gaps (each with evidence file).
2. **Method:** hardware, OS, Flutter, device model/Android version, reference tool versions, corpus description and how to regenerate it.
3. **Per-tool sections** (cases, metric tables, gates, feature matrix with URLs and dates, score arithmetic, verdict).
4. **Cross-cutting results:** robustness, performance, privacy.
5. **Not verified list** with reasons.
6. **Prioritised fix list:** Critical → High → Medium, each tied to a tool, a measured gap and the expected improvement.
7. **Claims ledger** and **evidence index**.

## FINAL SELF-CHECK (state the results at the end of the report)

- Every number has an evidence file; no competitor quality claim without a local reference run.
- No file was uploaded anywhere; no third-party photos used; consent recorded if the operator's photo was used.
- App code untouched (`git diff --stat` shows only benchmark folders); `key.properties` never opened; no bundle built.
- `flutter analyze --fatal-infos` and the existing `flutter test` suite still pass.
