# Preset verification against official sources (20 Nov 2026)

Rule followed: a preset gets `source_url` + `last_verified` only when an
official document states its requirements and the preset matches every
requirement that document states. Third-party sites were used only to locate
official documents, never as sources. Quotes are verbatim from the official
text (extracted locally with `pdftotext` from the PDFs the official sites serve).

**Result: 14 presets verified (8 changed, 6 unchanged), 24 in-scope presets left
unverified.** The other 118 catalogue presets were out of scope for this pass.

**Second pass (29 Nov 2026) on the 24:** 2 more verified, 5 removed because the
official sources show there is no such upload, 17 left unverified (details in
"Second pass" below). Catalogue: 156 → 151 presets.

Where an official source prescribes a file-size range and format but **no pixel
size** (NEET, JEE), the preset keeps SnapSpec's default pixel size. That size
does not conflict with the source, but the source does not require it either.

## Verified

### SSC CGL 2026 – signature (`ssc_cgl_signature`) – changed 472×236 → 472×157
- Source: https://ssc.gov.in/api/attachment/uploads/masterData/NoticeBoards/Notice_of_adv_cgl_2025.pdf
  (file name says 2025; the content is the Combined Graduate Level Examination, 2026 notice, "To be uploaded … on 21-05-2026"), para 9.6, page 18.
- Quote: "Candidates are required to upload the scanned signature in JPEG/JPG format (10 to 20 KB). Image dimension of the signature should be about 6.0 cm (width) x 2.0 cm (height)."
- 6.0 × 2.0 cm at the preset's 200 DPI = 472 × 157 px. KB 10–20 matches.

### SSC CHSL 2026 – signature (`ssc_chsl_signature`) – changed 472×236 → 472×157
- Source: https://ssc.gov.in/api/attachment/uploads/masterData/NoticeBoards/Notice_of_adv_chsle_2026.pdf
  (Combined Higher Secondary (10+2) Level Examination, 2026, "To be uploaded … on 07-09-2026"), para 9.6.
- Quote: identical wording to CGL para 9.6 above.

### IBPS PO/MT (CRP PO/MT-XVI) – all four slots, unchanged
- Source: https://www.ibps.in/wp-content/uploads/Detailed-Notification_CRP-PO-XVI_Final_V1_30.06.2026.pdf
  (Notification CRP PO/MT-XVI, dated 01.07.2026), "Guidelines for scanning and upload of documents", pages 36–37.
- `ibps_po_photo` 200×230, 20–50 KB: "Dimensions 200 x 230 pixels (preferred). Size of file should be between 20kb-50 kb."
- `ibps_po_signature` 140×60, 10–20 KB: "Dimensions 140 x 60 pixels (preferred). Size of file should be between 10kb - 20kb."
- `ibps_po_thumb` 240×240 @200 DPI, 20–50 KB: "Dimensions: 240 x 240 pixels in 200 DPI (Preferred for required quality) … File Size: 20 KB - 50 KB."
- `ibps_po_declaration` 800×400 @200 DPI, 50–100 KB: "Dimensions: 800 x 400 pixels in 200 DPI (Preferred for required quality) … File Size: 50 KB - 100 KB"
- Note: IBPS also requires a separate live photo capture in the form (not a file SnapSpec produces).

### NTA NEET (UG) 2026 – changed KB windows
- Source: https://cdnbbsr.s3waas.gov.in/s37bc1ec1d9c3426357e69acd5bf320061/uploads/2026/02/202602231394640855.pdf
  (Information Bulletin NEET (UG)-2026, linked from https://neet.nta.nic.in/document/information-bulletin-english/), section d, page 15.
- `neet_ug_photo` 20–50 → **10–200 KB**: "Photograph should be in JPG/JPEG format (clearly legible) between 10 kb to 200 kb."
- `neet_ug_signature` 10–20 → **10–100 KB**: "Signature file should be in JPG/JPEG format between 10 kb to 100 kb"
- `neet_ug_id_pdf` 50–300 KB, unchanged: "Scanned copy of Category Certificate (if applicable) should be in pdf format between 50 kb to 300 kb."
- Pixel size not prescribed (kept 413×531 / 472×236 / A4).

### NTA JEE (Main) – changed KB windows
- Source: https://cdnbbsr.s3waas.gov.in/s3f8e59f4b2fe7c5705bf878bbd494ccdf/uploads/2026/10/202610241890224107.pdf
  (Information Bulletin – Joint Entrance Examination (Main) – 2027, linked from https://jeemain.nta.nic.in/document/information-bulletin/).
- `jee_main_photo` 20–50 → **10–200 KB**: "Size of the photograph should be between 10 kB to 200 kB and in JPG/JPEG format (clearly legible)."
- `jee_main_signature` 10–20 → **10–100 KB**: "Signature file should be JPG/JPEG format (clearly legible) between 10 kB to 100 kB."
- `jee_main_id_pdf` 50–300 KB, unchanged: "Scanned copy of Class 10 or Equivalent Certificate/Marks-sheet should be a pdf between 50 kB to 300 kB (clearly legible)."
- Also requires a live photo at application time. Pixel size not prescribed.

### PAN – Protean (NSDL), DSC applications
- Source: https://tin.tin.proteantech.in/pan/InstructionDSC.html, "Additional Guidelines for DSC based PAN applications", point 5 table (page footer © 2010, so it may be old, but it is the current official page).
- `pan_nsdl_photo` 197×276 @200 DPI, 10–50 → **10–20 KB**: table "Resolution (in DPI) 200 DPI · Type Color · File type JPEG · Size Max. 20 KB · Dimension 3.5X2.5 cms." (2.5 × 3.5 cm at 200 DPI = 197 × 276 px; no minimum stated, the preset keeps 10 KB.)
- `pan_nsdl_sign` 354×157 @200 DPI, 5–50 → **5–10 KB**: "200 DPI · Color · JPEG · Max. 10 KB · 2X4.5 cms" (4.5 × 2.0 cm at 200 DPI = 354 × 157 px).

## Left unverified (`source_url` / `last_verified` empty)

| Preset(s) | Reason |
|---|---|
| `ssc_cgl_photo`, `ssc_chsl_photo` | The 2026 notices require a **live photo captured in the form** (para 9.4/9.5); no photo file is uploaded, so no file spec exists. **Product follow-up:** the app still offers an SSC photo slot with a name/date strip; consider relabelling it or removing it. |
| `ssc_cgl_id_pdf`, `ssc_chsl_id_pdf` | Neither notice states a PDF size; the only uploads mentioned are disability certificates, with no KB limit. |
| all 15 `upsc_*` presets | The official notice (No. 05/2026-CSE, 04.02.2026) could not be read: the automated fetch got HTTP 403, and after the upsc.gov.in redesign (19 Nov 2026) the PDF URL returns 404 in a normal browser. Search snippets alone are not a source. |
| `pan_nsdl_doc_pdf` | The official table requires "Black & White … Max. 300KB/per page"; SnapSpec can't enforce black & white. |
| `pan_utiitsl_photo`, `pan_utiitsl_sign` | https://www.pan.utiitsl.com/PAN_ONLINE/IPGguidelines.html gives no scan specifications (only "two (same) photographs of 4.5cms X 3.5cms size" to affix on a printed form). |
| `passport_seva_photo`, `passport_seva_sign` | Instruction booklet (https://mportal.passportindia.gov.in/pdf/ApplicationformInstructionBooklet-V3.0.pdf): "Photograph is NOT REQUIRED for applications submitted at Passport Seva Kendra (PSK), Post Office Passport Seva Kendra (POPSK)." It specifies only a printed 4.5 × 3.5 cm photo; no digital upload spec found. |

Test: `test/audit/preset_sources_test.dart` checks that every verified preset has
an https `source_url` on an allow-listed official host, a date that isn't in the
future, and a valid KB window.

## Second pass on the 24 unverified presets (29 Nov 2026)

Sources were read in UPSC's own document viewer on upsc.gov.in (the site's
redesign moved every notice; automated fetches get HTTP 403, and the
application portal's upload instructions need a login, which was not used).

### Verified

**UPSC ESE 2027 – photograph and signature (`upsc_ese_photo`, `upsc_ese_signature`) – unchanged KB, slot names clarified, name/date strip no longer required**
- Source: https://www.upsc.gov.in/uploads/2026/09/Notif-ESEP-2027-Engl-160926.pdf
  (Engineering Services Examination, 2027, Examination Notice No. 02/2027-Engg., dated 16.09.2026), Appendix-IIA, para 4, page 51.
- Quote: "Before start filling up Online Application, a candidate must have his/her photograph and signature duly scanned in the .jpg format in such a manner that each file should not exceed 300 KB each and must not be less than 20 KB in size for the photograph and signature."
- No pixel size is prescribed (the presets keep 350 × 350). The notice does not ask for the candidate's name or date on the photo, so `requires_name_dop_slate` is now false.

### Removed (no such upload exists)

| Preset | Official source |
|---|---|
| `ssc_cgl_photo`, `ssc_chsl_photo` | SSC CGL 2026 and CHSL 2026 notices (para 9.4/9.5, see first pass): the photograph is **captured live in the form**; no photo file is uploaded. |
| `passport_seva_photo`, `passport_seva_sign` | Passport Seva instruction booklet (see first pass): "Photograph is NOT REQUIRED for applications submitted at Passport Seva Kendra (PSK), Post Office Passport Seva Kendra (POPSK)." The photo is taken at the PSK; no digital upload spec exists. |
| `upsc_ese_id_pdf` | ESE 2027 notice, Appendix-IIA para 6: "The details of this Photo ID Card will have to be provided by the candidate while filling up the Universal Registration Number (URN) profile." Only the card's details are entered; no document is uploaded. |

Tests that used `ssc_cgl_photo` as a sample now use `ssc_mts_photo` (same values; out of scope for this pass).

### Still unverified

| Preset(s) | Reason |
|---|---|
| `upsc_cse_*`, `upsc_nda_*`, `upsc_cds_*`, `upsc_capf_*` photo and signature (8) | Their own notices (e.g. CSE: No. 05/2026-CSE, 04.02.2026; NDA-II: No. 10/2026-NDA-II, 20.05.2026) don't state file sizes; they refer to the instructions on https://upsconline.nic.in, which need a login. All UPSC exams use that one portal and the ESE 2027 notice states 20–300 KB JPG for it, which these presets already use. Slot names and the name/date strip were aligned with ESE. |
| `upsc_cse_id_pdf`, `upsc_nda_id_pdf`, `upsc_cds_id_pdf`, `upsc_capf_id_pdf` | Not stated in their notices. If they follow ESE, only the ID card's details are entered (no upload); consider removing them once confirmed. |
| `ssc_cgl_id_pdf`, `ssc_chsl_id_pdf` | Unchanged from the first pass: no PDF size in either notice. |
| `pan_nsdl_doc_pdf` | Unchanged: "Black & White … Max. 300KB/per page"; SnapSpec can't enforce black & white. |
| `pan_utiitsl_photo`, `pan_utiitsl_sign` | Unchanged: the official page gives no scan specification. |

**Follow-up (out of scope):** `ssc_mts_photo`, `ssc_gd_photo`, `ssc_je_photo` and `ssc_cpo_photo` have the same values as the removed SSC CGL/CHSL photo slots. If those exams also capture the photo live, they should go too.
