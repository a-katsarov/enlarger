#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov
"""A real scan beside a photograph of ours, any with any: the owner judges the grain against the film, not against what it was
before.  python3 pair_page.py FILM --version "Проба 2=DIR/*_new.jpg" [--version "Enlarger 0.4.0=DIR/*_now.jpg"]

runs/profiles/FILM/pair.html: on the left a scan assess.py accepted, on the right our finished photograph, both at the measuring
scale (85 px on 1 mm of film), so a grain of one size looks one size. A tone button takes both to an even place of that tone,
counted from each one's own black to its own white; a click on a place takes the other side to the same tone. Under each: the
tone there and how strong the grain is, at one contrast. The page is in Bulgarian, it is only for the owner."""
import argparse
import base64
import glob
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter as gf, uniform_filter as uf

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from common import LUMA, films, load_scan                                  # noqa: E402

Image.MAX_IMAGE_PIXELS = None
STEP, BOX = 16, 96                              # the grid of places, and how big a place is, in px at the measuring scale


def grids(a, black, white):
    """the tone (0 to 250: black to white), the unevenness and the grain of every place, a byte each"""
    Y = a @ LUMA
    b, c = gf(Y, 3), gf(Y, 10)
    k = 205 / max(white - black, 1)             # as if every picture went from our print's black to its white
    at = lambda m: m[BOX // 2:-BOX // 2:STEP, BOX // 2:-BOX // 2:STEP]
    spread = lambda m: np.sqrt(np.maximum(uf(m * m, BOX) - uf(m, BOX) ** 2, 0))
    tone = (at(uf(Y, BOX)) - black) / (white - black) * 250
    rough = (at(np.sqrt(np.maximum(uf((b - gf(b, 14)) ** 2, BOX), 0))) + at(spread(c)) * 0.5) * k * 20
    grain = at(np.sqrt(np.maximum(uf((Y - b) ** 2, BOX), 0))) * k * 20
    pack = lambda m: base64.b64encode(np.clip(np.round(m), 0, 250).astype(np.uint8).tobytes()).decode()
    return dict(gw=tone.shape[1], tone=pack(tone), rough=pack(rough), grain=pack(grain))


def item(path, mm, out, name, ends=None):
    """one picture at the measuring scale, saved with all of its grain, and what the page needs to know about it"""
    a = np.clip(load_scan(path, mm)[0], 0, 255)
    Y = a[::3, ::3] @ LUMA
    lo, hi = ends or (None, None)
    lo = float(np.percentile(Y, .1)) if lo is None else lo
    hi = max(float(np.percentile(Y, 99.95)), 200.0) if hi is None else hi
    big = Image.fromarray(np.floor(a + .5).astype(np.uint8))
    big.save(out / f"{name}.jpg", quality=97, subsampling=0)
    t = big.copy()
    t.thumbnail((260, 170), Image.LANCZOS)
    t.save(out / f"{name}_t.jpg", quality=85)
    return dict(src=name, w=a.shape[1], h=a.shape[0], lo=round(lo, 1), hi=round(hi, 1), **grids(a, lo, hi))


def page(film, versions, W):
    A, out = W / "assess", W / "pair"
    out.mkdir(exist_ok=True)
    R, F = json.load(open(A / "result.json")), json.load(open(A / "files.json"))
    disk = {p.name: p for p in Path((W / "folder.txt").read_text().strip()).rglob("*") if p.is_file()}
    memo = out / "pair.json"
    M = json.loads(memo.read_text()) if memo.exists() else {}

    def known(key, path, make):                 # made once for every state of the file
        stamp = [str(path), path.stat().st_mtime, STEP, BOX, "whole-file scale"]
        if M.get(key, {}).get("stamp") != stamp or not (out / f"{key}.jpg").exists():
            M[key] = dict(make(), stamp=stamp)
            print("made", key, flush=True)
            memo.write_text(json.dumps(M))
        return {k: v for k, v in M[key].items() if k != "stamp"}

    S, vote = [], R["voters"]
    for f in F:
        if f["why"] or f["file"] not in disk:
            continue
        k = "scan_" + f["id"].strip("#")
        q = known(k, disk[f["file"]], lambda: item(disk[f["file"]], float(f["mm"] or 36), out, k, (f.get("black"), f.get("white"))))
        v = next((v for n, v in vote.items() if n.startswith(f["author"])), None)
        if v is None or v > 1.8 or v < 0.5:      # processed far from the others, or hardly any grain left: it would only mislead
            continue
        note = "" if v is None else f"зърно ×{v:.2f} спрямо средата".replace(".", ",") + (": силно обработен" if v > 1.8 else ": много слабо" if v < 0.5 else ": меко" if v < 0.7 else "")
        S.append(dict(q, name=f["author"], note=note, off=abs(np.log(v)) if v else 9))
    S.sort(key=lambda s: s["off"])              # the most typical first
    P, order = {}, []
    for label, pattern in versions:
        for p in map(Path, sorted(glob.glob(pattern))):
            n = p.stem.rsplit("_", 1)[0]
            k = f"{p.parent.parent.name}_{p.stem}"          # the same picture keeps its name when a new trial joins
            q = known(k, p, lambda: item(p, 36.0, out, k, tuple(R["print"])))
            P.setdefault(n, {})[label] = q
            order += [n] if n not in order else []
    first = [n for n in ("_MG_5769", "D06_70D_MG_5827", "_MG_0030", "_MG_5887") if n in P]
    O = [dict(name=n, v=P[n]) for n in first + [n for n in order if n not in first] if versions[0][0] in P[n]]
    html = (HERE / "pair_page.html").read_text()
    for a, b in (("__TITLE__", films()[film]["name"]), ("__SCANS__", json.dumps(S, ensure_ascii=False)), ("__OURS__", json.dumps(O, ensure_ascii=False)), ("__VERSIONS__", json.dumps([v[0] for v in versions], ensure_ascii=False))):
        html = html.replace(a, b)
    (W / "pair.html").write_text(html)
    return W / "pair.html"


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("film")
    ap.add_argument("--version", action="append", required=True, help="LABEL=pattern of the finished photographs, NAME_something.jpg; the first is shown")
    a = ap.parse_args()
    print(page(a.film, [v.split("=", 1) for v in a.version], HERE.parent / "runs" / "profiles" / a.film))
