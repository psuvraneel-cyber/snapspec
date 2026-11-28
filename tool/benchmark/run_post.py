"""Benchmark phase 3 (after the Dart harness): reference tools + metrics.

source tool/benchmark/env.sh && python -P tool/benchmark/run_post.py [section ...]

Reads SnapSpec outputs from build/benchmark/<tool>/, runs the local reference
tools on the same corpus inputs, and writes metric CSVs plus a command log to
docs/benchmark/evidence/<NN_tool>/. Every number in the report comes from
these CSVs. Nothing is uploaded anywhere.
"""
from __future__ import annotations

import csv
import io
import json
import re
import shutil
import statistics
import subprocess
import sys
import tempfile
import time
from pathlib import Path

import cv2
import jiwer
import numpy as np
import pikepdf
from PIL import Image, ImageOps
from skimage.metrics import structural_similarity, peak_signal_noise_ratio
from skimage.segmentation import find_boundaries

csv.field_size_limit(2**31 - 1)

REPO = Path(__file__).resolve().parents[2]
C = REPO / "tool/benchmark/corpus"
B = REPO / "build/benchmark"
EV = REPO / "docs/benchmark/evidence"
REF = REPO / "build/benchmark/_reference"
REF.mkdir(parents=True, exist_ok=True)
TMP = Path(tempfile.mkdtemp(prefix="snapbench_"))
CMDLOG: list[str] = []


# ------------------------------------------------------------------ helpers
def run(cmd: list, check=False, text=True, **kw) -> subprocess.CompletedProcess:
    CMDLOG.append(" ".join(str(c) for c in cmd))
    r = subprocess.run([str(c) for c in cmd], capture_output=True, text=text, **kw)
    if check and r.returncode != 0:
        raise RuntimeError(f"{cmd}: {r.stderr[-400:]}")
    return r


def timed(cmd: list, runs=3) -> tuple[subprocess.CompletedProcess, float]:
    ts = []
    for _ in range(runs):
        t = time.perf_counter()
        r = run(cmd)
        ts.append((time.perf_counter() - t) * 1000)
    return r, statistics.median(ts)


def save_csv(sec: str, name: str, rows: list[dict]) -> Path:
    d = EV / sec
    d.mkdir(parents=True, exist_ok=True)
    p = d / f"{name}.csv"
    keys: list[str] = []
    for r in rows:
        for k in r:
            if k not in keys:
                keys.append(k)
    with p.open("w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, keys)
        w.writeheader()
        w.writerows(rows)
    print(f"  wrote {p.relative_to(REPO)} ({len(rows)} rows)")
    return p


def read_csv(p: Path) -> list[dict]:
    with p.open(encoding="utf-8") as f:
        return list(csv.DictReader(f))


def qpdf_ok(p: Path) -> bool:
    return run(["qpdf", "--check", p]).returncode in (0, 3) and run(["qpdf", "--check", p]).returncode == 0


def pages(p: Path) -> int | None:
    r = run(["pdfinfo", p])
    m = re.search(r"Pages:\s+(\d+)", r.stdout)
    return int(m.group(1)) if m else None


def page_text(p: Path, page: int | None = None) -> str:
    cmd = ["pdftotext", "-enc", "UTF-8"]
    if page:
        cmd += ["-f", page, "-l", page]
    r = run(cmd + [p, "-"], text=False)
    return r.stdout.decode("utf-8", "replace")


def norm(s: str) -> str:
    return " ".join(s.split())


def render(p: Path, page: int, dpi: int, gray=True) -> np.ndarray:
    out = TMP / f"r_{abs(hash((str(p), page, dpi)))}"
    run(["pdftoppm", "-r", dpi, "-f", page, "-l", page, "-png", "-singlefile"] + (["-gray"] if gray else []) + [p, out], check=True)
    im = Image.open(f"{out}.png")
    return np.asarray(im.convert("L" if gray else "RGB"))


def ssim(a: np.ndarray, b: np.ndarray) -> float:
    if a.shape != b.shape:
        b = cv2.resize(b, (a.shape[1], a.shape[0]), interpolation=cv2.INTER_AREA)
    if a.ndim == 3:
        return float(structural_similarity(a, b, channel_axis=2, data_range=255))
    return float(structural_similarity(a, b, data_range=255))


def cer(ref: str, hyp: str) -> float:
    return float(jiwer.cer(norm(ref), norm(hyp) or " "))


def wer(ref: str, hyp: str) -> float:
    return float(jiwer.wer(norm(ref), norm(hyp) or " "))


def tesseract(img_path: Path) -> str:
    return run(["tesseract", img_path, "-", "-l", "eng"], text=False).stdout.decode("utf-8", "replace")


def truth(name: str) -> list[list[str]]:
    return json.loads((C / "pdf" / f"{name}.truth.json").read_text())


def exif_tags(p: Path) -> dict:
    r = run(["exiftool", "-j", "-GPS*", "-Orientation", "-Make", "-Model", p])
    try:
        return json.loads(r.stdout)[0]
    except Exception:
        return {}


def pdf_features(p: Path) -> dict:
    with pikepdf.open(p) as pdf:
        try:
            outline = len(list(pdf.open_outline().root))
        except Exception:
            outline = 0
        links = annots_text = 0
        for pg in pdf.pages:
            for a in pg.get("/Annots", []) or []:
                st = str(a.get("/Subtype"))
                links += st == "/Link"
                annots_text += st == "/Text"
        acro = pdf.Root.get("/AcroForm")
        fields = len(acro.get("/Fields", [])) if acro is not None else 0
        info = {k: str(v) for k, v in pdf.docinfo.items()} if pdf.docinfo is not None else {}
        try:
            meta = pdf.open_metadata()
            pdfa = f"{meta.get('pdfaid:part', '')}{meta.get('pdfaid:conformance', '')}"
        except Exception:
            pdfa = ""
        rot = [int(pg.get("/Rotate", 0)) for pg in pdf.pages]
    return {"outline": outline, "link_annots": links, "text_annots": annots_text, "acroform_fields": fields,
            "title": info.get("/Title", ""), "author": info.get("/Author", ""), "pdfa": pdfa, "rotations": rot}


def size(p: Path) -> int:
    return p.stat().st_size


# ------------------------------------------------------------- 1 compress
def sec_compress():
    print("[compress]")
    rows = []
    src_rows = read_csv(B / "compress/compress.csv")
    refs = {}
    for name in ["vec_5_a4", "vec_20_a4", "scan_5", "scan_20", "mixed"]:
        src = C / f"pdf/{name}.pdf"
        for label, cmd in {
            "gs_ebook": ["gswin64c", "-q", "-dBATCH", "-dNOPAUSE", "-sDEVICE=pdfwrite", "-dPDFSETTINGS=/ebook"],
            "gs_screen": ["gswin64c", "-q", "-dBATCH", "-dNOPAUSE", "-sDEVICE=pdfwrite", "-dPDFSETTINGS=/screen"],
            "qpdf_lossless": ["qpdf", "--recompress-flate", "--compression-level=9", "--object-streams=generate"],
        }.items():
            out = REF / f"compress_{name}_{label}.pdf"
            if label.startswith("gs"):
                _, ms = timed(cmd + [f"-sOutputFile={out}", src], runs=1 if "20" in name else 3)
            else:
                _, ms = timed(cmd + [src, out], runs=3)
            refs[(name, label)] = (out, ms)
    truthcache = {n: truth(n) for n in ["scan_5", "scan_20"]}
    orig_cer = {}

    def measure(name, pdf: Path):
        src = C / f"pdf/{name}.pdf"
        n = min(3, pages(src) or 1)
        s = [ssim(render(src, i, 150), render(pdf, i, 150)) for i in range(1, n + 1)]
        txt = norm(page_text(pdf))
        m = {"valid_qpdf": run(["qpdf", "--check", pdf]).returncode == 0, "pages": pages(pdf),
             "ssim150_mean_p1_3": round(statistics.mean(s), 4), "selectable_chars": len(txt)}
        if name.startswith("scan"):
            img = TMP / "ocr_p1"
            run(["pdftoppm", "-r", 300, "-f", 1, "-l", 1, "-png", "-singlefile", "-gray", pdf, img], check=True)
            gt = "\n".join(truthcache[name][0])
            m["tess_cer_p1"] = round(cer(gt, tesseract(Path(f"{img}.png"))), 4)
            if name not in orig_cer:
                run(["pdftoppm", "-r", 300, "-f", 1, "-l", 1, "-png", "-singlefile", "-gray", src, img], check=True)
                orig_cer[name] = round(cer(gt, tesseract(Path(f"{img}.png"))), 4)
            m["tess_cer_p1_original"] = orig_cer[name]
        return m

    for name in ["vec_5_a4", "vec_20_a4", "scan_5", "scan_20", "mixed"]:
        src = C / f"pdf/{name}.pdf"
        rows.append({"tool": "original", "input": name, "target_kb": "", "bytes": size(src), "hit_target": "",
                     **measure(name, src)})
        for label in ["gs_ebook", "gs_screen", "qpdf_lossless"]:
            out, ms = refs[(name, label)]
            rows.append({"tool": label, "input": name, "target_kb": "", "bytes": size(out), "median_ms": round(ms),
                         **measure(name, out)})
    for r in src_rows:
        if not r.get("file"):
            rows.append({"tool": "snapspec", "input": r["input"], "target_kb": r["target_kb"], "error": r["warnings"]})
            continue
        out = B / "compress" / r["file"]
        rows.append({"tool": "snapspec", "input": r["input"], "min_kb": r.get("min_kb", ""), "target_kb": r["target_kb"],
                     "method": r.get("method", ""), "bytes": size(out),
                     "hit_target": int(r.get("min_kb") or 0) * 1024 <= size(out) <= int(r["target_kb"]) * 1024,
                     "jpeg_quality": r["jpeg_quality"], "image_dpi": r.get("image_dpi", ""),
                     "median_ms": r.get("total_ms") or (int(r["raster_ms"]) + int(r["shrink_ms"])), "warnings": r["warnings"],
                     **measure(r["input"], out)})
    save_csv("10_compress", "compress_metrics", rows)


# ---------------------------------------------------------- 2 merge/split
def src_pages(spec: list[tuple[str, int]]) -> list[str]:
    cache = {}
    out = []
    for f, p in spec:
        key = (f, p)
        if key not in cache:
            cache[key] = norm(page_text(C / f"pdf/{f}.pdf", p))
        out.append(cache[key])
    return out


def sec_merge():
    print("[merge/split/organise]")
    def allp(f):
        return [(f, i) for i in range(1, pages(C / f"pdf/{f}.pdf") + 1)]
    ten = ['vec_1_a4', 'vec_5_letter', 'vec_20_a4', 'rich_features', 'fonts_embedded', 'pdfa_1b', 'scan_5',
           'vec_1_letter', 'vec_5_a4', 'vec_20_letter']
    cases = {
        "merge_2": (sum([allp(f) for f in ["vec_5_a4", "vec_5_letter"]], []),
                    ["--empty", "--pages", C / "pdf/vec_5_a4.pdf", C / "pdf/vec_5_letter.pdf", "--"]),
        "merge_10": (sum([allp(f) for f in ten], []), ["--empty", "--pages"] + [C / f"pdf/{f}.pdf" for f in ten] + ["--"]),
        "merge_20pages": (allp("vec_5_a4") * 4, ["--empty", "--pages"] + [C / "pdf/vec_5_a4.pdf"] * 4 + ["--"]),
        "merge_rich": (allp("rich_features") + allp("vec_1_a4"),
                       ["--empty", "--pages", C / "pdf/rich_features.pdf", C / "pdf/vec_1_a4.pdf", "--"]),
        "split_1-3_5_8-": ([("vec_100_a4", i) for i in [1, 2, 3, 5] + list(range(8, 101))],
                           [C / "pdf/vec_100_a4.pdf", "--pages", ".", "1-3,5,8-z", "--"]),
        "organize_rich": ([("rich_features", 3), ("rich_features", 1), ("rich_features", 2)],
                          [C / "pdf/rich_features.pdf", "--pages", ".", "3,1,2", "--", "--rotate=+90:1", "--rotate=+180:3"]),
        "organize_vec20": ([("vec_20_a4", i + 1) for i in range(19, -1, -1) if i % 4 != 0],
                           [C / "pdf/vec_20_a4.pdf", "--pages", ".", ",".join(str(i + 1) for i in range(19, -1, -1) if i % 4 != 0), "--"]
                           + [f"--rotate=+{(i % 4) * 90}:{n + 1}" for n, i in enumerate(j for j in range(19, -1, -1) if j % 4 != 0) if i % 4]),
        "organize_pdfa": ([("pdfa_1b", 2), ("pdfa_1b", 1)], [C / "pdf/pdfa_1b.pdf", "--pages", ".", "2,1", "--"]),
    }
    exp_rot = {"organize_rich": [90, 0, 180],
               "organize_vec20": [(i % 4) * 90 for i in range(19, -1, -1) if i % 4 != 0]}
    snap = {r["case"]: r for r in read_csv(B / "merge_split/merge_split.csv")}
    rows = []
    for case, (spec, qargs) in cases.items():
        expected = src_pages(spec)
        qout = REF / f"qpdf_{case}.pdf"
        _, qms = timed(["qpdf"] + qargs[:1] + qargs[1:] + [qout] if qargs[0] == "--empty" else ["qpdf"] + qargs + [qout])
        for tool, pdf, ms in [("snapspec", B / "merge_split" / snap[case]["file"], snap[case]["median_ms"]),
                              ("qpdf", qout, round(qms))]:
            got = [norm(page_text(pdf, i)) for i in range(1, (pages(pdf) or 0) + 1)]
            feats = pdf_features(pdf)
            rot_ok = ""
            if case in exp_rot:
                # effective rotation = /Rotate relative to source (sources have 0)
                rot_ok = feats["rotations"] == exp_rot[case]
            rows.append({"case": case, "tool": tool, "valid_qpdf": run(["qpdf", "--check", pdf]).returncode == 0,
                         "pages_expected": len(expected), "pages_got": len(got),
                         "text_order_exact": got == expected,
                         "pages_text_mismatch": sum(1 for a, b in zip(expected, got) if a != b) + abs(len(expected) - len(got)),
                         # rotated pages extract in a different reading order: compare word multisets too
                         "words_per_page_exact": all(sorted(a.split()) == sorted(b.split()) for a, b in zip(expected, got)) and len(expected) == len(got),
                         "rotation_ok": rot_ok, "bytes": size(pdf), "median_ms": ms,
                         **{k: v for k, v in feats.items() if k != "rotations"}})
    for f in ["rich_features", "pdfa_1b"]:
        rows.append({"case": f"source:{f}", "tool": "input", **{k: v for k, v in pdf_features(C / f"pdf/{f}.pdf").items() if k != "rotations"}})
    # 100-way split (every page) timing vs qpdf --split-pages
    d = TMP / "split"
    d.mkdir(exist_ok=True)
    _, qms = timed(["qpdf", "--split-pages", C / "pdf/vec_100_a4.pdf", d / "p-%d.pdf"])
    rows.append({"case": "split_every_page", "tool": "qpdf", "pages_got": len(list(d.glob("*.pdf"))), "median_ms": round(qms),
                 "bytes": sum(size(p) for p in d.glob("*.pdf"))})
    s = snap["split_every_page"]
    rows.append({"case": "split_every_page", "tool": "snapspec", "pages_got": s["out_pages"], "median_ms": s["median_ms"], "bytes": s["out_bytes"],
                 "text_order_exact": norm(page_text(B / "merge_split/split_every_page_p37.pdf")) == src_pages([("vec_100_a4", 37)])[0]})
    save_csv("11_merge_split", "merge_split_metrics", rows)


# --------------------------------------------------------------- 3 render
def sec_render():
    print("[render]")
    rows = []
    for r in read_csv(B / "render/render.csv"):
        src = C / f"pdf/{r['input']}.pdf" if r["input"] != "poster" else B / "render/poster_input.pdf"
        dpi = int(r["dpi"])
        snap = np.asarray(Image.open(B / "render" / r["file"]).convert("L"))
        ref_png = TMP / f"pp_{r['input']}_{dpi}"
        if r["input"] == "poster":  # pdftoppm has no cap: record its size, skip SSIM
            refim = np.zeros((round(float(r["page_h_pt"]) * dpi / 72), round(float(r["page_w_pt"]) * dpi / 72)), np.uint8)
            ms = float("nan")
        else:
            _, ms = timed(["pdftoppm", "-r", dpi, "-f", 1, "-l", 1, "-png", "-singlefile", "-gray", src, ref_png])
            refim = np.asarray(Image.open(f"{ref_png}.png").convert("L"))
        ref_jpg = REF / f"pdftoppm_{r['input']}_{dpi}"
        if r["input"] != "poster":
            run(["pdftoppm", "-r", dpi, "-f", 1, "-l", 1, "-jpeg", "-jpegopt", "quality=90", "-singlefile", src, ref_jpg])
        ew, eh = int(r["expected_w"]), int(r["expected_h"])
        rows.append({"input": r["input"], "dpi": dpi, "out_w": r["out_w"], "out_h": r["out_h"], "expected_w": ew, "expected_h": eh,
                     "dims_ok_1px": abs(int(r["out_w"]) - ew) <= 1 and abs(int(r["out_h"]) - eh) <= 1,
                     "capped_4000": max(int(r["out_w"]), int(r["out_h"])) <= 4000,
                     "pdftoppm_w": refim.shape[1], "pdftoppm_h": refim.shape[0],
                     "ssim_vs_pdftoppm": round(ssim(refim, snap), 4) if r["input"] != "poster" else "n/a (capped)",
                     "ssim_pdftoppm_jpeg_vs_png": round(ssim(refim, np.asarray(Image.open(f"{ref_jpg}.jpg").convert("L"))), 4) if r["input"] != "poster" else "",
                     "snap_jpeg_bytes_q90": r["bytes"], "pdftoppm_jpeg_bytes_q90": size(Path(f"{ref_jpg}.jpg")) if r["input"] != "poster" else "",
                     "snap_ms": r["median_ms"], "pdftoppm_png_ms": "" if ms != ms else round(ms)})
    save_csv("12_render", "render_metrics", rows)


# ---------------------------------------------------------- 4 images to pdf
def pdfimages_list(p: Path) -> list[dict]:
    r = run(["pdfimages", "-list", p])
    lines = r.stdout.splitlines()[2:]
    out = []
    for l in lines:
        f = l.split()
        if len(f) >= 14:
            out.append({"page": int(f[0]), "w": int(f[3]), "h": int(f[4]), "color": f[5], "bpc": f[7], "enc": f[8],
                        "x_ppi": f[12], "y_ppi": f[13]})
    return out


def extract_first_image(p: Path) -> np.ndarray:
    d = TMP / f"ex_{abs(hash(str(p)))}"
    d.mkdir(exist_ok=True)
    run(["pdfimages", "-f", 1, "-l", 1, "-png", p, d / "i"])
    f = sorted(d.glob("i-*.png"))[0]
    return np.asarray(Image.open(f).convert("RGB"))


def chart_de(rgb: np.ndarray, patches: list) -> float:
    h, w = rgb.shape[:2]
    pw, ph = w / 6, h / 4
    lab = cv2.cvtColor(rgb.astype(np.float32) / 255, cv2.COLOR_RGB2LAB)
    ref = cv2.cvtColor(np.float32([patches]) / 255, cv2.COLOR_RGB2LAB)[0]
    des = []
    for i, _ in enumerate(patches):
        cx, cy = int((i % 6 + 0.5) * pw), int((i // 6 + 0.5) * ph)
        m = lab[cy - int(ph / 6):cy + int(ph / 6), cx - int(pw / 6):cx + int(pw / 6)].reshape(-1, 3).mean(0)
        des.append(float(np.linalg.norm(m - ref[i])))
    return round(float(np.mean(des)), 2)


def sec_images_to_pdf():
    print("[images to pdf]")
    man = json.loads((C / "manifest.json").read_text(encoding="utf-8"))
    patches = man["image/chart_srgb.png"]["chart_patches_srgb"]
    pts = {"a4": (595.28, 841.89), "letter": (612, 792)}
    rows = []
    for r in read_csv(B / "images_to_pdf/images_to_pdf.csv"):
        if not r.get("file"):
            rows.append({"input": r["input"], "size": r["size"], "error": r["result"]})
            continue
        pdf = B / "images_to_pdf" / r["file"]
        info = run(["pdfinfo", pdf]).stdout
        m = re.search(r"Page size:\s+([\d.]+) x ([\d.]+)", info)
        pw_, ph_ = float(m.group(1)), float(m.group(2))
        imgs = pdfimages_list(pdf)
        row = {"input": r["input"], "size": r["size"], "page_w_pt": pw_, "page_h_pt": ph_, "bytes": size(pdf),
               "valid_qpdf": run(["qpdf", "--check", pdf]).returncode == 0}
        if r["size"] in pts:
            a, b = pts[r["size"]]
            row["page_size_exact"] = (abs(pw_ - a) < 0.5 and abs(ph_ - b) < 0.5) or (abs(pw_ - b) < 0.5 and abs(ph_ - a) < 0.5)
        if imgs:
            row.update({"img_w": imgs[0]["w"], "img_h": imgs[0]["h"], "img_color": imgs[0]["color"],
                        "img_ppi": imgs[0]["x_ppi"], "img_enc": imgs[0]["enc"]})
        if r["input"].startswith("docphoto"):
            rows.append(row)
            continue
        srcp = C / "image" / r["input"]
        src = ImageOps.exif_transpose(Image.open(srcp))
        if src.mode in ("RGBA", "LA", "P"):
            bg = Image.new("RGB", src.size, (255, 255, 255))
            src = src.convert("RGBA")
            bg.paste(src, mask=src.split()[3])
            src = bg
        src_rgb = np.asarray(src.convert("RGB"))
        emb = extract_first_image(pdf)
        row["orientation_matches_exif"] = (emb.shape[1] > emb.shape[0]) == (src_rgb.shape[1] > src_rgb.shape[0])
        row["ssim_embedded_vs_source"] = round(ssim(cv2.cvtColor(cv2.resize(src_rgb, (emb.shape[1], emb.shape[0]), interpolation=cv2.INTER_AREA), cv2.COLOR_RGB2GRAY),
                                                   cv2.cvtColor(emb, cv2.COLOR_RGB2GRAY)), 4) if row["orientation_matches_exif"] else "orientation differs"
        if r["input"] == "transparent.png":
            row["corner_rgb"] = emb[5, 5].tolist()
            row["transparent_to_white"] = bool(np.all(emb[5, 5] > 240))
        if r["input"].startswith("chart"):
            row["chart_mean_dE76"] = chart_de(emb, patches)
        rows.append(row)
    # references: img2pdf (lossless embedding) and ImageMagick -page
    for f in ["photo_12mp_exif6_gps.jpg", "transparent.png", "chart_cmyk.jpg", "png16.png", "progressive.jpg", "photo.webp",
              "photo.gif", "chart_srgb.png"]:
        out = REF / f"img2pdf_{f.replace('.', '_')}_a4.pdf"
        r, ms = timed([sys.executable, "-P", "-m", "img2pdf", "--pagesize", "A4", "-o", out, C / "image" / f], runs=1)
        row = {"input": f, "size": "a4", "tool": "img2pdf", "median_ms": round(ms), "ok": r.returncode == 0, "error": r.stderr.strip()[-160:] if r.returncode else ""}
        if r.returncode == 0:
            row["bytes"] = size(out)
            imgs = pdfimages_list(out)
            if imgs:
                row.update({"img_w": imgs[0]["w"], "img_h": imgs[0]["h"], "img_color": imgs[0]["color"], "img_ppi": imgs[0]["x_ppi"]})
            if f.startswith("chart"):
                # colour check on a page that is exactly the image (no margins)
                exact = REF / f"img2pdf_{f.split('.')[0]}_exact.pdf"
                run([sys.executable, "-P", "-m", "img2pdf", "-o", exact, C / "image" / f])
                row["chart_mean_dE76_render"] = chart_de(render(exact, 1, 72, gray=False), patches)
        rows.append(row)
        mout = REF / f"magick_{f.replace('.', '_')}_letter.pdf"
        r2 = run(["magick", C / "image" / f, "-page", "Letter", mout])
        rows.append({"input": f, "size": "letter", "tool": "magick -page Letter", "ok": r2.returncode == 0,
                     "bytes": size(mout) if mout.exists() else ""})
    save_csv("13_images_to_pdf", "images_to_pdf_metrics", rows)


# ------------------------------------------------- 5/7/8 fill-sign, redact, watermark
def red_bbox(rgb: np.ndarray):
    m = (rgb[..., 0] > 200) & (rgb[..., 1] < 60) & (rgb[..., 2] < 60)
    ys, xs = np.nonzero(m)
    h, w = m.shape
    return xs.min() / w, ys.min() / h, (xs.max() + 1 - xs.min()) / w, (ys.max() + 1 - ys.min()) / h


def sec_stamp():
    print("[fill & sign / redact / watermark]")
    rows = []
    st = {r["case"]: r for r in read_csv(B / "stamp/stamp.csv")}
    # 5 fill & sign
    src = C / "pdf/vec_5_a4.pdf"
    out = B / "stamp/sign_vec5_p2.pdf"
    l, t, w, h = red_bbox(render(out, 2, 150, gray=False))
    r = st["fill_sign"]
    sizes_in = re.findall(r"size:\s+([\d.]+ x [\d.]+)", run(["pdfinfo", "-f", 1, "-l", 5, src]).stdout)
    sizes_out = re.findall(r"size:\s+([\d.]+ x [\d.]+)", run(["pdfinfo", "-f", 1, "-l", 5, out]).stdout)
    untouched = all(norm(page_text(src, p)) == norm(page_text(out, p)) for p in (1, 3, 4, 5))
    imgs = [i for i in pdfimages_list(out) if i["page"] == 2]
    rows.append({"case": "fill_sign", "valid_qpdf": run(["qpdf", "--check", out]).returncode == 0,
                 "req_left": r["left"], "got_left": round(l, 4), "req_top": r["top"], "got_top": round(t, 4),
                 "req_w": r["width"], "got_w": round(w, 4), "req_h": r["height"], "got_h": round(h, 4),
                 "placement_err_max": round(max(abs(l - float(r["left"])), abs(t - float(r["top"])), abs(w - float(r["width"])), abs(h - float(r["height"]))), 4),
                 "page_sizes_unchanged": sizes_in == sizes_out, "untouched_pages_text_same": untouched,
                 "signed_page_chars": len(norm(page_text(out, 2))), "signed_page_img_ppi": imgs[0]["x_ppi"] if imgs else "",
                 "signed_page_text_same": norm(page_text(src, 2)) == norm(page_text(out, 2)),
                 "in_bytes": size(src), "out_bytes": size(out), "median_ms": r["median_ms"]})
    # 7 redact (vector)
    rsrc = C / "pdf/rich_features.pdf"
    rout = B / "stamp/redact_rich_p1.pdf"
    qdf = TMP / "redact_qdf.pdf"
    run(["qpdf", "--qdf", "--object-streams=disable", rout, qdf])
    raw = qdf.read_bytes()
    txt = page_text(rout)
    info = run(["pdfinfo", rout]).stdout
    feats = pdf_features(rout)
    rows.append({"case": "redact_vector", "valid_qpdf": run(["qpdf", "--check", rout]).returncode == 0,
                 "redacted_in_pdftotext": "CONFIDENTIAL-1000" in txt,
                 "redacted_in_raw_bytes": b"CONFIDENTIAL-1000" in raw or b"Rich page 1" in raw,
                 "other_page_text_kept": "CONFIDENTIAL-1001" in txt and "CONFIDENTIAL-1002" in txt,
                 "page1_chars_after": len(norm(page_text(rout, 1))), "page1_chars_before": len(norm(page_text(rsrc, 1))),
                 "metadata_title_after": re.search(r"Title:\s*(.*)", info).group(1).strip() if "Title:" in info else "",
                 "metadata_subject_leak": b"SECRET-METADATA-SUBJECT" in raw, "outline_after": feats["outline"],
                 "acroform_after": feats["acroform_fields"], "link_annots_after": feats["link_annots"],
                 "in_bytes": size(rsrc), "out_bytes": size(rout), "median_ms": st["redact"]["median_ms"]})
    # 7 redact (scan)
    sout = B / "stamp/redact_scan5_p1.pdf"
    pg = render(sout, 1, 100)
    hh, ww = pg.shape
    box = pg[int(0.075 * hh):int(0.115 * hh), int(0.11 * ww):int(0.89 * ww)]
    rows.append({"case": "redact_scan", "valid_qpdf": run(["qpdf", "--check", sout]).returncode == 0,
                 "box_mean_luma": round(float(box.mean()), 2), "images_on_p1": len([i for i in pdfimages_list(sout) if i["page"] == 1]),
                 "other_pages_identical_images": all(a == b for a, b in zip(
                     [(i["w"], i["h"]) for i in pdfimages_list(C / "pdf/scan_5.pdf") if i["page"] > 1],
                     [(i["w"], i["h"]) for i in pdfimages_list(sout) if i["page"] > 1])),
                 "out_bytes": size(sout), "in_bytes": size(C / "pdf/scan_5.pdf")})
    # 8 watermark: SnapSpec vs vector overlay (reportlab + qpdf --overlay)
    wout = B / "stamp/watermark_vec5.pdf"
    from reportlab.lib.pagesizes import A4
    from reportlab.pdfgen import canvas
    wm = REF / "wm_overlay.pdf"
    c = canvas.Canvas(str(wm), pagesize=A4)
    for i in range(5):
        c.saveState()
        c.setFillColorRGB(0.35, 0.35, 0.35, alpha=0.18)
        c.setFont("Helvetica-Bold", 48)
        c.translate(297, 421)
        c.rotate(35)
        c.drawCentredString(0, 0, "BENCHMARK COPY")
        c.restoreState()
        c.setFont("Helvetica", 10)
        c.drawCentredString(297, 20, f"{i + 1} / 5")
        c.showPage()
    c.save()
    qout = REF / "qpdf_overlay_vec5.pdf"
    _, qms = timed(["qpdf", src, "--overlay", wm, "--", qout])
    for tool, p, ms in [("snapspec", wout, st["watermark"]["median_ms"]), ("qpdf --overlay (vector)", qout, round(qms))]:
        texts = [norm(page_text(p, i)) for i in range(1, 6)]
        orig = [norm(page_text(src, i)) for i in range(1, 6)]
        pg1 = render(p, 1, 100)
        bottom = pg1[int(pg1.shape[0] * 0.9):, :]
        ys, xs = np.nonzero(bottom < 128)
        rows.append({"case": "watermark", "tool": tool, "valid_qpdf": run(["qpdf", "--check", p]).returncode == 0,
                     "in_bytes": size(src), "out_bytes": size(p), "size_ratio": round(size(p) / size(src), 2),
                     "original_text_kept_pages": sum(1 for a, b in zip(orig, texts) if a and a.split()[0] in b and len(b) >= len(a) * 0.9),
                     "selectable_chars": sum(len(t) for t in texts),
                     "page_number_centre_x": round(float(xs.mean()) / pg1.shape[1], 3) if len(xs) else "",
                     "watermark_visible_mid_luma": round(float(pg1[int(pg1.shape[0] * .3):int(pg1.shape[0] * .7)].mean()), 1),
                     "median_ms": ms})
    save_csv("14_stamp", "stamp_metrics", rows)


# ---------------------------------------------------------------- 9 unlock
def sec_unlock():
    print("[unlock]")
    rows = []
    for r in read_csv(B / "unlock/unlock.csv"):
        src = C / f"pdf/enc/{r['input']}.pdf"
        row = dict(r)
        ref = REF / f"qpdf_decrypt_{r['input']}_{r['password'] or 'empty'}.pdf"
        q = run(["qpdf", f"--password={r['password']}", "--decrypt", src, ref])
        row["qpdf_decrypt_exit"] = q.returncode
        row["qpdf_msg"] = q.stderr.strip()[-120:]
        if r.get("file"):
            out = B / "unlock" / r["file"]
            enc = run(["qpdf", "--show-encryption", out]).stdout.strip()
            row["output_encrypted"] = "not encrypted" not in enc
            row["valid_qpdf"] = run(["qpdf", "--check", out]).returncode == 0
            if ref.exists():
                row["text_equals_qpdf_decrypt"] = norm(page_text(out)) == norm(page_text(ref))
        rows.append(row)
    # qpdf timing on aes-256
    _, ms = timed(["qpdf", "--password=user123", "--decrypt", C / "pdf/enc/enc_aes_256.pdf", TMP / "d.pdf"])
    rows.append({"input": "enc_aes_256", "password": "user123", "outcome": "qpdf_reference", "ms": round(ms)})
    save_csv("15_unlock", "unlock_metrics", rows)


# ------------------------------------------------------------------- 6 OCR
def sec_ocr():
    print("[ocr]")
    rows = []
    man = json.loads((C / "manifest.json").read_text(encoding="utf-8"))
    scan_truth = truth("scan_5")
    inputs = [(f"ocr/phone_{pt}pt.jpg", (C / f"ocr/phone_{pt}pt.txt").read_text()) for pt in (8, 11, 16)]
    inputs += [(f"scan/scan_5/page_0{i}.jpg", "\n".join(scan_truth[i - 1])) for i in range(1, 6)]
    dev = {}
    devf = EV / "20_device/device_results.jsonl"
    if devf.exists():
        for l in devf.read_text(encoding="utf-8").splitlines():
            d = json.loads(l)
            if d.get("kind") == "ocr" and "text" in d:
                dev[d["input"]] = d
    for rel, gt in inputs:
        t0 = time.perf_counter()
        hyp = tesseract(C / rel)
        ms = (time.perf_counter() - t0) * 1000
        row = {"input": rel, "tesseract_cer": round(cer(gt, hyp), 4), "tesseract_wer": round(wer(gt, hyp), 4), "tesseract_ms": round(ms)}
        if rel in dev:
            row["mlkit_cer"] = round(cer(gt, dev[rel]["text"]), 4)
            row["mlkit_wer"] = round(wer(gt, dev[rel]["text"]), 4)
            row["mlkit_ms_median"] = sorted(dev[rel]["ms"])[1]
        rows.append(row)
    save_csv("16_ocr", "ocr_accuracy", rows)
    # searchable PDF builder
    sp = B / "ocr/searchable_scan_5.pdf"
    lines = json.loads((B / "ocr/tesseract_lines_scan_5.json").read_text())
    srows = []
    if sp.exists():
        # tesseract's own searchable PDF as reference
        parts = []
        for i in range(1, 6):
            base = REF / f"tess_scan5_p{i}"
            run(["tesseract", C / f"scan/scan_5/page_0{i}.jpg", base, "-l", "eng", "pdf"])
            parts.append(Path(f"{base}.pdf"))
        tref = REF / "tesseract_searchable_scan_5.pdf"
        run(["qpdf", "--empty", "--pages", *parts, "--", tref])
        # invisibility: strip text objects and compare renders
        stripped = TMP / "stripped.pdf"
        with pikepdf.open(sp) as pdf:
            for pg in pdf.pages:
                ops = [o for o in pikepdf.parse_content_stream(pg)]
                keep, intext = [], False
                for operands, op in ops:
                    if str(op) == "BT":
                        intext = True
                    if not intext:
                        keep.append((operands, op))
                    if str(op) == "ET":
                        intext = False
                pg.Contents = pdf.make_stream(pikepdf.unparse_content_stream(keep))
            pdf.save(stripped)
        for i in range(1, 6):
            rec = "\n".join(l["text"] for l in lines[i - 1]["lines"])
            got = page_text(sp, i)
            gt = "\n".join(scan_truth[i - 1])
            inv = ssim(render(sp, i, 100), render(stripped, i, 100))
            # alignment: pdftotext -bbox-layout lines vs OCR line boxes (scaled to points)
            bx = run(["pdftotext", "-bbox-layout", "-f", i, "-l", i, sp, "-"]).stdout
            pdf_lines = [tuple(float(v) for v in m) for m in re.findall(r'<line xMin="([\d.]+)" yMin="([\d.]+)" xMax="([\d.]+)" yMax="([\d.]+)"', bx)]
            iw, ih = Image.open(C / lines[i - 1]["image"]).size
            k = min(595.28 / iw, 841.89 / ih)
            ox, oy = (595.28 - iw * k) / 2, (841.89 - ih * k) / 2
            ious = []
            for l in lines[i - 1]["lines"]:
                a = (ox + l["left"] * k, oy + l["top"] * k, ox + (l["left"] + l["width"]) * k, oy + (l["top"] + l["height"]) * k)
                best = 0
                for b in pdf_lines:
                    ix = max(0, min(a[2], b[2]) - max(a[0], b[0]))
                    iy = max(0, min(a[3], b[3]) - max(a[1], b[1]))
                    inter = ix * iy
                    u = (a[2] - a[0]) * (a[3] - a[1]) + (b[2] - b[0]) * (b[3] - b[1]) - inter
                    best = max(best, inter / u if u else 0)
                ious.append(best)
            srows.append({"page": i, "cer_pdftext_vs_ocr_text": round(cer(rec, got), 4),
                          "snap_cer_vs_truth": round(cer(gt, got), 4),
                          "tess_pdf_cer_vs_truth": round(cer(gt, page_text(tref, i)), 4),
                          "text_layer_invisible_ssim": round(inv, 4),
                          "line_box_iou_mean": round(float(np.mean(ious)), 3) if ious else "",
                          "lines": len(ious)})
        srows.append({"page": "file", "snap_bytes": size(sp), "tesseract_pdf_bytes": size(tref),
                      "snap_valid_qpdf": run(["qpdf", "--check", sp]).returncode == 0,
                      "ocrmypdf": "Not verified - ocrmypdf not installed (tesseract pdf renderer used as reference)"})
        save_csv("16_ocr", "searchable_pdf_metrics", srows)


# --------------------------------------------------------------- 10 id photo
def sec_id_photo():
    print("[id photo]")
    rows = []
    for r in read_csv(B / "id_photo/id_photo.csv"):
        row = dict(r)
        if r.get("digital_file"):
            im = np.asarray(Image.open(B / "id_photo" / r["digital_file"]).convert("RGB")).astype(int)
            skin = (np.abs(im[..., 0] - 170) < 30) & (np.abs(im[..., 1] - 120) < 30) & (np.abs(im[..., 2] - 95) < 30)
            ys, xs = np.nonzero(skin)
            hh, ww = skin.shape
            ratio = (ys.max() - ys.min() + 1) / hh
            row["measured_head_ratio"] = round(ratio, 4)
            row["head_in_official_range"] = float(r["head_min"]) <= ratio <= float(r["head_max"])
            row["head_centre_offset"] = round(abs(xs.mean() / ww - 0.5), 4)
            row["centred_2pct"] = abs(xs.mean() / ww - 0.5) <= 0.02
            sheet = Image.open(B / "id_photo" / r["sheet_file"])
            row["sheet_px"] = f"{sheet.width}x{sheet.height}"
            row["sheet_dpi"] = sheet.info.get("dpi", ("", ""))[0]
            # plain crop+resize (PIL Lanczos) vs SnapSpec digital: only resampling error expected
            src = Image.open(C / f"portrait/{r['portrait']}.jpg").convert("RGB")
            cl, ct, cw, ch = (float(r[k]) for k in ("crop_left", "crop_top", "crop_w", "crop_h"))
            x, y = round(cl), round(ct)
            plain = src.crop((x, y, x + round(cw), y + round(ch))).resize((int(r["digital_w"]), int(r["digital_h"])), Image.LANCZOS)
            row["psnr_vs_plain_resize_db"] = round(float(peak_signal_noise_ratio(np.asarray(plain), im.astype(np.uint8))), 2)
            # printed photo size on the sheet: grey cut lines
            s = np.asarray(sheet.convert("L")).astype(int)
            col = np.nonzero((np.abs(s - 170) < 25).mean(0) > 0.5)[0]
            row["sheet_cutline_cols"] = len(col)
        rows.append(row)
    src = Image.open(C / "portrait/p_medium_light.jpg").convert("RGB")
    rr = next(r for r in rows if r["portrait"] == "p_medium_light" and r["spec"] == "us_passport")
    cl, ct, cw, ch = (float(rr[k]) for k in ("crop_left", "crop_top", "crop_w", "crop_h"))
    ts = []
    for _ in range(3):
        t0 = time.perf_counter()
        c = src.crop((round(cl), round(ct), round(cl + cw), round(ct + ch)))
        c.resize((600, 600), Image.LANCZOS).save(TMP / "d.jpg", quality=92)
        sheet = Image.new("RGB", (1800, 1200), "white")
        ph = c.resize((600, 600), Image.LANCZOS)
        for i in range(3):
            for j in range(2):
                sheet.paste(ph, (i * 600, j * 600))
        sheet.save(TMP / "s.jpg", quality=95)
        ts.append((time.perf_counter() - t0) * 1000)
    rows.append({"portrait": "p_medium_light", "spec": "us_passport", "make_ms": round(statistics.median(ts)),
                 "warnings": "reference: PIL crop+Lanczos+sheet (host)"})
    save_csv("17_id_photo", "id_photo_metrics", rows)


# ------------------------------------------------------------ 11 convert
def cjpeg_at_size(ppm: Path, target: int) -> tuple[Path, int]:
    lo, hi, best = 5, 100, None
    while lo <= hi:
        q = (lo + hi) // 2
        out = TMP / f"cj_{q}.jpg"
        run(["cjpeg", "-quality", q, "-optimize", "-outfile", out, ppm])
        if size(out) <= target:
            best, lo = (out, q), q + 1
        else:
            hi = q - 1
    if best is None:
        out = TMP / "cj_5.jpg"
        best = (out, 5)
    final = REF / f"cjpeg_{ppm.stem}_{target}.jpg"
    shutil.copy(best[0], final)
    return final, best[1]


def sec_convert():
    print("[convert]")
    man = json.loads((C / "manifest.json").read_text(encoding="utf-8"))
    patches = man["image/chart_srgb.png"]["chart_patches_srgb"]
    rows = []
    for r in read_csv(B / "convert/convert.csv"):
        row = dict(r)
        if not r.get("file"):
            rows.append(row)
            continue
        out = B / "convert" / r["file"]
        srcp = C / "image" / r["input"]
        src = Image.open(srcp)
        disp = ImageOps.exif_transpose(src)
        tags = exif_tags(out)
        row["gps_leak"] = any(k.startswith("GPS") for k in tags)
        row["orientation_tag_out"] = tags.get("Orientation", "")
        row["make_tag_out"] = tags.get("Make", "")
        o = Image.open(out)
        row["exif_orientation_applied"] = (o.width > o.height) == (disp.width > disp.height) if disp.width != disp.height else ""
        row["never_enlarged"] = o.width <= disp.width and o.height <= disp.height
        row["aspect_err"] = round(abs((o.width / o.height) / (disp.width / disp.height) - 1), 4)
        row["kb_limit_met"] = (size(out) <= int(r["max_kb"]) * 1024) if r["max_kb"] else ""
        if r["input"] == "transparent.png" and r["format"] == "jpg":
            row["corner_rgb"] = list(o.convert("RGB").getpixel((5, 5)))
        if r["input"].startswith("chart") and r["format"] == "jpg" and not r["max_kb"]:
            row["chart_mean_dE76"] = chart_de(np.asarray(o.convert("RGB")), patches)
        # equal-size quality vs libjpeg-turbo cjpeg (same pixels, same byte budget)
        if r["format"] == "jpg" and r["input"] in ("photo_12mp_plain.jpg", "progressive.jpg", "photo.webp", "png16.png"):
            refpix = disp.convert("RGB")
            if refpix.size != o.size:
                refpix = refpix.resize(o.size, Image.LANCZOS)
            ppm = TMP / f"{Path(r['file']).stem}.ppm"
            refpix.save(ppm)
            cj, q = cjpeg_at_size(ppm, size(out))
            a = np.asarray(refpix.convert("L"))
            row["ssim_snap_vs_source"] = round(ssim(a, np.asarray(o.convert("L"))), 4)
            row["ssim_cjpeg_same_size"] = round(ssim(a, np.asarray(Image.open(cj).convert("L"))), 4)
            row["cjpeg_quality"] = q
            row["cjpeg_bytes"] = size(cj)
        rows.append(row)
    # reference: ImageMagick colour handling for CMYK and 16-bit
    mref = REF / "magick_chart_cmyk.png"
    run(["magick", C / "image/chart_cmyk.jpg", "-colorspace", "sRGB", mref])
    rows.append({"input": "chart_cmyk.jpg", "format": "png", "result": "magick reference",
                 "chart_mean_dE76": chart_de(np.asarray(Image.open(mref).convert("RGB")), patches)})
    pil = np.asarray(Image.open(C / "image/chart_cmyk.jpg").convert("RGB"))
    rows.append({"input": "chart_cmyk.jpg", "format": "png", "result": "PIL reference", "chart_mean_dE76": chart_de(pil, patches)})
    _, ms = timed(["magick", C / "image/photo_12mp_plain.jpg", "-quality", 90, TMP / "m.jpg"])
    rows.append({"input": "photo_12mp_plain.jpg", "format": "jpg", "result": "magick reference q90 re-encode", "median_ms": round(ms)})
    _, ms = timed(["magick", C / "image/photo_12mp_plain.jpg", "-filter", "Lanczos", "-resize", "1600x1600", TMP / "m2.jpg"])
    rows.append({"input": "photo_12mp_plain.jpg", "format": "jpg", "max_side": 1600, "result": "magick Lanczos reference", "median_ms": round(ms)})
    save_csv("18_convert", "convert_metrics", rows)
    rk = []
    for r in read_csv(B / "resize_kb/resize_kb.csv"):
        row = dict(r)
        out = B / "resize_kb" / r["file"]
        row["gps_leak"] = any(k.startswith("GPS") for k in exif_tags(out))
        q = int(r["quality"])
        row["quality_ge60_or_pixels_reduced"] = q >= 60 or int(r["out_w"]) * int(r["out_h"]) < int(r["src_w"]) * int(r["src_h"])
        o = Image.open(out)
        refpix = ImageOps.exif_transpose(Image.open(C / "image" / r["input"])).convert("RGB").resize(o.size, Image.LANCZOS)
        ppm = TMP / f"rk_{Path(r['file']).stem}.ppm"
        refpix.save(ppm)
        cj, cq = cjpeg_at_size(ppm, size(out))
        a = np.asarray(refpix.convert("L"))
        row["ssim_snap"] = round(ssim(a, np.asarray(o.convert("L"))), 4)
        row["ssim_cjpeg_same_size_dims"] = round(ssim(a, np.asarray(Image.open(cj).convert("L"))), 4)
        row["cjpeg_quality"] = cq
        rk.append(row)
    for kb in (50, 100, 200, 500):
        mo = REF / f"magick_extent_{kb}kb.jpg"
        _, ms = timed(["magick", C / "image/photo_12mp_plain.jpg", "-define", f"jpeg:extent={kb}kb", mo])
        rk.append({"input": "photo_12mp_plain.jpg", "max_kb": kb, "file": mo.name, "out_bytes": size(mo),
                   "out_w": Image.open(mo).width, "out_h": Image.open(mo).height, "median_ms": round(ms),
                   "warnings": "reference: magick -define jpeg:extent (keeps full 4000x3000)"})
    save_csv("18_convert", "resize_kb_metrics", rk)


# ---------------------------------------------------------- 12 cutout
def iou_bf(alpha: np.ndarray, gt: np.ndarray, tol=2):
    a, g = alpha > 127, gt > 127
    iou = (a & g).sum() / max(1, (a | g).sum())
    ba, bg_ = find_boundaries(a), find_boundaries(g)
    k = np.ones((2 * tol + 1, 2 * tol + 1), np.uint8)
    da = cv2.dilate(ba.astype(np.uint8), k) > 0
    dg = cv2.dilate(bg_.astype(np.uint8), k) > 0
    p = (ba & dg).sum() / max(1, ba.sum())
    r = (bg_ & da).sum() / max(1, bg_.sum())
    return round(float(iou), 4), round(float(2 * p * r / max(1e-9, p + r)), 4)


def sec_cutout():
    print("[cutout]")
    rows = []
    dev = {}
    devf = EV / "20_device/device_results.jsonl"
    if devf.exists():
        import base64
        for l in devf.read_text(encoding="utf-8").splitlines():
            d = json.loads(l)
            if d.get("kind") == "seg":
                dev[Path(d["input"]).stem] = d
    for r in read_csv(B / "cutout/cutout.csv"):
        if r["background"] != "transparent":
            continue
        gt = np.asarray(Image.open(C / f"cutout/{r['input']}_mask.png").convert("L"))
        out = Image.open(B / "cutout" / r["file"])
        alpha = np.asarray(out.split()[3])
        iou, bf = iou_bf(alpha, gt)
        wpath = B / "cutout" / r["file"].replace("_transparent.png", "_white.jpg")
        white_ok = ""
        if wpath.exists():
            w = np.asarray(Image.open(wpath).convert("RGB"))
            white_ok = round(float(w[gt < 10].mean()), 1)
        rows.append({"input": r["input"], "mask_source": r["mask_source"], "iou": iou, "boundary_f_2px": bf,
                     "png_has_alpha": out.mode == "RGBA", "bg_mean_white_output": white_ok, "ms": r["ms"]})
    rt = json.loads((B / "cutout/rembg_masks/timing.json").read_text())
    for stem, d in dev.items():
        gt = np.asarray(Image.open(C / f"cutout/{stem}_mask.png").convert("L"))
        if "mask_b64" in d:
            import base64
            m = np.frombuffer(base64.b64decode(d["mask_b64"]), np.uint8).reshape(d["h"], d["w"])
            m = cv2.resize(m, (gt.shape[1], gt.shape[0]), interpolation=cv2.INTER_NEAREST)
            # Cutout maps confidence lo=0.35..hi=0.65 -> alpha; threshold at 0.5
            iou, bf = iou_bf(np.where(m >= 128, 255, 0).astype(np.uint8), gt)
            rows.append({"input": stem, "mask_source": "mlkit_device", "iou": iou, "boundary_f_2px": bf, "ms": d.get("ms")})
        else:
            rows.append({"input": stem, "mask_source": "mlkit_device", "error": d.get("error")})
    rows.append({"input": "rembg_u2net_timing", "mask_source": "rembg", "ms": round(statistics.median(rt["seconds"]) * 1000)})
    save_csv("19_cutout", "cutout_metrics", rows)


# -------------------------------------------------------- 13 perspective
def sec_perspective():
    print("[perspective]")
    rows = []
    for r in read_csv(B / "perspective/perspective.csv"):
        if not r["input"].startswith("docphoto"):
            rows.append({"input": r["input"], "result": r["result"]})
            continue
        t = json.loads((C / f"photo_doc/{r['input']}.truth.json").read_text())
        snap = cv2.imread(str(B / "perspective" / r["file"]))
        h, w = snap.shape[:2]
        src = cv2.imread(str(C / f"photo_doc/{r['input']}.jpg"))
        M = cv2.getPerspectiveTransform(np.float32(t["corners"]), np.float32([[0, 0], [w - 1, 0], [w - 1, h - 1], [0, h - 1]]))
        t0 = time.perf_counter()
        for _ in range(3):
            ocv = cv2.warpPerspective(src, M, (w, h), flags=cv2.INTER_LINEAR)
        ocv_ms = (time.perf_counter() - t0) * 1000 / 3
        cv2.imwrite(str(REF / f"opencv_{r['input']}.jpg"), ocv, [cv2.IMWRITE_JPEG_QUALITY, 92])
        flat = cv2.imread(str(C / f"photo_doc/{r['input']}_flat.png"))
        flat_r = cv2.resize(flat, (w, h), interpolation=cv2.INTER_AREA)
        g = lambda x: cv2.cvtColor(x, cv2.COLOR_BGR2GRAY)
        # residual corner error: ECC homography snap -> flat ground truth
        warp = np.eye(3, dtype=np.float32)
        try:
            _, warp = cv2.findTransformECC(g(flat_r).astype(np.float32), g(snap).astype(np.float32), warp,
                                           cv2.MOTION_HOMOGRAPHY, (cv2.TERM_CRITERIA_EPS | cv2.TERM_CRITERIA_COUNT, 200, 1e-6), None, 5)
            cs = np.float32([[0, 0], [w - 1, 0], [w - 1, h - 1], [0, h - 1]]).reshape(-1, 1, 2)
            moved = cv2.perspectiveTransform(cs, warp)
            corner_err = float(np.max(np.linalg.norm(moved - cs, axis=2)))
        except cv2.error:
            corner_err = None
        rows.append({"input": r["input"], "out_w": w, "out_h": h, "ssim_vs_opencv": round(ssim(g(ocv), g(snap)), 4),
                     "ssim_snap_vs_flat_truth": round(ssim(g(flat_r), g(snap)), 4),
                     "ssim_opencv_vs_flat_truth": round(ssim(g(flat_r), g(ocv)), 4),
                     "residual_corner_err_px": round(corner_err, 2) if corner_err is not None else "ECC failed",
                     "snap_ms": r["median_ms"], "opencv_ms": round(ocv_ms)})
    save_csv("21_perspective", "perspective_metrics", rows)


# ----------------------------------------------------- 14 signature + presets
def sig_metrics(clean: np.ndarray, gt: np.ndarray):
    ink = gt > 127
    paper = cv2.dilate(ink.astype(np.uint8), np.ones((15, 15), np.uint8)) == 0
    return {"paper_mean": round(float(clean[paper].mean()), 1), "paper_std": round(float(clean[paper].std()), 2),
            "ink_recall": round(float((clean[ink] < 128).mean()), 4), "false_ink_rate": round(float((clean[paper] < 128).mean()), 5)}


def sec_signature():
    print("[signature + presets]")
    rows = []
    for r in read_csv(B / "signature/signature.csv"):
        stem = r["input"]
        gt = np.asarray(Image.open(C / f"signature/{stem}_mask.png").convert("L"))
        ys, xs = np.nonzero(gt > 127)
        gtb = (xs.min(), ys.min(), xs.max() - xs.min() + 1, ys.max() - ys.min() + 1)
        orig = np.asarray(Image.open(C / f"signature/{stem}.jpg").convert("L"))
        clean = np.asarray(Image.open(B / "signature" / r["clean_file"]).convert("L"))

        def box_iou(a, b):
            ix = max(0, min(a[0] + a[2], b[0] + b[2]) - max(a[0], b[0]))
            iy = max(0, min(a[1] + a[3], b[1] + b[3]) - max(a[1], b[1]))
            return ix * iy / (a[2] * a[3] + b[2] * b[3] - ix * iy)
        sb = tuple(int(r[k]) for k in ("ink_x", "ink_y", "ink_w", "ink_h")) if r["ink_x"] else None
        rows.append({"input": stem, "tool": "original", **sig_metrics(orig, gt)})
        rows.append({"input": stem, "tool": "snapspec cleanDocument", **sig_metrics(clean, gt),
                     "crop_box_iou_vs_gt_ink": round(box_iou(sb, gtb), 4) if sb else "",
                     "gt_ink_inside_crop": bool(sb and sb[0] <= gtb[0] and sb[1] <= gtb[1] and sb[0] + sb[2] >= gtb[0] + gtb[2] and sb[1] + sb[3] >= gtb[1] + gtb[3]),
                     "out_bytes": r["out_bytes"], "out_px": f"{r['out_w']}x{r['out_h']}", "compliance_all_passed": r["compliance_all_passed"],
                     "ms": r["clean_ms"]})
        refp = REF / f"magick_lat_{stem}.png"
        _, ms = timed(["magick", C / f"signature/{stem}.jpg", "-colorspace", "Gray", "-lat", "60x60-8%", refp], runs=1)
        ref = np.asarray(Image.open(refp).convert("L"))
        trim = run(["magick", refp, "-negate", "-trim", "-format", "%w %h %X %Y", "info:"]).stdout.split()
        tb = (int(trim[2].lstrip("+")), int(trim[3].lstrip("+")), int(trim[0]), int(trim[1])) if len(trim) == 4 else None
        small = REF / f"magick_sig_{stem}.ppm"
        run(["magick", refp, "-trim", "-resize", "140x60", "-background", "white", "-gravity", "center", "-extent", "140x60", small])
        cj, q = cjpeg_at_size(small, 20 * 1024)
        rows.append({"input": stem, "tool": "magick -lat 60x60-8% (reference)", **sig_metrics(ref, gt),
                     "crop_box_iou_vs_gt_ink": round(box_iou(tb, gtb), 4) if tb else "",
                     "gt_ink_inside_crop": bool(tb and tb[0] <= gtb[0] and tb[1] <= gtb[1] and tb[0] + tb[2] >= gtb[0] + gtb[2] and tb[1] + tb[3] >= gtb[1] + gtb[3]),
                     "out_bytes": size(cj),
                     "out_px": "140x60", "ms": round(ms)})
    save_csv("22_signature", "signature_metrics", rows)
    pr = read_csv(B / "presets/presets.csv")
    save_csv("22_signature", "presets_compliance", pr)
    summ = [{"presets": len(pr), "all_passed": sum(r["all_passed"] == "true" for r in pr),
             "failed": "; ".join(f"{r['preset_id']}: {r['failed_checks']}" for r in pr if r["all_passed"] != "true")}]
    save_csv("22_signature", "presets_summary", summ)


# --------------------------------------------------- 15 robustness / perf / privacy
FRIENDLY = {"FileValidationException", "PdfToolException", "ShrinkException", "ConvertException", "PerspectiveException", "CutoutException", "FormatException"}


def sec_cross():
    print("[cross-cutting]")
    rows = []
    for f in ["robustness_pdf", "robustness_photo"]:
        for r in read_csv(B / f"robustness/{f}.csv"):
            clear = r["outcome"] == "error" and r["type"] in FRIENDLY and len(r["detail"]) > 15 and "Instance of" not in r["detail"]
            if len(r["detail"]) > 160:
                r["detail"] = r["detail"][:160] + "...(truncated)"
            rows.append({**r, "clear_message": clear if r["outcome"] == "error" else "", "hang": r["outcome"].startswith("HANG")})
    save_csv("30_cross", "robustness", rows)
    # reference timings
    perf = []
    d = TMP / "perf"
    d.mkdir(exist_ok=True)
    _, ms = timed(["qpdf", "--empty", "--pages"] + [C / "pdf/vec_5_a4.pdf"] * 4 + ["--", d / "m.pdf"])
    perf.append({"case": "merge_20pages", "reference": "qpdf", "median_ms": round(ms)})
    _, ms = timed(["qpdf", C / "pdf/vec_100_a4.pdf", "--pages", ".", "1-3,5,8-z", "--", d / "s.pdf"])
    perf.append({"case": "split_100 (1-3,5,8-)", "reference": "qpdf", "median_ms": round(ms)})
    _, ms = timed(["magick", C / "image/photo_12mp_plain.jpg", "-quality", 90, d / "c.jpg"])
    perf.append({"case": "convert_12mp_jpg", "reference": "magick", "median_ms": round(ms)})
    t0 = time.perf_counter()
    for i in range(10):
        run(["tesseract", C / f"scan/scan_5/page_0{i % 5 + 1}.jpg", "-", "-l", "eng"])
    perf.append({"case": "ocr_10page", "reference": "tesseract 5 (host)", "median_ms": round((time.perf_counter() - t0) * 1000)})
    save_csv("30_cross", "reference_perf", perf)
    # privacy: GPS / EXIF in every SnapSpec image output
    priv = []
    for p in sorted(B.glob("*/*.jpg")):
        if "_reference" in p.parts:
            continue
        tags = exif_tags(p)
        priv.append({"file": str(p.relative_to(B)), "gps": any(k.startswith("GPS") for k in tags),
                     "orientation": tags.get("Orientation", ""), "make": tags.get("Make", "")})
    save_csv("30_cross", "privacy_exif", priv)


def sec_face():
    print("[face guides]")
    man = json.loads((C / "manifest.json").read_text(encoding="utf-8"))
    rows = []
    devf = EV / "20_device/device_results.jsonl"
    for l in devf.read_text(encoding="utf-8").splitlines():
        d = json.loads(l)
        if d.get("kind") != "face":
            continue
        t = man[d["input"]]
        hh = t["chin"] - t["head_top"]
        row = {"input": d["input"], "faces": len(d.get("faces", [])), "true_top": t["head_top"], "true_chin": t["chin"]}
        if d.get("faces"):
            left, top, w, h = d["faces"][0]
            chin = top + h
            head_top = max(0, top - h * 0.28)  # headFromFaceBox, bounding-box path
            row.update({"guide_top": round(head_top, 1), "guide_chin": round(chin, 1),
                        "top_err_pct_of_head": round(abs(head_top - t["head_top"]) / hh * 100, 1),
                        "chin_err_pct_of_head": round(abs(chin - t["chin"]) / hh * 100, 1),
                        "centre_err_pct_of_width": round(abs(left + w / 2 - t["center_x"]) / t["size"][0] * 100, 2)})
            row["within_5pct"] = row["top_err_pct_of_head"] <= 5 and row["chin_err_pct_of_head"] <= 5
        rows.append(row)
    save_csv("17_id_photo", "face_guides_device", rows)


SECTIONS = {"face": sec_face, "compress": sec_compress, "merge": sec_merge, "render": sec_render, "images_to_pdf": sec_images_to_pdf,
            "stamp": sec_stamp, "unlock": sec_unlock, "ocr": sec_ocr, "id_photo": sec_id_photo, "convert": sec_convert,
            "cutout": sec_cutout, "perspective": sec_perspective, "signature": sec_signature, "cross": sec_cross}

if __name__ == "__main__":
    want = sys.argv[1:] or list(SECTIONS)
    for s in want:
        try:
            SECTIONS[s]()
        except Exception as e:  # keep going; record the failure
            import traceback
            traceback.print_exc()
            print(f"SECTION {s} FAILED: {e}")
    log = EV / "commands.log"
    with log.open("a", encoding="utf-8") as f:
        f.write(f"# run_post.py {' '.join(want)} @ {time.strftime('%Y-%m-%dT%H:%M:%S')}\n")
        f.write("\n".join(CMDLOG) + "\n")
    shutil.rmtree(TMP, ignore_errors=True)
