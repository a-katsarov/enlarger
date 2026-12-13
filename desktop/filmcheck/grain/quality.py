#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
"""Which scans of a film can be trusted as the reference.

Evidence per scan, measured (the notes written when the scan was chosen count only as a hint):
  in the original file: pixels per mm of film against the measuring scale (a downscaled copy cannot
    show the grain), JPEG blocks in flat areas, sharpening halos (a negative lobe of the
    autocorrelation), clipped tones;
  in its windows at the measuring scale, each against our old render of the same window (so the tone
    does not enter): softness and strength against the film's other scans (softer AND weaker = noise
    reduction or a soft scanner; much weaker but not softer = noise reduction that kept the edges),
    grain too Gaussian (smoothed).
Strong evidence excludes a scan by itself; weak evidence needs a second piece. When no scan passes,
the least bad one is kept, with a warning.

python3 quality.py <film> [...]     -> the "quality" of each scan in registry.json
"""
import json
import re
import sys
from pathlib import Path

import numpy as np
from PIL import Image, JpegImagePlugin
from scipy.ndimage import gaussian_filter

sys.path.insert(0, str(Path(__file__).resolve().parent))
import measure as M                                                     # noqa: E402
from common import REGISTRY, RUN, SIDE, films, scan_path                # noqa: E402

PX_PER_MM = SIDE / 36.0
PRIOR = re.compile(r"noritsu|noise red|smoothed|soft scan|edited|crushed|sharpened|thumbnail|grainless|blurred|"
                   r"presentation|almost no grain|lab noise", re.I)
B = 256
_w = np.outer(np.hanning(B), np.hanning(B))


def native(path):
    """measurements of the original file: size, JPEG blocking, sharpening halos, clipping"""
    im = Image.open(path)
    out = {"size": list(im.size), "jpeg": im.format == "JPEG"}
    if out["jpeg"]:
        out["subsampling"] = {0: "4:4:4", 1: "4:2:2", 2: "4:2:0"}.get(JpegImagePlugin.get_sampling(im))
    L = np.asarray(im.convert("L"), np.float32)
    h, w = L.shape
    my, mx = int(h * 0.04) // 8 * 8, int(w * 0.04) // 8 * 8
    small = L[my:h - my:max(1, h // 1500), mx:w - mx:max(1, w // 1500)]
    out["clip"] = float(max((small <= 2).mean(), (small >= 253).mean()))
    ys, xs = np.arange(my, h - my - B, B), np.arange(mx, w - mx - B, B)
    step = max(1, int(np.sqrt(len(ys) * len(xs) / 500)))
    cand = []
    for y in ys[::step]:
        for x in xs[::step]:
            b = L[y:y + B, x:x + B]
            if 40 <= b.mean() <= 215:
                lo = gaussian_filter(b, 4)
                cand.append((float(np.std(lo - gaussian_filter(lo, 16))), y, x))
    cand.sort()
    acfm, blk = [], []
    for _, y, x in cand[:max(5, len(cand) // 10)][:30]:
        b = L[y:y + B, x:x + B]
        r = b - gaussian_filter(b, 4)
        r = r - r.mean()
        v = (r * r).mean() + 1e-9
        acfm.append(min(((r[:, l:] * r[:, :-l]).mean() + (r[l:, :] * r[:-l, :]).mean()) / 2 / v for l in range(1, 6)))
        if out["jpeg"]:
            dx, dy = np.abs(np.diff(b, axis=1)), np.abs(np.diff(b, axis=0))
            cx, cy = (x + np.arange(B - 1)) % 8 == 7, (y + np.arange(B - 1)) % 8 == 7
            blk.append(float((dx[:, cx].mean() / dx[:, ~cx].mean() + dy[cy, :].mean() / dy[~cy, :].mean()) / 2))
    out["acf_min"] = float(np.median(acfm)) if acfm else None
    out["block"] = float(np.median(blk)) if blk else None
    return out


def judge(film, reg):
    F = reg["films"][film]
    per = {}
    for w in F["windows"]:
        if not w["use"]:
            continue
        s, o = RUN / film / f"{w['name']}_scan_lum.jpg", RUN / film / f"{w['name']}_before_lum.jpg"
        if s.exists() and o.exists():
            fs, fo = M.feats(s), M.feats(o)
            per.setdefault(w["scan"], []).append((fs["soft"] / fo["soft"], fs["strength"] / fo["strength"], fs["kurt"]))
    med = {i: tuple(float(np.median([v[j] for v in L])) for j in range(3)) for i, L in per.items()}
    for s in F["scans"]:
        strong, weak, notes = [], [], {}
        p = scan_path(film, s["file"])
        if p:
            n = native(p)
            mm = s.get("mm") or 36.0
            ppm = max(n["size"]) / mm
            notes.update(px_per_mm=round(ppm, 1), acf_min=n["acf_min"], jpeg_block=n["block"], clipped=round(n["clip"], 3))
            if ppm < PX_PER_MM * 0.95:
                strong.append(f"downscaled copy: {ppm:.0f} px/mm, below the measuring scale's {PX_PER_MM:.0f}")
            if n["acf_min"] is not None and n["acf_min"] < -0.22:
                strong.append(f"strong sharpening halos (autocorrelation {n['acf_min']:.2f})")
            elif n["acf_min"] is not None and n["acf_min"] < -0.17:
                weak.append(f"sharpening halos (autocorrelation {n['acf_min']:.2f})")
            if n["block"] is not None and n["block"] > 1.6:
                strong.append(f"JPEG blocks in flat areas (x{n['block']:.2f} at the 8 px grid)")
            elif n["block"] is not None and n["block"] > 1.3:
                weak.append(f"some JPEG blocking (x{n['block']:.2f})")
            if n["clip"] > 0.05:
                weak.append(f"clipped tones ({100 * n['clip']:.0f} % at 0 or 255)")
        else:
            notes["original_file"] = "not on disk: windows only"
        i = s["idx"]
        others = [j for j in med if j != i]
        if i in med and others:
            rel = med[i][0] / float(np.median([med[j][0] for j in others]))
            rs = med[i][1] / float(np.median([med[j][1] for j in others]))
            notes.update(soft_vs_others=round(rel, 2), strength_vs_others=round(rs, 2))
            if rel > 1.3 and rs < 0.9:
                (strong if rel > 1.5 else weak).append(
                    f"softer (x{rel:.2f}) and weaker (x{rs:.2f}) than the film's other scans: noise reduction or a soft scanner")
            elif rs < 0.5:
                # much weaker grain with the detail kept (not softer): grain taken away while edges stay,
                # the mark of noise reduction rather than of a soft scanner
                weak.append(f"much weaker grain (x{rs:.2f}) but not softer (x{rel:.2f}) than the film's other scans: "
                            "noise reduction")
            if rs > 2.5 or rs < 0.4:
                notes["strength_conflict"] = f"x{rs:.2f} against the film's other scans"
        if i in med and med[i][2] < 1.335:
            weak.append(f"grain too Gaussian (Moors {med[i][2]:.3f}; film grain 1.35-1.43)")
        m = PRIOR.search((s.get("notes") or "") + " " + (s.get("scanner") or ""))
        if m:
            weak.append(f"notes say: '{m.group(0)}'")
        s["quality"] = {"pass": not strong and len(weak) < 2, "why": strong + weak, "measures": notes,
                        "windows": len(per.get(i, []))}
    withw = [s for s in F["scans"] if s["quality"]["windows"]]
    if withw and not any(s["quality"]["pass"] for s in withw):
        b = min(withw, key=lambda s: (len(s["quality"]["why"]), -s["quality"]["windows"]))
        b["quality"].update(**{"pass": True, "least_bad": True})
    return F["scans"]


if __name__ == "__main__":
    reg = json.load(open(REGISTRY))
    for k in sys.argv[1:] or list(reg["films"]):
        judge(k, reg)
        for s in reg["films"][k]["scans"]:
            q = s["quality"]
            print(f"QUALITY {k} #{s['idx']} {'pass' if q['pass'] else 'EXCLUDED'} {'; '.join(q['why'])}")
    json.dump(reg, open(REGISTRY, "w"), indent=1, ensure_ascii=False)
