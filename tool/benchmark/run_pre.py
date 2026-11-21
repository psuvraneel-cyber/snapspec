"""Benchmark phase 1 (before the Dart harness): reference inputs.

python -P tool/benchmark/run_pre.py   (source tool/benchmark/env.sh first)

* Tesseract 5 line boxes for scan_5 pages -> build/benchmark/ocr/tesseract_lines_scan_5.json
  (fed to SearchablePdf.build so the PDF builder is measured independently of ML Kit)
* rembg (u2net, local) masks for the cut-out composites -> build/benchmark/cutout/rembg_masks/
"""
import csv
import io
import json
import subprocess
import time
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
C = REPO / "tool/benchmark/corpus"
B = REPO / "build/benchmark"


def tesseract_lines():
    out = []
    (B / "ocr").mkdir(parents=True, exist_ok=True)
    for img in sorted((C / "scan/scan_5").glob("page_*.jpg")):
        tsv = subprocess.run(["tesseract", str(img), "-", "-l", "eng", "tsv"], capture_output=True, text=True,
                             encoding="utf-8").stdout
        rows = list(csv.DictReader(io.StringIO(tsv), delimiter="\t", quoting=csv.QUOTE_NONE))
        lines = {}
        for r in rows:
            if r["level"] != "5" or not r["text"].strip():
                continue
            k = (r["block_num"], r["par_num"], r["line_num"])
            l, t, w, h = (int(r[x]) for x in ("left", "top", "width", "height"))
            if k not in lines:
                lines[k] = {"words": [], "l": l, "t": t, "r": l + w, "b": t + h}
            e = lines[k]
            e["words"].append(r["text"])
            e["l"], e["t"] = min(e["l"], l), min(e["t"], t)
            e["r"], e["b"] = max(e["r"], l + w), max(e["b"], t + h)
        out.append({"image": img.relative_to(C).as_posix(), "lines": [
            {"text": " ".join(e["words"]), "left": e["l"], "top": e["t"], "width": e["r"] - e["l"],
             "height": e["b"] - e["t"]} for e in lines.values()]})
    (B / "ocr/tesseract_lines_scan_5.json").write_text(json.dumps(out, indent=1))
    print("tesseract lines:", sum(len(p["lines"]) for p in out))


def rembg_masks():
    from rembg import new_session, remove
    from PIL import Image
    d = B / "cutout/rembg_masks"
    d.mkdir(parents=True, exist_ok=True)
    sess = new_session("u2net")
    times = []
    for f in sorted((C / "cutout").glob("composite_*[!k].jpg")):
        im = Image.open(f).convert("RGB")
        t = time.perf_counter()
        m = remove(im, session=sess, only_mask=True)
        times.append(time.perf_counter() - t)
        m.save(d / f"{f.stem}_rembg.png")
    (d / "timing.json").write_text(json.dumps({"model": "u2net", "seconds": times}))
    print("rembg masks:", len(times))


if __name__ == "__main__":
    tesseract_lines()
    rembg_masks()
