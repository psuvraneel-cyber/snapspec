"""Tiny adb UI driver for release checks on the emulator.

python -P tool/benchmark/adb_ui.py <cmd> [args]
  dump                      -> visible texts / content-descs with centres ("C" = clickable)
  tap "<text>" [n]          -> tap the n-th element whose text matches (exact matches first)
  wait "<text>" [seconds]   -> wait until an element containing <text> appears
  shot <file.png>           -> screenshot (via /data/local/tmp, then pulled)
Set ADB_SERIAL to target another device (default emulator-5554).
"""
import os
import re
import subprocess
import sys
import time
import xml.etree.ElementTree as ET

ADB = ["adb", "-s", os.environ.get("ADB_SERIAL", "emulator-5554")]


def sh(*a):
    return subprocess.run(ADB + list(a), capture_output=True, text=True)


def nodes():
    sh("shell", "uiautomator", "dump", "/data/local/tmp/ui.xml")
    xml = sh("exec-out", "cat", "/data/local/tmp/ui.xml").stdout
    if "<hierarchy" not in xml:
        return []
    root = ET.fromstring(xml[xml.index("<hierarchy"):])
    out = []
    for n in root.iter("node"):
        label = (n.get("text") or "") or (n.get("content-desc") or "")
        b = re.findall(r"\d+", n.get("bounds", ""))
        if label and len(b) == 4:
            x0, y0, x1, y1 = map(int, b)
            out.append((label, (x0 + x1) // 2, (y0 + y1) // 2, n.get("clickable")))
    return out


def find(text, n=0):
    ns = nodes()
    t = text.lower()
    hits = [x for x in ns if x[0].lower() == t] + [x for x in ns if t in x[0].lower() and x[0].lower() != t]
    return hits[n] if len(hits) > n else None


def main():
    cmd = sys.argv[1]
    if cmd == "dump":
        for label, x, y, c in nodes():
            print(f"{x:5} {y:5} {'C' if c == 'true' else ' '} {label[:90]!r}")
    elif cmd == "tap":
        hit = find(sys.argv[2], int(sys.argv[3]) if len(sys.argv) > 3 else 0)
        if not hit:
            print(f"NOT FOUND: {sys.argv[2]}")
            sys.exit(1)
        sh("shell", "input", "tap", str(hit[1]), str(hit[2]))
        print(f"tapped {hit[0][:60]!r} at {hit[1]},{hit[2]}")
    elif cmd == "wait":
        limit = float(sys.argv[3]) if len(sys.argv) > 3 else 30
        t0 = time.time()
        while time.time() - t0 < limit:
            hit = find(sys.argv[2])
            if hit:
                print(f"found {hit[0][:80]!r} after {time.time() - t0:.1f}s")
                return
            time.sleep(1)
        print(f"TIMEOUT waiting for {sys.argv[2]}")
        sys.exit(1)
    elif cmd == "shot":
        sh("shell", "screencap", "-p", "/data/local/tmp/shot.png")
        subprocess.run(ADB + ["pull", "/data/local/tmp/shot.png", sys.argv[2]], capture_output=True)
        print("saved", sys.argv[2])


if __name__ == "__main__":
    main()
