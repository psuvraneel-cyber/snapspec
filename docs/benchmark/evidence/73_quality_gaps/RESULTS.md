# Benchmark quality gaps closed (29 Nov 2026)

Branch `feature/quality-gaps`. The PDF benchmark tests were re-run for the
changed tools (01 compress, 02 merge/split/organise, 03 PDF to images,
04 images to PDF, 05 fill & sign / watermark, 06 searchable PDF), then
`run_post.py compress merge render images_to_pdf stamp ocr` and `score.py`.

| Tool | Before | After | What changed |
|---|---|---|---|
| Compress PDF | 81.7 | 93.8 | Pictures replaced as stored objects (forms and pages with inline images handled; large inline images moved out first); lossless compaction tried first; ~3x faster (scan_5 @1 MB 8.4 s -> 2.8 s); quality calibrated to the limit |
| Merge PDFs | 88.0 | 88.0 | Form fields of every file listed (clashing names renamed), every file's bookmarks kept, PDF/A claim dropped when not all files are PDF/A; size vs qpdf +18 % -> -5 % median |
| Split / Organise | 93.0 / 98.0 | 93.0 / 98.0 | Bookmarks to pages no longer in the file removed |
| PDF to images | 75.2 | 87.7 | 4:2:0 JPEG (like pdftoppm); clear message for a PDF without pages |
| Images to PDF | 58.0* | 83.0 | (*stale evidence from before the transparency fix; gate now passes) |
| Fill & sign | 67.5 | 94.2 | Stamps laid on top of the page; page text kept (762 chars), file smaller |
| Watermark | 88.0 | 88.0 | Drawn as a layer on top (no page regeneration: inline images and all content kept); non-Latin text laid on as a picture instead of flattening pages |
| **Overall** | **77.1** | **79.8** | |

Validation:
- Every rewritten file passes `qpdf --check` (corpus round trips, merges, split parts).
- The tidy step compares page count, sizes, rotation, text on every page and a render of the first/last page with PDFium before it is used; otherwise PDFium's own output is kept.
- `flutter test`: 364 passed, 2 skipped (benchmark). New: `pdf_tidy_test` (17), `pdf_overlay_test` (4), compressor form-object and inline-image tests.

Not changed on purpose: Redact still flattens redacted pages (owner's choice).
Images to PDF performance reads 0/10 this run because img2pdf's reference time
dropped (487 -> 332 ms); SnapSpec's own time was unchanged (1946 ms).
