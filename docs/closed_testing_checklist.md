# SnapSpec 1.0.0 – test checklist before closed testing

Build on your phone: release APK from `main` (c2750a8), Google **test ads**
("Test Ad" label – never tap real ads on your own phone). Tick each box.
Note anything odd with a screenshot and the file you used.

Have ready: 2–3 normal PDFs (one with text you can select), one scanned PDF,
one big PDF (> 10 MB), one password-protected PDF and its password, phone
photos (one portrait selfie, one of a document on a table, one of a product),
a HEIC photo if you can get one, and a signature on white paper.

## 1. First launch and basics
- [ ] App opens to the navy splash, then Home – with Wi-Fi/data **on**.
- [ ] Close the app, turn on **airplane mode**, open again: it still opens (no "connect to the internet" screen).
- [ ] In the EEA/UK only: Google's consent form appears once. (In India it won't.)
- [ ] Bottom tabs work: Home, Tools, Vault, Settings. Back button behaves.
- [ ] Rotate the phone on a few screens – nothing breaks.
- [ ] Settings → Display: Light, Dark, System, and High contrast all look right; restart the app and the choice is kept.
- [ ] Phone font size at the largest setting: text doesn't overlap or get cut off.

## 2. Free uses, ads and Pro (the money part – test carefully)
Start with a fresh install (Settings → Apps → SnapSpec → Clear data, or reinstall).
- [ ] Tools screen shows "3 of 3 free uses left this month".
- [ ] Use a free tool on 3 **different** files: the counter goes 3 → 2 → 1 → used up. Running the **same** file again doesn't use another.
- [ ] 4th new file: the "Free uses used for this month" note appears **once**.
- [ ] After "Continue": the processing screen shows your file and the step; a full-screen test ad plays; after closing it the result appears (not before about 5 s).
- [ ] Another new file within 90 s: no second full-screen ad; a banner shows at the bottom of the processing screen; the result follows within ~5 s.
- [ ] "Cancel" on the processing screen: no result, back on the tool screen.
- [ ] Used up + **airplane mode**: "You are offline" sheet; nothing runs.
- [ ] Free uses left + airplane mode: the tool works without ads.
- [ ] Premium tool (e.g. Remove background): "Watch a short ad…" sheet → Watch ad → rewarded test ad → result. "Not now" does nothing. Closing the ad early shows "Watch the ad to the end…".
- [ ] Same file again in a premium tool: no second ad.
- [ ] Premium tool + airplane mode: offline sheet.
- [ ] Save and Share on every result screen never ask for an ad.
- [ ] Banners appear on Home/Tools/results but **never** inside an editor (Studio, tool screens) or next to Save/Share.
- [ ] Settings → SnapSpec Pro card: opens the Pro screen. On a sideloaded build it says Pro "can't be bought right now" – expected (the demo build shows sample ₹ prices instead and can't buy). "Restore purchases" shows a message, no crash.
- [ ] Pro screen: Yearly is pre-selected with "Best value — save 41%", "only ₹58/month" and the 7-day trial; the button says "Start 7-day free trial" and the text under it gives the price, renewal, the trial end date and "Cancel anytime in Google Play". Tapping Monthly changes the button to "Get Monthly for ₹99".
- [ ] When the 3 free uses run out, the 4th new file opens the Pro screen with "You've used your 3 free uses…" and "Continue with a short ad" (once a month). Back runs nothing.
- [ ] Premium tool → "Get SnapSpec Pro" opens the Pro screen with "This is a premium tool" and "Watch a short ad instead".
- [ ] The Pro screen never appears by itself at launch.
- [ ] Pro screen links: Terms and Privacy policy open in the browser.
- **Only in closed testing (installed from Play, licence-tester account):** start the yearly free trial and buy monthly, check ads disappear at once, a file waiting behind the Pro screen is made without an ad, premium tools need no ad, the app works offline, "Restore purchases" after reinstall, and cancelling in Play ends Pro when the period ends.

## 3. Exam/portal forms (Home and Search)
- [ ] Home → popular portals: SSC CGL, UPSC CSE, IBPS PO, NEET UG, PAN Card, JEE Main open their checklist.
- [ ] Search finds portals and slots (try "IBPS", "signature", "NEET").
- [ ] Open a **photo** slot (e.g. IBPS PO photo): add a photo from Camera, Gallery and Files; "Fit to portal spec" → Result shows pixel size, KB and DPI all passing.
- [ ] A slot with the name & date strip (e.g. SSC MTS photo): type a name and date; the strip appears on the photo.
- [ ] A **signature** slot with "Clean white paper": shadows removed, ink crisp.
- [ ] A **PDF** slot (e.g. NEET ID PDF): one PDF that's too big → it shrinks under the limit and its text is still selectable (open it in another PDF app). A PDF already under the limit is kept as is.
- [ ] A PDF slot with photos of 3 pages → one PDF under the limit.
- [ ] Result screen: "Save to Gallery"/"Save" works, "Share" opens the share sheet, "Keep in Vault only" works.
- [ ] The portal checklist marks the slot done afterwards; "Continue where you left off" appears on Home.
- [ ] Non-affiliation disclaimer is visible (portal screen / Settings → About).

## 4. Tools tab – every tool
For each: a normal case, check the output in another app, and one bad input
(wrong file type, damaged file) gives a clear message.

**PDF**
- [ ] **Scan document** – Google's scanner opens (needs up-to-date Play services); edges detected; result PDF looks clean. *(Never tested on a real phone before – important.)*
- [ ] **Images to PDF** – several photos, A4 and US Letter and "Same as image"; reorder; a size limit (e.g. 1 MB) is met; a transparent PNG gets a white background.
- [ ] **Merge PDFs** – 2–3 PDFs; order kept; text still selectable; a PDF with form fields keeps them (fill them in another app); bookmarks from every file are there.
- [ ] **Split & extract pages** – extract "2-3"; split into parts; bad ranges ("9" on a 5-page PDF) show an error.
- [ ] **Organise pages** (premium) – reorder by dragging, rotate, remove; Save stays off until you change something; bookmarks of removed pages are gone.
- [ ] **PDF to images** – pick pages and DPI; JPGs look sharp.
- [ ] **Fill & sign** (premium) – draw a signature, type text, add date and a tick; place and resize them; output keeps the page text selectable and the stamps where you put them. *(Hand-drawn signature never tested on a real phone.)*
- [ ] **Extract text (OCR)** (premium) – from a scan, a photo and a PDF; text is correct; "Copy text" works; searchable PDF + .txt are made.
- [ ] **Redact PDF** (premium) – draw boxes over text; in the output the text under the box is gone (try selecting/searching it); other pages unchanged.
- [ ] **Watermark & page numbers** (premium) – English watermark (text stays selectable), Hindi/Bengali watermark (shows correctly, page text still selectable), page numbers "3" and "Page 3 of 10", opacity slider.
- [ ] **Unlock PDF** (premium) – wrong password shows an error; right one unlocks.
- [ ] **Compress PDF** – a text PDF, a scanned PDF and a big PDF with photos to e.g. 50–300 KB and 1 MB; text stays selectable when possible; a very tight limit shows a warning or rebuilds pages.

**Photos**
- [ ] **Passport & visa photo** (premium) – US, UK, Canada, Australia, India e-Visa; face guides land on the face and head *(face detection never tested on a real phone)*; print sheet 6×4 in.
- [ ] **Convert & resize images** – HEIC → JPG, PNG → JPG, size presets (100 KB, 1 MB, 2 MB); output has **no location data** (check photo details in Gallery).
- [ ] **Remove background** (premium) – person and product; transparent PNG and white background. *(Needs Play services' segmentation module – first run may download it; never tested on a real phone.)*
- [ ] **Straighten a photo** – drag corners; result is flat and readable; "clean paper" option.
- [ ] **Resize photo to KB** – keep shape vs exact pixels; hits the KB window.
- [ ] **Signature cleaner** – white paper, crisp ink, cropped.

## 5. Vault, sharing in, saving
- [ ] Vault lists kept files; open, share again (no ad), delete one, delete all.
- [ ] Share a PDF/photo **into** SnapSpec from WhatsApp/Gallery/Files: it opens and asks which document it is.
- [ ] Saved images appear in the Gallery; saved PDFs in the folder you chose.
- [ ] Files with spaces, Hindi characters or very long names save fine.

## 6. Robustness and performance
- [ ] A 20-page PDF and a 15 MB PDF in Merge, Compress and PDF to images: no crash, reasonable time (note how long).
- [ ] Switch to another app mid-job and come back: the job finishes or shows a clear message.
- [ ] Low storage / no permission to Gallery (deny it once): clear message, no crash.
- [ ] Password-protected PDF in Merge/Compress: clear "password-protected" message.
- [ ] A non-PDF renamed to .pdf: clear "not a PDF" message.

## 7. Privacy promises (what the store listing claims)
- [ ] Settings → Privacy promise reads correctly; "Privacy choices" only in EEA/UK.
- [ ] With airplane mode on, every free tool with uses left still works (files really stay on the phone).
- [ ] No permission prompts except Gallery/photos when saving (no camera, location or contacts permission requests from SnapSpec itself).

## 8. Before uploading for closed testing (your Play Console steps)
- [ ] Create the app in Play Console (name "SnapSpec: Photo & PDF Tools", English, App, Free).
- [ ] Release bundle with real AdMob IDs (`scripts\build_release.ps1`) – I still need to fix 5 Windows-only test timeouts so the script finishes.
- [ ] Subscription `snapspec_pro` with base plans `monthly` and `yearly`, a 7-day free-trial offer on `yearly` (see `docs/play_console_answers.md`); set prices; add licence testers.
- [ ] App content forms (answers drafted in `docs/play_console_answers.md`), store listing (`store_assets/play_listing.md`), new screenshots.
- [ ] Closed testing track with at least 12 testers for 14 days (needed for new personal accounts), with a feedback email or link.
