"""Generates the SnapSpec benchmark corpus (all synthetic, deterministic).

Run from anywhere with:  python -P tool/benchmark/make_corpus.py
(-P keeps the repo's coverage/ folder from shadowing Python modules.)

Writes tool/benchmark/corpus/** plus corpus/manifest.json describing how
every file was made and its ground truth. Encrypted PDFs use pikepdf
(libqpdf). The PDF/A and HEIC files need Ghostscript / ImageMagick and are
skipped (recorded in the manifest) when those tools are missing.
"""
from __future__ import annotations

import io
import json
import math
import os
import random
import shutil
import subprocess
import sys
from pathlib import Path

import cv2
import numpy as np
import pikepdf
import img2pdf
from PIL import Image, ImageDraw, ImageFilter, ImageFont
from reportlab.lib.pagesizes import A4, letter
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.pdfgen import canvas

ROOT = Path(__file__).resolve().parent
OUT = ROOT / "corpus"
FONTS = Path(os.environ.get("WINDIR", "C:/Windows")) / "Fonts"
SANS = str(FONTS / "arial.ttf")
manifest: dict[str, dict] = {}

WORDS = (
    "form portal upload limit photo scan page office visa passport letter "
    "address number account record student exam result notice signature "
    "document applicant identity proof bank river garden window market "
    "station winter summer orange purple silver table chair simple quick "
    "careful honest public private secure local device memory paper ink"
).split()


def note(path: Path, **info) -> None:
    manifest[path.relative_to(OUT).as_posix()] = info


def page_lines(seed: int, n: int = 12) -> list[str]:
    r = random.Random(seed)
    return [" ".join(r.choice(WORDS) for _ in range(9)).capitalize() + "." for _ in range(n)]


# ---------------------------------------------------------------- vector PDFs
def vector_pdf(pages: int, size, name: str) -> Path:
    p = OUT / "pdf" / name
    c = canvas.Canvas(str(p), pagesize=size)
    c.setTitle(f"SnapSpec benchmark {pages} pages")
    c.setAuthor("Benchmark Generator")
    truth = []
    for i in range(pages):
        lines = [f"Benchmark page {i + 1} of {pages}"] + page_lines(1000 * pages + i)
        truth.append(lines)
        c.setFont("Helvetica-Bold", 18)
        c.drawString(72, size[1] - 72, lines[0])
        c.setFont("Helvetica", 11)
        for j, line in enumerate(lines[1:]):
            c.drawString(72, size[1] - 110 - j * 18, line)
        c.showPage()
    c.save()
    (p.with_suffix(".truth.json")).write_text(json.dumps(truth, indent=1))
    note(p, kind="vector", pages=pages, size=("A4" if size == A4 else "Letter"),
         generator="reportlab", truth=p.with_suffix(".truth.json").name)
    return p


def rich_pdf() -> Path:
    p = OUT / "pdf" / "rich_features.pdf"
    c = canvas.Canvas(str(p), pagesize=A4)
    c.setTitle("Rich Features Title")
    c.setAuthor("Rich Features Author")
    c.setSubject("SECRET-METADATA-SUBJECT")
    for i in range(3):
        c.bookmarkPage(f"p{i}")
        c.addOutlineEntry(f"Chapter {i + 1}", f"p{i}", level=0)
        c.setFont("Helvetica", 14)
        c.drawString(72, 760, f"Rich page {i + 1} CONFIDENTIAL-{1000 + i}")
        c.drawString(72, 700, "Visit example.org")
        c.linkURL("https://example.org/", (72, 695, 200, 715), relative=0)
        c.linkAbsolute("to chapter 1", "p0", (72, 640, 200, 660))
        c.drawString(72, 645, "Go to chapter 1")
        c.textAnnotation(f"Sticky note {i + 1}", Rect=(300, 700, 340, 740))
        if i == 0:
            c.acroForm.textfield(name="full_name", tooltip="Full name", x=72, y=500,
                                 width=250, height=24, value="Jane Sample")
            c.acroForm.checkbox(name="agree", x=72, y=460, size=18, checked=True)
        c.showPage()
    c.save()
    note(p, kind="rich", pages=3, has=["outline(3)", "URI link", "GoTo link",
                                      "text annotation", "AcroForm(2 fields)", "Title/Author/Subject"],
         generator="reportlab")
    return p


def fonts_pdf() -> Path:
    p = OUT / "pdf" / "fonts_embedded.pdf"
    pdfmetrics.registerFont(TTFont("ArialEmb", SANS))
    cjk = None
    for f, idx in (("msyh.ttc", 0), ("simsun.ttc", 0), ("msgothic.ttc", 0)):
        if (FONTS / f).exists():
            try:
                pdfmetrics.registerFont(TTFont("CJKEmb", str(FONTS / f), subfontIndex=idx))
                cjk = f
                break
            except Exception:
                continue
    c = canvas.Canvas(str(p), pagesize=A4)
    c.setFont("ArialEmb", 20)
    latin = "Café über 100 € – naïve façade"
    c.drawString(72, 760, latin)
    cjk_text = "中文字体测试 日本語"
    if cjk:
        c.setFont("CJKEmb", 20)
        c.drawString(72, 720, cjk_text)
    c.showPage()
    c.save()
    note(p, kind="fonts", latin=latin, cjk=cjk_text if cjk else None, cjk_font=cjk,
         generator="reportlab TTF subset embedding")
    return p


# --------------------------------------------------------------- scanned PDFs
def scan_page(lines: list[str], seed: int, dpi: int = 300) -> Image.Image:
    r = np.random.default_rng(seed)
    w, h = int(8.27 * dpi), int(11.69 * dpi)
    # grey/shadowed background: radial falloff + a side shadow
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    bg = 225 - 35 * ((xx - w * 0.3) ** 2 + (yy - h * 0.2) ** 2) / (w * w + h * h)
    bg -= 30 * np.clip((xx - w * 0.8) / (w * 0.2), 0, 1)
    im = Image.fromarray(np.clip(bg, 0, 255).astype(np.uint8)).convert("RGB")
    d = ImageDraw.Draw(im)
    big = ImageFont.truetype(SANS, int(18 / 72 * dpi))
    small = ImageFont.truetype(SANS, int(11 / 72 * dpi))
    d.text((dpi, dpi), lines[0], font=big, fill=(25, 25, 30))
    for j, line in enumerate(lines[1:]):
        d.text((dpi, int(dpi * 1.55 + j * 18 / 72 * dpi)), line, font=small, fill=(30, 30, 35))
    im = im.rotate(0.6, resample=Image.BICUBIC, fillcolor=(200, 200, 200))
    im = im.filter(ImageFilter.GaussianBlur(1.1))
    a = np.asarray(im).astype(np.int16) + r.normal(0, 7, (h, w, 1)).astype(np.int16)
    im = Image.fromarray(np.clip(a, 0, 255).astype(np.uint8))
    buf = io.BytesIO()
    im.save(buf, "JPEG", quality=55)  # JPEG artefacts
    return Image.open(io.BytesIO(buf.getvalue()))


def scanned_pdf(pages: int) -> Path:
    d = OUT / "scan" / f"scan_{pages}"
    d.mkdir(parents=True, exist_ok=True)
    truth, jpgs = [], []
    for i in range(pages):
        lines = [f"Scanned page {i + 1} of {pages}"] + page_lines(5000 * pages + i)
        truth.append(lines)
        im = scan_page(lines, i)
        f = d / f"page_{i + 1:02d}.jpg"
        im.save(f, "JPEG", quality=80, dpi=(300, 300))
        jpgs.append(str(f))
    p = OUT / "pdf" / f"scan_{pages}.pdf"
    p.write_bytes(img2pdf.convert(jpgs))
    p.with_suffix(".truth.json").write_text(json.dumps(truth, indent=1))
    note(p, kind="scanned", pages=pages, dpi=300, degradations=[
        "radial+side shadow", "0.6deg skew", "gaussian blur 1.1", "noise sd 7", "JPEG q55 then q80"],
         truth=p.with_suffix(".truth.json").name, generator="PIL+img2pdf")
    return p


# ------------------------------------------------------------- encrypted PDFs
def encrypted(src: Path) -> None:
    variants = {
        "enc_rc4_40.pdf": pikepdf.Encryption(user="user123", owner="owner123", R=2, aes=False, metadata=False),
        "enc_rc4_128.pdf": pikepdf.Encryption(user="user123", owner="owner123", R=3, aes=False, metadata=False),
        "enc_aes_128.pdf": pikepdf.Encryption(user="user123", owner="owner123", R=4, aes=True),
        "enc_aes_256.pdf": pikepdf.Encryption(user="user123", owner="owner123", R=6, aes=True),
        "enc_owner_only.pdf": pikepdf.Encryption(user="", owner="owner123", R=6, aes=True,
                                                 allow=pikepdf.Permissions(print_lowres=False, print_highres=False)),
    }
    for name, enc in variants.items():
        with pikepdf.open(src) as pdf:
            p = OUT / "pdf" / "enc" / name
            pdf.save(p, encryption=enc)
        note(p, kind="encrypted", source=src.name, user_password=enc.user, R=enc.R,
             aes=getattr(enc, "aes", None), generator=f"pikepdf {pikepdf.__version__} / libqpdf {pikepdf.__libqpdf_version__}")


# --------------------------------------------------------------- damaged PDFs
def damaged(src: Path, jpeg: Path) -> None:
    raw = src.read_bytes()
    d = OUT / "pdf" / "damaged"
    (d / "truncated.pdf").write_bytes(raw[: int(len(raw) * 0.55)])
    note(d / "truncated.pdf", kind="damaged", how="first 55% of " + src.name)
    i = raw.rfind(b"xref")
    broken = bytearray(raw)
    # overwrite every xref offset digit run after 'xref' with zeros
    j = i + 4
    while j < len(broken) and broken[j:j + 7] != b"trailer":
        if 48 <= broken[j] <= 57:
            broken[j] = 57  # '9' -> offsets point past EOF
        j += 1
    (d / "broken_xref.pdf").write_bytes(bytes(broken))
    note(d / "broken_xref.pdf", kind="damaged", how="xref table digits overwritten with 9s")
    pdf = pikepdf.new()
    pdf.save(d / "zero_pages.pdf")
    note(d / "zero_pages.pdf", kind="damaged", how="pikepdf.new() with no pages")
    shutil.copy(jpeg, d / "jpeg_renamed.pdf")
    note(d / "jpeg_renamed.pdf", kind="damaged", how="JPEG file renamed to .pdf")


# ---------------------------------------------------------- photos of documents
def table_texture(w: int, h: int, seed: int) -> np.ndarray:
    r = np.random.default_rng(seed)
    base = np.zeros((h, w, 3), np.float32)
    base[:] = (60, 95, 140)  # BGR wood-ish
    grain = cv2.resize(r.normal(0, 1, (h // 40 + 1, 8)).astype(np.float32), (w, h), interpolation=cv2.INTER_CUBIC)
    base += grain[..., None] * 18
    base += r.normal(0, 6, (h, w, 1)).astype(np.float32)
    return base


def doc_photo(seed: int, corners: list[tuple[float, float]], w=4000, h=3000) -> Path:
    lines = [f"Photographed page {seed}"] + page_lines(9000 + seed, 14)
    page = Image.new("RGB", (1240, 1754), (245, 245, 240))
    d = ImageDraw.Draw(page)
    d.text((100, 100), lines[0], font=ImageFont.truetype(SANS, 46), fill=(20, 20, 20))
    f = ImageFont.truetype(SANS, 30)
    for j, line in enumerate(lines[1:]):
        d.text((100, 200 + j * 46), line, font=f, fill=(25, 25, 25))
    page.save(OUT / "photo_doc" / f"docphoto_{seed}_flat.png")
    pg = cv2.cvtColor(np.asarray(page), cv2.COLOR_RGB2BGR).astype(np.float32)
    src = np.float32([[0, 0], [1239, 0], [1239, 1753], [0, 1753]])
    dst = np.float32(corners)
    M = cv2.getPerspectiveTransform(src, dst)
    warped = cv2.warpPerspective(pg, M, (w, h), flags=cv2.INTER_LINEAR)
    mask = cv2.warpPerspective(np.ones((1754, 1240), np.float32), M, (w, h))
    out = table_texture(w, h, seed) * (1 - mask[..., None]) + warped * mask[..., None]
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    light = 1.05 - 0.35 * (xx / w) * (yy / h)  # uneven lighting
    out = np.clip(out * light[..., None], 0, 255).astype(np.uint8)
    p = OUT / "photo_doc" / f"docphoto_{seed}.jpg"
    cv2.imwrite(str(p), out, [cv2.IMWRITE_JPEG_QUALITY, 92])
    p.with_suffix(".truth.json").write_text(json.dumps({"corners": corners, "lines": lines}))
    note(p, kind="doc_photo", size=[w, h], corners_tl_tr_br_bl=corners, generator="OpenCV warpPerspective",
         flat_page=f"docphoto_{seed}_flat.png", truth=p.with_suffix(".truth.json").name)
    return p


# ------------------------------------------------------------------ signatures
def signature(seed: int, w=3000, h=2000) -> Path:
    r = random.Random(seed)
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    paper = 175 - 45 * (xx / w) - 25 * ((yy - h / 2) / h) ** 2 + np.random.default_rng(seed).normal(0, 4, (h, w))
    im = Image.fromarray(np.clip(paper, 0, 255).astype(np.uint8)).convert("RGB")
    mask = Image.new("L", (w, h), 0)
    d, dm = ImageDraw.Draw(im), ImageDraw.Draw(mask)
    x = 700
    for _ in range(5):
        pts = []
        for k in range(40):
            t = k / 39
            pts.append((x + t * 380 + 60 * math.sin(t * 9 + r.random()), 1000 + 220 * math.sin(t * 6 + r.random() * 3)))
        width = r.randint(7, 11)
        d.line(pts, fill=(20, 22, 60), width=width, joint="curve")
        dm.line(pts, fill=255, width=width, joint="curve")
        x += 320
    im = im.filter(ImageFilter.GaussianBlur(0.8))
    p = OUT / "signature" / f"signature_{seed}.jpg"
    im.save(p, "JPEG", quality=90)
    mask.save(p.with_name(p.stem + "_mask.png"))
    note(p, kind="signature", size=[w, h], ink_mask=p.stem + "_mask.png", generator="PIL strokes on shaded grey paper")
    return p


# ------------------------------------------------------------ conversion images
def procedural_photo(w: int, h: int, seed: int) -> np.ndarray:
    r = np.random.default_rng(seed)
    out = np.zeros((h, w, 3), np.float32)
    for octave, amp in ((8, 70), (32, 35), (128, 18), (512, 8)):
        n = r.normal(0, 1, (octave * h // w + 2, octave + 2, 3)).astype(np.float32)
        out += cv2.resize(n, (w, h), interpolation=cv2.INTER_CUBIC) * amp
    out += 128
    im = Image.fromarray(np.clip(out, 0, 255).astype(np.uint8))
    d = ImageDraw.Draw(im)
    pr = random.Random(seed)
    for _ in range(40):
        x, y = pr.randrange(w), pr.randrange(h)
        s = pr.randrange(w // 40, w // 8)
        d.ellipse((x, y, x + s, y + s), fill=tuple(pr.randrange(256) for _ in range(3)))
    d.text((w * 0.05, h * 0.85), "Fine detail 0123456789 ABCDEFG", font=ImageFont.truetype(SANS, h // 30), fill=(255, 255, 255))
    return np.asarray(im)


def colour_chart(w=1200, h=800) -> np.ndarray:
    # 6x4 patches spanning hue/saturation/greys (sRGB values recorded)
    patches = []
    for i in range(24):
        if i < 18:
            hue = i * 20
            c = cv2.cvtColor(np.uint8([[[hue / 2, 200 if i % 2 else 120, 220 if i % 3 else 150]]]), cv2.COLOR_HSV2RGB)[0, 0]
        else:
            v = int((i - 18) * 255 / 5)
            c = np.array([v, v, v], np.uint8)
        patches.append(c.tolist())
    im = np.zeros((h, w, 3), np.uint8)
    pw, ph = w // 6, h // 4
    for i, c in enumerate(patches):
        x, y = (i % 6) * pw, (i // 6) * ph
        im[y:y + ph, x:x + pw] = c
    return im, patches


def exif_bytes_orient6_gps() -> bytes:
    ex = Image.Exif()
    ex[0x0112] = 6  # Orientation: rotate 90 CW
    ex[0x010F] = "BenchmarkCam"
    ex[0x0110] = "Synthetic-1"
    gps = {1: "N", 2: (51.0, 30.0, 12.0), 3: "W", 4: (0.0, 7.0, 39.0), 0: b"\x02\x02\x00\x00"}
    ex.get_ifd(0x8825).update(gps)
    return ex.tobytes()


def conversion_images() -> None:
    d = OUT / "image"
    big = procedural_photo(4000, 3000, 7)
    p = d / "photo_12mp_exif6_gps.jpg"
    Image.fromarray(big).save(p, "JPEG", quality=92, exif=exif_bytes_orient6_gps())
    note(p, kind="convert", size=[4000, 3000], exif={"Orientation": 6, "GPS": "51°30'12\"N 0°7'39\"W", "Make": "BenchmarkCam"},
         displayed_size=[3000, 4000])
    p = d / "photo_12mp_plain.jpg"
    Image.fromarray(big).save(p, "JPEG", quality=92)
    note(p, kind="convert", size=[4000, 3000], exif=None)
    p = d / "png16.png"
    cv2.imwrite(str(p), cv2.cvtColor((procedural_photo(1600, 1200, 8).astype(np.uint16) * 257), cv2.COLOR_RGB2BGR))
    note(p, kind="convert", size=[1600, 1200], bit_depth=16)
    alpha = np.zeros((900, 1200), np.uint8)
    cv2.circle(alpha, (600, 450), 350, 255, -1)
    rgba = np.dstack([procedural_photo(1200, 900, 9), alpha])
    p = d / "transparent.png"
    Image.fromarray(rgba, "RGBA").save(p)
    note(p, kind="convert", size=[1200, 900], alpha="opaque circle r=350 at centre, rest fully transparent")
    chart, patches = colour_chart()
    Image.fromarray(chart).save(d / "chart_srgb.png")
    note(d / "chart_srgb.png", kind="convert", chart_patches_srgb=patches, layout="6x4 patches 200x200")
    Image.fromarray(chart).convert("CMYK").save(d / "chart_cmyk.jpg", "JPEG", quality=95)
    note(d / "chart_cmyk.jpg", kind="convert", colour="CMYK JPEG from chart_srgb via PIL naive conversion (Adobe APP14)",
         chart_patches_srgb=patches)
    Image.fromarray(procedural_photo(2000, 1500, 10)).save(d / "progressive.jpg", "JPEG", quality=90, progressive=True)
    note(d / "progressive.jpg", kind="convert", size=[2000, 1500], progressive=True)
    Image.fromarray(procedural_photo(1600, 1200, 11)).save(d / "photo.webp", "WEBP", quality=85)
    note(d / "photo.webp", kind="convert", size=[1600, 1200])
    Image.fromarray(procedural_photo(800, 600, 12)).convert("P", palette=Image.ADAPTIVE).save(d / "photo.gif")
    note(d / "photo.gif", kind="convert", size=[800, 600])
    magick = shutil.which("magick")
    heic = d / "photo.heic"
    if magick:
        res = subprocess.run([magick, str(d / "progressive.jpg"), str(heic)], capture_output=True, text=True)
        ok = res.returncode == 0 and heic.exists() and "no encode delegate" not in res.stderr
        if not ok:
            heic.unlink(missing_ok=True)
            manifest["image/photo.heic"] = {"kind": "convert", "skipped": "ImageMagick build has no HEIC encoder", "stderr": res.stderr[-200:]}
        else:
            note(heic, kind="convert", generator="ImageMagick")
    else:
        manifest["image/photo.heic"] = {"kind": "convert", "skipped": "ImageMagick unavailable"}
    manifest["image/display_p3"] = {"kind": "convert", "skipped": "no Display-P3 ICC profile generator available offline; P3 handling Not verified"}


# ------------------------------------------------------------ cut-out composites
def cutout_composites(n=10) -> None:
    d = OUT / "cutout"
    for i in range(n):
        r = random.Random(100 + i)
        w, h = 1200, 1600
        bg = procedural_photo(w, h, 200 + i).copy()
        stripes = (np.indices((h, w))[1] // 30 % 2 == 0)
        bg[stripes] = (bg[stripes] * 0.6).astype(np.uint8)  # busy background
        mask = Image.new("L", (w, h), 0)
        dm = ImageDraw.Draw(mask)
        kind = ["bottle", "mug", "figure", "box", "lamp"][i % 5]
        cx = w // 2 + r.randint(-150, 150)
        if kind == "bottle":
            dm.rounded_rectangle((cx - 170, 600, cx + 170, 1450), 60, fill=255)
            dm.rectangle((cx - 60, 380, cx + 60, 620), fill=255)
        elif kind == "mug":
            dm.rounded_rectangle((cx - 260, 700, cx + 200, 1300), 40, fill=255)
            dm.ellipse((cx + 140, 820, cx + 360, 1150), fill=255)
            dm.ellipse((cx + 200, 900, cx + 290, 1070), fill=0)
        elif kind == "figure":
            dm.ellipse((cx - 150, 300, cx + 150, 650), fill=255)
            dm.rounded_rectangle((cx - 330, 650, cx + 330, 1600), 140, fill=255)
        elif kind == "box":
            dm.polygon([(cx - 300, 750), (cx, 600), (cx + 300, 750), (cx + 300, 1350), (cx, 1500), (cx - 300, 1350)], fill=255)
        else:
            dm.polygon([(cx - 250, 500), (cx + 250, 500), (cx + 120, 300), (cx - 120, 300)], fill=255)
            dm.rectangle((cx - 25, 500, cx + 25, 1350), fill=255)
            dm.ellipse((cx - 200, 1300, cx + 200, 1420), fill=255)
        m = np.asarray(mask) > 127
        subj = np.zeros((h, w, 3), np.uint8)
        col = np.array([r.randrange(40, 220) for _ in range(3)], np.uint8)
        yy = np.linspace(0.75, 1.15, h)[:, None, None]
        subj[:] = np.clip(col[None, None, :] * yy, 0, 255).astype(np.uint8)
        comp = np.where(m[..., None], subj, bg)
        p = d / f"composite_{i:02d}_{kind}.jpg"
        Image.fromarray(comp).save(p, "JPEG", quality=92)
        mask.point(lambda v: 255 if v > 127 else 0).save(p.with_name(p.stem + "_mask.png"))
        note(p, kind="cutout", subject=kind, size=[w, h], gt_mask=p.stem + "_mask.png")


# ------------------------------------------------------------- passport portraits
def portrait(name: str, head_top: float, head_h: float, cx_off: float, wall, busy=False, w=1200, h=1600) -> Path:
    im = Image.new("RGB", (w, h), wall)
    d = ImageDraw.Draw(im)
    if busy:
        for x in range(0, w, 40):
            d.rectangle((x, 0, x + 20, h), fill=(30, 90, 30))
    cx = w / 2 + cx_off
    r = w * 0.32
    d.ellipse((cx - r, h * 0.95 - r, cx + r, h * 0.95 + r), fill=(40, 60, 120))
    cy, ry, rx = head_top + head_h / 2, head_h / 2, head_h * 0.37
    for y in range(math.ceil(head_top), math.floor(head_top + head_h)):
        t = (y + 0.5 - cy) / ry
        if abs(t) >= 1:
            continue
        half = round(rx * math.sqrt(1 - t * t))
        d.line((cx - half, y, cx + half, y), fill=(170, 120, 95))
    # eyes/mouth so the face region has detail for the pixel-diff test
    d.ellipse((cx - rx * 0.5 - 18, cy - 40, cx - rx * 0.5 + 18, cy - 10), fill=(40, 30, 30))
    d.ellipse((cx + rx * 0.5 - 18, cy - 40, cx + rx * 0.5 + 18, cy - 10), fill=(40, 30, 30))
    d.line((cx - 50, cy + ry * 0.45, cx + 50, cy + ry * 0.45), fill=(120, 40, 40), width=8)
    p = OUT / "portrait" / f"{name}.jpg"
    im.save(p, "JPEG", quality=92)
    note(p, kind="portrait", head_top=head_top, chin=head_top + head_h, center_x=cx, size=[w, h],
         wall=wall, busy=busy, generator="PIL synthetic ellipse head (not a real person)")
    return p


def portraits() -> None:
    cases = [
        ("p_small_light", 470, 420, 0, (235, 235, 235)),
        ("p_medium_light", 420, 520, 0, (235, 235, 235)),
        ("p_large_light", 360, 640, 0, (235, 235, 235)),
        ("p_offset_left", 420, 520, -120, (235, 235, 235)),
        ("p_offset_right", 420, 520, 120, (235, 235, 235)),
        ("p_high", 250, 520, 0, (235, 235, 235)),
        ("p_dark_bg", 420, 520, 0, (70, 70, 80)),
        ("p_busy_bg", 420, 520, 0, (235, 235, 235), True),
        ("p_toobig", 150, 1100, 0, (235, 235, 235)),
    ]
    for c in cases:
        portrait(*c)


# ---------------------------------------------------------------- OCR images
def ocr_phone_text(pt: int, seed: int) -> Path:
    lines = page_lines(7000 + pt, 10)
    dpi = 300
    px = int(pt / 72 * dpi)
    page = Image.new("RGB", (2480, 120 + len(lines) * int(px * 1.6) + 120), (240, 238, 232))
    d = ImageDraw.Draw(page)
    f = ImageFont.truetype(SANS, px)
    for j, line in enumerate(lines):
        d.text((120, 120 + j * int(px * 1.6)), line, font=f, fill=(25, 25, 25))
    a = cv2.cvtColor(np.asarray(page), cv2.COLOR_RGB2BGR)
    h, w = a.shape[:2]
    src = np.float32([[0, 0], [w, 0], [w, h], [0, h]])
    dst = np.float32([[w * 0.03, h * 0.02], [w * 0.97, 0], [w, h], [0, h * 0.98]])
    a = cv2.warpPerspective(a, cv2.getPerspectiveTransform(src, dst), (w, h), borderValue=(90, 110, 130))
    a = cv2.GaussianBlur(a, (0, 0), 1.0)
    a = np.clip(a.astype(np.int16) + np.random.default_rng(seed).normal(0, 6, a.shape).astype(np.int16), 0, 255).astype(np.uint8)
    a = cv2.resize(a, (w * 3 // 5, h * 3 // 5), interpolation=cv2.INTER_AREA)  # ~180 dpi like a phone
    p = OUT / "ocr" / f"phone_{pt}pt.jpg"
    cv2.imwrite(str(p), a, [cv2.IMWRITE_JPEG_QUALITY, 85])
    p.with_suffix(".txt").write_text("\n".join(lines))
    note(p, kind="ocr", font_pt=pt, effective_dpi=180, truth=p.with_suffix(".txt").name)
    return p


def pdfa() -> None:
    gs = shutil.which("gswin64c")
    p = OUT / "pdf" / "pdfa_1b.pdf"
    if not gs:
        manifest["pdf/pdfa_1b.pdf"] = {"kind": "pdfa", "skipped": "Ghostscript unavailable"}
        return
    res = subprocess.run([gs, "-q", "-dPDFA=1", "-dBATCH", "-dNOPAUSE", "-dNOOUTERSAVE", "-dPDFACompatibilityPolicy=1",
                          "-sColorConversionStrategy=RGB", "-sDEVICE=pdfwrite", f"-sOutputFile={p}",
                          str(OUT / "pdf" / "vec_5_a4.pdf")], capture_output=True, text=True)
    note(p, kind="pdfa", generator="Ghostscript -dPDFA=1 (PDF/A-1b claimed, not veraPDF validated)",
         ok=res.returncode == 0, stderr=res.stderr[-300:])


def mixed_pdf() -> None:
    """Text + every awkward kind of picture, to test compression that keeps
    the PDF structure (see PdfCompressor)."""
    from reportlab.lib.utils import ImageReader
    d = OUT / "pdf"
    tmp = OUT / "image" / "_mixed"
    tmp.mkdir(parents=True, exist_ok=True)
    photo = Image.fromarray(procedural_photo(2400, 1800, 21))
    photo.save(tmp / "photo.png")  # lossless -> Flate in the PDF
    logo = Image.new("RGBA", (600, 600), (0, 0, 0, 0))
    ImageDraw.Draw(logo).ellipse((50, 50, 550, 550), fill=(200, 30, 30, 255))
    logo.save(tmp / "logo_alpha.png")
    small = Image.fromarray(procedural_photo(300, 120, 22))
    small.save(tmp / "shared_logo.png")
    Image.fromarray(procedural_photo(1600, 1200, 23)).convert("CMYK").save(tmp / "cmyk.jpg", quality=95)
    Image.fromarray(procedural_photo(1600, 1000, 24)).save(tmp / "rotated.jpg", quality=95)
    bw = Image.new("1", (1700, 2200), 1)
    ImageDraw.Draw(bw).text((100, 100), "FAX STYLE 1-BIT PAGE", fill=0, font=ImageFont.truetype(SANS, 120))
    bw.save(tmp / "bilevel.png")
    Image.fromarray(procedural_photo(800, 600, 25)).save(tmp / "inline.png")
    Image.fromarray(procedural_photo(1400, 1000, 26)).save(tmp / "inform.jpg", quality=95)

    p = d / "mixed.pdf"
    c = canvas.Canvas(str(p), pagesize=A4)
    c.setTitle("Mixed Title")
    c.setAuthor("Mixed Author")
    texts = []
    def head(i, txt):
        c.bookmarkPage(f"m{i}")
        c.addOutlineEntry(f"Mixed {i + 1}", f"m{i}", level=0)
        c.setFont("Helvetica", 14)
        line = f"Mixed page {i + 1}: {txt}"
        c.drawString(60, 800, line)
        texts.append(line)
        c.drawImage(str(tmp / "shared_logo.png"), 460, 790, width=90, height=36)  # same picture on every page
    # 1: big lossless photo + vector + link + form field
    head(0, "lossless photo, vector shapes, link, form field")
    c.drawImage(str(tmp / "photo.png"), 60, 380, width=360, height=270)  # ~480 dpi
    c.setFillColorRGB(0.1, 0.4, 0.8)
    c.rect(440, 380, 100, 270, fill=1)
    c.setFillColorRGB(0, 0, 0)
    c.linkURL("https://example.org/mixed", (60, 340, 300, 360), relative=0)
    c.drawString(60, 345, "Link to example.org")
    c.acroForm.textfield(name="mixed_name", x=60, y=290, width=200, height=22, value="Sam")
    c.showPage()
    # 2: transparent logo + CMYK photo + rotated photo + sticky note
    head(1, "transparent logo, CMYK photo, rotated photo")
    c.drawImage(str(tmp / "logo_alpha.png"), 60, 520, width=200, height=200, mask="auto")
    c.drawImage(str(tmp / "cmyk.jpg"), 300, 520, width=240, height=180)
    c.saveState()
    c.translate(300, 150)
    c.rotate(30)
    c.drawImage(str(tmp / "rotated.jpg"), 0, 0, width=240, height=150)
    c.restoreState()
    c.textAnnotation("Sticky on mixed page 2", Rect=(60, 400, 90, 430))
    c.showPage()
    # 3: 1-bit page image + inline image
    head(2, "one-bit image and inline image")
    c.drawImage(str(tmp / "bilevel.png"), 60, 300, width=340, height=440)
    c.drawInlineImage(str(tmp / "inline.png"), 420, 500, width=120, height=90)
    c.showPage()
    # 4: picture inside a form XObject
    head(3, "picture inside a form XObject")
    c.beginForm("pictureForm")
    c.drawImage(str(tmp / "inform.jpg"), 0, 0, width=280, height=200)
    c.endForm()
    c.doForm("pictureForm")
    c.showPage()
    c.save()
    p.with_suffix(".truth.json").write_text(json.dumps(texts))
    note(p, kind="mixed", pages=4, generator="reportlab",
         contents=["shared logo on every page", "p1 lossless 2400x1800 photo (~480dpi) + vector + link + AcroForm",
                   "p2 RGBA logo (SMask), CMYK JPEG, rotated JPEG, text annotation",
                   "p3 1-bit image 1700x2200 + inline image", "p4 JPEG inside a form XObject"])


def main() -> None:
    if OUT.exists():
        shutil.rmtree(OUT)
    for sub in ["pdf/enc", "pdf/damaged", "scan", "photo_doc", "signature", "image", "cutout", "portrait", "ocr"]:
        (OUT / sub).mkdir(parents=True, exist_ok=True)
    for n in (1, 5, 20, 100):
        vector_pdf(n, A4, f"vec_{n}_a4.pdf")
        vector_pdf(n, letter, f"vec_{n}_letter.pdf")
    rich_pdf()
    fonts_pdf()
    pdfa()
    mixed_pdf()
    scanned_pdf(5)
    scanned_pdf(20)
    encrypted(OUT / "pdf" / "vec_5_a4.pdf")
    doc_photo(1, [(900, 520), (3050, 700), (3250, 2750), (700, 2600)])
    doc_photo(2, [(1200, 300), (2900, 380), (2800, 2800), (1000, 2700)])
    doc_photo(3, [(600, 700), (3300, 400), (3500, 2500), (500, 2850)])
    for s in (1, 2, 3):
        signature(s)
    conversion_images()
    damaged(OUT / "pdf" / "vec_5_a4.pdf", OUT / "image" / "progressive.jpg")
    cutout_composites()
    portraits()
    for pt in (8, 11, 16):
        ocr_phone_text(pt, pt)
    (OUT / "manifest.json").write_text(json.dumps(manifest, indent=1, ensure_ascii=False))
    print(f"wrote {len(manifest)} entries to {OUT}")


if __name__ == "__main__":
    sys.exit(main())
