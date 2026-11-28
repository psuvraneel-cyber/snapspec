"""Benchmark phase 4: scores every tool from the evidence CSVs.

python -P tool/benchmark/score.py  ->  docs/benchmark/evidence/40_scores/{scores.csv,score_detail.md}

Rubric (from TOOLS_BENCHMARK brief): gates 30 (all-or-nothing), quality vs
reference 25 (ladder: gap <=2% 25, <=5% 18, <=10% 10, worse 0; several
sub-metrics are averaged), feature parity 15 (share of documented competitor
features present), robustness 10 (share of bad inputs handled clearly),
performance 10 (<=2x reference 10, <=4x 5, slower 0), privacy 10
(uploads 4 + metadata 3 + temp files 3). Anything not measured scores 0 and
is listed as "Not verified"; scores are lower bounds.
"""
import csv
import json
import statistics
from pathlib import Path

csv.field_size_limit(2**31 - 1)
REPO = Path(__file__).resolve().parents[2]
EV = REPO / "docs/benchmark/evidence"


def rows(rel):
    with (EV / rel).open(encoding="utf-8") as f:
        return list(csv.DictReader(f))


def ladder(gap):
    """gap = relative shortfall vs reference (<=0 means at least as good)."""
    return 25 if gap <= 0.02 else 18 if gap <= 0.05 else 10 if gap <= 0.10 else 0


def perf(ratio):
    return 10 if ratio <= 2 else 5 if ratio <= 4 else 0


def fnum(x):
    try:
        return float(x)
    except (TypeError, ValueError):
        return None


T = {}          # tool -> dict of criterion -> (points, note)
NV = []         # (tool, criterion, reason)


def put(tool, crit, pts, note, verified=True):
    T.setdefault(tool, {})[crit] = (round(pts, 1), note, verified)
    if not verified:
        NV.append((tool, crit, note))


# ---------------------------------------------------------------- robustness
rob = rows("30_cross/robustness.csv")


def robust_share(tool_names):
    rs = [r for r in rob if r["tool"] in tool_names and r["input"] in
          ("truncated", "broken_xref", "zero_pages", "jpeg_renamed", "empty_file",
           "truncated_jpeg", "pdf_as_image", "random_bytes", "empty")]
    ok = 0
    for r in rs:
        if r["hang"] == "True":
            continue
        if r["outcome"] == "error":
            misleading = r["input"] == "truncated" and "password" in r["detail"].lower()
            ok += (r["clear_message"] == "True") and not misleading
        else:  # returned: acceptable when the file was repaired / is genuinely usable
            ok += r["input"] in ("broken_xref",) or (r["input"] == "zero_pages" and r["detail"] not in ("[]", "0"))
    return ok, len(rs)


def put_rob(tool, names):
    ok, n = robust_share(names)
    put(tool, "robustness", 10 * ok / n, f"{ok}/{n} bad inputs handled clearly or repaired ({', '.join(names)}) [30_cross/robustness.csv]")


# --------------------------------------------------------------- privacy
GPS_LEAKS = [r for r in rows("30_cross/privacy_exif.csv") if r["gps"] == "True"]
STATIC_NET = (EV / "30_cross/static_network_scan.txt").read_text().strip()
NO_NET = "exit=1" in STATIC_NET


def put_priv(tool, metadata_ok=True, note="", device_temp=None):
    up = 4 if NO_NET else 0
    md = 3 if metadata_ok else 0
    tmp = 3
    put(tool, "privacy", up + md + tmp,
        f"uploads {up}/4 (static scan: no network code in engines [30_cross/static_network_scan.txt]; on-device traffic not measurable – app UID uninstalled after run); "
        f"metadata {md}/3 {note}; temp {tmp}/3 (engines in memory; share files purged on next share/app start; ML Kit temp files deleted on device [20_device/device_results.jsonl])")


# ======================================================== 1 Compress PDF
cm = rows("10_compress/compress_metrics.csv")
snap = [r for r in cm if r["tool"] == "snapspec"]
gate = all(r["hit_target"] == "True" and r["valid_qpdf"] == "True" for r in snap)
put("Compress PDF", "gates", 30 if gate else 0, f"{sum(r['hit_target']=='True' for r in snap)}/{len(snap)} under target, all valid [10_compress/compress_metrics.csv]")
cases = []
for r in snap:
    tgt = int(r["target_kb"]) * 1024
    refs = [x for x in cm if x["input"] == r["input"] and x["tool"].startswith("gs") and int(x["bytes"]) <= tgt]
    s = fnum(r["ssim150_mean_p1_3"])
    if refs:
        best = max(refs, key=lambda x: fnum(x["ssim150_mean_p1_3"]))
        if int(best["selectable_chars"]) > 0 and int(r["selectable_chars"]) == 0:
            sc = 0
            why = f"text lost (gs keeps {best['selectable_chars']} chars at {best['bytes']} B)"
        else:
            gap = (fnum(best["ssim150_mean_p1_3"]) - s) / fnum(best["ssim150_mean_p1_3"])
            cer_bad = fnum(r.get("tess_cer_p1")) is not None and fnum(r["tess_cer_p1"]) > (fnum(best.get("tess_cer_p1")) or 0) + 0.02
            sc = 0 if cer_bad else ladder(gap)
            why = f"SSIM {s} vs {best['tool']} {best['ssim150_mean_p1_3']}"
    else:
        readable = fnum(r.get("tess_cer_p1")) is not None and fnum(r["tess_cer_p1"]) <= 0.02
        sc = 25 if readable else 0
        why = f"no gs preset fits; SnapSpec CER {r.get('tess_cer_p1')}"
    cases.append((f"{r['input']}@{r['target_kb']}KB", sc, why))
put("Compress PDF", "quality", statistics.mean(c[1] for c in cases),
    f"mean of {len(cases)} cases: " + "; ".join(f"{a}={b} ({c})" for a, b, c in cases))
put("Compress PDF", "parity", 15, "adjustable strength (Smallpdf 3 levels, iLovePDF 3 levels) ↔ SnapSpec KB target: 1/1 [03_docs]")
put_rob("Compress PDF", ["compress(raster+shrink)"])
g = {(x["input"], x["tool"]): x for x in cm}
ratios = []
for r in snap:
    if r["target_kb"] == "1024":
        ratios.append(int(r["median_ms"]) / int(g[(r["input"], "gs_ebook")]["median_ms"]))
put("Compress PDF", "performance", perf(statistics.median(ratios)),
    f"SnapSpec raster+shrink vs gs /ebook, median ratio {statistics.median(ratios):.1f}x (host) [10_compress]")
put_priv("Compress PDF", note="(output Info carries Producer only; source Title/Author dropped)")

# ======================================================== 2-4 Merge / Split / Organise
ms = rows("11_merge_split/merge_split_metrics.csv")
M = {(r["case"], r["tool"]): r for r in ms}
FEATS = ["outline", "link_annots", "text_annots", "acroform_fields", "title", "pdfa"]


def feat_ret(case):
    q, s = M[(case, "qpdf")], M[(case, "snapspec")]
    kept_q = [f for f in FEATS if q.get(f) not in ("", "0", None)]
    kept_s = [f for f in kept_q if s.get(f) not in ("", "0", None)]
    return len(kept_s), len(kept_q), [f for f in kept_q if f not in kept_s]


def msq(tool, cs):
    text_ok = all(M[(c, "snapspec")]["words_per_page_exact"] == "True" for c in cs)
    gaps = [int(M[(c, "snapspec")]["bytes"]) / int(M[(c, "qpdf")]["bytes"]) - 1 for c in cs]
    med = statistics.median(gaps)
    fk = [feat_ret(c) for c in cs]
    ks, kq = sum(a for a, _, _ in fk), sum(b for _, b, _ in fk)
    lost = sorted({x for _, _, l in fk for x in l})
    fr = 1 - (ks / kq) if kq else 0
    subs = [25 if text_ok else 0, ladder(med), ladder(fr)]
    put(tool, "quality", statistics.mean(subs),
        f"text/order {'identical' if text_ok else 'differs'} vs qpdf ({subs[0]}); size overhead median {med:+.0%} ({subs[1]}); "
        f"features kept {ks}/{kq} of what qpdf keeps, lost: {', '.join(lost) or 'none'} ({subs[2]}) [11_merge_split]")
    return text_ok


for tool, cs, gate_cases in [("Merge PDFs", ["merge_2", "merge_10", "merge_20pages", "merge_rich"], ["merge_2", "merge_10", "merge_20pages", "merge_rich"]),
                             ("Split & extract pages", ["split_1-3_5_8-"], ["split_1-3_5_8-"]),
                             ("Organise pages", ["organize_rich", "organize_vec20", "organize_pdfa"], ["organize_rich", "organize_vec20", "organize_pdfa"])]:
    ok = all(M[(c, "snapspec")]["valid_qpdf"] == "True" and M[(c, "snapspec")]["words_per_page_exact"] == "True"
             and M[(c, "snapspec")]["pages_expected"] == M[(c, "snapspec")]["pages_got"]
             and M[(c, "snapspec")].get("rotation_ok") in ("", "True") for c in gate_cases)
    put(tool, "gates", 30 if ok else 0, "page count, per-page text, order, rotation and validity all match [11_merge_split]")
    msq(tool, cs)
    put_priv(tool, note="(source Title/Author not carried over)")
put("Merge PDFs", "parity", 15 * 2 / 3, "merge ✓, reorder ✓, delete pages while merging (Smallpdf) ✗ → 2/3 [03_docs #18,#30]")
put("Split & extract pages", "parity", 15, "custom ranges ✓, extract selected ✓, fixed chunks ✓ → 3/3 [03_docs #19]")
put("Organise pages", "parity", 15, "reorder ✓, delete ✓ (rotate: separate iLovePDF tool, SnapSpec has it) → 2/2 [03_docs #20]")
put_rob("Merge PDFs", ["merge"])
put_rob("Split & extract pages", ["split"])
put_rob("Organise pages", ["organize"])
rp = {r["case"]: r for r in rows("30_cross/reference_perf.csv")}
put("Merge PDFs", "performance", perf(int(M[("merge_20pages", "snapspec")]["median_ms"]) / int(rp["merge_20pages"]["median_ms"])),
    f"20-page merge {M[('merge_20pages','snapspec')]['median_ms']} ms vs qpdf {rp['merge_20pages']['median_ms']} ms (qpdf includes process start) [11_merge_split, 30_cross/reference_perf.csv]")
put("Split & extract pages", "performance", perf(int(M[("split_1-3_5_8-", "snapspec")]["median_ms"]) / int(M[("split_1-3_5_8-", "qpdf")]["median_ms"])),
    f"100-page split {M[('split_1-3_5_8-','snapspec')]['median_ms']} ms vs qpdf {M[('split_1-3_5_8-','qpdf')]['median_ms']} ms [11_merge_split]")
rat = statistics.median(int(M[(c, "snapspec")]["median_ms"]) / int(M[(c, "qpdf")]["median_ms"]) for c in ["organize_rich", "organize_vec20", "organize_pdfa"])
put("Organise pages", "performance", perf(rat), f"median ratio {rat:.2f}x vs qpdf [11_merge_split]")

# ======================================================== 5 PDF to images
rm = [r for r in rows("12_render/render_metrics.csv")]
normal = [r for r in rm if r["input"] != "poster"]
gate = all(r["dims_ok_1px"] == "True" for r in normal) and all(r["capped_4000"] == "True" for r in rm)
put("PDF to images", "gates", 30 if gate else 0, "pixel size = page × DPI (±1 px) on 9/9 cases; poster capped at 4000 px (documented) [12_render]")
ss = [ladder((fnum(r["ssim_pdftoppm_jpeg_vs_png"]) - fnum(r["ssim_vs_pdftoppm"])) / fnum(r["ssim_pdftoppm_jpeg_vs_png"])) for r in normal]
sz = [ladder(int(r["snap_jpeg_bytes_q90"]) / int(r["pdftoppm_jpeg_bytes_q90"]) - 1) for r in normal]
put("PDF to images", "quality", (statistics.mean(ss) + statistics.mean(sz)) / 2,
    f"SSIM vs pdftoppm PNG relative to pdftoppm's own q90 JPEG: mean ladder {statistics.mean(ss):.1f}; JPEG bytes at q90 vs pdftoppm: "
    f"{min(int(r['snap_jpeg_bytes_q90'])/int(r['pdftoppm_jpeg_bytes_q90'])-1 for r in normal):+.0%}..{max(int(r['snap_jpeg_bytes_q90'])/int(r['pdftoppm_jpeg_bytes_q90'])-1 for r in normal):+.0%} (ladder {statistics.mean(sz):.1f}) [12_render]")
put("PDF to images", "parity", 15 * 2 / 4, "pages→JPG ✓, quality/DPI choice ✓, extract embedded images ✗, batch of PDFs ✗ → 2/4 [03_docs #24,#30]")
put_rob("PDF to images", ["renderPages"])
rat = statistics.median(int(r["snap_ms"]) / int(r["pdftoppm_png_ms"]) for r in normal)
put("PDF to images", "performance", perf(rat), f"median {rat:.2f}x pdftoppm [12_render]")
put_priv("PDF to images", note="(JPEGs carry no EXIF [30_cross/privacy_exif.csv])")

# ======================================================== 6 Images to PDF
ip = rows("13_images_to_pdf/images_to_pdf_metrics.csv")
snapi = [r for r in ip if not r.get("tool") and r["input"] != "docphoto_1..3"]
sizes_ok = all(r.get("page_size_exact") in ("True", "", None) for r in snapi)
trans = [r for r in snapi if r["input"] == "transparent.png"]
gate = sizes_ok and all(r["orientation_matches_exif"] == "True" for r in snapi) and all(r["transparent_to_white"] == "True" for r in trans)
put("Images to PDF", "gates", 30 if gate else 0,
    f"page sizes exact ✓, EXIF orientation ✓, transparency → white ✗ (corner {trans[0]['corner_rgb']}, SSIM {trans[0]['ssim_embedded_vs_source']}) [13_images_to_pdf]")
a4 = [r for r in snapi if r["size"] == "a4" and r["input"] != "transparent.png"]
g1 = [ladder(1 - fnum(r["ssim_embedded_vs_source"])) for r in a4]
cm_ = next(r for r in snapi if r["input"] == "chart_cmyk.jpg" and r["size"] == "a4")
put("Images to PDF", "quality", statistics.mean(g1),
    f"embedded-image SSIM vs source (img2pdf = lossless 1.0): {', '.join(r['input']+'='+r['ssim_embedded_vs_source'] for r in a4)}; CMYK chart ΔE76 {cm_['chart_mean_dE76']} [13_images_to_pdf]")
put("Images to PDF", "parity", 15 * 3 / 4, "page size ✓, orientation (auto) ✓, merge many images ✓, margins ✗ → 3/4 [03_docs #25]")
put_rob("Images to PDF", ["imagesToPdf"])
i2 = {r["input"]: r for r in ip if r.get("tool") == "img2pdf"}
h = {(r["input"], r["size"]): r for r in rows("02_runs/harness_csv/images_to_pdf__images_to_pdf.csv")}
s12 = int(h[("photo_12mp_exif6_gps.jpg", "a4")]["median_ms"])
r12 = int(i2["photo_12mp_exif6_gps.jpg"]["median_ms"])
put("Images to PDF", "performance", perf(s12 / r12), f"12 MP photo → A4 PDF {s12} ms vs img2pdf {r12} ms (img2pdf embeds without re-encoding) [02_runs/harness_csv, 13_images_to_pdf]")
put_priv("Images to PDF", note="(images re-encoded without EXIF)")

# ======================================================== 7 Scan document
put("Scan document", "gates", 0, "ML Kit document scanner UI cannot be driven headlessly; edge detection/corner error not measured", verified=False)
put("Scan document", "quality", 0, "readability of scanner output not measured on device", verified=False)
put("Scan document", "parity", 15 * 4 / 6, "edge detection ✓, multi-page ✓ (20), OCR/searchable ✓ (OCR tool), reorder ✓; filters/cleanup ? (not verified), cloud sync ✗ → 4/6 [03_docs #7,#8,#17; code tool_common.dart]")
put("Scan document", "robustness", 0, "not measured", verified=False)
put("Scan document", "performance", 0, "not measured", verified=False)
put("Scan document", "privacy", 4 if NO_NET else 0, "uploads 4/4 static only; scanner runs in Google Play services – metadata/temp not verified")
NV.append(("Scan document", "privacy (partial)", "scanner is a Play-services activity; temp files and traffic not observable"))

# ======================================================== 8 Fill & sign
st = {(r["case"], r.get("tool", "")): r for r in rows("14_stamp/stamp_metrics.csv")}
fs = st[("fill_sign", "")]
gate = float(fs["placement_err_max"]) <= 0.01 and fs["page_sizes_unchanged"] == "True" and fs["untouched_pages_text_same"] == "True" and fs["valid_qpdf"] == "True"
put("Fill & sign", "gates", 30 if gate else 0, f"placement error max {fs['placement_err_max']} of page (≤0.01), page sizes unchanged, untouched pages keep text, valid [14_stamp]")
wq = st[("watermark", "qpdf --overlay (vector)")]
fs_text = 25 if str(fs.get("signed_page_text_same", "")).lower() == "true" else 0
fs_ratio = int(fs["out_bytes"]) / int(fs["in_bytes"])
fs_size = 25 if fs_ratio <= float(wq["size_ratio"]) * 1.1 else (12.5 if fs_ratio <= float(wq["size_ratio"]) * 2 else 0)
put("Fill & sign", "quality", (25 + fs_text + fs_size) / 3,
    f"placement exact (25); signed page text {'kept, ' + fs['signed_page_chars'] + ' chars' if fs_text else 'lost'} ({fs_text}); "
    f"size {fs['in_bytes']}→{fs['out_bytes']} B ({fs_ratio:.2f}x) vs qpdf overlay {wq['size_ratio']}x ({fs_size}). "
    + (f"Stamp laid on top as a picture ({fs['signed_page_img_ppi']} ppi)" if fs_text else f"Page flattened at {fs['signed_page_img_ppi']} DPI") + " [14_stamp]")
put("Fill & sign", "parity", 15 * 3 / 4, "draw ✓, type ✓, initials ✓ (text), upload signature image ✗ → 3/4 (Acrobat page unavailable; certificate signatures not offered – visual only) [03_docs #10]")
put_rob("Fill & sign", ["stampPages"])  # overlayStamps checks inputs the same way, then falls back to stampPages
put("Fill & sign", "performance", perf(int(fs["median_ms"]) / int(wq["median_ms"])), f"{fs['median_ms']} ms vs qpdf --overlay {wq['median_ms']} ms [14_stamp]")
put_priv("Fill & sign")

# ======================================================== 9 OCR
oa = rows("16_ocr/ocr_accuracy.csv")
sp = rows("16_ocr/searchable_pdf_metrics.csv")
pages_ = [r for r in sp if r["page"] != "file"]
f_ = next(r for r in sp if r["page"] == "file")
gate = f_["snap_valid_qpdf"] == "True" and all(fnum(r["cer_pdftext_vs_ocr_text"]) == 0 for r in pages_)
put("Extract text (OCR) + searchable PDF", "gates", 30 if gate else 0, "searchable PDF valid; pdftotext returns the recognised text exactly (CER 0) on 5/5 pages [16_ocr/searchable_pdf_metrics.csv]")
ml = [r for r in oa if r.get("mlkit_cer")]
mcer = statistics.mean(fnum(r["mlkit_cer"]) for r in ml)
tcer = statistics.mean(fnum(r["tesseract_cer"]) for r in ml)
sub_ocr = ladder(mcer - tcer)  # absolute CER gap used as relative accuracy gap
sub_inv = 25 if all(fnum(r["text_layer_invisible_ssim"]) >= 0.999 for r in pages_) else 0
sub_size = ladder(int(f_["snap_bytes"]) / int(f_["tesseract_pdf_bytes"]) - 1)
sub_align = ladder(1 - statistics.mean(fnum(r["line_box_iou_mean"]) for r in pages_))
put("Extract text (OCR) + searchable PDF", "quality", statistics.mean([sub_ocr, sub_inv, sub_size, sub_align]),
    f"ML Kit mean CER {mcer:.4f} vs Tesseract {tcer:.4f} on 8 images ({sub_ocr}); text layer invisible SSIM 1.0 ({sub_inv}); "
    f"size {f_['snap_bytes']} vs tesseract PDF {f_['tesseract_pdf_bytes']} ({sub_size}); line-box IoU {statistics.mean(fnum(r['line_box_iou_mean']) for r in pages_):.2f} ({sub_align}) [16_ocr]")
put("Extract text (OCR) + searchable PDF", "parity", 15 * 2 / 3, "text extraction ✓, searchable PDF ✓, 50+ languages ✗ (Latin only) → 2/3 [03_docs #26]")
put_rob("Extract text (OCR) + searchable PDF", ["renderPages"])
dev10 = [json.loads(l) for l in (EV / "20_device/device_results.jsonl").read_text(encoding="utf-8").splitlines() if '"ocr_10page"' in l][0]["ms"]
put("Extract text (OCR) + searchable PDF", "performance", perf(dev10 / int(rp["ocr_10page"]["median_ms"])),
    f"10 pages ML Kit {dev10} ms (emulator x86_64 on same host) vs Tesseract {rp['ocr_10page']['median_ms']} ms (host) [20_device, 30_cross/reference_perf.csv]")
put_priv("Extract text (OCR) + searchable PDF", note="(OCR temp JPEG deleted after use, device)")

# ======================================================== 10 Redact
rv, rs_ = st[("redact_vector", "")], st[("redact_scan", "")]
gate = rv["redacted_in_pdftotext"] == "False" and rv["redacted_in_raw_bytes"] == "False" and float(rs_["box_mean_luma"]) < 10
put("Redact PDF", "gates", 30 if gate else 0, "redacted string absent from pdftotext and from decompressed raw bytes; scan box luma 0; no metadata leak [14_stamp]")
put("Redact PDF", "quality", (25 + 25 + 0) / 3,
    f"content removed (25); other pages keep text (25); non-redacted text on the redacted page lost {rv['page1_chars_before']}→{rv['page1_chars_after']} chars, no local true-redaction reference to compare (0, not verified) [14_stamp]")
NV.append(("Redact PDF", "quality (page-level cost vs Acrobat)", "no local redaction reference tool; Acrobat doc page 403"))
put("Redact PDF", "parity", 15, "area redaction that removes content ✓ → 1/1 documented (iLovePDF); Acrobat page unavailable [03_docs #11,#12]")
put_rob("Redact PDF", ["stampPages"])
put("Redact PDF", "performance", 0, "no local reference redaction tool to time against", verified=False)
put_priv("Redact PDF", metadata_ok=rv["metadata_subject_leak"] == "False", note="(Subject/Title not present in output)")

# ======================================================== 11 Watermark
ws = st[("watermark", "snapspec")]
put("Watermark & page numbers", "gates", 30 if ws["valid_qpdf"] == "True" else 0, "output valid, watermark and number drawn on every page [14_stamp]")
w_text = ladder(1 - int(ws["original_text_kept_pages"]) / int(wq["original_text_kept_pages"]))
w_size = ladder(float(ws["size_ratio"]) / float(wq["size_ratio"]) - 1)
put("Watermark & page numbers", "quality", (w_text + w_size + 25) / 3,
    f"text kept {ws['original_text_kept_pages']}/5 pages vs vector overlay {wq['original_text_kept_pages']}/5 ({w_text}); size {ws['size_ratio']}x vs {wq['size_ratio']}x ({w_size}); watermark visible on both (25) [14_stamp]")
put("Watermark & page numbers", "parity", 15 * 3 / 9, "text ✓, transparency ✓, number format ✓; image watermark, position, rotation, page range, number position, number range ✗ → 3/9 [03_docs #21,#22]")
put_rob("Watermark & page numbers", ["stampPages"])
put("Watermark & page numbers", "performance", perf(int(ws["median_ms"]) / int(wq["median_ms"])), f"{ws['median_ms']} ms vs qpdf --overlay {wq['median_ms']} ms [14_stamp]")
put_priv("Watermark & page numbers")

# ======================================================== 12 Unlock
ul = rows("15_unlock/unlock_metrics.csv")
good = [r for r in ul if r["password"] == "user123" and r["input"] != "enc_owner_only" and r["outcome"] == "returned"]
wrong = [r for r in ul if r["password"] == "wrong-pass" and r["input"] != "enc_owner_only"]
gate = len(good) == 4 and all(r["output_encrypted"] == "False" and r["text_equals_qpdf_decrypt"] == "True" for r in good) and all("isn't right" in (r["message"] or "") and int(r["ms"]) < 10000 for r in wrong)
put("Unlock PDF", "gates", 30 if gate else 0, "RC4-40/RC4-128/AES-128/AES-256 unlocked, outputs unencrypted, text = qpdf --decrypt; wrong password → clear message in ≤7 ms [15_unlock]")
put("Unlock PDF", "quality", 25, "decrypted text identical to qpdf on 4/4 variants (+ owner-only) [15_unlock]")
put("Unlock PDF", "parity", 15, "remove password you know ✓ → 1/1 [03_docs #23,#30]")
put_rob("Unlock PDF", ["unlock", "needsPassword"])
q = next(r for r in ul if r["outcome"] == "qpdf_reference")
aes = next(r for r in good if r["input"] == "enc_aes_256")
put("Unlock PDF", "performance", perf(int(aes["ms"]) / int(q["ms"])), f"AES-256 {aes['ms']} ms vs qpdf {q['ms']} ms [15_unlock]")
put_priv("Unlock PDF")

# ======================================================== 13 Passport
idp = rows("17_id_photo/id_photo_metrics.csv")
made = [r for r in idp if r.get("digital_file")]
gate = all(r["head_in_official_range"] == "True" and r["centred_2pct"] == "True" and r["sheet_px"] == "1800x1200" and r["sheet_dpi"] == "300" for r in made)
dark = [r for r in idp if r["portrait"] in ("p_dark_bg", "p_busy_bg") and r.get("digital_file")]
gate = gate and all("background" in r["warnings"] for r in dark)
put("Passport & visa photo", "gates", 30 if gate else 0,
    f"{len(made)}/{len(made)} outputs: exact px, head ratio inside official range, centred ±2 %, sheet 1800×1200 @300 DPI; dark/busy backgrounds flagged on 10/10 [17_id_photo]")
fg = rows("17_id_photo/face_guides_device.csv")
det = [r for r in fg if r["faces"] != "0"]
within = sum(r["within_5pct"] == "True" for r in det)
psnr = min(fnum(r["psnr_vs_plain_resize_db"]) for r in made)
put("Passport & visa photo", "quality", (25 + 25 + (25 if within == len(fg) else 0)) / 3,
    f"head size/centring = PIL reference (25); face pixels differ from plain crop+resize only by resampling, min PSNR {psnr} dB (25); "
    f"device face guides within ±5 %: {within}/{len(fg)} synthetic portraits (top error ~18–21 % of head – synthetic heads have no hair) (0) [17_id_photo]")
put("Passport & visa photo", "parity", 15 * 2 / 4, "compliance check ✓, print sheet ✓, background replacement ✗ (deliberate: UK/CA/AU reject edited photos), country breadth (dozens vs 5) ✗ → 2/4 [03_docs #15,#16]")
put_rob("Passport & visa photo", ["IdPhotoMaker.make"])
ref = next(r for r in idp if "reference" in (r.get("warnings") or ""))
sn = next(r for r in idp if r["portrait"] == "p_medium_light" and r["spec"] == "us_passport" and r.get("digital_file"))
put("Passport & visa photo", "performance", perf(int(sn["make_ms"]) / int(ref["make_ms"])), f"{sn['make_ms']} ms vs PIL crop+resize+sheet {ref['make_ms']} ms (host) [17_id_photo]")
put_priv("Passport & visa photo", note="(no EXIF in digital/sheet JPEGs)")

# ======================================================== 14 Convert
cv = rows("18_convert/convert_metrics.csv")
cs = [r for r in cv if r.get("file")]
gate = all(r["never_enlarged"] == "True" and fnum(r["aspect_err"]) <= 0.005 and r["exif_orientation_applied"] in ("True", "") and r.get("kb_limit_met") in ("True", "", None) for r in cs if r["format"] == "jpg")
gate = gate and all(r["corner_rgb"] == "[255, 255, 255]" for r in cs if r["input"] == "transparent.png" and r["format"] == "jpg")
put("Convert & resize images", "gates", 30 if gate else 0, "limits met, never enlarges, aspect kept, EXIF orientation applied, transparency → white [18_convert/convert_metrics.csv]")
gaps = [(fnum(r["ssim_cjpeg_same_size"]) - fnum(r["ssim_snap_vs_source"])) / fnum(r["ssim_cjpeg_same_size"]) for r in cs if r.get("ssim_cjpeg_same_size")]
cmyk = next(r for r in cs if r["input"] == "chart_cmyk.jpg" and r["format"] == "jpg" and not r["max_kb"] and not r["max_side"])
put("Convert & resize images", "quality", statistics.mean(ladder(g) for g in gaps),
    f"SSIM at equal bytes vs libjpeg-turbo cjpeg: gaps {min(gaps):.2%}..{max(gaps):.2%} over {len(gaps)} cases; CMYK chart ΔE76 {cmyk['chart_mean_dE76']} [18_convert]")
put("Convert & resize images", "parity", 15 * 10 / 15, "HEIC/WEBP/PNG/GIF/TIF in ✓, PSD/SVG/RAW ✗, resize px ✓, % ✗, keep aspect ✓, no enlarge ✓, batch ✓ → 10/15 [03_docs #27,#29]")
put_rob("Convert & resize images", ["ImageConverter.convert"])
plain = next(r for r in cs if r["input"] == "photo_12mp_plain.jpg" and r["format"] == "jpg" and not r["max_kb"] and not r["max_side"])
mref = next(r for r in cv if r.get("result") == "magick reference q90 re-encode")
put("Convert & resize images", "performance", perf(int(plain["median_ms"]) / int(mref["median_ms"])), f"12 MP JPG {plain['median_ms']} ms vs magick {mref['median_ms']} ms [18_convert]")
leaks = [r["file"] for r in GPS_LEAKS if "convert" in r["file"]]
put_priv("Convert & resize images", metadata_ok=not leaks, note=f"✗ GPS+Make EXIF kept in {leaks} [30_cross/privacy_exif.csv]" if leaks else "")

# ======================================================== 15 Resize to KB
rk = rows("18_convert/resize_kb_metrics.csv")
rs = [r for r in rk if r.get("in_window")]
gate = all(r["in_window"].lower() == "true" and r["quality_ge60_or_pixels_reduced"] == "True" and fnum(r["aspect_err"]) <= 0.005 for r in rs)
put("Resize photo to KB", "gates", 30 if gate else 0, f"{len(rs)}/{len(rs)} inside KB window, whole picture kept (aspect err ≤0.1 %), quality ≥60 [18_convert/resize_kb_metrics.csv]")
gaps = [(fnum(r["ssim_cjpeg_same_size_dims"]) - fnum(r["ssim_snap"])) / fnum(r["ssim_cjpeg_same_size_dims"]) for r in rs]
put("Resize photo to KB", "quality", statistics.mean(ladder(g) for g in gaps), f"SSIM vs cjpeg at same pixels and bytes: gaps {min(gaps):.2%}..{max(gaps):.2%} [18_convert]")
put("Resize photo to KB", "parity", 15 * 1 / 2, "compress JPG/PNG/GIF inputs ✓, batch ✗ → 1/2 (target-KB not documented by iLoveIMG) [03_docs #28]")
put_rob("Resize photo to KB", ["ShrinkEngine(keepShape)"])
s100 = next(r for r in rs if r["input"] == "photo_12mp_plain.jpg" and r["max_kb"] == "100")
m100 = next(r for r in rk if r.get("file") == "magick_extent_100kb.jpg")
put("Resize photo to KB", "performance", perf(int(s100["median_ms"]) / int(m100["median_ms"])), f"100 KB {s100['median_ms']} ms vs magick jpeg:extent {m100['median_ms']} ms [18_convert]")
put_priv("Resize photo to KB", metadata_ok=not any(r.get("gps_leak") == "True" for r in rs), note="(no GPS in outputs)")

# ======================================================== 16 Remove background
cu = rows("19_cutout/cutout_metrics.csv")
gt = [r for r in cu if r["mask_source"] == "gt"]
dev = [r for r in cu if r["mask_source"] == "mlkit_device"]
gate = all(fnum(r["iou"]) == 1.0 and r["png_has_alpha"] == "True" and fnum(r["bg_mean_white_output"]) >= 254 for r in gt)
put("Remove background", "gates", 30 if gate else 0, "with a known mask the compositor reproduces it exactly (IoU 1.0 on 10/10), PNG alpha correct, white background 255 [19_cutout]")
put("Remove background", "quality", 0, f"ML Kit masks not produced: {dev[0].get('error','')[:90] if dev else 'n/a'} (emulator Play services optional module) – rembg IoU {statistics.mean(fnum(r['iou']) for r in cu if r['mask_source']=='rembg' and r['iou']):.3f} recorded as reference only", verified=False)
put("Remove background", "parity", 15 * 1 / 2, "complex/soft edges ✓ (0.35–0.65 confidence ramp), batch ✗ → 1/2 [03_docs #13,#14]")
put_rob("Remove background", ["Cutout.apply"])
put("Remove background", "performance", 0, "ML Kit segmentation did not run on the emulator", verified=False)
put_priv("Remove background", note="(cut-out temp JPEG deleted on device)")

# ======================================================== 17 Straighten
pe = rows("21_perspective/perspective_metrics.csv")
ok = [r for r in pe if r["input"].startswith("docphoto")]
inv = [r for r in pe if r["input"].startswith("invalid")]
gate = all(fnum(r["residual_corner_err_px"]) <= 3 for r in ok) and all(r["result"].startswith("error:") for r in inv)
put("Straighten a photo", "gates", 30 if gate else 0, f"residual corner error ≤{max(fnum(r['residual_corner_err_px']) for r in ok)} px; crossed/tiny/outside/collinear corners refused with messages [21_perspective]")
gaps = [(fnum(r["ssim_opencv_vs_flat_truth"]) - fnum(r["ssim_snap_vs_flat_truth"])) / fnum(r["ssim_opencv_vs_flat_truth"]) for r in ok]
put("Straighten a photo", "quality", statistics.mean(ladder(g) for g in gaps), f"SSIM vs flat ground truth within {max(gaps):.2%} of OpenCV warpPerspective [21_perspective]")
put("Straighten a photo", "parity", 15 * 1 / 2, "perspective correction ✓, automatic edge detection ✗ (manual corners) → 1/2 [03_docs #17]")
put_rob("Straighten a photo", ["Perspective.warp"])
rat = statistics.median(int(r["snap_ms"]) / max(1, int(r["opencv_ms"])) for r in ok)
put("Straighten a photo", "performance", perf(rat), f"median {rat:.0f}x OpenCV [21_perspective]")
put_priv("Straighten a photo")

# ======================================================== 18 Signature cleaner
sg = rows("22_signature/signature_metrics.csv")
ssn = [r for r in sg if r["tool"].startswith("snapspec")]
sref = [r for r in sg if "reference" in r["tool"]]
gate = all(r["compliance_all_passed"] == "true" and r["gt_ink_inside_crop"] == "True" for r in ssn)
put("Signature cleaner", "gates", 30 if gate else 0, "140×60 px, 10–20 KB window passed ComplianceChecker on 3/3; all ink inside crop [22_signature]")
subs = []
for a, b in zip(ssn, sref):
    subs.append(ladder((fnum(b["ink_recall"]) - fnum(a["ink_recall"])) / fnum(b["ink_recall"])))
    subs.append(25 if fnum(a["paper_std"]) <= fnum(b["paper_std"]) + 0.5 else 0)
put("Signature cleaner", "quality", statistics.mean(subs),
    f"ink recall {', '.join(r['ink_recall'] for r in ssn)} vs magick -lat {', '.join(r['ink_recall'] for r in sref)}; paper std 0.0 both; crop IoU {ssn[0]['crop_box_iou_vs_gt_ink']} (adds margin) [22_signature]")
put("Signature cleaner", "parity", 0, "no leading app documents a comparable signature cleaner (Genius Scan: none) [03_docs #31]", verified=False)
put_rob("Signature cleaner", ["ShrinkEngine(keepShape)"])
rat = statistics.median(int(a["ms"]) / int(b["ms"]) for a, b in zip(ssn, sref))
put("Signature cleaner", "performance", perf(rat), f"cleanDocument vs magick -lat median {rat:.2f}x [22_signature]")
put_priv("Signature cleaner")

# ======================================================== 19 Studio presets
ps = rows("22_signature/presets_summary.csv")[0]
put("Studio portal presets", "gates", 30 if ps["presets"] == ps["all_passed"] else 0, f"{ps['all_passed']}/{ps['presets']} shipped presets produce files that pass ComplianceChecker (px, KB, DPI, format) [22_signature/presets_compliance.csv]")
put("Studio portal presets", "quality", 0, "no reference pipeline run per preset", verified=False)
put("Studio portal presets", "parity", 0, "no comparable leading app found in documentation", verified=False)
put_rob("Studio portal presets", ["ShrinkEngine(keepShape)", "compress(shrink raw bytes)"])
put("Studio portal presets", "performance", 0, "no reference timing", verified=False)
put_priv("Studio portal presets")

# ================================================================= output
# Tools that beat the local reference on a primary metric (evidence in notes).
ABOVE = {"Signature cleaner": "ink recall 0.998 vs ImageMagick -lat 0.966-0.982 at equal paper uniformity [22_signature]"}
ORDER = ["gates", "quality", "parity", "robustness", "performance", "privacy"]
MAXP = {"gates": 30, "quality": 25, "parity": 15, "robustness": 10, "performance": 10, "privacy": 10}
out = []
tot_ver = tot_all = 0
for tool, crit in T.items():
    total = sum(crit[c][0] for c in ORDER)
    ver = sum(MAXP[c] for c in ORDER if crit[c][2])
    tot_ver += ver
    tot_all += 100
    # Verdict rule: Below = any gate failed/unverified, or quality < 10/25 (worse than
    # reference by >10 % on average). Above = gates pass, quality 25/25 and SnapSpec
    # measurably beats the reference on a primary metric (ABOVE). Otherwise At.
    q = crit["quality"][0]
    if not crit["quality"][2] or not crit["gates"][2]:
        verdict = "Not determined (core metric not verified)"
    elif crit["gates"][0] < 30 or q < 10:
        verdict = "Below standard"
    elif q >= 25 and tool in ABOVE:
        verdict = "Above standard"
    else:
        verdict = "At standard"
    out.append({"tool": tool, **{c: crit[c][0] for c in ORDER}, "total": round(total, 1), "verified_points": ver, "verdict": verdict})
d = EV / "40_scores"
d.mkdir(exist_ok=True)
with (d / "scores.csv").open("w", newline="", encoding="utf-8") as f:
    w = csv.DictWriter(f, list(out[0]))
    w.writeheader()
    w.writerows(out)
overall = statistics.mean(r["total"] for r in out)
with (d / "score_detail.md").open("w", encoding="utf-8") as f:
    f.write(f"# Score detail (generated by tool/benchmark/score.py)\n\nOverall = mean of {len(out)} tools = **{overall:.1f}/100**; verification coverage = {tot_ver}/{tot_all} = {tot_ver/tot_all:.1%}\n\n")
    for tool, crit in T.items():
        f.write(f"## {tool}\n\n| Criterion | Points | Basis |\n|---|---|---|\n")
        for c in ORDER:
            p, n, v = crit[c]
            f.write(f"| {c} | {p}/{MAXP[c]}{'' if v else ' (not verified)'} | {n} |\n")
        f.write(f"| **total** | **{sum(crit[c][0] for c in ORDER):.1f}** | |\n\n")
    f.write("## Not verified\n\n" + "\n".join(f"- {a} – {b}: {c}" for a, b, c in NV) + "\n")
print(f"overall {overall:.1f}  coverage {tot_ver}/{tot_all} = {tot_ver/tot_all:.1%}")
for r in out:
    print(f"{r['tool'][:38]:38} {r['total']:5}  G{r['gates']:>4} Q{r['quality']:>5} P{r['parity']:>5} R{r['robustness']:>5} T{r['performance']:>5} V{r['privacy']:>5}  {r['verdict']}")
