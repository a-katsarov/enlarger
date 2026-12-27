#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
"""Sample windows in a scan by free coordinates: a square slides anywhere over the scan, no grid.

For one scan at the measuring scale, full-resolution maps say how clean a window centred on each pixel
is; windows are picked by exact x, y. Cleanliness, relative to the window's own grain so a grainy scan
is not punished:
  struct  RMS of the 3-12 px band (gaussian 3 minus gaussian 12): twigs, edges, hairs, dust blobs
  corner  the worst 60 x 60 block of that band in the window: a defect in one corner
  lf      non-planar low frequencies (gaussian 8 minus the window's plane): clouds, blotches
  slope   the plane's tone change across the window, in levels
  rowb    row banding: RMS of the row means of the grain, against what grain alone gives
  colb    the same for columns
  dust    pixels whose DoG(1.5, 5) is above 6 x the local RMS (specks, hairs)
  clip    share of pixels with a channel >= 250 or <= 4
A window passes when every feature is under its threshold (THRESHOLDS: the 95th percentile of the
windows judged clean by eye on 12.12.2026). Search: a coarse pass at a 25 px stride over the whole
scan, then each candidate refined at 1 px within +-25 px; up to 3 non-overlapping windows per tone band.

python3 sample.py <film> <scan idx> [--per-band 3]   -> windows added to registry.json, tiles cut
"""
import argparse
import json
import sys
from pathlib import Path

import numpy as np
from scipy import ndimage as nd

sys.path.insert(0, str(Path(__file__).resolve().parent))
from common import BANDS, LUMA, REGISTRY, RUN, TILE, img, load_scan, lum_tile, scan_path   # noqa: E402

FEATS = ("struct", "corner", "lf", "slope", "rowb", "colb", "dust", "clip")
THRESHOLDS = {"struct": 0.345, "corner": 0.452, "lf": 0.504, "slope": 24.8, "rowb": 1.75, "colb": 1.81,
              "dust": 0.0, "clip": 0.0086}
STRIDE, REFINE = 25, 25
SMALL = 200              # the smaller window (2.3 mm of film), for a tone band with too few even places of the full size


def maps(a, s):
    """feature maps for windows of side s, valued at the window's centre pixel"""
    f32 = np.float32
    Y = (a @ LUMA).astype(f32)
    h, w = Y.shape
    box = lambda x, n=s: nd.uniform_filter(x, n, mode="reflect")
    m = {"tone": box(Y)}
    b3 = nd.gaussian_filter(Y, 3)
    hp = Y - b3
    g = np.sqrt(np.maximum(box(hp * hp), 1e-6)).astype(f32)
    m["grain"] = g
    rm = nd.uniform_filter1d(hp, s, axis=1)
    m["rowb"] = (np.sqrt(np.maximum(nd.uniform_filter1d(rm * rm, s, axis=0), 0)) / (g / np.sqrt(s))).astype(f32)
    cm = nd.uniform_filter1d(hp, s, axis=0)
    m["colb"] = (np.sqrt(np.maximum(nd.uniform_filter1d(cm * cm, s, axis=1), 0)) / (g / np.sqrt(s))).astype(f32)
    del rm, cm, hp
    D2 = (b3 - nd.gaussian_filter(Y, 12)) ** 2
    del b3
    m["struct"] = (np.sqrt(np.maximum(box(D2), 0)) / g).astype(f32)
    blk = np.sqrt(np.maximum(box(D2, 60), 0))
    del D2
    m["corner"] = (nd.maximum_filter(blk, max(s - 60, 1), mode="nearest") / g).astype(f32)
    del blk
    # the plane of the gaussian-8 picture over the window: on a square, x and y are orthogonal, so the
    # plane's share is cov(x, b)^2 / var(x) + cov(y, b)^2 / var(y), var(x) = (s^2 - 1) / 12
    b8 = nd.gaussian_filter(Y, 8)
    mb = box(b8)
    xx = np.broadcast_to(np.arange(w, dtype=f32)[None, :], (h, w))
    yy = np.broadcast_to(np.arange(h, dtype=f32)[:, None], (h, w))
    cx = box(b8 * xx) - box(np.ascontiguousarray(xx)) * mb
    cy = box(b8 * yy) - box(np.ascontiguousarray(yy)) * mb
    vx = (s * s - 1) / 12.0
    var = box(b8 * b8) - mb * mb
    pl = cx * cx + cy * cy
    m["lf"] = (np.sqrt(np.maximum(var - pl / vx, 0)) / g).astype(f32)
    m["slope"] = (np.sqrt(pl) / vx * s).astype(f32)
    del b8, mb, cx, cy, var, pl
    dog = nd.gaussian_filter(Y, 1.5) - nd.gaussian_filter(Y, 5)
    lr = np.sqrt(np.maximum(box(dog * dog, 60), 1e-6))
    m["dust"] = (box((np.abs(dog) > 6 * lr).astype(f32)) * s * s).astype(f32)
    del dog, lr
    m["clip"] = box(((a.max(2) >= 250) | (a.min(2) <= 4)).astype(f32))
    valid = np.zeros((h, w), bool)
    e = 16                                    # off the very edge (rebate, light falloff)
    valid[s // 2 + e:h - (s - s // 2) + 1 - e, s // 2 + e:w - (s - s // 2) + 1 - e] = True
    m["valid"] = valid
    return m


def score(m):
    sc = np.zeros_like(m["tone"])
    ok = m["valid"].copy()
    for f in FEATS:
        sc += np.minimum(m[f] / max(THRESHOLDS[f], 1.0 if f == "dust" else 1e-6), 5)
        ok &= m[f] <= THRESHOLDS[f]
    return sc / len(FEATS), ok


def overlap(x, y, s, taken):
    return any(abs(x - tx) < (s + ts) / 2 and abs(y - ty) < (s + ts) / 2 for tx, ty, ts in taken)


def best(sc, ok, tone, lo, hi, taken, s):
    """the cleanest passing centre with lo <= tone < hi: coarse at STRIDE, then refined at 1 px"""
    h, w = sc.shape
    Y, X = np.meshgrid(np.arange(0, h, STRIDE), np.arange(0, w, STRIDE), indexing="ij")
    good = ok[Y, X] & (tone[Y, X] >= lo) & (tone[Y, X] < hi)
    for j in np.argsort(np.where(good, sc[Y, X], np.inf), axis=None)[:400]:
        if not good.flat[j]:
            break
        y0, x0 = int(Y.flat[j]), int(X.flat[j])
        y1, y2, x1, x2 = max(y0 - REFINE, 0), min(y0 + REFINE + 1, h), max(x0 - REFINE, 0), min(x0 + REFINE + 1, w)
        t = tone[y1:y2, x1:x2]
        sub = np.where(ok[y1:y2, x1:x2] & (t >= lo) & (t < hi), sc[y1:y2, x1:x2], np.inf)
        i = int(np.argmin(sub))
        yy, xx = divmod(i, sub.shape[1])
        yy, xx = yy + y1, xx + x1
        if np.isfinite(sub.min()) and not overlap(xx, yy, s, taken):
            return xx, yy
    return None


def cut(a, meta, x, y, s):
    """a window's scan tiles: grey (written at the window's tone) and colour at full chroma resolution"""
    sc = a[y:y + s, x:x + s]
    return sc, dict(scan_x=int(round(meta["box"][2] + x * meta["scale"])),
                    scan_y=int(round(meta["box"][0] + y * meta["scale"])), scan_size=int(round(s * meta["scale"])))


def write_scan_tiles(film, name, sc):
    """the grey tile, and the colour tile with its mean colour moved to grey at the window's tone, so the
    page compares the grain's colour and not the scene's (the factors do not depend on the mean)"""
    d = RUN / film
    d.mkdir(parents=True, exist_ok=True)
    img(lum_tile(sc)).save(d / f"{name}_scan_lum.jpg", quality=95)
    t = float((sc @ LUMA).mean())
    img(sc - sc.reshape(-1, 3).mean(0) + t).save(d / f"{name}_scan_col444.png")


def search(film, idx, per_band=3, size=TILE):
    reg = json.load(open(REGISTRY))
    F = reg["films"][film]
    s = next(x for x in F["scans"] if x["idx"] == idx)
    a, meta = load_scan(scan_path(film, s["file"]), s.get("mm") or 36.0)
    taken = [(w["x"] + w["size"] // 2, w["y"] + w["size"] // 2, w["size"]) for w in F["windows"]
             if w.get("scan") == idx and w.get("x") is not None and w["use"]]
    new = []
    for s_ in (size, SMALL):                  # a tone band short of full-size windows is searched with the smaller one
        short = [(b, lo, hi, per_band - sum(w["band"] == b for w in new)) for b, lo, hi in BANDS]
        if s_ > size or not any(n > 0 for *_, n in short):
            break
        m = maps(a, s_)
        sc, ok = score(m)
        for band, lo, hi, n in short:
            for _ in range(n):
                p = best(sc, ok, m["tone"], lo, hi, taken, s_)
                if not p:
                    break
                x, y = p[0] - s_ // 2, p[1] - s_ // 2
                name = f"{film}_{idx}_x{x}_y{y}"
                tile, pos = cut(a, meta, x, y, s_)
                write_scan_tiles(film, name, tile)
                new.append(dict(name=name, scan=idx, x=int(x), y=int(y), size=s_, tone=round(float(m["tone"][p[1], p[0]]), 1),
                                use=True, why="clean by the window score", origin="free", band=band,
                                score=round(float(sc[p[1], p[0]]), 3), **pos))
                taken.append((p[0], p[1], s_))
    return new


def recut_colour(film, w):
    """the full-chroma colour tile of a window cut before 4:4:4 tiles existed (needs its x, y)"""
    reg = json.load(open(REGISTRY))
    s = next(x for x in reg["films"][film]["scans"] if x["idx"] == w["scan"])
    a, meta = load_scan(scan_path(film, s["file"]), s.get("mm") or 36.0)
    sz = w.get("size") or TILE
    x, y = w["x"], w["y"]
    if "scan_x" in w:                         # in the scan's own pixels: holds whatever the scale of x, y was
        x, y = (int(round((w[n] - meta["box"][i]) / meta["scale"])) for n, i in (("scan_x", 2), ("scan_y", 0)))
    img(a[y:y + sz, x:x + sz]).save(RUN / film / f"{w['name']}_scan_col444.png")


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("film")
    ap.add_argument("scan", type=int)
    ap.add_argument("--per-band", type=int, default=3)
    a = ap.parse_args()
    new = search(a.film, a.scan, a.per_band)
    reg = json.load(open(REGISTRY))
    reg["films"][a.film]["windows"] += new
    json.dump(reg, open(REGISTRY, "w"), indent=1, ensure_ascii=False)
    print(f"SAMPLE {a.film} #{a.scan}: {len(new)} windows", ", ".join(f"{w['band']} {w['tone']}" for w in new))
