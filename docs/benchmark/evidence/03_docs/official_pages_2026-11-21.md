# Official pages read on 2026-11-21 (web-fetch, read-only; nothing uploaded)

Short quotes only (<15 words). "Not verified – page unavailable" = fetch failed; no claim made.

## Passport / visa specs (docs/id_photo_sources.md re-check)
| Spec | URL | Status | Confirmed |
|---|---|---|---|
| US | https://fam.state.gov/fam/08fam/08fam040201.html | Not verified – page unavailable (TLS certificate error) | — |
| UK printed | https://www.gov.uk/photos-for-passports/photo-requirements | 200 | "measure 45 millimetres (mm) high by 35mm wide"; "must be between 29mm and 34mm high"; "plain cream or light grey background" |
| UK digital | https://www.gov.uk/photos-for-passports | 200 | "at least 600 pixels wide and 750 pixels tall"; "at least 50KB and no more than 10MB" |
| Canada | https://www.canada.ca/en/immigration-refugees-citizenship/services/canadian-passports/photos.html | 200 (page dated 2026-09-23) | "They must be 50 mm wide by 70 mm high"; "between 31 mm (1¼ inches) and 36 mm"; "plain white or light-coloured background" |
| Australia | https://www.passports.gov.au/help/passport-photos | Not verified – page unavailable (timed out twice) | — |
| India e-Visa | https://indianvisaonline.gov.in/evisa/ | 200 | "Format - JPEG"; "Minimum 10 KB" / "Maximum 1 MB"; "The height and width of the Photo must be equal." |

Result: every value that could be read matches lib/core/photo/id_photo.dart. US and Australia could not be re-read today.

## Competitor feature documentation
| # | Product | URL read | Status | Documented features (quote) |
|---|---|---|---|---|
| 6 | Microsoft Lens | support.microsoft.com …ec124207… | Not verified – page unavailable (404; alternate timed out) | — |
| 7 | Adobe Scan | https://www.adobe.com/acrobat/mobile/scanner-app.html | 200 | edge detection "automatic boundary detection"; OCR "editable, searchable PDF files"; cleanup "remove glares and shadows"; auto-capture/multi-page/reorder/offline not stated |
| 8 | Genius Scan | https://thegrizzlylabs.com/genius-scan/ | 200 | detection "automatically detect your document"; multi-page "add more pages"; OCR "A text layer is added for indexing and searching."; reorder "move pages around"; colour "enhance the colors"; offline not stated |
| 9 | Adobe Acrobat Fill & Sign | adobe.com fill-sign-pdf.html / helpx fill-and-sign | Not verified – page unavailable (404 / 403) | — |
| 10 | Smallpdf | https://smallpdf.com/compress-pdf, https://smallpdf.com/sign-pdf | 200 | "Basic, Moderate (Pro), or Strong (Pro) compression"; "Smallpdf's tools are cloud-based"; "Draw, type, or upload your signature"; certificate signatures not stated for this tool |
| 11 | iLovePDF | https://www.ilovepdf.com/compress_pdf, /help/faq, /redact-pdf | 200 | "Extreme / Recommended / Less compression"; "While your files are in our servers"; "Remove sensitive content from PDFs" |
| 12 | Adobe Acrobat redaction | helpx …removing-sensitive-content-pdfs.html | Not verified – page unavailable (403) | — |
| 13 | remove.bg | https://www.remove.bg/, /help | 200 | batch "Batch background removal on Windows, Mac and Linux"; hair detail/max resolution not stated |
| 14 | Photoroom | https://www.photoroom.com/tools/background-remover | 200 | "Detect complex edges and deliver clean cutouts"; batch "Edit thousands at once"; resolution not stated |
| 15 | PhotoAiD | https://photoaid.com/ | 200 | "dozens of IDs used in the US and worldwide"; "run an initial compliance check"; "adjust the background of your image"; price not stated |
| 16 | Persofoto | https://persofoto.com/ | 200 | "Incl. Compliance-Check"; "Background Replacement Service"; "6 Passport Pictures via Mail"; "only GBP 7.95" |
| 17 | CamScanner | https://www.camscanner.com/ | 200 | "AI automatically detects edges, corrects perspective"; "extracts text in 41 languages"; "Scan multiple pages"; "synced and backed up to the cloud" |

## Second batch (same day) – tool pages
| # | Product / page | Status | Documented (quote) |
|---|---|---|---|
| 18 | iLovePDF merge https://www.ilovepdf.com/merge_pdf | 200 | merge + reorder "drag and drop the files as you want"; bookmarks/forms kept: not stated |
| 19 | iLovePDF split https://www.ilovepdf.com/split_pdf | 200 | custom ranges "Split into page ranges of:"; extract "Selected pages will be converted into separate PDF files." |
| 20 | iLovePDF organise https://www.ilovepdf.com/organize-pdf | 200 | reorder "Drag and drop the page thumbnails"; delete "Sort, add and delete PDF pages."; rotate: separate tool |
| 21 | iLovePDF watermark https://www.ilovepdf.com/pdf_add_watermark (alt; /add_watermark 404) | 200 | "Place text", "Place image", transparency, rotation, page range |
| 22 | iLovePDF page numbers https://www.ilovepdf.com/add_pdf_page_number | 200 | position, format "Page {n} of {p}", page range |
| 23 | iLovePDF unlock https://www.ilovepdf.com/unlock_pdf | 200 | "Remove PDF password security" |
| 24 | iLovePDF PDF→JPG https://www.ilovepdf.com/pdf_to_jpg | 200 | pages to JPG; "embedded images inside the PDF will be extracted"; quality Normal/High |
| 25 | iLovePDF JPG→PDF https://www.ilovepdf.com/jpg_to_pdf | 200 | page size Fit/A4/Letter; orientation; margins; "Merge all images in one PDF file" |
| 26 | iLovePDF OCR https://www.ilovepdf.com/ocr-pdf | 200 | searchable PDF; "Supports more than 50 languages." |
| 27 | iLoveIMG resize https://www.iloveimg.com/resize-image | 200 | pixels, percentage, "Maintain aspect ratio", "Do not enlarge if smaller", bulk |
| 28 | iLoveIMG compress https://www.iloveimg.com/compress-image | 200 | JPG/PNG/GIF; target size not stated; bulk |
| 29 | iLoveIMG convert https://www.iloveimg.com/convert-to-jpg | 200 | "PNG, GIF, TIF, PSD, SVG, WEBP, HEIC or RAW"; bulk |
| 30 | Smallpdf merge/split/unlock/pdf-to-jpg (smallpdf.com/…) | 200 | merge+reorder+delete; extract/split; unlock "enter the password"; pdf-to-jpg pages + extract images (Pro), batch; "Our online PDF merger is cloud-based" |
| 31 | Genius Scan https://thegrizzlylabs.com/genius-scan/ | 200 | signature feature: not documented; ID photo: not documented |
