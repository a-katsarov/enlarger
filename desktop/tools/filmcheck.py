#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
"""Film check: our film profiles measured against photographs on real film.

The same few RAW frames are developed as every film (the shared C++ core both
apps develop with, through core/python/darkroom.py),
and both they and the real photographs (a folder of scans per film, with a
SOURCES.md saying where each came from) are measured the same way, on a
common scale: every picture made 1800 pixels on its long side and taken as a
36 mm frame, so a pixel is about 20 micrometres of film. Only measures that
do not depend much on what is in the picture are used, and they are pooled
over several pictures:

  grain      the noise left in flat places once the picture's structure is
             taken away (the picture less a gaussian blur of 3 pixels, in
             blocks where the blurred picture hardly changes): its spread by
             tone (sRGB code values and L*), its colour (a*, b*) against its
             luminance, and how far it is correlated (grain size)
  sharpness  how wide the strongest straight edges rise, 10 to 90 %
  tone       L* at the darkest and brightest half percent, and how the ends
             roll off
  colour     the cast of near-neutral pixels in the shadows, mid tones and
             highlights, how saturated the picture is, which hues it leans to
  halation   the red ring round small clipped lights on dark ground, where
             there are any; and on a test picture of lamps developed as
             each film

    filmcheck.py all  --out DIR --refs REFS --card CARD    everything below, in order
    filmcheck.py cache      decode the chosen RAW frames once (linear, kept as 16 bit)
    filmcheck.py verify     one frame from the cache is the same, bit for bit, as develop.py makes it
    filmcheck.py develop    develop the frames as each film (or a variant: --variant portra400:grain=0)
    filmcheck.py validate   the grain measure tried on made-up noise and on our frames with grain off
    filmcheck.py halation   the lamp test, developed as every film
    filmcheck.py measure    measure our prints and the real photographs
    filmcheck.py calibrate  new grain, grain_size and soft that would match, tried on a few frames
    filmcheck.py report     results.csv, results.json and report.html

Real photographs are untrusted files: they are only opened as pictures (PIL)
and SOURCES.md only read as text. Nothing is written but under --out.
"""

import argparse
import base64
import io
import json
import math
import multiprocessing
import os
import re
import sys
import time
from concurrent.futures import ProcessPoolExecutor, as_completed
from pathlib import Path

import numpy as np
from PIL import Image

PROJECT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(PROJECT))
sys.path.insert(0, str(PROJECT.parent / "core/python"))
import darkroom  # noqa: E402  (the shared C++ core: what the apps develop with is what is measured)

Image.MAX_IMAGE_PIXELS = 400_000_000

COMMON = 1800                 # the long side every picture is measured at
FRAME_MM = 36.0               # ... taken as a 36 mm frame
UM_PER_PX = FRAME_MM * 1000 / COMMON
MIN_GRAIN_SIDE = 1500         # smaller pictures are not used for grain or sharpness

# the frames used by default: indoor, faces, flat walls, paper, strong edges,
# small lights, a bright window (the card has no daylight frames)
FRAMES = ["IMG_8893", "IMG_8899", "IMG_8906", "IMG_8912", "IMG_8919", "IMG_8924", "IMG_8939", "IMG_8952"]

LUMA709 = np.array([0.2126, 0.7152, 0.0722], np.float32)


# ------------------------------------------------------------------ the films

def load_films():
    data = json.loads((darkroom.DATA / "films.json").read_text())
    return {f["key"]: f for f in data["films"]}


def film_with(d, changes):
    """A film's entry with some of its values changed (a variant)."""
    d = dict(d)
    d.update(changes)
    return d


def parse_variant(text):
    """'portra400:grain=0,soft=1.2' -> ('portra400', {'grain': 0.0, 'soft': 1.2})."""
    key, _, rest = text.partition(":")
    ch = {}
    for kv in filter(None, rest.split(",")):
        k, v = kv.split("=")
        ch[k.strip()] = float(v)
    return key, ch


def variant_name(key, ch):
    if not ch:
        return key
    return key + "@" + ",".join(f"{k}={ch[k]:g}" for k in sorted(ch))


# ------------------------------------------------------------------ resampling to the common scale

def to_common(rgb, side=COMMON):
    """H x W x 3 (any numbers, 0..255) made `side` on its long side with a
    Lanczos filter, each colour in floating point; a smaller picture is left
    at its size. Returns float32."""
    rgb = np.asarray(rgb, np.float32)
    h, w = rgb.shape[:2]
    s = side / max(h, w)
    if s >= 1:
        return rgb.copy()
    nw, nh = max(1, round(w * s)), max(1, round(h * s))
    out = np.empty((nh, nw, 3), np.float32)
    for c in range(3):
        out[..., c] = np.asarray(Image.fromarray(np.ascontiguousarray(rgb[..., c]), "F").resize((nw, nh), Image.LANCZOS))
    return out


def save_png(rgb, path):
    """Written whole or not at all (a stopped run leaves no half picture that would count as done)."""
    tmp = path.with_suffix(".part.png")
    Image.fromarray(np.clip(np.floor(rgb + 0.5), 0, 255).astype(np.uint8), "RGB").save(tmp, optimize=False,
                                                                                     compress_level=3)
    os.replace(tmp, path)


def load_png(path):
    return np.asarray(Image.open(path).convert("RGB"), np.float32)


# ------------------------------------------------------------------ colour

def srgb_to_lab(rgb):
    """sRGB code values (0..255) -> L*, a*, b* (D65)."""
    c = np.clip(rgb / 255.0, 0, 1)
    lin = np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)
    m = np.array([[0.4124, 0.3576, 0.1805], [0.2126, 0.7152, 0.0722], [0.0193, 0.1192, 0.9505]], np.float32)
    xyz = lin @ m.T
    xyz /= np.array([0.95047, 1.0, 1.08883], np.float32)
    f = np.where(xyz > 0.008856, np.cbrt(xyz), 7.787 * xyz + 16 / 116)
    L = 116 * f[..., 1] - 16
    a = 500 * (f[..., 0] - f[..., 1])
    b = 200 * (f[..., 1] - f[..., 2])
    return L.astype(np.float32), a.astype(np.float32), b.astype(np.float32)


def blur(a, sigma):
    return darkroom._gauss_here(np.ascontiguousarray(a, np.float32), sigma)


# ------------------------------------------------------------------ the real photographs

MF_WORDS = re.compile(r"mamiya|hasselblad|rolleiflex|rolleicord|pentax 67|pentax 6x7|rz67|rb67|\b645\b|6x7|6x6|6x9|"
                      r"bronica|gw670|gw690|gsw690|ga645|fujifilm gw|fuji gw|yashica.?mat|kiev 88|lubitel|holga|"
                      r"seagull|medium format|large format|4x5|\b120\b film|linhof|graflex|speed graphic", re.I)
STANDIN_WORDS = re.compile(r"makes no|proxy|proxies|not the lomography|no genuine|expired|sibling|rebrand|"
                           r"possibly|stand-in|closest", re.I)


def read_sources(refs):
    """SOURCES.md as data: for each film key its note, and for each file the
    line that describes it (camera words, size)."""
    films, files = {}, {}
    p = refs / "SOURCES.md"
    if not p.exists():
        return films, files
    key = None
    for line in p.read_text(errors="replace").splitlines():
        m = re.match(r"## (\w+) — (.*)", line)
        if m:
            key = m.group(1)
            films[key] = {"title": m.group(2).strip(), "note": ""}
            continue
        if line.startswith("## "):
            key = None
            continue
        if key and line.startswith("*Note:*"):
            films[key]["note"] = line[7:].strip()
            continue
        m = re.match(r"- \*\*([^*]+)\*\* — (.*)", line)
        if key and m:
            files[m.group(1)] = {"film": key, "line": m.group(2)}
    return films, files


def load_ref(path):
    """A real photograph as float32 RGB 0..255 (16-bit grey scaled down)."""
    im = Image.open(path)
    if im.mode in ("I;16", "I;16B", "I;16L", "I"):
        a = np.asarray(im, np.float32)
        a = a / (257.0 if a.max() > 255 else 1.0)
        return np.repeat(a[..., None], 3, 2)
    if im.mode == "RGB":
        return np.asarray(im, np.float32)
    if im.mode in ("RGBA", "LA", "P", "CMYK", "L", "1", "YCbCr"):
        return np.asarray(im.convert("RGB"), np.float32)
    a = np.asarray(im.convert("RGB"), np.float32)
    return a


def crop_borders(rgb):
    """A scan's border or film rebate taken away: rows and columns from each
    edge that are nearly even and very dark or very bright (at most 12 % a
    side), then 1 % more all round. Returns the picture and the box."""
    y = rgb @ LUMA709
    h, w = y.shape

    def edge(lines, limit):
        n = 0
        for v in lines[:limit]:
            if v.std() < 8 and (v.mean() < 45 or v.mean() > 228):
                n += 1
            else:
                break
        return n

    t = edge(list(y), int(0.12 * h))
    b = edge(list(y[::-1]), int(0.12 * h))
    l = edge(list(y.T), int(0.12 * w))
    r = edge(list(y.T[::-1]), int(0.12 * w))
    mh, mw = int(0.01 * h), int(0.01 * w)
    box = (t + mh, h - b - mh, l + mw, w - r - mw)
    return rgb[box[0]:box[1], box[2]:box[3]], box


def ref_list(refs, films):
    """Every reference picture: (film key, path)."""
    out = []
    for d in sorted(p for p in refs.iterdir() if p.is_dir()):
        if d.name not in films:
            continue
        for f in sorted(d.iterdir()):
            if f.suffix.lower() in (".jpg", ".jpeg", ".png", ".tif", ".tiff", ".webp"):
                out.append((d.name, f))
    return out


# ------------------------------------------------------------------ measure 1: grain

BLOCK = 24
HP_SIGMA = 3.0                # the structure taken away: a gaussian of 3 pixels
FLAT_GRAD = 0.8               # the blurred picture changes less than this, code values a pixel
CODE_BINS = np.linspace(0, 255, 11)
LSTAR_BINS = np.linspace(0, 100, 11)


def _blocks(a, n=BLOCK):
    h, w = a.shape[:2]
    H, W = h // n, w // n
    a = a[:H * n, :W * n]
    return a.reshape(H, n, W, n, *a.shape[2:]).swapaxes(1, 2).reshape(H * W, n, n, *a.shape[2:])


def grain_blocks(rgb):
    """The flat blocks of a picture and what the noise in each is:
    luminance (luma code values) and L*, a*, b* residuals, the block's tone
    and how much structure it has."""
    Y = rgb @ LUMA709
    L, A, B = srgb_to_lab(rgb)
    Ys = blur(Y, HP_SIGMA)
    gy, gx = np.gradient(Ys)
    grad = np.hypot(gx, gy)
    res = {"Y": Y - Ys, "L": L - blur(L, HP_SIGMA), "a": A - blur(A, HP_SIGMA), "b": B - blur(B, HP_SIGMA)}
    tone = _blocks(Ys).mean(axis=(1, 2))
    tone_L = _blocks(blur(L, HP_SIGMA)).mean(axis=(1, 2))
    struct = _blocks(grad).mean(axis=(1, 2))
    lo = _blocks(rgb.min(axis=2)).min(axis=(1, 2))
    hi = _blocks(rgb.max(axis=2)).max(axis=(1, 2))
    sd = {k: _blocks(v).std(axis=(1, 2)) for k, v in res.items()}
    # blocks in the outer 2 % are left out (a resampled or scanned edge)
    h, w = Y.shape
    H, W = h // BLOCK, w // BLOCK
    yy, xx = np.mgrid[0:H, 0:W]
    inner = ((yy > 0) & (yy < H - 1) & (xx > 0) & (xx < W - 1)).reshape(-1)
    ok = inner & (lo > 3) & (hi < 252) & (struct < FLAT_GRAD)
    return {"tone": tone, "tone_L": tone_L, "struct": struct, "sd": sd, "ok": ok, "resY": res["Y"]}


def _flattest(idx, struct, share=0.3, least=5):
    """Of the candidate blocks idx, the flattest share (at least `least`)."""
    if len(idx) < least:
        return idx[:0]
    k = max(least, int(round(share * len(idx))))
    return idx[np.argsort(struct[idx])[:k]]


def acf_rho(res, idx_blocks):
    """The noise's correlation one and two pixels away, from the average
    power spectrum of the chosen blocks of the residual."""
    if len(idx_blocks) == 0:
        return float("nan"), float("nan")
    bl = _blocks(res)[idx_blocks]
    bl = bl - bl.mean(axis=(1, 2), keepdims=True)
    P = (np.abs(np.fft.fft2(bl)) ** 2).mean(axis=0)
    acf = np.real(np.fft.ifft2(P))
    acf /= acf[0, 0]
    r1 = 0.5 * (acf[0, 1] + acf[1, 0])
    r2 = 0.5 * (acf[0, 2] + acf[2, 0])
    return float(r1), float(r2)


def measure_grain(rgb):
    g = grain_blocks(rgb)
    out = {"bins_code": [], "bins_L": [], "bins_n": [], "bins_chroma": []}
    ok = np.flatnonzero(g["ok"])
    for i in range(10):
        lo, hi = CODE_BINS[i], CODE_BINS[i + 1]
        idx = _flattest(ok[(g["tone"][ok] >= lo) & (g["tone"][ok] < hi)], g["struct"])
        out["bins_code"].append(float(np.median(g["sd"]["Y"][idx])) if len(idx) else None)
        out["bins_chroma"].append(float(math.sqrt((np.median(g["sd"]["a"][idx]) ** 2 + np.median(g["sd"]["b"][idx]) ** 2) / 2))
                                  if len(idx) else None)    # colour noise (a*, b*) by the same luma bins
        out["bins_n"].append(int(len(idx)))
        lo, hi = LSTAR_BINS[i], LSTAR_BINS[i + 1]
        idx = _flattest(ok[(g["tone_L"][ok] >= lo) & (g["tone_L"][ok] < hi)], g["struct"])
        out["bins_L"].append(float(np.median(g["sd"]["L"][idx])) if len(idx) else None)
    # the mid tones pooled: luma 80..170 (about L* 35..70)
    mid = _flattest(ok[(g["tone"][ok] >= 80) & (g["tone"][ok] < 170)], g["struct"], least=6)
    out["n_mid"] = int(len(mid))
    if len(mid):
        out["mid_code"] = float(np.median(g["sd"]["Y"][mid]))
        out["mid_L"] = float(np.median(g["sd"]["L"][mid]))
        ca = np.median(g["sd"]["a"][mid])
        cb = np.median(g["sd"]["b"][mid])
        out["chroma"] = float(math.sqrt((ca * ca + cb * cb) / 2))
        out["chroma_ratio"] = out["chroma"] / max(out["mid_L"], 1e-6)
        out["rho1"], out["rho2"] = acf_rho(g["resY"], mid)
    else:
        out.update(mid_code=None, mid_L=None, chroma=None, chroma_ratio=None, rho1=None, rho2=None)
    # shadows (luma 25..80) and highlights (170..235) against the mid tones: the shape by tone
    for name, lo, hi in (("shadow_code", 25, 80), ("high_code", 170, 235)):
        idx = _flattest(ok[(g["tone"][ok] >= lo) & (g["tone"][ok] < hi)], g["struct"], least=6)
        out[name] = float(np.median(g["sd"]["Y"][idx])) if len(idx) else None
    return out


# ------------------------------------------------------------------ measure 2: sharpness

def _bilinear(img, y, x):
    h, w = img.shape
    x = np.clip(x, 0, w - 1.001)
    y = np.clip(y, 0, h - 1.001)
    x0 = np.floor(x).astype(np.int32)
    y0 = np.floor(y).astype(np.int32)
    fx, fy = x - x0, y - y0
    return ((img[y0, x0] * (1 - fx) + img[y0, x0 + 1] * fx) * (1 - fy)
            + (img[y0 + 1, x0] * (1 - fx) + img[y0 + 1, x0 + 1] * fx) * fy)


def _smooth1(a, n):
    """A moving average of n samples along the last axis (the ends kept)."""
    k = np.ones(n, np.float32) / n
    p = np.pad(a, [(0, 0)] * (a.ndim - 1) + [(n // 2, n // 2)], mode="edge")
    return np.apply_along_axis(lambda v: np.convolve(v, k, "valid"), -1, p)


def measure_sharpness(rgb, noise=0.0, max_edges=600):
    """10-90 % rise of the strongest clean straight edges, in pixels of the
    common scale: the median of the sharpest quarter (the best-focused
    edges) and of them all. noise (the grain's spread, code values) makes
    the tests for a clean edge allow for it, so a grainy picture still has
    edges to measure."""
    Y = rgb @ LUMA709
    Ys = blur(Y, 0.7)
    gy, gx = np.gradient(Ys)
    mag = np.hypot(gx, gy)
    h, w = Y.shape
    m = 12
    mag[:m] = 0
    mag[-m:] = 0
    mag[:, :m] = 0
    mag[:, -m:] = 0
    thr = np.percentile(mag, 98)
    cand = np.flatnonzero(mag > thr)
    cand = cand[np.argsort(-mag.reshape(-1)[cand])]
    taken = set()
    pts = []
    for c in cand:
        y, x = divmod(int(c), w)
        cell = (y // 12, x // 12)
        if cell in taken:
            continue
        taken.add(cell)
        pts.append((y, x))
        if len(pts) >= max_edges:
            break
    t = np.arange(-8, 8.001, 0.25, dtype=np.float32)
    offs = np.array([-3, -1.5, 0, 1.5, 3], np.float32)
    widths = []
    for y, x in pts:
        ny, nx = gy[y, x], gx[y, x]
        n = math.hypot(ny, nx)
        if n == 0:
            continue
        ny, nx = ny / n, nx / n
        ty, tx = nx, -ny
        Py = y + offs[:, None] * ty + t[None, :] * ny
        Px = x + offs[:, None] * tx + t[None, :] * nx
        prof = _bilinear(Y, Py, Px)
        P = _smooth1(prof.mean(axis=0)[None], 3)[0]       # 0.75 px: the noise's spikes off the crossings
        lo, hi = P[t < -5].mean(), P[t > 5].mean()
        con = hi - lo
        if con < max(25, 8 * noise) or hi > 250 or lo < 2:
            continue
        allow = 0.08 * con + 0.8 * noise
        if P[t < -5].std() > allow or P[t > 5].std() > allow:
            continue
        q = (_smooth1(prof, 5) - lo) / con
        if np.abs(q - q.mean(axis=0)).max() > 0.2 + 2 * noise / con:     # not straight, or a corner
            continue
        q = (P - lo) / con
        c = int(np.argmin(np.abs(q - 0.5) + 0.02 * np.abs(t)))
        i = c
        while i > 0 and q[i] > 0.1:
            i -= 1
        j = c
        while j < len(q) - 1 and q[j] < 0.9:
            j += 1
        if i == 0 or j == len(q) - 1:
            continue
        t10 = t[i] + (0.1 - q[i]) / max(q[i + 1] - q[i], 1e-6) * 0.25
        t90 = t[j - 1] + (0.9 - q[j - 1]) / max(q[j] - q[j - 1], 1e-6) * 0.25
        widths.append(float(t90 - t10))
    widths = np.sort(np.array(widths))
    if len(widths) < 8:
        return {"esf_best": None, "esf_all": None, "n_edges": int(len(widths))}
    return {"esf_best": float(np.median(widths[:max(4, len(widths) // 4)])), "esf_all": float(np.median(widths)),
            "n_edges": int(len(widths))}


# ------------------------------------------------------------------ measure 3 and 4: tone and colour

def measure_tone_colour(rgb, mono):
    L, A, B = srgb_to_lab(rgb)
    L, A, B = L.reshape(-1)[::3], A.reshape(-1)[::3], B.reshape(-1)[::3]
    C = np.hypot(A, B)
    out = {}
    for p in (0.5, 2, 10, 50, 90, 98, 99.5):
        out[f"L{p:g}"] = float(np.percentile(L, p))
    out["black"] = out["L0.5"]
    out["white"] = out["L99.5"]
    out["toe"] = out["L2"] - out["L0.5"]           # how far the shadows roll off
    out["shoulder"] = out["L99.5"] - out["L98"]     # ... and the highlights
    neutral = C < 15
    for name, lo, hi in (("sh", 8, 35), ("mid", 35, 70), ("hi", 70, 95)):
        m = neutral & (L >= lo) & (L < hi)
        if m.sum() > 500:
            out[f"cast_{name}_a"] = float(A[m].mean())
            out[f"cast_{name}_b"] = float(B[m].mean())
        else:
            out[f"cast_{name}_a"] = out[f"cast_{name}_b"] = None
    out["C50"] = float(np.median(C))
    out["C90"] = float(np.percentile(C, 90))
    sat = C > 25
    out["sat_share"] = float(sat.mean())
    if sat.sum() > 200:
        h = (np.degrees(np.arctan2(B[sat], A[sat])) + 360) % 360
        out["hue_warm"] = float(((h >= 15) & (h < 105)).mean())      # reds-oranges-yellows
        out["hue_green"] = float(((h >= 105) & (h < 195)).mean())
        out["hue_blue"] = float(((h >= 195) & (h < 315)).mean())
        out["hue_magenta"] = float(((h >= 315) | (h < 15)).mean())
    else:
        out["hue_warm"] = out["hue_green"] = out["hue_blue"] = out["hue_magenta"] = None
    if mono:
        out["tint"] = float(np.hypot(A.mean(), B.mean()))
        out["tint_a"], out["tint_b"] = float(A.mean()), float(B.mean())
    return out


# ------------------------------------------------------------------ measure 5: halation

def _label(mask):
    """Connected groups of True pixels (4-neighbour), as lists of flat
    indices; for small sparse masks."""
    h, w = mask.shape
    left = set(np.flatnonzero(mask).tolist())
    groups = []
    while left and len(groups) < 400:
        s = left.pop()
        stack, g = [s], [s]
        while stack:
            p = stack.pop()
            y, x = divmod(p, w)
            for q in ((p - w) if y > 0 else -1, (p + w) if y < h - 1 else -1,
                      (p - 1) if x > 0 else -1, (p + 1) if x < w - 1 else -1):
                if q >= 0 and q in left:
                    left.remove(q)
                    stack.append(q)
                    g.append(q)
            if len(g) > 4000:
                break
        groups.append(g)
    return groups


def measure_halation(rgb, max_r=40):
    """Small clipped lights on dark ground, and the red ring round them: the
    red excess R - (G+B)/2 beside the light (2-10 pixels out) above the
    ground's (30-40 out), and the distance where it falls to half."""
    Y = rgb @ LUMA709
    h, w = Y.shape
    mn = rgb.min(axis=2)
    # a light is the picture's own white: a negative film's table may stop short of 255
    core = mn >= min(245.0, float(mn.max()) - 10)
    if core.sum() > 0.02 * h * w or core.sum() == 0:
        return {"lamps": 0}
    E = rgb[..., 0] - 0.5 * (rgb[..., 1] + rgb[..., 2])
    peaks, halves, rings = [], [], []
    for g in _label(core):
        if not 3 <= len(g) <= 3000:
            continue
        ys, xs = np.divmod(np.array(g), w)
        cy, cx = ys.mean(), xs.mean()
        r0 = math.sqrt(len(g) / math.pi)
        R = int(r0 + max_r + 2)
        y0, y1, x0, x1 = int(cy - R), int(cy + R + 1), int(cx - R), int(cx + R + 1)
        if y0 < 0 or x0 < 0 or y1 > h or x1 > w:
            continue
        yy, xx = np.mgrid[y0:y1, x0:x1]
        d = np.hypot(yy - cy, xx - cx) - r0
        Yl, El, Cl = Y[y0:y1, x0:x1], E[y0:y1, x0:x1], core[y0:y1, x0:x1]
        ground = (d >= 30) & (d < 40) & ~Cl
        if ground.sum() < 50 or np.median(Yl[ground]) > 70:
            continue                                   # not on dark ground
        if Cl[(d > 3)].mean() > 0.01:
            continue                                   # other lights too close
        prof = np.array([El[(d >= k) & (d < k + 1) & ~Cl].mean() if ((d >= k) & (d < k + 1) & ~Cl).any() else np.nan
                         for k in range(1, max_r)])
        base = float(np.nanmean(prof[29:]))
        ex = prof - base
        pk = float(np.nanmax(ex[1:10]))
        peaks.append(pk)
        rings.append(float(np.nanmean(ex[1:10])))
        if pk > 3:
            k = int(np.nanargmax(ex[1:10])) + 1
            while k < len(ex) - 1 and not (ex[k] < 0.5 * pk):
                k += 1
            halves.append(k + 1)
    if not peaks:
        return {"lamps": 0}
    return {"lamps": len(peaks), "red_peak": float(np.median(peaks)), "red_ring": float(np.median(rings)),
            "half_px": float(np.median(halves)) if halves else None,
            "half_frame": float(np.median(halves)) / COMMON if halves else None}


# ------------------------------------------------------------------ all the measures of one picture

def measure_all(rgb, mono, size_ok=True):
    out = {"w": int(rgb.shape[1]), "h": int(rgb.shape[0])}
    g = measure_grain(rgb)
    out.update({"g_" + k: v for k, v in g.items()})
    noise = g["mid_code"] or np.median([v for v in g["bins_code"] if v is not None] or [0.0])
    out.update({"s_" + k: v for k, v in measure_sharpness(rgb, float(noise)).items()})
    out.update({"t_" + k: v for k, v in measure_tone_colour(rgb, mono).items()})
    out.update({"h_" + k: v for k, v in measure_halation(rgb).items()})
    out["size_ok"] = bool(size_ok)
    return out


# ------------------------------------------------------------------ cache: each RAW read once

def find_raw(card, name):
    for p in sorted((card / "DCIM").glob(f"*/{name}.CR2")):
        return p
    alt = name.replace("IMG_", "_MG_")
    for p in sorted((card / "DCIM").glob(f"*/{alt}.CR2")):
        return p
    raise FileNotFoundError(name)


def cmd_cache(a):
    cdir = a.out / "cache"
    cdir.mkdir(parents=True, exist_ok=True)
    for name in a.frames:
        npy = cdir / f"{name}.npy"
        if npy.exists() and not a.force:
            continue
        raw = find_raw(a.card, name)
        lin, info = darkroom.linear(str(raw), a.demosaic)
        # kept as the 16-bit numbers LibRaw gave: lin is exactly them times clip / 65535
        u = np.round(lin / np.float32(info["clip"] / 65535.0)).astype(np.uint16)
        back = u.astype(np.float32)
        back *= info["clip"] / 65535.0
        assert np.array_equal(back, lin), "the 16-bit cache would not give the same frame"
        np.save(npy, u)
        info["raw"] = str(raw)
        (cdir / f"{name}.json").write_text(json.dumps(info))
        print(f"cached {name} ({raw}) {lin.shape[1]}x{lin.shape[0]}", flush=True)


def cached_linear(out, name):
    """The frame as linear() returns it, from the cache: (lin, info, raw path)."""
    info = json.loads((out / "cache" / f"{name}.json").read_text())
    lin = np.load(out / "cache" / f"{name}.npy").astype(np.float32)
    lin *= info["clip"] / 65535.0
    raw = info.pop("raw")
    info["wb"] = tuple(info["wb"])
    return lin, info, raw


# ------------------------------------------------------------------ develop (in workers)

# darkroom's module-level constants a variant may change (set in the worker for each job, then
# put back): how the grain is made and how far the sensor's colour noise is smoothed
DARKROOM_KNOBS = {k: getattr(darkroom, k) for k in ("GRAIN_SHARED", "GRAIN_SCALES", "GRAIN_RGB", "CHROMA_SIGMA", "SENSOR_QUIET")}


def set_knobs(knobs):
    """darkroom's constants as a variant has them, the rest at their defaults."""
    for k, v in DARKROOM_KNOBS.items():
        v = knobs.get(k, v)
        setattr(darkroom, k, tuple(tuple(x) for x in v) if k == "GRAIN_SCALES" else v)


def _develop_one(out, name, key, changes, film_d, table, dest, seed=None, knobs=None, scale=1.0, raw=None):
    os.environ.setdefault("OMP_NUM_THREADS", "1")
    darkroom.set_threads(1)                         # one thread a worker, as numpy
    set_knobs(knobs or {})
    if (out / "cache" / f"{name}.npy").exists():
        lin, info, raw = cached_linear(out, name)
    else:                       # not cached: read from the RAW (about a second), exactly as develop() would
        lin, info = darkroom.linear(str(raw), "AHD")
    if scale != 1.0:
        # developed smaller, as the window's preview is (gui_api.preview): darkroom scales grain,
        # softness and every other size with the picture's width
        h, w = lin.shape[:2]
        lin = darkroom.shrink(lin, round(w * scale), round(h * scale))
    f = darkroom.Film.of(film_d)
    lut = darkroom.load_table(table)
    rgb, info = darkroom.develop(raw, f, lut, linear_image=(lin, info), seed=seed)
    del lin
    small = to_common(rgb)
    dest.parent.mkdir(parents=True, exist_ok=True)
    save_png(small, dest)
    return str(dest)


def table_for(film_d):
    return darkroom.table_path(film_d)


# the stages and batches of a long run, for the progress page (work/plan.json): see plan_start
PLAN = {"path": None, "stages": [], "at": 0, "started": None}


def plan_start(path, stages):
    """stages: [(name, [jobs in each batch, ...]), ...] in the order they run."""
    PLAN.update(path=path, stages=[{"name": n, "batches": list(b)} for n, b in stages], at=0, started=time.time())
    _plan_write()


def _plan_write():
    if PLAN["path"]:
        PLAN["path"].write_text(json.dumps({"started": PLAN["started"], "stages": PLAN["stages"]}, ensure_ascii=False))


def _plan_batch(n):
    """The next batch of the plan has n jobs (fewer if some were done before)."""
    if not PLAN["path"]:
        return
    i = PLAN["at"]
    for st in PLAN["stages"]:
        if i < len(st["batches"]):
            st["batches"][i] = n
            break
        i -= len(st["batches"])
    PLAN["at"] += 1
    _plan_write()


def run_jobs(jobs, workers):
    """jobs: list of argument tuples for _develop_one; run `workers` at a time."""
    _plan_batch(len(jobs))
    if not jobs:
        return
    t0 = time.time()
    env = dict(OMP_NUM_THREADS="1", OPENBLAS_NUM_THREADS="1", MKL_NUM_THREADS="1")
    os.environ.update(env)
    with ProcessPoolExecutor(max_workers=workers, mp_context=multiprocessing.get_context("spawn")) as ex:
        futs = [ex.submit(_develop_one, *j) for j in jobs]
        for i, fu in enumerate(as_completed(futs), 1):
            fu.result()
            if i % 10 == 0 or i == len(jobs):
                el = time.time() - t0
                print(f"  {i}/{len(jobs)} developed, {el:.0f} s, about {el / i * (len(jobs) - i):.0f} s to go", flush=True)


def develop_jobs(a, specs, frames=None, subdir="ours", knobs=None):
    films = load_films()
    scale = getattr(a, "scale", 1.0) or 1.0
    jobs = []
    for key, ch in specs:
        d = film_with(films[key], ch)
        vn = variant_name(key, ch)
        for name in frames or a.frames:
            dest = a.out / subdir / vn / f"{name}.png"
            if dest.exists() and not a.force:
                continue
            raw = None
            if not (a.out / "cache" / f"{name}.npy").exists():
                raw = find_raw(a.card, name)
            jobs.append((a.out, name, key, ch, d, table_for(films[key]), dest, None, knobs, scale, raw))
    return jobs


def cmd_develop(a):
    films = load_films()
    specs = [parse_variant(v) for v in a.variant] if a.variant else [(k, {}) for k in (a.films or films)]
    run_jobs(develop_jobs(a, specs), a.workers)


# ------------------------------------------------------------------ verify: the cache changes nothing

def cmd_verify(a):
    """One frame developed from the cache, and as develop.py develops it from
    the RAW (its develop_frame, into a JPEG), must be the same picture."""
    import develop as dv
    films = load_films()
    name, key = a.frames[0], "portra400"
    vdir = a.out / "verify"
    vdir.mkdir(parents=True, exist_ok=True)
    raw = find_raw(a.card, name)
    j1 = vdir / f"{name}_develop_py.jpg"
    dv.develop_frame(raw, j1, films[key], 95, a.demosaic)
    lin, info, rawp = cached_linear(a.out, name)
    rgb, _ = darkroom.develop(rawp, darkroom.Film.of(films[key]), darkroom.load_table(table_for(films[key])),
                              linear_image=(lin, info))
    j2 = vdir / f"{name}_cached.jpg"
    Image.fromarray(rgb, "RGB").save(j2, "JPEG", quality=95, subsampling=0, optimize=True)
    p1 = np.asarray(Image.open(j1))
    p2 = np.asarray(Image.open(j2))
    same = p1.shape == p2.shape and np.array_equal(p1, p2)
    print(f"verify {name} as {key}: develop.py and the cache give {'the same' if same else 'DIFFERENT'} pixels "
          f"({p1.shape[1]}x{p1.shape[0]})")
    (vdir / "verify.json").write_text(json.dumps({"frame": name, "film": key, "identical": bool(same)}))
    if not same:
        sys.exit(1)


# ------------------------------------------------------------------ measure

def _measure_ref(key, path, mono, srcline):
    rgb = load_ref(path)
    h0, w0 = rgb.shape[:2]
    rgb, box = crop_borders(rgb)
    hc, wc = rgb.shape[:2]
    small = to_common(rgb)
    aspect = max(hc, wc) / min(hc, wc)
    mf = bool(MF_WORDS.search(srcline or ""))
    fmt = "35mm" if (1.42 <= aspect <= 1.58 and not mf) else ("medium format" if mf else f"other ({aspect:.2f}:1)")
    size_ok = max(hc, wc) >= MIN_GRAIN_SIDE
    m = measure_all(small, mono, size_ok)
    orig = re.search(r"original (\d+)x(\d+)", srcline or "")
    m.update(film=key, file=path.name, native=f"{w0}x{h0}", cropped=f"{wc}x{hc}", crop_box=list(box), format=fmt,
             original=f"{orig.group(1)}x{orig.group(2)}" if orig else f"{w0}x{h0}",
             grain_ok=bool(size_ok and fmt == "35mm"))
    return m


def _measure_ours(path, mono):
    rgb = load_png(path)
    m = measure_all(rgb, mono)
    m.update(file=path.name)
    return m


def measure_ours_dirs(a, names, subdir="ours", log=False):
    """Measure every developed variant in out/subdir/<name>/ (cached per picture). log: progress lines
    as run_jobs writes them, and a batch of the plan."""
    films = load_films()
    res = {}
    mdir = a.out / "metrics" / subdir
    mdir.mkdir(parents=True, exist_ok=True)
    todo = []
    for vn in names:
        key = vn.split("@")[0]
        mono = films[key]["mono"]
        pngs = sorted((a.out / subdir / vn).glob("*.png"))
        for p in pngs:
            j = mdir / vn / (p.stem + ".json")
            if j.exists() and j.stat().st_mtime >= p.stat().st_mtime and not a.force:
                res.setdefault(vn, []).append(json.loads(j.read_text()))
            else:
                todo.append((vn, p, mono, j))
        # pictures deleted to save room: their measures, kept, still count
        have = {p.stem for p in pngs}
        for j in sorted((mdir / vn).glob("*.json")):
            if j.stem not in have:
                res.setdefault(vn, []).append(json.loads(j.read_text()))
    if log:
        _plan_batch(len(todo))
    if todo:
        t0 = time.time()
        with ProcessPoolExecutor(max_workers=a.workers, mp_context=multiprocessing.get_context("spawn")) as ex:
            futs = {ex.submit(_measure_ours, p, mono): (vn, j) for vn, p, mono, j in todo}
            for i, fu in enumerate(as_completed(futs), 1):
                vn, j = futs[fu]
                m = fu.result()
                j.parent.mkdir(parents=True, exist_ok=True)
                j.write_text(json.dumps(m))
                res.setdefault(vn, []).append(m)
                if log and (i % 10 == 0 or i == len(todo)):
                    el = time.time() - t0
                    print(f"  {i}/{len(todo)} developed, {el:.0f} s, about {el / i * (len(todo) - i):.0f} s to go (measured)", flush=True)
    for v in res.values():
        v.sort(key=lambda m: m["file"])
    return res


def cmd_measure(a):
    films = load_films()
    names = sorted(p.name for p in (a.out / "ours").iterdir() if p.is_dir()) if (a.out / "ours").exists() else []
    ours = measure_ours_dirs(a, names)
    (a.out / "metrics" / "ours.json").write_text(json.dumps(ours))
    print(f"measured our prints: {sum(len(v) for v in ours.values())} in {len(ours)} sets", flush=True)
    srcf, srcs = read_sources(a.refs)
    refs = ref_list(a.refs, films)
    rfile = a.out / "metrics" / "refs.json"
    old = json.loads(rfile.read_text()) if rfile.exists() and not a.force else {}
    done = {(m["film"], m["file"]): m for v in old.values() for m in v}
    out = {}
    todo = []
    for key, p in refs:
        if (key, p.name) in done:
            out.setdefault(key, []).append(done[(key, p.name)])
        else:
            todo.append((key, p))
    if todo:
        with ProcessPoolExecutor(max_workers=a.workers, mp_context=multiprocessing.get_context("spawn")) as ex:
            futs = {ex.submit(_measure_ref, key, p, films[key]["mono"], srcs.get(p.name, {}).get("line", "")): key
                    for key, p in todo}
            for i, fu in enumerate(as_completed(futs), 1):
                try:
                    m = fu.result()
                except Exception as e:                       # a file PIL cannot read: noted, not fatal
                    print(f"  a reference could not be measured: {e}", flush=True)
                    continue
                out.setdefault(m["film"], []).append(m)
                if i % 20 == 0:
                    print(f"  {i}/{len(todo)} references measured", flush=True)
    for v in out.values():
        v.sort(key=lambda m: m["file"])
    rfile.write_text(json.dumps(out))
    print(f"measured the references: {sum(len(v) for v in out.values())} pictures of {len(out)} films", flush=True)


# ------------------------------------------------------------------ validate the grain measure

def synthetic_noise(h, w, std, sigma_g, rng):
    n = rng.standard_normal((h, w)).astype(np.float32)
    if sigma_g > 0:
        n = blur(n, sigma_g)
    return n / n.std() * std


def cmd_validate(a):
    """1. Made-up grain of known spread and size on a smooth ramp: how much
    of it the measure sees, and the correlation it reads for each size (the
    table later used to turn a correlation into a size).
    2. The same grain added to one of our frames developed without grain:
    does the scene's texture get in the way?
    3. Our frames with the film's grain and with none (the texture floor).
    4. What a JPEG of a scaled scan does to the measure."""
    rng = np.random.default_rng(1)
    vdir = a.out / "validate"
    vdir.mkdir(parents=True, exist_ok=True)
    rep = {"synthetic": [], "on_scene": [], "on_off": {}, "jpeg": []}
    h, w = 1200, 1800
    ramp = np.tile(np.linspace(20, 235, w, dtype=np.float32), (h, 1))
    # a gentle 2-D modulation so the picture is not perfectly flat
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    base = ramp + 6 * np.sin(xx / 150) * np.cos(yy / 110)
    for sg in (0.0, 0.4, 0.7, 1.0, 1.5, 2.0, 3.0):
        for std in (2.0, 5.0, 10.0):
            n = synthetic_noise(h, w, std, sg, rng)
            img = np.repeat((base + n)[..., None], 3, 2)
            g = measure_grain(img)
            if g["mid_code"] is None:            # no block flat enough: such coarse strong noise reads as structure
                print(f"  synthetic sigma {sg:.1f} std {std:4.1f}: no flat blocks", flush=True)
                continue
            rep["synthetic"].append({"sigma_g": sg, "std": std, "mid_code": g["mid_code"], "rho1": g["rho1"],
                                     "rho2": g["rho2"], "frac": g["mid_code"] / std})
            print(f"  synthetic sigma {sg:.1f} std {std:4.1f}: measured {g['mid_code']:.2f} "
                  f"({g['mid_code'] / std:.2f} of it), rho1 {g['rho1']:.3f}", flush=True)
    films = load_films()
    # 3. grain on and off (developed by `develop` with the variants key@grain=0)
    specs = [(k, {"grain": 0.0}) for k in ("portra400", "hp5", "trix400", "ektar100")]
    run_jobs(develop_jobs(a, specs), a.workers)
    run_jobs(develop_jobs(a, [(k, {}) for k, _ in specs]), a.workers)
    names = [variant_name(k, c) for k, c in specs] + [k for k, _ in specs]
    ms = measure_ours_dirs(a, names)
    for k, c in specs:
        off = ms[variant_name(k, c)]
        on = ms[k]
        rows = []
        for m0, m1 in zip(off, on):
            rows.append({"frame": m0["file"], "off_mid_code": m0["g_mid_code"], "on_mid_code": m1["g_mid_code"],
                         "off_rho1": m0["g_rho1"], "on_rho1": m1["g_rho1"], "off_n": m0["g_n_mid"],
                         "off_esf": m0["s_esf_best"], "on_esf": m1["s_esf_best"]})
        rep["on_off"][k] = rows
    # 2. made-up grain on a grain-free frame of ours: the scene's texture as a floor
    for fr in a.frames[:4]:
        p = a.out / "ours" / "portra400@grain=0" / f"{fr}.png"
        if not p.exists():
            continue
        img0 = load_png(p)
        g0 = measure_grain(img0)
        for std in (2.0, 4.0, 8.0):
            n = synthetic_noise(img0.shape[0], img0.shape[1], std, 0.7, rng)
            g = measure_grain(img0 + n[..., None])
            seen = next(r["frac"] for r in rep["synthetic"] if r["sigma_g"] == 0.7 and r["std"] == 5.0)
            exp = None if g0["mid_code"] is None else math.sqrt(g0["mid_code"] ** 2 + (std * seen) ** 2)
            rep["on_scene"].append({"frame": fr, "std": std, "floor": g0["mid_code"], "measured": g["mid_code"],
                                    "expected": exp})
    # 4. JPEG: one of our prints at 3840 wide, saved as a JPEG of quality q, then to the common scale
    for key in ("portra400", "trix400"):
        fr = a.frames[4]
        lin, info, raw = cached_linear(a.out, fr)
        rgb, _ = darkroom.develop(raw, darkroom.Film.of(films[key]), darkroom.load_table(table_for(films[key])),
                                  linear_image=(lin, info))
        del lin
        big = to_common(rgb, 3840)
        del rgb
        ref = measure_grain(to_common(big))
        for q in (95, 85, 75):
            buf = io.BytesIO()
            Image.fromarray(np.clip(big + 0.5, 0, 255).astype(np.uint8)).save(buf, "JPEG", quality=q)
            j = np.asarray(Image.open(io.BytesIO(buf.getvalue())), np.float32)
            g = measure_grain(to_common(j))
            rep["jpeg"].append({"film": key, "frame": fr, "q": q, "mid_code": g["mid_code"], "rho1": g["rho1"],
                                "no_jpeg_mid_code": ref["mid_code"], "no_jpeg_rho1": ref["rho1"]})
    (vdir / "validate.json").write_text(json.dumps(rep, indent=1))
    print("validation written to", vdir / "validate.json")


def rho_to_sigma(rho, table):
    """A measured correlation (rho1) turned into the equivalent gaussian
    blur of white noise (pixels of the common scale), from the synthetic
    table."""
    if rho is None or not np.isfinite(rho):
        return None
    pts = {}
    for r in table:
        pts.setdefault(r["sigma_g"], []).append(r["rho1"])
    sg = np.array(sorted(pts))
    rh = np.array([np.mean(pts[s]) for s in sg])
    return float(np.interp(rho, rh, sg))


# ------------------------------------------------------------------ halation: the lamp test

def lamp_scene(W=5184, H=3456):
    """Scene-linear test picture: dark ground (about 1 % grey) with lamps
    of 3, 6, 12 and 25 pixels' radius at 12 times white, far apart, and a
    mid-grey patch so the scanner exposes it as a night scene."""
    lin = np.full((H, W, 3), 0.004, np.float32)
    lin[: H // 3, : W // 3] = 0.12
    yy, xx = np.mgrid[0:H, 0:W]
    lamps = []
    for i, r in enumerate((3, 6, 12, 25)):
        for j in range(3):
            cy, cx = int(H * (0.45 + 0.17 * j)), int(W * (0.18 + 0.21 * i))
            lin[(yy - cy) ** 2 + (xx - cx) ** 2 <= r * r] = 12.0
            lamps.append((cy, cx, r))
    return lin, lamps


def _halation_one(out, key, film_d, table, dest, force=False):
    os.environ.setdefault("OMP_NUM_THREADS", "1")
    darkroom.set_threads(1)                         # one thread a worker, as numpy
    if dest.exists() and not force:                 # developed before: measured again only
        return key, measure_halation(load_png(dest))
    lin, _ = lamp_scene()
    f = darkroom.Film.of(film_d)
    lut = darkroom.load_table(table)
    pw, ph = darkroom.print_size(lin.shape[1], lin.shape[0])
    ev = darkroom.scanner_ev(darkroom.shrink(lin, pw, ph), f)
    info = {"clip": 1.0, "wb": (1, 1, 1), "has_wb": True, "black": 0, "white": 1}
    # exposed as the scanner would (its 3.5 stops at most leave the ground dark)
    rgb, _ = darkroom.develop("lamp_test", f, lut, linear_image=(lin, info), seed=7, ev_offset=0.0)
    small = to_common(rgb)
    dest.parent.mkdir(parents=True, exist_ok=True)
    save_png(small, dest)
    m = measure_halation(small)
    m["ev"] = ev
    return key, m


def cmd_halation(a):
    films = load_films()
    hdir = a.out / "halation"
    res = {}
    jobs = []
    for key, d in films.items():
        dest = hdir / f"{key}.png"
        jobs.append((a.out, key, d, table_for(d), dest, a.force))
    with ProcessPoolExecutor(max_workers=a.workers, mp_context=multiprocessing.get_context("spawn")) as ex:
        for fu in as_completed([ex.submit(_halation_one, *j) for j in jobs]):
            k, m = fu.result()
            res[k] = m
    (hdir / "halation.json").write_text(json.dumps(res, indent=1))
    print(f"lamp test developed as {len(res)} films")


# ------------------------------------------------------------------ comparing

def stats(vals):
    v = np.array([x for x in vals if x is not None and np.isfinite(x)], np.float64)
    if len(v) == 0:
        return None, None, 0
    return float(v.mean()), float(v.std(ddof=1)) if len(v) > 1 else 0.0, int(len(v))



# ------------------------------------------------------------------ references: reliability and checks

GRAIN_FIELDS = {"grain_mid": "g_mid_code", "rho1": "g_rho1", "chroma_ratio": "g_chroma_ratio"}
REF_MIN_N, REF_GOOD_N = 20, 50      # a reference with fewer flat mid-tone blocks than REF_MIN_N is dropped when
                                    # the film has one with REF_GOOD_N or more
DISAGREE_RATIO, DISAGREE_CV = 2.0, 0.30     # references disagree: max/min over 2x, or weighted sd over 30% of the mean
BEST_RATIO = (0.75, 1.33)           # ours against the most reliable reference: outside this, a flag
RHO_NEAR0 = 0.05                    # rho1 near 0: ratios mean nothing, differences are used (RHO_DIFF)
RHO_DIFF = 0.10
SPREAD_FLOOR = {"g_mid_code": 0.0, "g_rho1": 0.03, "g_chroma_ratio": 0.03}   # weighted spread at least this,
SPREAD_REL = 0.10                                                              # and 10 % of the target


def grain_refs(rm):
    """The references the weighted targets use: good for grain, with flat blocks, and without the
    low-n ones when the film has a well-measured one."""
    rm = [m for m in rm if m.get("grain_ok") and (m.get("g_n_mid") or 0) > 0]
    if any(m["g_n_mid"] >= REF_GOOD_N for m in rm):
        rm = [m for m in rm if m["g_n_mid"] >= REF_MIN_N]
    return rm


def wstats(vals, weights):
    """Weighted mean, weighted sd (reliability weights) and count."""
    pairs = [(x, w) for x, w in zip(vals, weights) if x is not None and np.isfinite(x) and w and w > 0]
    if not pairs:
        return None, None, 0
    x = np.array([p[0] for p in pairs], np.float64)
    w = np.array([p[1] for p in pairs], np.float64)
    mu = float((w * x).sum() / w.sum())
    if len(x) < 2:
        return mu, 0.0, 1
    v1, v2 = w.sum(), (w * w).sum()
    return mu, float(math.sqrt((w * (x - mu) ** 2).sum() / (v1 - v2 / v1))), int(len(x))


def ref_targets_w(a, keys):
    """As ref_targets, weighted by each reference's flat mid-tone blocks (g_n_mid), low-n ones
    dropped where the film has a well-measured one (grain_refs)."""
    refs = json.loads((a.out / "metrics" / "refs.json").read_text())
    out = {}
    for k in keys:
        rm = grain_refs(refs.get(k, []))
        w = [m["g_n_mid"] for m in rm]
        t = {f: wstats([m.get(f) for m in rm], w) for f in ("g_mid_code", "g_rho1", "g_chroma_ratio")}
        t["bins"] = [wstats([m["g_bins_code"][i] for m in rm], w) for i in range(10)]
        out[k] = t
    return out


def w_spread(field, r, sd):
    return max(sd or 0.0, SPREAD_REL * abs(r), SPREAD_FLOOR.get(field, 0.0))


def ref_checks(rm_all, field, ours, mono=False):
    """For one film and grain measure: (a) do the references disagree (max/min over DISAGREE_RATIO,
    or weighted sd over DISAGREE_CV of the mean), (b) ours against the most reliable reference (the
    most flat blocks; outside BEST_RATIO a flag; near-zero rho1 by difference), (c) low-n references
    used (fewer than REF_MIN_N blocks). Evidence is solid when none of the three flags is up."""
    if mono and field == "g_chroma_ratio":
        return None
    rm = [m for m in rm_all if m.get("grain_ok") and m.get(field) is not None and (m.get("g_n_mid") or 0) > 0]
    if not rm:
        return None
    used = grain_refs(rm)
    vals = [m[field] for m in rm]
    lo, hi = min(vals), max(vals)
    mu, sd, n = wstats([m[field] for m in used], [m["g_n_mid"] for m in used])
    if field == "g_rho1" and lo < RHO_NEAR0:
        disagree = len(vals) >= 2 and hi - lo > RHO_DIFF
    else:
        disagree = len(vals) >= 2 and lo > 0 and hi / lo > DISAGREE_RATIO
    if n >= 2 and mu and abs(mu) > 1e-9 and sd / abs(mu) > DISAGREE_CV and not (field == "g_rho1" and abs(mu) < RHO_NEAR0):
        disagree = True
    best = max(rm, key=lambda m: m["g_n_mid"])
    ratio = diff = None
    best_flag = False
    if ours is not None:
        if field == "g_rho1" and abs(best[field]) < RHO_NEAR0:
            diff = ours - best[field]
            best_flag = abs(diff) > RHO_DIFF
        elif abs(best[field]) > 1e-9:
            ratio = ours / best[field]
            best_flag = not (BEST_RATIO[0] <= ratio <= BEST_RATIO[1])
    low = [m["file"] for m in used if m["g_n_mid"] < REF_MIN_N]
    return {"refs_disagree": bool(disagree), "ref_min": lo, "ref_max": hi, "best_ref": best["file"],
            "best_n": best["g_n_mid"], "best_value": best[field], "ratio_best": ratio, "diff_best": diff,
            "best_flag": bool(best_flag), "low_n_refs": low,
            "evidence": "weak" if (disagree or best_flag or low) else "solid"}


def evidence_summary(rows):
    """Per grain measure: films inside the references' spread on solid evidence, on weak evidence, and outside."""
    out = {}
    for name in GRAIN_FIELDS:
        c = {"solid": 0, "weak": 0, "outside": 0, "n": 0}
        for r in rows:
            m = r["metrics"].get(name)
            if not m or not m.get("checks") or m["diff"] is None:
                continue
            c["n"] += 1
            inside = m["ref_n"] >= 2 and m["ref_sd"] is not None and abs(m["diff"]) <= m["ref_sd"]
            c["outside" if not inside else m["checks"]["evidence"]] += 1
        out[name] = c
    return out


def evidence_line(rows):
    es = evidence_summary(rows)
    return "; ".join(f"{n}: {c['solid']} inside on solid evidence, {c['weak']} inside on weak evidence, "
                     f"{c['outside']} outside (of {c['n']})" for n, c in es.items())


def checks_text(ch):
    if not ch:
        return ""
    t = []
    if ch["refs_disagree"]:
        t.append(f"refs disagree ({fmt(ch['ref_min'])}-{fmt(ch['ref_max'])})")
    if ch["ratio_best"] is not None:
        t.append(f"ours/best {ch['ratio_best']:.2f}{' !' if ch['best_flag'] else ''}")
    elif ch["diff_best"] is not None:
        t.append(f"ours-best {ch['diff_best']:+.2f}{' !' if ch['best_flag'] else ''}")
    t.append(f"best {ch['best_ref']} (n {ch['best_n']})")
    if ch["low_n_refs"]:
        t.append("low-n: " + ", ".join(ch["low_n_refs"]))
    return f"{ch['evidence']}: " + "; ".join(t)


# the measures compared, how each is used, and when a difference is worth a flag
METRICS = [
    # name, label, field, refs used (grain = 35 mm and big enough), flag if |diff| > abs or > rel * ref
    ("grain_mid", "grain std, mid tones (luma code values)", "g_mid_code", "grain", 0.0, 0.25),
    ("grain_mid_L", "grain std, mid tones (L*)", "g_mid_L", "grain", 0.0, 0.25),
    ("grain_shadow", "grain std, shadows (code)", "g_shadow_code", "grain", 0.0, 0.3),
    ("grain_high", "grain std, highlights (code)", "g_high_code", "grain", 0.0, 0.3),
    ("chroma_ratio", "colour noise / luminance noise", "g_chroma_ratio", "grain", 0.08, 0.3),
    ("rho1", "grain correlation at 1 px", "g_rho1", "grain", 0.08, 0.0),
    ("grain_um", "grain size, equiv. gaussian sigma (um)", "grain_um", "grain", 0.0, 0.3),
    ("esf", "edge 10-90% width, best edges (px)", "s_esf_best", "grain", 0.0, 0.2),
    ("black", "black point L* (0.5th pct)", "t_black", "all", 4.0, 0.0),
    ("white", "white point L* (99.5th pct)", "t_white", "all", 4.0, 0.0),
    ("toe", "shadow roll-off L*(2%)-L*(0.5%)", "t_toe", "all", 3.0, 0.0),
    ("shoulder", "highlight roll-off L*(99.5%)-L*(98%)", "t_shoulder", "all", 3.0, 0.0),
    ("cast_sh_a", "cast a*, shadows", "t_cast_sh_a", "all", 3.0, 0.0),
    ("cast_sh_b", "cast b*, shadows", "t_cast_sh_b", "all", 3.0, 0.0),
    ("cast_mid_a", "cast a*, mid tones", "t_cast_mid_a", "all", 3.0, 0.0),
    ("cast_mid_b", "cast b*, mid tones", "t_cast_mid_b", "all", 3.0, 0.0),
    ("cast_hi_a", "cast a*, highlights", "t_cast_hi_a", "all", 3.0, 0.0),
    ("cast_hi_b", "cast b*, highlights", "t_cast_hi_b", "all", 3.0, 0.0),
    ("C50", "chroma C*, median", "t_C50", "all", 4.0, 0.0),
    ("C90", "chroma C*, 90th pct", "t_C90", "all", 6.0, 0.0),
    ("hue_warm", "saturated pixels: warm share", "t_hue_warm", "all", 0.15, 0.0),
    ("hue_green", "saturated pixels: green share", "t_hue_green", "all", 0.15, 0.0),
    ("tint", "mono: tint |a*b*| (should be ~0)", "t_tint", "all", 1.5, 0.0),
    ("hal_peak", "halation: red excess beside lights", "h_red_peak", "all", 5.0, 0.0),
]


def add_derived(m, table):
    m["grain_um"] = None
    s = rho_to_sigma(m.get("g_rho1"), table)
    if s is not None:
        m["grain_um"] = s * UM_PER_PX
    return m


def confidence(key, refs_used, srcf, metric_kind):
    note = srcf.get(key, {}).get("note", "")
    stand = bool(STANDIN_WORDS.search(note))
    n = len(refs_used)
    big = sum(1 for m in refs_used if max(m["w"], m["h"]) >= COMMON)
    if metric_kind == "all":            # tone and colour: scene, scan and editing dominate
        level = "medium" if n >= 3 and not stand else "low"
    else:
        level = "high" if n >= 3 and big >= 3 and not stand else ("medium" if n >= 2 and not stand else "low")
    return level, stand


def compare(a, ours=None, keys=None, values=None):
    """Our measures against the references', film by film. ours (measures by
    film key), keys (the films) and values (each film's changed entries)
    are given for a variant; by default the films as they are."""
    films = load_films()
    if values:
        films = {k: film_with(d, values.get(k, {})) for k, d in films.items()}
    if keys:
        films = {k: films[k] for k in keys}
    if ours is None:
        ours = json.loads((a.out / "metrics" / "ours.json").read_text())
    refs = json.loads((a.out / "metrics" / "refs.json").read_text())
    val = json.loads((a.out / "validate" / "validate.json").read_text())
    table = val["synthetic"]
    srcf, _ = read_sources(a.refs)
    rows = []
    for key, d in films.items():
        om = [add_derived(m, table) for m in ours.get(key, [])]
        rm = [add_derived(m, table) for m in refs.get(key, [])]
        row = {"key": key, "title": f"{d['brand']} {d['name']}", "mono": d["mono"], "slide": d["slide"],
               "params": {k: d.get(k) for k in ("grain", "grain_size", "soft", "edge", "halation")},
               "n_ours": len(om), "n_refs": len(rm), "n_refs_grain": sum(1 for m in rm if m.get("grain_ok")),
               "refs": [{k: m.get(k) for k in ("file", "native", "original", "format", "grain_ok")} for m in rm],
               "note": srcf.get(key, {}).get("note", ""), "metrics": {}}
        for name, label, field, use, fa, fr in METRICS:
            if name == "tint" and not d["mono"]:
                continue
            used = [m for m in rm if (m.get("grain_ok") if use == "grain" else True)]
            if name == "hal_peak":
                used = [m for m in rm if m.get("h_lamps", 0) >= 2]
                omu = [m for m in om if m.get("h_lamps", 0) >= 2]
            else:
                omu = om
            o_mean, o_sd, o_n = stats([m.get(field) for m in omu])
            r_mean, r_sd, r_n = stats([m.get(field) for m in used])
            level, stand = confidence(key, [m for m in used if m.get(field) is not None], srcf,
                                      "all" if use == "all" else "grain")
            if name == "hal_peak" and r_n < 3:
                level = "low"
            diff = None if o_mean is None or r_mean is None else o_mean - r_mean
            flag = diff is not None and abs(diff) > max(fa, fr * abs(r_mean))
            if diff is not None and r_n >= 2 and r_sd and abs(diff) < r_sd:
                flag = False                 # inside the references' own spread
            row["metrics"][name] = {"label": label, "ours": o_mean, "ours_sd": o_sd, "ours_n": o_n, "ref": r_mean,
                                    "ref_sd": r_sd, "ref_n": r_n, "diff": diff, "flag": bool(flag),
                                    "confidence": level if r_n else "none", "standin": stand}
            if name in GRAIN_FIELDS:
                gr = grain_refs(rm)
                w_mean, w_sd, w_n = wstats([m.get(field) for m in gr], [m["g_n_mid"] for m in gr])
                ch = ref_checks(rm, field, o_mean, d["mono"])
                row["metrics"][name].update(
                    ref_w=w_mean, ref_w_sd=w_sd, ref_w_n=w_n,
                    diff_w=None if o_mean is None or w_mean is None else o_mean - w_mean, checks=ch)
                if ch and diff is not None and r_n >= 2 and r_sd and abs(diff) <= r_sd and ch["evidence"] == "weak":
                    row["metrics"][name]["confidence"] = "low"      # inside a spread the references do not agree on
        rows.append(row)
    return rows


# ------------------------------------------------------------------ calibrate

CAL_FRAMES = 3      # frames used when trying new values (those with the most flat mid-tone area)
REF_FLOOR = 1.0     # what of a reference's measured noise is not grain (scanner, texture), code values; assumed


def _per_frame(ms, frames):
    return {m["file"][:-4]: m for m in ms if m["file"][:-4] in frames}


def _grain_part(m_on, m_off, frames):
    """The grain's own share of the measured noise, frame by frame (on and
    off differ only by the grain): sqrt(on^2 - off^2), its correlation, and
    the floor's; averaged over the frames."""
    G, rG, F, rF = [], [], [], []
    on, off = _per_frame(m_on, frames), _per_frame(m_off, frames)
    for f in frames:
        a, b = on.get(f), off.get(f)
        if not a or not b or a.get("g_mid_code") is None or b.get("g_mid_code") is None:
            continue
        M, Fl = a["g_mid_code"], b["g_mid_code"]
        g2 = max(M * M - Fl * Fl, 1e-6)
        G.append(math.sqrt(g2))
        rG.append((M * M * a["g_rho1"] - Fl * Fl * b["g_rho1"]) / g2)
        F.append(Fl)
        rF.append(b["g_rho1"])
    if not G:
        return None
    return {"G": float(np.mean(G)), "rhoG": float(np.mean(rG)), "F": float(np.mean(F)), "rhoF": float(np.mean(rF))}


def _mean(ms, field, frames):
    v = [m.get(field) for m in ms if m["file"][:-4] in frames and m.get(field) is not None]
    return float(np.mean(v)) if v else None


def _interp(pts, x):
    pts = sorted(pts)
    return float(np.interp(x, [p[0] for p in pts], [p[1] for p in pts]))


def _interp_inv(pts, y):
    """x where the curve pts reaches y (the curve taken as monotonic)."""
    pts = sorted(pts, key=lambda p: p[1])
    return float(np.interp(y, [p[1] for p in pts], [p[0] for p in pts]))


def cmd_calibrate(a):
    """New grain, grain_size and soft for the films whose references are
    good enough for grain (35 mm, at least 1500 pixels).

    Our measured noise is the grain plus a floor (the sensor's luminance
    noise at the frames' ISO 800-3200, and scene texture), so the grain's
    own share is found by developing each film with and without grain.
    The reference's noise is taken as all grain but REF_FLOOR. Then:
      grain_size  from the correlation of the grain's share, on a curve
                  measured on a colour (portra400) and a mono (hp5) film
      grain       so the grain's share matches the reference
      soft        from the edge width, on a curve measured the same way
    and each film is developed again with the new values on the
    calibration frames, the grain corrected once from what was measured,
    and developed and measured a last time: those are the after-values."""
    films = load_films()
    rows = {r["key"]: r for r in compare(a)}
    ours = json.loads((a.out / "metrics" / "ours.json").read_text())
    flat = sorted(ours["portra400"], key=lambda m: -(m.get("g_n_mid") or 0))
    cal = [m["file"][:-4] for m in flat[:CAL_FRAMES]]
    print("calibration frames:", cal, flush=True)
    todo = [k for k, r in rows.items() if r["n_refs_grain"] > 0 and r["metrics"]["grain_mid"]["ref"] is not None]
    # 1. the curves: grain_size and soft swept on a colour and a mono film, the grain doubled so it shows
    sweep = []
    for key in ("portra400", "hp5"):
        g2 = films[key]["grain"] * 2
        sweep.append((key, {"grain": 0.0}))
        for gs in (0.4, 0.6, 0.8, 1.2, 1.8, 2.5):
            sweep.append((key, {"grain": g2, "grain_size": gs}))
        for sf in (0.0, 1.5, 3.0, 5.0):
            sweep.append((key, {"soft": sf}))
    sweep += [(k, {"grain": 0.0}) for k in todo]
    run_jobs(develop_jobs(a, sweep, cal, "cal"), a.workers)
    sm = measure_ours_dirs(a, sorted({variant_name(k, c) for k, c in sweep}), "cal")
    curves = {}
    for key in ("portra400", "hp5"):
        d = films[key]
        off = sm[variant_name(key, {"grain": 0.0})]
        kc, rc = [], []
        for k, c in sweep:
            if k == key and "grain_size" in c:
                gp = _grain_part(sm[variant_name(k, c)], off, cal)
                kc.append((c["grain_size"], gp["G"] / c["grain"]))
                rc.append((c["grain_size"], gp["rhoG"]))
        es = [(d["soft"], _mean(ours[key], "s_esf_best", cal))]
        es += [(c["soft"], _mean(sm[variant_name(k, c)], "s_esf_best", cal)) for k, c in sweep
               if k == key and "soft" in c]
        curves[key] = {"k_vs_gs": kc, "rhoG_vs_gs": rc, "esf_vs_soft": sorted(es)}
    print(json.dumps(curves, indent=1), flush=True)
    # 2. proposals
    props = {}
    for key in todo:
        d, r = films[key], rows[key]
        M = r["metrics"]
        cv = curves["hp5" if d["mono"] else "portra400"]
        gp = _grain_part(ours[key], sm[variant_name(key, {"grain": 0.0})], cal)
        p = {"grain": d["grain"], "grain_size": d["grain_size"], "soft": d["soft"]}
        notes = []
        # grain size: the reference's correlation, as the grain's own (a scan's noise and JPEG are near white)
        rho_ref = M["rho1"]["ref"]
        rmin = min(v for _, v in cv["rhoG_vs_gs"])
        if rho_ref is not None:
            gs = _interp_inv(cv["rhoG_vs_gs"], rho_ref)
            if rho_ref < rmin:
                notes.append(f"real grain finer than our finest tried (rho {rho_ref:.2f} < {rmin:.2f})")
            p["grain_size"] = round(min(max(gs, 0.4), 2.5), 2)
        # grain: the grain's share to match the reference's noise less its floor
        T = M["grain_mid"]["ref"]
        Gt = math.sqrt(max(T * T - REF_FLOOR ** 2, 0.0))
        k_film = gp["G"] / d["grain"]
        k_new = k_film * _interp(cv["k_vs_gs"], p["grain_size"]) / _interp(cv["k_vs_gs"], d["grain_size"])
        p["grain"] = round(Gt / k_new, 4)
        # soft: the edge width, the film's own offset from the class curve carried over
        esf_ref = M["esf"]["ref"]
        if esf_ref is not None:
            esf_here = _mean(ours[key], "s_esf_best", cal)
            shift = esf_here - _interp(cv["esf_vs_soft"], d["soft"])
            sharpest = _interp(cv["esf_vs_soft"], 0.0) + shift
            if esf_ref <= sharpest:
                p["soft"] = 0.0
                notes.append("references sharper than our frames even at soft 0 (our lens, focus and ISO "
                             "limit it, not soft)")
            else:
                p["soft"] = round(min(_interp_inv(cv["esf_vs_soft"], esf_ref - shift), 8.0), 2)
        props[key] = {"current": {k: d[k] for k in ("grain", "grain_size", "soft")}, "proposed": dict(p),
                      "before": {"total": _mean(ours[key], "g_mid_code", cal), "G": gp["G"], "rhoG": gp["rhoG"],
                                 "F": gp["F"], "rho1": _mean(ours[key], "g_rho1", cal),
                                 "esf": _mean(ours[key], "s_esf_best", cal)},
                      "target": {"total": T, "G": Gt, "rho1": rho_ref, "esf": esf_ref}, "notes": notes}
    # 3. tried: developed with the proposal, the grain corrected once, developed again
    for it in (1, 2):
        specs = [(k, dict(v["proposed"])) for k, v in props.items()]
        run_jobs(develop_jobs(a, specs, cal, "cal"), a.workers)
        ms = measure_ours_dirs(a, [variant_name(k, c) for k, c in specs], "cal")
        for k, c in specs:
            m = ms[variant_name(k, c)]
            gp = _grain_part(m, sm[variant_name(k, {"grain": 0.0})], cal)
            after = {"total": _mean(m, "g_mid_code", cal), "G": gp["G"] if gp else None,
                     "rhoG": gp["rhoG"] if gp else None, "rho1": _mean(m, "g_rho1", cal),
                     "esf": _mean(m, "s_esf_best", cal), "values": dict(c)}
            props[k][f"after_{it}"] = after
            Gt = props[k]["target"]["G"]
            if it == 1 and gp and Gt > 0:
                props[k]["proposed"] = dict(c, grain=round(c["grain"] * Gt / gp["G"], 4))
    (a.out / "calibrate.json").write_text(json.dumps({"frames": cal, "ref_floor": REF_FLOOR, "curves": curves,
                                                      "proposals": props}, indent=1))
    print(f"proposals for {len(props)} films written to", a.out / "calibrate.json")


# ------------------------------------------------------------------ variants: grain corrections measured

# the films whose references are good enough to calibrate grain on (high or medium confidence)
VARIANT_FILMS = ["superia400", "superia200", "xtra800", "portra400uc", "provia100f", "hp5", "fp4", "delta100",
                 "neopan1600", "tmax3200", "trix400", "ektar100", "reala100"]
VARIANT_FRAMES = ["IMG_8924", "IMG_8919", "IMG_8893", "IMG_8899", "IMG_8939"]
FINE_SCALES = [[0.25, 0.9], [0.45, 0.35]]     # V3: the coarse clump smaller and weaker
FINE_SIZE = 0.2                              # V3: grain_size to start from where the calibration hit 0.4
RHO_PER_SIZE = 0.49                          # with FINE_SCALES, rho1 rises about this much per 1 of grain_size
CHROMA_STRONG = 6.0                          # V4: the sensor's colour noise smoothed over 6 pixels, not 2
VARIANTS = {
    "V0": {"knobs": {}, "values": "current", "refit": False, "about": "current settings"},
    "V1": {"knobs": {}, "values": "proposed", "refit": False, "about": "proposed grain and grain_size"},
    "V2": {"knobs": {"GRAIN_SHARED": 0.9}, "values": "proposed", "refit": True,
           "about": "V1 + GRAIN_SHARED 0.9, grain re-fitted"},
    "V3": {"knobs": {"GRAIN_SHARED": 0.9, "GRAIN_SCALES": FINE_SCALES}, "values": "fine", "refit": True,
           "about": f"V2 + GRAIN_SCALES {FINE_SCALES}, grain_size and grain re-fitted to the reference"},
    "V4": {"knobs": {"GRAIN_SHARED": 0.9, "GRAIN_SCALES": FINE_SCALES, "CHROMA_SIGMA": CHROMA_STRONG},
           "values": "fine", "refit": True, "about": f"V3 + CHROMA_SIGMA {CHROMA_STRONG}, re-fitted"},
}


def ref_targets(a, keys):
    """For each film, the references' grain measures: mean, spread and count
    of mid-tone noise, correlation, colour/luminance ratio and noise per tone bin."""
    refs = json.loads((a.out / "metrics" / "refs.json").read_text())
    out = {}
    for k in keys:
        rm = [m for m in refs.get(k, []) if m.get("grain_ok")]
        t = {}
        for f in ("g_mid_code", "g_rho1", "g_chroma_ratio"):
            t[f] = stats([m.get(f) for m in rm])
        t["bins"] = [stats([m["g_bins_code"][i] for m in rm]) for i in range(10)]
        out[k] = t
    return out


def score_set(ms, tgt, mono, weighted=False):
    """Our measures (mean over the frames) against the references': error
    and whether inside the references' +-1 sd (weighted targets: inside
    max(weighted sd, 10 % of the target, a floor), from one reference on)."""
    def mean(f):
        v = [m.get(f) for m in ms if m.get(f) is not None]
        return float(np.mean(v)) if v else None

    res = {}
    for f, name in (("g_mid_code", "grain"), ("g_rho1", "rho1"), ("g_chroma_ratio", "chroma")):
        if f == "g_chroma_ratio" and mono:
            continue
        o = mean(f)
        r, sd, n = tgt[f]
        if o is None or r is None:
            continue
        inside = (n >= 1 and abs(o - r) <= w_spread(f, r, sd)) if weighted else (n >= 2 and abs(o - r) <= sd)
        res[name] = {"ours": o, "ref": r, "sd": sd, "n": n, "err": o - r, "inside": bool(inside)}
    errs, ins, tot = [], 0, 0
    for i in range(10):
        v = [m["g_bins_code"][i] for m in ms if m["g_bins_code"][i] is not None]
        r, sd, n = tgt["bins"][i]
        if not v or r is None:
            continue
        o = float(np.mean(v))
        errs.append(abs(o - r))
        if weighted and n >= 1:
            tot += 1
            ins += abs(o - r) <= w_spread("g_mid_code", r, sd)
        elif n >= 2:
            tot += 1
            ins += abs(o - r) <= sd
    res["bins"] = {"mae": float(np.median(errs)) if errs else None, "inside": ins, "of": tot}
    return res


def cmd_variants(a):
    """V0-V4 (VARIANTS) developed on VARIANT_FRAMES for VARIANT_FILMS and
    measured against the references; where a variant changes how the grain is
    made its grain is re-fitted (twice) so the grain's own mid-tone spread is
    what the calibration asked for. Then the class multipliers on every film
    calibrate proposed values for, with the winner's settings."""
    films = load_films()
    cal = json.loads((a.out / "calibrate.json").read_text())
    props = cal["proposals"]
    frames = VARIANT_FRAMES
    keys = VARIANT_FILMS
    tgt = ref_targets(a, list(props))
    vdir = a.out / "variants"
    vdir.mkdir(parents=True, exist_ok=True)
    base = "variants" if (a.scale or 1.0) == 1.0 else f"variants_s{a.scale:g}"     # half size kept apart
    n = len(keys) * len(frames)
    nc = len(props) * CAL_FRAMES
    plan_start(a.out / "work" / "plan.json", [
        ("Bases without grain", [n, n]), ("V0 current values", [n]), ("V1 proposed grain and grain_size", [n]),
        ("V2 shared grain 0.9", [n, n]), ("V3 finer grain", [n, n, n]), ("V4 stronger colour smoothing", [n, n, n]),
        ("Class multipliers", [nc, nc])] + (day_plan(a) if a.then_daylight else []))
    # the floors: each film without grain, with the default colour smoothing and with V4's
    for tag, kn in (("floor", {}), ("floor_cq", {"CHROMA_SIGMA": CHROMA_STRONG})):
        run_jobs(develop_jobs(a, [(k, {"grain": 0.0}) for k in keys], frames, f"{base}/{tag}", kn), a.workers)
    floors = {tag: measure_ours_dirs(a, [variant_name(k, {"grain": 0.0}) for k in keys], f"{base}/{tag}")
              for tag in ("floor", "floor_cq")}

    def values(k, how):
        cur = {x: films[k][x] for x in ("grain", "grain_size")}
        if how == "current":
            return cur
        p = props[k]["after_2"]["values"]
        v = {"grain": p["grain"], "grain_size": p["grain_size"]}
        if how == "fine" and v["grain_size"] <= 0.4 + 1e-6:
            v["grain_size"] = FINE_SIZE
        return v

    results = {}
    for vname, V in VARIANTS.items():
        kn = V["knobs"]
        fl = floors["floor_cq" if "CHROMA_SIGMA" in kn else "floor"]
        vals = {k: values(k, V["values"]) for k in keys}
        passes = (3 if V["values"] == "fine" else 2) if V["refit"] else 1
        for it in range(passes):
            specs = [(k, vals[k]) for k in keys]
            run_jobs(develop_jobs(a, specs, frames, f"{base}/{vname}", kn), a.workers)
            ms = measure_ours_dirs(a, [variant_name(k, c) for k, c in specs], f"{base}/{vname}")
            if it < passes - 1:                     # re-fit: the grain's own share to the calibration's target
                for k in keys:
                    m = ms[variant_name(k, vals[k])]
                    gp = _grain_part(m, fl[variant_name(k, {"grain": 0.0})], frames)
                    new = dict(vals[k], grain=round(vals[k]["grain"] * props[k]["target"]["G"] / gp["G"], 4))
                    rho_ref = tgt[k]["g_rho1"][0]
                    if V["values"] == "fine" and rho_ref is not None:    # and the size to the reference's correlation
                        rho = float(np.mean([x["g_rho1"] for x in m if x.get("g_rho1") is not None]))
                        new["grain_size"] = round(float(np.clip(vals[k]["grain_size"] + (rho_ref - rho) / RHO_PER_SIZE,
                                                                0.15, 1.5)), 2)
                    vals[k] = new
        res = {}
        for k in keys:
            m = ms[variant_name(k, vals[k])]
            gp = _grain_part(m, fl[variant_name(k, {"grain": 0.0})], frames)
            res[k] = {"values": vals[k], "score": score_set(m, tgt[k], films[k]["mono"]),
                      "G": gp["G"] if gp else None, "G_target": props[k]["target"]["G"]}
        results[vname] = {"about": V["about"], "knobs": kn, "films": res, "summary": summarise(res)}
        print(vname, json.dumps(results[vname]["summary"]), flush=True)
        (vdir / "variants.json").write_text(json.dumps({"frames": frames, "base": base, "scale": a.scale,
                                                         "variants": results}, indent=1))
    # the winner: most films inside the references' spread over the three measures, then the smallest errors
    def rank(v):
        s = results[v]["summary"]
        return (-(s["grain"]["inside"] + s["rho1"]["inside"] + s["chroma"]["inside"] + s["bins"]["inside"]),
                s["rho1"]["mae"] + s["chroma"]["mae"] + s["grain"]["mae"] / 5)
    winner = min([v for v in results if v != "V0"], key=rank)
    print("winner:", winner, flush=True)
    # class multipliers on every calibratable film, with the winner's darkroom settings
    W = VARIANTS[winner]
    kn = W["knobs"]
    def cls(k):
        f = films[k]
        return "mono" if f["mono"] else ("slide" if f["slide"] else "colour neg")
    # the multipliers as asked (from the calibration under the default settings), and the same
    # re-derived from the winner's re-fitted grain on the 13 films
    asked = {"full": {"colour neg": 5.0, "mono": 2.9, "slide": 4.0},
             "cautious": {"colour neg": 4.0, "mono": 2.5, "slide": 2.0}}
    # the multipliers were found with darkroom's grain as it is; if the winner makes grain another
    # way, the same two sets are found again from its re-fitted grain on the 13 films (full = their
    # median by class, cautious = the same share of it as asked)
    sets = dict(asked)
    if W["refit"]:
        der = {}
        for c in ("colour neg", "mono", "slide"):
            r = [results[winner]["films"][k]["values"]["grain"] / films[k]["grain"] for k in keys if cls(k) == c]
            der[c] = round(float(np.median(r)), 2)
        sets = {"full": der, "cautious": {c: round(der[c] * asked["cautious"][c] / asked["full"][c], 2) for c in der}}
    cal_frames = cal["frames"]
    classres = {}
    for sname, mult in sets.items():
        specs = []
        for k in props:
            v = values(k, W["values"])
            v["grain"] = round(films[k]["grain"] * mult[cls(k)], 4)
            specs.append((k, v))
        run_jobs(develop_jobs(a, specs, cal_frames, f"{base}/class_{sname}_{winner}", kn), a.workers)
        ms = measure_ours_dirs(a, [variant_name(k, c) for k, c in specs], f"{base}/class_{sname}_{winner}")
        per = {k: {"values": c, "class": cls(k), "score": score_set(ms[variant_name(k, c)], tgt[k], films[k]["mono"])}
               for k, c in specs}
        n2 = [k for k in per if per[k]["score"].get("grain", {}).get("n", 0) >= 2]
        classres[sname] = {"multipliers": mult, "films": per, "summary": summarise(per),
                           "grain_inside": sum(per[k]["score"]["grain"]["inside"] for k in n2), "grain_of": len(n2)}
        print("class", sname, mult, classres[sname]["grain_inside"], "/", len(n2), flush=True)

    (vdir / "variants.json").write_text(json.dumps({"frames": frames, "base": base, "scale": a.scale,
                                                     "variants": results, "winner": winner,
                                                     "class_runs": classres, "class_frames": cal_frames}, indent=1))
    print("written", vdir / "variants.json")
    if a.then_daylight:
        cmd_daylight(a)


# the colour of the grain: tried on top of darkroom as it is (V4 applied), each with the grain re-fitted
CHROMA_VARIANTS = {
    "V5": {"knobs": {"GRAIN_SHARED": 0.97}, "about": "V4 + GRAIN_SHARED 0.97"},
    "V6": {"knobs": {"GRAIN_RGB": (1.0, 1.0, 1.0)}, "about": "V4 + GRAIN_RGB (1, 1, 1)"},
    "V7": {"knobs": {"GRAIN_SHARED": 1.0, "GRAIN_RGB": (1.0, 1.0, 1.0)}, "about": "V4 + fully shared grain"},
}
KEEP_RENDERS = ("superia400", "portra400uc", "hp5", "trix400")     # kept for the comparison crops


def cmd_chroma(a):
    """CHROMA_VARIANTS on VARIANT_FILMS x VARIANT_FRAMES at full size, starting
    from the films and darkroom as they are now; the grain re-fitted once so
    its own mid-tone spread stays at the calibration's target. A variant's
    pictures are deleted once measured (but KEEP_RENDERS)."""
    films = load_films()
    props = json.loads((a.out / "calibrate.json").read_text())["proposals"]
    frames, keys = VARIANT_FRAMES, VARIANT_FILMS
    tgt = ref_targets(a, keys)
    n = len(keys) * len(frames)
    plan_start(a.out / "work" / "plan.json", [(f"{v} {V['about']}", [n, n]) for v, V in CHROMA_VARIANTS.items()])
    # the floor as darkroom is now (its colour smoothing): measured before, CHROMA_SIGMA 6
    fl = measure_ours_dirs(a, [variant_name(k, {"grain": 0.0}) for k in keys], "variants/floor_cq")
    results = {}
    for vname, V in CHROMA_VARIANTS.items():
        kn = V["knobs"]
        vals = {k: {"grain": films[k]["grain"], "grain_size": films[k]["grain_size"]} for k in keys}
        for it in range(2):
            specs = [(k, vals[k]) for k in keys]
            run_jobs(develop_jobs(a, specs, frames, f"chroma/{vname}", kn), a.workers)
            ms = measure_ours_dirs(a, [variant_name(k, c) for k, c in specs], f"chroma/{vname}")
            if it == 0:
                for k in keys:
                    gp = _grain_part(ms[variant_name(k, vals[k])], fl[variant_name(k, {"grain": 0.0})], frames)
                    vals[k] = dict(vals[k], grain=round(vals[k]["grain"] * props[k]["target"]["G"] / gp["G"], 4))
            for k, c in specs:                                  # measured: the pictures can go
                if k not in KEEP_RENDERS or it == 0:
                    for p in (a.out / "chroma" / vname / variant_name(k, c)).glob("*.png"):
                        p.unlink()
        res = {}
        for k in keys:
            m = ms[variant_name(k, vals[k])]
            gp = _grain_part(m, fl[variant_name(k, {"grain": 0.0})], frames)
            res[k] = {"values": vals[k], "score": score_set(m, tgt[k], films[k]["mono"]),
                      "G": gp["G"] if gp else None, "G_target": props[k]["target"]["G"]}
        results[vname] = {"about": V["about"], "knobs": {k: list(v) if isinstance(v, tuple) else v for k, v in kn.items()},
                          "films": res, "summary": summarise(res)}
        print(vname, json.dumps(results[vname]["summary"]), flush=True)
        (a.out / "variants" / "chroma.json").write_text(json.dumps({"frames": frames, "variants": results}, indent=1))
    print("written", a.out / "variants" / "chroma.json", flush=True)


V8_DAY = ["D01_650D_IMG_9731", "D05_70D_MG_5814"]       # daylight frames added to VARIANT_FRAMES for V8
V8_CROP_FILMS = ("trix400", "portra400uc", "fp4", "hp5", "superia400", "reala100")
V8_CROP_FRAMES = ["IMG_8924", "D05_70D_MG_5814"]
CHROMA_AGREE_CV, CHROMA_AGREE_RATIO = 0.40, 2.5         # the references agree on colour noise enough to fit to
SHARED_MIN, SHARED_PROBE_LO = 0.90, 0.93


def chroma_fit_films(a, keys, films):
    """Colour films whose references agree on the colour/luminance noise ratio (weighted sd under
    CHROMA_AGREE_CV of the mean and max/min under CHROMA_AGREE_RATIO, over every reference good for grain)."""
    refs = json.loads((a.out / "metrics" / "refs.json").read_text())
    out = {}
    for k in keys:
        if films[k]["mono"]:
            continue
        rm = [m for m in refs.get(k, []) if m.get("grain_ok") and m.get("g_chroma_ratio") is not None
              and (m.get("g_n_mid") or 0) > 0]
        v = [m["g_chroma_ratio"] for m in rm]
        mu, sd, n = wstats(v, [m["g_n_mid"] for m in rm])
        if n >= 2 and mu and sd / mu < CHROMA_AGREE_CV and min(v) > 0 and max(v) / min(v) <= CHROMA_AGREE_RATIO:
            out[k] = {"cv": sd / mu, "range": [min(v), max(v)]}
    return out


def _merge(*dicts):
    out = {}
    for d in dicts:
        for k, v in d.items():
            out.setdefault(k, []).extend(v)
    return out


def _shared_fit(points, target):
    """k (grain_shared) for the target colour ratio from two (k, ratio) points: ratio^2 = A + B (1 - k^2)."""
    (k0, c0), (k1, c1) = points[-2], points[-1]
    s0, s1 = 1 - k0 * k0, 1 - k1 * k1
    if abs(s1 - s0) < 1e-9:
        return k1
    B = (c1 * c1 - c0 * c0) / (s1 - s0)
    A = c1 * c1 - B * s1
    if B <= 1e-9:
        return k1
    s = float(np.clip((target * target - A) / B, 0.0, 1 - SHARED_MIN ** 2))
    return round(math.sqrt(1 - s), 3)


def cmd_weighted(a):
    """V8: the 13 films' grain and grain_size fitted again from the applied V5, to targets weighted
    by each reference's flat blocks (ref_targets_w), on VARIANT_FRAMES + V8_DAY at full size; and,
    where the references agree on it, the film's own grain_shared fitted to their colour noise.
    Three passes; the last is measured, not corrected. Nothing is written to films.json."""
    films = load_films()
    keys, frames = VARIANT_FILMS, VARIANT_FRAMES + V8_DAY
    tgt_old, tgt_w = ref_targets(a, keys), ref_targets_w(a, keys)
    cfit = chroma_fit_films(a, keys, films)
    print("colour noise fitted for:", {k: round(v["cv"], 2) for k, v in cfit.items()}, flush=True)
    wdir = a.out / "weighted"
    wdir.mkdir(parents=True, exist_ok=True)
    n = len(keys) * len(frames)
    plan_start(a.out / "work" / "plan.json", [("V8 pass 1 (and V5 for the crops)", [n + len(V8_CROP_FILMS) * len(V8_CROP_FRAMES)]),
                                               ("V8 pass 2", [n]), ("V8 pass 3", [n])])
    off = {"grain": 0.0}
    fl = _merge(measure_ours_dirs(a, [variant_name(k, off) for k in keys], "variants/floor_cq"),
                measure_ours_dirs(a, [variant_name(k, off) for k in keys], "day_grain/floor"))
    fl = {vn: [m for m in v if m["file"][:-4] in frames] for vn, v in fl.items()}
    v5 = {k: {"grain": films[k]["grain"], "grain_size": films[k]["grain_size"]} for k in keys}
    ind = measure_ours_dirs(a, [variant_name(k, v5[k]) for k in keys], "chroma/V5")
    day = measure_ours_dirs(a, keys, "day_grain/now")
    base = {k: [m for m in ind.get(variant_name(k, v5[k]), []) if m["file"][:-4] in VARIANT_FRAMES]
               + [m for m in day.get(k, []) if m["file"][:-4] in V8_DAY] for k in keys}
    for k in keys:
        assert len(base[k]) == len(frames), (k, len(base[k]))

    def Gt(k):
        T = tgt_w[k]["g_mid_code"][0]
        return math.sqrt(max(T * T - REF_FLOOR ** 2, 0.01))

    def mean(ms, f):
        v = [m.get(f) for m in ms if m.get(f) is not None]
        return float(np.mean(v)) if v else None

    def refit(k, vals, ms):
        gp = _grain_part(ms, fl[variant_name(k, off)], frames)
        new = dict(vals, grain=round(vals["grain"] * Gt(k) / gp["G"], 4))
        rho_t, rho = tgt_w[k]["g_rho1"][0], mean(ms, "g_rho1")
        if rho_t is not None and rho is not None:
            new["grain_size"] = round(float(np.clip(vals["grain_size"] + (rho_t - rho) / RHO_PER_SIZE, 0.15, 1.5)), 2)
        return new

    points = {k: [(DARKROOM_KNOBS["GRAIN_SHARED"], mean(base[k], "g_chroma_ratio"))] for k in cfit}
    vals = {}
    for k in keys:
        vals[k] = refit(k, v5[k], base[k])
        if k in cfit:
            c0, ct = points[k][0][1], tgt_w[k]["g_chroma_ratio"][0]
            vals[k]["grain_shared"] = 1.0 if ct < c0 else SHARED_PROBE_LO
    history = [{"pass": 0, "values": v5}]
    for it in range(3):
        specs = [(k, vals[k]) for k in keys]
        jobs = _day_jobs(a, specs, frames, f"weighted/V8_p{it + 1}")      # what was measured before is not redone
        if it == 0:
            jobs += develop_jobs(a, [(k, v5[k]) for k in V8_CROP_FILMS], V8_CROP_FRAMES, "weighted/V5")
        run_jobs(jobs, a.workers)
        ms = measure_ours_dirs(a, [variant_name(k, c) for k, c in specs], f"weighted/V8_p{it + 1}")
        history.append({"pass": it + 1, "values": {k: dict(v) for k, v in vals.items()},
                        "measured": {k: {f: mean(ms[variant_name(k, vals[k])], f) for f in ("g_mid_code", "g_rho1", "g_chroma_ratio")}
                                     for k in keys}})
        for k, c in specs:                      # measured: the pictures can go (the crop films' last kept)
            if k in V8_CROP_FILMS and it == 2:
                for p in (a.out / "weighted" / f"V8_p{it + 1}" / variant_name(k, c)).glob("*.png"):
                    if p.stem not in V8_CROP_FRAMES:
                        p.unlink()
                continue
            for p in (a.out / "weighted" / f"V8_p{it + 1}" / variant_name(k, c)).glob("*.png"):
                p.unlink()
        final = {k: ms[variant_name(k, vals[k])] for k in keys}
        print(f"V8 pass {it + 1}", json.dumps(summarise({k: {"score": score_set(final[k], tgt_w[k], films[k]["mono"], True), "weighted": True}
                                                       for k in keys})), flush=True)
        if it < 2:
            for k in keys:
                m = final[k]
                new = refit(k, vals[k], m)
                if k in cfit:
                    points[k].append((vals[k]["grain_shared"], mean(m, "g_chroma_ratio")))
                    new["grain_shared"] = _shared_fit(points[k], tgt_w[k]["g_chroma_ratio"][0])
                vals[k] = new
        (wdir / "v8_progress.json").write_text(json.dumps({"history": history}, indent=1))
    # the last pass measured: scores against both targets, V5 and V8
    res = {}
    for name, sets, vv in (("V5", base, v5), ("V8", final, vals)):
        res[name] = {"values": vv}
        for tname, tg, wtd in (("old", tgt_old, False), ("weighted", tgt_w, True)):
            per = {}
            for k in keys:
                gp = _grain_part(sets[k], fl[variant_name(k, off)], frames)
                per[k] = {"values": vv[k], "score": score_set(sets[k], tg[k], films[k]["mono"], wtd),
                          "G": gp["G"] if gp else None, "G_target": Gt(k) if wtd else None, "weighted": wtd}
            res[name][tname] = {"films": per, "summary": summarise(per)}
        print(name, "old", json.dumps(res[name]["old"]["summary"]), flush=True)
        print(name, "weighted", json.dumps(res[name]["weighted"]["summary"]), flush=True)
    out = {"frames": frames, "chroma_fit": cfit, "targets_old": tgt_old, "targets_w": tgt_w,
           "results": res, "history": history, "darkroom": {k: list(v) if isinstance(v, tuple) else v
                                                             for k, v in DARKROOM_KNOBS.items()}}
    (wdir / "v8.json").write_text(json.dumps(out, indent=1))
    print("written", wdir / "v8.json", flush=True)


ISO_SET = "iso3200"
ISO_FILMS = VARIANT_FILMS + ["velvia50", "portra160"]
ISO_FRAMES_N = 6                    # the ISO 3200 frames with the most flat mid-tone area (portra400uc's floor)
ISO_FLOOR_CMP = ("portra400uc", "provia100f", "hp5")       # the floor compared over ISO on these
ISO_LOW = ["D01_650D_IMG_9731", "D05_70D_MG_5814"]          # ISO 100
ISO_INDOOR = ["IMG_8893", "IMG_8919", "IMG_8939"]          # ISO 800, 1600, 3200 (indoor, lamp light)
ISO_CROP_FILMS = ("tmax3200", "hp5", "trix400", "ektar100", "provia100f", "portra400uc")


def wait_for_user():
    """While the user develops in the app (a develop.py process), wait."""
    def busy():
        for d in Path("/proc").iterdir():
            if not d.name.isdigit() or int(d.name) == os.getpid():
                continue
            try:
                c = (d / "cmdline").read_bytes().replace(b"\0", b" ").decode(errors="replace")
            except OSError:
                continue
            if "develop.py" in c and "filmcheck" not in c and "bash -c" not in c:
                return True
        return False
    t0 = None
    while busy():
        if t0 is None:
            t0 = time.time()
            print("  paused: the app is developing", flush=True)
        time.sleep(20)
    if t0 is not None:
        print(f"  resumed after {time.time() - t0:.0f} s", flush=True)


def _iso_batch(a, jobs, subdir_names, keep=lambda vn, f: False):
    wait_for_user()
    run_jobs(jobs, a.workers)
    out = {}
    for sub, names in subdir_names:
        out.update(measure_ours_dirs(a, names, sub))
        for vn in names:
            for p in (a.out / sub / vn).glob("*.png"):
                if not keep(vn, p.stem):
                    p.unlink()
    return out


def cmd_iso(a):
    """The camera's own noise at ISO 3200 against the grain added (films.json and darkroom as they are):
    the floor (no grain) and the total, per film, on the ISO 3200 frames (frames.json set iso3200), the
    floor also at ISO 100 and indoors (ISO 800-3200), the total also at ISO 100. Pictures deleted once
    measured, but the crop films'."""
    allf = json.loads((a.card / "frames.json").read_text())
    iso_names = [f["name"] for f in allf if f.get("set") == ISO_SET]
    off = {"grain": 0.0}
    idir = a.out / "iso"
    idir.mkdir(parents=True, exist_ok=True)
    nf = len(ISO_FILMS)
    plan_start(a.out / "work" / "plan.json", [
        ("ISO 3200: noise without grain, frame selection", [len(iso_names)]),
        ("ISO 3200: without grain and with V8, all films", [(nf - 1) * ISO_FRAMES_N + nf * ISO_FRAMES_N]),
        ("Comparison: ISO 100 and indoor frames", [len(ISO_FLOOR_CMP) * (len(ISO_LOW) + len(ISO_INDOOR)) + nf * len(ISO_LOW) * 2])])
    a.scale = 1.0
    a.force = False
    # 1. the floor of one film on every ISO 3200 frame: which frames have flat mid-tone area
    probe = "portra400uc"
    ms = _iso_batch(a, _day_jobs(a, [(probe, off)], iso_names, "iso/floor"), [("iso/floor", [variant_name(probe, off)])],
                    keep=lambda vn, f: True)
    pm = {m["file"][:-4]: m for m in ms[variant_name(probe, off)]}
    frames = sorted(iso_names, key=lambda n: -(pm[n].get("g_n_mid") or 0))[:ISO_FRAMES_N]
    crop = frames[0]
    print("ISO 3200 frames:", frames, "crop frame:", crop, {n: pm[n].get("g_n_mid") for n in iso_names}, flush=True)
    keep_crop = lambda vn, f: vn.split("@")[0] in ISO_CROP_FILMS and f in (crop, "D05_70D_MG_5814")
    for p in (a.out / "iso/floor" / variant_name(probe, off)).glob("*.png"):
        if p.stem != crop:
            p.unlink()
    # 2. floor and total for every film on the chosen frames
    fl_names = [variant_name(k, off) for k in ISO_FILMS]
    jobs = _day_jobs(a, [(k, off) for k in ISO_FILMS], frames, "iso/floor") + _day_jobs(a, [(k, {}) for k in ISO_FILMS], frames, "iso/v8")
    _iso_batch(a, jobs, [("iso/floor", fl_names), ("iso/v8", ISO_FILMS)], keep_crop)
    # 3. the floor over ISO (three films), and every film at ISO 100 with and without grain
    jobs = _day_jobs(a, [(k, off) for k in ISO_FLOOR_CMP], ISO_LOW + ISO_INDOOR, "iso/floor_cmp")
    jobs += _day_jobs(a, [(k, {}) for k in ISO_FILMS], ISO_LOW, "iso/low") + _day_jobs(a, [(k, off) for k in ISO_FILMS], ISO_LOW, "iso/low_floor")
    _iso_batch(a, jobs, [("iso/floor_cmp", [variant_name(k, off) for k in ISO_FLOOR_CMP]), ("iso/low", ISO_FILMS),
                         ("iso/low_floor", fl_names)], keep_crop)
    res = {}
    for sub, names in (("iso/floor", fl_names), ("iso/v8", ISO_FILMS), ("iso/floor_cmp", [variant_name(k, off) for k in ISO_FLOOR_CMP]),
                       ("iso/low", ISO_FILMS), ("iso/low_floor", fl_names)):
        res[sub] = measure_ours_dirs(a, names, sub)
    res["iso/floor"] = {vn: [m for m in v if m["file"][:-4] in frames] for vn, v in res["iso/floor"].items()}
    (idir / "iso.json").write_text(json.dumps({"frames": frames, "crop": crop, "all_iso_frames": iso_names,
                                               "films": ISO_FILMS, "measures": res,
                                               "darkroom": {k: list(v) if isinstance(v, tuple) else v for k, v in DARKROOM_KNOBS.items()}}))
    print("written", idir / "iso.json", flush=True)


WALL_SET = "wall"
WALL_SWEEP = ("portra400", "ektar100", "hp5")        # every ISO, both frames: a neutral, a fine-grain colour, a B&W film
WALL_ISOS = (100, 400, 800, 1600, 3200)              # every film, the first frame of each
WALL_CROP_FILMS = ("ektar100", "provia100f", "portra400uc", "hp5")
WALL_CROP_ISOS = (100, 800, 3200)
WALL_BIN = 16                                        # tone bins of the wall's fall-off, luma code values


def measure_wall(path, mono):
    """Noise of the grey wall by tone (its light fall-off gives the tones): in bins of WALL_BIN code
    values, the median luma, L*, chroma (a*, b*) spread of the flat blocks' high-passed residual
    (the picture less its gaussian blur, so the smooth fall-off is not counted) and rho1; and the
    usual grain measures."""
    rgb = load_png(path)
    g = grain_blocks(rgb)
    ok = np.flatnonzero(g["ok"])
    out = {"file": path.name, "wall_bins": []}
    for lo in range(0, 256, WALL_BIN):
        idx = ok[(g["tone"][ok] >= lo) & (g["tone"][ok] < lo + WALL_BIN)]
        if len(idx) < 8:
            continue
        ca, cb = np.median(g["sd"]["a"][idx]), np.median(g["sd"]["b"][idx])
        r1, _ = acf_rho(g["resY"], idx)
        out["wall_bins"].append({"lo": lo, "n": int(len(idx)), "Y": float(np.median(g["sd"]["Y"][idx])),
                                 "L": float(np.median(g["sd"]["L"][idx])), "chroma": float(math.sqrt((ca * ca + cb * cb) / 2)),
                                 "rho1": float(r1)})
    out.update({"g_" + k: v for k, v in measure_grain(rgb).items()})
    return out


def _wall_measure(a, sub, names, keep):
    films = load_films()
    res, todo = {}, []
    for vn in names:
        for p in sorted((a.out / sub / vn).glob("*.png")):
            todo.append((vn, p, films[vn.split("@")[0]]["mono"], a.out / "metrics" / sub / vn / (p.stem + ".json")))
    if todo:
        with ProcessPoolExecutor(max_workers=a.workers, mp_context=multiprocessing.get_context("spawn")) as ex:
            futs = {ex.submit(measure_wall, p, mono): (vn, p, j) for vn, p, mono, j in todo}
            for fu in as_completed(futs):
                vn, p, j = futs[fu]
                j.parent.mkdir(parents=True, exist_ok=True)
                j.write_text(json.dumps(fu.result()))
                if not keep(vn, p.stem):
                    p.unlink()
    for vn in names:
        res[vn] = [json.loads(j.read_text()) for j in sorted((a.out / "metrics" / sub / vn).glob("*.json"))]
    return res


def cmd_wall(a):
    """The noise table: a grey wall shot at ISO 100-3200 (frames.json set wall), developed without grain
    (the floor) and, for the crops, with the films as they are; measured by tone (measure_wall)."""
    allf = [f for f in json.loads((a.card / "frames.json").read_text()) if f.get("set") == WALL_SET]
    by_iso = {}
    for f in allf:
        by_iso.setdefault(f["iso"], []).append(f["name"])
    first = {iso: sorted(v)[0] for iso, v in by_iso.items()}
    off = {"grain": 0.0}
    keep = lambda vn, f: vn.split("@")[0] in WALL_CROP_FILMS and f in [first[i] for i in WALL_CROP_ISOS]
    others = [k for k in ISO_FILMS + ["portra400"] if k not in WALL_SWEEP]
    plan_start(a.out / "work" / "plan.json", [("Wall: noise without grain, all ISOs (3 films)", [len(WALL_SWEEP) * len(allf)]),
                                               ("Wall: the other films at 100/400/800/1600/3200 and V8 for the crops",
                                                [len(others) * len(WALL_ISOS) + len(WALL_CROP_FILMS) * len(WALL_CROP_ISOS)])])
    a.scale, a.force = 1.0, False
    names = [f["name"] for f in allf]
    wait_for_user()
    run_jobs(_day_jobs(a, [(k, off) for k in WALL_SWEEP], names, "wall/floor"), a.workers)
    _wall_measure(a, "wall/floor", [variant_name(k, off) for k in WALL_SWEEP], keep)
    wait_for_user()
    jobs = _day_jobs(a, [(k, off) for k in others], [first[i] for i in WALL_ISOS], "wall/floor")
    jobs += _day_jobs(a, [(k, {}) for k in WALL_CROP_FILMS], [first[i] for i in WALL_CROP_ISOS], "wall/v8")
    run_jobs(jobs, a.workers)
    fl = _wall_measure(a, "wall/floor", [variant_name(k, off) for k in list(WALL_SWEEP) + others], keep)
    v8 = _wall_measure(a, "wall/v8", list(WALL_CROP_FILMS), keep)
    (a.out / "wall").mkdir(parents=True, exist_ok=True)
    (a.out / "wall" / "wall.json").write_text(json.dumps({"frames": allf, "first": first, "floor": fl, "v8": v8,
                                                          "sweep": WALL_SWEEP, "films": list(WALL_SWEEP) + others}))
    print("written", a.out / "wall" / "wall.json", flush=True)


DAY_HALF = 0.5          # tone, colour, halation and edges agree at half size (validated); grain does not
DAY_CHUNK = 10          # films developed, measured and their pictures deleted at a time (/tmp is small)
DAY_GRAIN_FRAMES = 6    # daylight frames developed at full size for grain
DAY_KEEP = ("portra400", "superia400", "portra400uc", "ektar100", "velvia50", "hp5")   # half-size pictures kept
GARDEN_DAY = "2025:05:15"   # most of the daylight frames are one garden shoot: scene bias is checked against the rest
TONE_DAY = ["black", "white", "toe", "shoulder", "L10", "L50", "L90", "cast_sh_a", "cast_sh_b", "cast_mid_a",
            "cast_mid_b", "cast_hi_a", "cast_hi_b", "C50", "C90", "hue_warm", "hue_green", "tint", "esf", "hal_peak"]
DAY_EXTRA = {"L10": ("t_L10", 4.0), "L50": ("t_L50", 4.0), "L90": ("t_L90", 4.0)}   # tone curve points, not in METRICS


def day_frames(a):
    """The added daylight frames (filmcheck/frames/frames.json): name, camera, ISO, when."""
    return [f for f in json.loads((a.card / "frames.json").read_text()) if f.get("set", "day") == "day"]


def day_plan(a):
    fr = day_frames(a)
    keys = list(load_films())
    return [("Daylight frames: all films, half size",
             [len(keys[i:i + DAY_CHUNK]) * len(fr) for i in range(0, len(keys), DAY_CHUNK)]),
            ("Daylight frames: grain at full size", [len(VARIANT_FILMS) * DAY_GRAIN_FRAMES * 2])]


def _day_jobs(a, specs, frames, subdir):
    # develop_jobs, less the pictures measured before (their PNGs are deleted after measuring)
    return [j for j in develop_jobs(a, specs, frames, subdir)
            if not (a.out / "metrics" / subdir / j[6].parent.name / (j[6].stem + ".json")).exists()]


def _drop_renders(a, subdir, names, keep=()):
    for vn in names:
        if vn.split("@")[0] in keep:
            continue
        for p in (a.out / subdir / vn).glob("*.png"):
            p.unlink()


def cmd_daylight(a):
    """The daylight frames with the code as it is: every film at half size
    for tone, colour, halation and edges (measured, then the pictures
    deleted, a few films kept), and the 13 films' grain at full size, with
    and without grain (the floor), on DAY_GRAIN_FRAMES of them."""
    films = load_films()
    fr = day_frames(a)
    names = [f["name"] for f in fr]
    garden = {f["name"]: f["when"].startswith(GARDEN_DAY) for f in fr}
    ddir = a.out / "daylight"
    ddir.mkdir(parents=True, exist_ok=True)
    plan_start(a.out / "work" / "plan.json", day_plan(a))
    keep = a.scale
    a.scale = DAY_HALF
    sub = f"day_s{DAY_HALF:g}"
    keys = list(films)
    ms = {}
    for i in range(0, len(keys), DAY_CHUNK):
        ch = keys[i:i + DAY_CHUNK]
        run_jobs(_day_jobs(a, [(k, {}) for k in ch], names, sub), a.workers)
        ms.update(measure_ours_dirs(a, ch, sub))
        _drop_renders(a, sub, ch, DAY_KEEP)
        print(f"  {i + len(ch)}/{len(keys)} films measured", flush=True)
    # grain: the frames off the garden shoot first, then the garden's cleanest (portra400's noise per flat block)
    p4 = {m["file"][:-4]: m for m in ms["portra400"]}
    usable = [n for n in names if (p4[n].get("g_n_mid") or 0) >= 20]
    noise = lambda n: (p4[n]["g_mid_code"] or 99) / math.sqrt(p4[n]["g_n_mid"])
    clean = ([n for n in usable if not garden[n]] + sorted([n for n in usable if garden[n]], key=noise))[:DAY_GRAIN_FRAMES]
    print("grain frames:", clean, flush=True)
    a.scale = 1.0
    off = {"grain": 0.0}
    run_jobs(_day_jobs(a, [(k, {}) for k in VARIANT_FILMS], clean, "day_grain/now")
             + _day_jobs(a, [(k, off) for k in VARIANT_FILMS], clean, "day_grain/floor"), a.workers)
    g = measure_ours_dirs(a, VARIANT_FILMS, "day_grain/now")
    fl = measure_ours_dirs(a, [variant_name(k, off) for k in VARIANT_FILMS], "day_grain/floor")
    _drop_renders(a, "day_grain/now", VARIANT_FILMS, KEEP_RENDERS)
    _drop_renders(a, "day_grain/floor", [variant_name(k, off) for k in VARIANT_FILMS])
    a.scale = keep
    out = {"frames": fr, "grain_frames": clean, "half": ms, "grain": g, "floor": fl,
           "darkroom": {k: list(v) if isinstance(v, tuple) else v for k, v in DARKROOM_KNOBS.items()}}
    (ddir / "daylight.json").write_text(json.dumps(out))
    print("written", ddir / "daylight.json", flush=True)


def cmd_dayreport(a):
    """The daylight frames against the references, film by film: our mean
    less the references', whether it lies inside their spread, whether the
    frames agree (the same sign on most of them, and on the frames off the
    garden shoot too), and what the indoor frames gave. A consistent
    difference is an observation, with a confidence; nothing is changed
    (the LUTs and the tone and colour settings stay as they are)."""
    films = load_films()
    dj = json.loads((a.out / "daylight" / "daylight.json").read_text())
    fr = dj["frames"]
    names = [f["name"] for f in fr]
    garden = {f["name"]: f["when"].startswith(GARDEN_DAY) for f in fr}
    half = dj["half"]
    refs = json.loads((a.out / "metrics" / "refs.json").read_text())
    table = json.loads((a.out / "validate" / "validate.json").read_text())["synthetic"]

    def pick(cond):
        return {k: [m for m in v if cond(m["file"][:-4])] for k, v in half.items()}

    groups = {"indoor": compare(a), "day_all": compare(a, ours=half),
              "day_garden": compare(a, ours=pick(lambda n: garden[n])),
              "day_other": compare(a, ours=pick(lambda n: not garden[n]))}
    groups["day_grain"] = compare(a, ours=dj["grain"], keys=VARIANT_FILMS)
    if a.run:
        for gname, rows in groups.items():
            write_results_csv(rows, a.run / gname / "results.csv")
    G = {g: {r["key"]: r for r in rows} for g, rows in groups.items()}
    fields = {n: (f, fa) for n, _, f, _, fa, _ in METRICS}
    fields.update(DAY_EXTRA)

    def ref_stats(key, field, name):
        rm = refs.get(key, [])
        if name == "hal_peak":
            rm = [m for m in rm if m.get("h_lamps", 0) >= 2]
        if name == "esf":
            rm = [m for m in rm if m.get("grain_ok")]
        return stats([add_derived(dict(m), table).get(field) for m in rm])

    obs, per_film = [], {}
    for key, d in films.items():
        per_film[key] = {}
        for name in TONE_DAY:
            if name not in fields or (d["mono"] and name.startswith(("cast", "C5", "C9", "hue"))) \
                    or (name == "tint" and not d["mono"]):
                continue
            field, tol = fields[name]
            r_mean, r_sd, r_n = ref_stats(key, field, name)
            ms = [m for m in half.get(key, []) if m.get(field) is not None
                  and (name != "hal_peak" or m.get("h_lamps", 0) >= 2)]
            if r_mean is None or not ms:
                continue
            dif = {m["file"][:-4]: m[field] - r_mean for m in ms}
            vals = list(dif.values())
            mean = float(np.mean(vals))
            sign = np.sign(mean)
            agree = sum(1 for v in vals if np.sign(v) == sign) / len(vals)
            other = [v for n, v in dif.items() if not garden[n]]
            other_agree = bool(other) and all(np.sign(v) == sign for v in other)
            spread = max(r_sd or 0.0, tol)
            outside = r_n >= 2 and abs(mean) > spread
            ind = G["indoor"].get(key, {}).get("metrics", {}).get(name, {}).get("diff")
            ind_same = ind is not None and np.sign(ind) == sign and abs(ind) > 0.5 * spread
            fsd = float(np.std(vals))
            conf = None
            # the frames off the garden shoot must show it too, and beyond the spread for "high"; the indoor
            # frames are lamp-lit and the garden late-afternoon sun, both warm, so for casts they do not count
            # as independent; tone-curve points depend on the scene and stay "low" at most
            o_mean = float(np.mean(other)) if other else None
            other_out = other_agree and abs(o_mean) > spread
            other_half = other_agree and abs(o_mean) > 0.5 * spread
            ind_ok = ind_same and not name.startswith(("cast", "hue", "C5", "C9"))
            if outside and agree >= 0.8 and abs(mean) > fsd:
                conf = "high" if (other_out and r_n >= 3 and (ind_ok or ind_same)) else \
                       "medium" if other_half else "low"
                if name in DAY_EXTRA:
                    conf = "low"
            rec = {"film": key, "measure": name, "ours_day": float(np.mean([m[field] for m in ms])), "ref": r_mean,
                   "ref_sd": r_sd, "ref_n": r_n, "diff_day": mean, "frames_sd": fsd, "n_frames": len(vals),
                   "same_sign": agree, "other_frames": len(other), "other_agree": other_agree,
                   "diff_garden": float(np.mean([v for n, v in dif.items() if garden[n]])) if any(garden[n] for n in dif) else None,
                   "diff_other": float(np.mean(other)) if other else None, "diff_indoor": ind,
                   "outside_spread": bool(outside), "observation": conf}
            per_film[key][name] = rec
            if conf:
                obs.append(rec)
    # grain on the daylight frames against the indoor ones (V5 as applied) and the references
    ch = json.loads((a.out / "variants" / "chroma.json").read_text())["variants"].get("V5", {}).get("films", {})
    grain = {}
    off = {"grain": 0.0}
    for k in VARIANT_FILMS:
        gp = _grain_part(dj["grain"].get(k, []), dj["floor"].get(variant_name(k, off), []), dj["grain_frames"])
        rr = G["day_grain"][k]["metrics"]
        grain[k] = {"total_day": rr["grain_mid"]["ours"], "ref": rr["grain_mid"]["ref"],
                    "ref_sd": rr["grain_mid"]["ref_sd"], "floor_day": gp and gp["F"], "G_day": gp and gp["G"],
                    "G_indoor": ch.get(k, {}).get("G"), "G_target": ch.get(k, {}).get("G_target"),
                    "total_indoor": ch.get(k, {}).get("score", {}).get("grain", {}).get("ours"),
                    "rho1_day": rr["rho1"]["ours"], "rho1_ref": rr["rho1"]["ref"],
                    "chroma_day": rr["chroma_ratio"]["ours"], "chroma_ref": rr["chroma_ratio"]["ref"],
                    "chroma_indoor": ch.get(k, {}).get("score", {}).get("chroma", {}).get("ours")}
    # per measure over the films: median signed / absolute gap and how many inside, by group
    gaps = {}
    for gname, rows in groups.items():
        gaps[gname] = {}
        for mname in GAP_METRICS:
            d = [r["metrics"][mname]["diff"] for r in rows if mname in r["metrics"] and r["metrics"][mname]["diff"] is not None
                 and not (r["mono"] and mname.startswith(("cast", "C5", "C9", "hue", "chroma")))]
            ins = [abs(r["metrics"][mname]["diff"]) <= (r["metrics"][mname]["ref_sd"] or 0)
                   for r in rows if mname in r["metrics"] and r["metrics"][mname]["diff"] is not None
                   and r["metrics"][mname]["ref_n"] >= 2]
            gaps[gname][mname] = {"abs": float(np.median(np.abs(d))) if d else None,
                                  "signed": float(np.median(d)) if d else None, "n": len(d),
                                  "inside": int(sum(ins)), "of": len(ins)}
    summ = {"frames": fr, "grain_frames": dj["grain_frames"], "garden": [n for n in names if garden[n]],
            "gaps": gaps, "grain": grain, "observations": obs, "per_film": per_film, "darkroom": dj.get("darkroom")}
    (a.out / "daylight" / "summary.json").write_text(json.dumps(summ, indent=1))
    if a.run:
        import csv
        a.run.mkdir(parents=True, exist_ok=True)
        cols = ["film", "measure", "observation", "diff_day", "ref", "ref_sd", "ref_n", "ours_day", "frames_sd",
                "n_frames", "same_sign", "other_frames", "other_agree", "diff_garden", "diff_other", "diff_indoor",
                "outside_spread"]
        with open(a.run / "per_film.csv", "w", newline="") as fh:
            w = csv.DictWriter(fh, cols)
            w.writeheader()
            for k in per_film:
                for rec in per_film[k].values():
                    w.writerow({c: (round(rec[c], 3) if isinstance(rec[c], float) else rec[c]) for c in cols})
        (a.run / "summary.json").write_text(json.dumps(summ, indent=1))
    # a page of its own
    H = [f"<!DOCTYPE html><html><head><meta charset='utf-8'><title>Film check: daylight frames</title><style>"
         "body{font:13px/1.4 system-ui,sans-serif;margin:20px}table{border-collapse:collapse;margin:6px 0}td,th{border:1px solid #ddd;"
         "padding:2px 6px;text-align:right}th{background:#eee}td.l{text-align:left}.small{color:#666}"
         ".high{background:#ffd9d0}.medium{background:#fff1c9}.low{background:#eef}</style></head><body>",
         "<h1>Daylight frames against the references</h1>",
         f"<p class=small>{len(fr)} frames ({', '.join(names)}); {sum(garden.values())} of them are one garden shoot "
         f"({GARDEN_DAY}), so a difference seen only there may be the scene. Darkroom as applied (V5). Tone, colour, "
         "halation, edges: every film at half size (validated against full size). Grain: full size, "
         f"{len(VARIANT_FILMS)} films, frames {', '.join(dj['grain_frames'])}, with a grain=0 develop for the floor. "
         "Observation: our daylight mean outside the references' spread (max of sd and the measure's tolerance), "
         "the same sign on at least 80% of the frames, and larger than the frames' own spread. High: also on the "
         "frames off the garden shoot and indoors, refs n &ge; 3; medium: one of those; low: neither. "
         "Observations only: nothing in the LUTs or films.json is changed from them.</p>",
         "<h2>Observations</h2><table><tr><th class=l>film</th><th class=l>measure</th><th>confidence</th><th>ours - ref</th>"
         "<th>ref sd (n)</th><th>frames sd</th><th>same sign</th><th>garden</th><th>other</th><th>indoor</th></tr>"]
    for o in sorted(obs, key=lambda o: ({"high": 0, "medium": 1, "low": 2}[o["observation"]], o["film"])):
        H.append(f"<tr class={o['observation']}><td class=l>{o['film']}</td><td class=l>{o['measure']}</td>"
                 f"<td>{o['observation']}</td><td>{fmt(o['diff_day'])}</td><td>{fmt(o['ref_sd'])} ({o['ref_n']})</td>"
                 f"<td>{fmt(o['frames_sd'])}</td><td>{o['same_sign']:.0%}</td><td>{fmt(o['diff_garden'])}</td>"
                 f"<td>{fmt(o['diff_other'])}</td><td>{fmt(o['diff_indoor'])}</td></tr>")
    H.append("</table><h2>By measure, median over the films (signed / abs / inside)</h2><table><tr><th class=l>measure</th>"
             + "".join(f"<th>{g}</th>" for g in gaps) + "</tr>")
    for mname in GAP_METRICS:
        H.append(f"<tr><td class=l>{mname}</td>" + "".join(
            f"<td>{fmt(gaps[g][mname]['signed'])} / {fmt(gaps[g][mname]['abs'])} / {gaps[g][mname]['inside']}/{gaps[g][mname]['of']}</td>"
            for g in gaps) + "</tr>")
    H.append("</table><h2>Grain: daylight against indoor and the references (mid tones, code values)</h2>"
             "<table><tr><th class=l>film</th><th>ref</th><th>day total</th><th>indoor total</th><th>day floor</th>"
             "<th>day grain part</th><th>indoor grain part</th><th>target</th><th>rho1 day / ref</th><th>chroma day / indoor / ref</th></tr>")
    for k, v in grain.items():
        H.append(f"<tr><td class=l>{k}</td><td>{fmt(v['ref'])} &plusmn; {fmt(v['ref_sd'])}</td><td>{fmt(v['total_day'])}</td>"
                 f"<td>{fmt(v['total_indoor'])}</td><td>{fmt(v['floor_day'])}</td><td>{fmt(v['G_day'])}</td>"
                 f"<td>{fmt(v['G_indoor'])}</td><td>{fmt(v['G_target'])}</td><td>{fmt(v['rho1_day'], 3)} / {fmt(v['rho1_ref'], 3)}</td>"
                 f"<td>{fmt(v['chroma_day'])} / {fmt(v['chroma_indoor'])} / {fmt(v['chroma_ref'])}</td></tr>")
    H.append("</table></body></html>")
    page = "\n".join(H)
    (a.out / "daylight" / "report_daylight.html").write_text(page)
    if a.run:
        (a.run / "report.html").write_text(page)
    print("observations:", len(obs), {c: sum(o["observation"] == c for o in obs) for c in ("high", "medium", "low")}, flush=True)
    print("written", a.out / "daylight" / "summary.json")


GAP_METRICS = ["black", "white", "toe", "shoulder", "cast_sh_a", "cast_sh_b", "cast_mid_a", "cast_mid_b", "cast_hi_a",
               "cast_hi_b", "C50", "C90", "hue_warm", "hue_green", "esf", "grain_mid", "rho1", "chroma_ratio", "hal_peak"]


def summarise(res):
    """Median absolute error and how many films inside the references' +-1 sd, per measure."""
    out = {}
    for name in ("grain", "rho1", "chroma"):
        e = [abs(r["score"][name]["err"]) for r in res.values() if name in r["score"]]
        ins = sum(r["score"][name]["inside"] for r in res.values() if name in r["score"])
        of = sum(1 for r in res.values() if name in r["score"] and r["score"][name]["n"] >= (1 if r.get("weighted") else 2))
        out[name] = {"mae": float(np.median(e)) if e else None, "inside": int(ins), "of": int(of)}
    b = [r["score"]["bins"] for r in res.values()]
    out["bins"] = {"mae": float(np.median([x["mae"] for x in b if x["mae"] is not None])),
                   "inside": int(sum(x["inside"] for x in b)), "of": int(sum(x["of"] for x in b))}
    return out


# ------------------------------------------------------------------ report

def thumb_b64(img, w=260, crop=None, q=80):
    im = Image.fromarray(np.clip(img + 0.5, 0, 255).astype(np.uint8)) if isinstance(img, np.ndarray) else img
    if crop:
        im = im.crop(crop)
        im = im.resize((im.width * 2, im.height * 2), Image.NEAREST)   # shown at 200 % so the grain shows
    else:
        im.thumbnail((w, w))
    b = io.BytesIO()
    im.save(b, "JPEG", quality=q)
    return "data:image/jpeg;base64," + base64.b64encode(b.getvalue()).decode()


def flat_crop(rgb, size=120):
    """Where in a picture its flattest mid-tone area is, size x size."""
    g = grain_blocks(rgb)
    H, W = rgb.shape[0] // BLOCK, rgb.shape[1] // BLOCK
    score = np.where(g["ok"] & (g["tone"] > 70) & (g["tone"] < 190), g["struct"], np.inf).reshape(H, W)
    k = max(1, size // BLOCK)
    best, at = np.inf, (H // 2, W // 2)
    for y in range(1, H - k):
        for x in range(1, W - k):
            s = score[y:y + k, x:x + k].max()
            if s < best:
                best, at = s, (y, x)
    y, x = at[0] * BLOCK, at[1] * BLOCK
    return (x, y, x + size, y + size)


def fmt(v, nd=2):
    if v is None:
        return "–"
    if abs(v) >= 100:
        return f"{v:.0f}"
    return f"{v:.{nd}f}"


def write_results_csv(rows, path):
    """results.csv: one line per film and measure (the format filmcheck/add_history.py reads)."""
    import csv
    path.parent.mkdir(parents=True, exist_ok=True)
    with open(path, "w", newline="") as fh:
        wr = csv.writer(fh)
        wr.writerow(["film", "title", "mono", "metric", "label", "ours_mean", "ours_sd", "ours_n", "ref_mean",
                     "ref_sd", "ref_n", "diff", "flag", "confidence", "standin_refs", "ref_w_mean", "ref_w_sd",
                     "ref_w_n", "diff_w", "refs_disagree", "best_ref", "best_n", "ratio_best", "diff_best", "best_flag",
                     "low_n_refs", "evidence"])
        for r in rows:
            for name, m in r["metrics"].items():
                ch = m.get("checks") or {}
                wr.writerow([r["key"], r["title"], r["mono"], name, m["label"], fmt(m["ours"], 3), fmt(m["ours_sd"], 3),
                             m["ours_n"], fmt(m["ref"], 3), fmt(m["ref_sd"], 3), m["ref_n"], fmt(m["diff"], 3),
                             int(m["flag"]), m["confidence"], int(m["standin"]),
                             fmt(m.get("ref_w"), 3), fmt(m.get("ref_w_sd"), 3), m.get("ref_w_n", ""), fmt(m.get("diff_w"), 3),
                             int(ch["refs_disagree"]) if ch else "", ch.get("best_ref", ""), ch.get("best_n", ""),
                             fmt(ch.get("ratio_best"), 3), fmt(ch.get("diff_best"), 3),
                             int(ch["best_flag"]) if ch else "", " ".join(ch.get("low_n_refs", [])), ch.get("evidence", "")])


def variant_sets(a):
    """Every variant set of variants.json as (name, subdir, knobs, values by film, frames)."""
    vj = json.loads((a.out / "variants" / "variants.json").read_text())
    out = []
    for vname, V in vj["variants"].items():
        out.append((vname, f"{vj.get('base', 'variants')}/{vname}", V["knobs"], {k: r["values"] for k, r in V["films"].items()},
                    vj["frames"], V["about"]))
    w = vj.get("winner")
    for sname, C in vj.get("class_runs", {}).items():
        out.append((f"class_{sname}", f"{vj.get('base', 'variants')}/class_{sname}_{w}", vj["variants"][w]["knobs"],
                    {k: r["values"] for k, r in C["films"].items()}, vj["class_frames"],
                    f"class multipliers {C['multipliers']} with {w}'s darkroom settings"))
    return vj, out


def cmd_archive(a):
    """The variants kept for later: a folder per variant set with its
    results.csv (as report writes it, only that set's films and frames),
    and settings.json with the exact values of each."""
    if not a.run:
        sys.exit("archive needs --run DIR")
    films = load_films()
    vj, sets = variant_sets(a)
    settings = {"frames_variants": vj["frames"], "frames_class": vj.get("class_frames"), "winner": vj.get("winner"),
                "darkroom_defaults": {k: v for k, v in DARKROOM_KNOBS.items()}, "sets": {}}
    for name, sub, knobs, vals, frames, about in sets:
        names = [variant_name(k, v) for k, v in vals.items()]
        ms = measure_ours_dirs(a, names, sub)
        ours = {k: [m for m in ms.get(variant_name(k, v), []) if m["file"][:-4] in frames] for k, v in vals.items()}
        rows = compare(a, ours=ours, keys=list(vals), values=vals)
        write_results_csv(rows, a.run / name / "results.csv")
        settings["sets"][name] = {"about": about, "darkroom": knobs, "films": {
            k: {"now": {x: films[k][x] for x in v}, "set": v} for k, v in vals.items()}}
        print("archived", name, len(vals), "films", flush=True)
    (a.run / "settings.json").write_text(json.dumps(settings, indent=1, ensure_ascii=False))


def cmd_report(a):
    films = load_films()
    rows = compare(a)
    cal = json.loads((a.out / "calibrate.json").read_text()) if (a.out / "calibrate.json").exists() else {}
    val = json.loads((a.out / "validate" / "validate.json").read_text())
    hal = json.loads((a.out / "halation" / "halation.json").read_text()) if (a.out / "halation" / "halation.json").exists() else {}
    props = cal.get("proposals", {})
    # CSV: one line per film and measure
    import csv
    write_results_csv(rows, a.out / "results.csv")
    with open(a.out / "proposals.csv", "w", newline="") as fh:
        wr = csv.writer(fh)
        wr.writerow(["film", "grain_now", "grain_new", "grain_size_now", "grain_size_new", "soft_now", "soft_new",
                     "ref_noise_mid", "ours_total_before", "ours_total_after", "target_grain_part",
                     "grain_part_before", "grain_part_after", "floor", "ref_rho1", "rhoG_before", "rhoG_after",
                     "ref_esf", "esf_before", "esf_after", "n_refs_grain", "confidence", "notes"])
        rmap = {r["key"]: r for r in rows}
        for k, p in props.items():
            af, bf, tg = p.get("after_2") or p.get("after_1") or {}, p["before"], p["target"]
            v = af.get("values", p["proposed"])
            wr.writerow([k, p["current"]["grain"], v["grain"], p["current"]["grain_size"], v["grain_size"],
                         p["current"]["soft"], v["soft"], fmt(tg["total"]), fmt(bf["total"]), fmt(af.get("total")),
                         fmt(tg["G"]), fmt(bf["G"]), fmt(af.get("G")), fmt(bf["F"]), fmt(tg["rho1"], 3),
                         fmt(bf["rhoG"], 3), fmt(af.get("rhoG"), 3), fmt(tg["esf"]), fmt(bf["esf"]), fmt(af.get("esf")),
                         rmap[k]["n_refs_grain"], rmap[k]["metrics"]["grain_mid"]["confidence"], "; ".join(p["notes"])])
    (a.out / "results.json").write_text(json.dumps({"films": rows, "proposals": props, "halation_test": hal,
                                                    "validation": val}, indent=1))
    # HTML
    css = """body{font:13px/1.4 system-ui,sans-serif;margin:20px;color:#222;background:#fafafa}
    h1{font-size:20px} h2{font-size:16px;margin:28px 0 6px;border-top:1px solid #ccc;padding-top:12px}
    table{border-collapse:collapse;margin:6px 0} td,th{border:1px solid #ddd;padding:2px 6px;text-align:right}
    th{background:#eee} td.l{text-align:left} .flag{background:#ffd9d0;font-weight:600} .ok{background:#e4f5e4}
    .imgs img{margin:2px;vertical-align:top;border:1px solid #ccc} .small{color:#666;font-size:12px}
    .conf-high{color:#060}.conf-medium{color:#a60}.conf-low,.conf-none{color:#a00}"""
    H = [f"<!DOCTYPE html><html><head><meta charset='utf-8'><title>Film check</title><style>{css}</style></head><body>"]
    H.append("<h1>Film check: our profiles against real film</h1>")
    H.append(f"<p><b>Grain evidence.</b> {evidence_line(rows)}. Weak evidence: the references disagree "
             f"(max/min over {DISAGREE_RATIO:g}x or weighted sd over {DISAGREE_CV:.0%} of the mean), ours is outside "
             f"{BEST_RATIO[0]}-{BEST_RATIO[1]} of the most reliable reference (most flat blocks), or a reference with "
             f"fewer than {REF_MIN_N} flat blocks is used.</p>")
    H.append(f"<p class=small>Every picture at {COMMON} px on its long side, taken as a 36 mm frame "
             f"(1 px &asymp; {UM_PER_PX:.0f} &micro;m). Ours: {len(a.frames)} RAW frames developed by the shared core. "
             "Real: the reference scans (grain and sharpness only from 35 mm references of at least 1500 px). "
             "Red cells: the difference is larger than the threshold and outside the references' spread. "
             "Grain crops: the flattest mid-tone 120 px of the picture, shown at 200 %.</p>")
    # validation summary
    syn = val["synthetic"]
    H.append("<h2>Estimator validation</h2><table><tr><th>noise sigma_g px</th><th>std</th><th>measured</th>"
             "<th>fraction seen</th><th>rho1</th></tr>")
    for s in syn:
        H.append(f"<tr><td>{s['sigma_g']}</td><td>{s['std']}</td><td>{fmt(s['mid_code'])}</td><td>{fmt(s['frac'])}</td>"
                 f"<td>{fmt(s['rho1'], 3)}</td></tr>")
    H.append("</table><table><tr><th>film</th><th>frame</th><th>grain off</th><th>grain on</th><th>rho1 off</th>"
             "<th>rho1 on</th><th>edge off</th><th>edge on</th></tr>")
    for k, rr in val["on_off"].items():
        for r in rr:
            H.append(f"<tr><td class=l>{k}</td><td class=l>{r['frame']}</td><td>{fmt(r['off_mid_code'])}</td>"
                     f"<td>{fmt(r['on_mid_code'])}</td><td>{fmt(r['off_rho1'], 3)}</td><td>{fmt(r['on_rho1'], 3)}</td>"
                     f"<td>{fmt(r['off_esf'])}</td><td>{fmt(r['on_esf'])}</td></tr>")
    H.append("</table><table><tr><th>frame</th><th>added std</th><th>scene floor</th><th>measured</th><th>expected</th></tr>")
    for r in val["on_scene"]:
        H.append(f"<tr><td class=l>{r['frame']}</td><td>{r['std']}</td><td>{fmt(r['floor'])}</td>"
                 f"<td>{fmt(r['measured'])}</td><td>{fmt(r['expected'])}</td></tr>")
    H.append("</table><table><tr><th>film</th><th>JPEG q (at 3840 px)</th><th>grain mid</th><th>without JPEG</th>"
             "<th>rho1</th><th>without</th></tr>")
    for r in val["jpeg"]:
        H.append(f"<tr><td class=l>{r['film']}</td><td>{r['q']}</td><td>{fmt(r['mid_code'])}</td>"
                 f"<td>{fmt(r['no_jpeg_mid_code'])}</td><td>{fmt(r['rho1'], 3)}</td><td>{fmt(r['no_jpeg_rho1'], 3)}</td></tr>")
    H.append("</table>")
    # proposals
    if props:
        H.append("<h2>Calibration proposals (tried on the calibration frames)</h2>"
                 f"<p class=small>Frames {', '.join(cal.get('frames', []))}. Grain part = sqrt(total&sup2; - floor&sup2;), "
                 "floor = the same film developed with grain 0 (sensor noise at ISO 800-3200 and scene texture). "
                 f"Target grain part = reference noise less an assumed {cal.get('ref_floor')} code values of scan noise. "
                 "rho = correlation at 1 px of the grain part (ours) / of the residual (real).</p><table><tr><th>film</th>"
                 "<th>grain now &rarr; new</th><th>grain_size now &rarr; new</th><th>soft now &rarr; new</th>"
                 "<th>grain part target / before / after</th><th>total ref / before / after</th>"
                 "<th>rho ref / before / after</th><th>edge px ref / before / after</th><th>refs</th><th>conf.</th>"
                 "<th class=l>notes</th></tr>")
        rmap = {r["key"]: r for r in rows}
        for k, p in props.items():
            af, bf, tg = p.get("after_2") or p.get("after_1") or {}, p["before"], p["target"]
            v = af.get("values", p["proposed"])
            c = rmap[k]["metrics"]["grain_mid"]["confidence"]
            H.append(f"<tr><td class=l><a href='#{k}'>{k}</a></td><td>{p['current']['grain']} &rarr; {v['grain']}</td>"
                     f"<td>{p['current']['grain_size']} &rarr; {v['grain_size']}</td>"
                     f"<td>{p['current']['soft']} &rarr; {v['soft']}</td>"
                     f"<td>{fmt(tg['G'])} / {fmt(bf['G'])} / {fmt(af.get('G'))}</td>"
                     f"<td>{fmt(tg['total'])} / {fmt(bf['total'])} / {fmt(af.get('total'))}</td>"
                     f"<td>{fmt(tg['rho1'])} / {fmt(bf['rhoG'])} / {fmt(af.get('rhoG'))}</td>"
                     f"<td>{fmt(tg['esf'])} / {fmt(bf['esf'])} / {fmt(af.get('esf'))}</td>"
                     f"<td>{rmap[k]['n_refs_grain']}</td><td class=conf-{c}>{c}</td><td class=l>{'; '.join(p['notes'])}</td></tr>")
        H.append("</table>")
    vpath = a.out / "variants" / "variants.json"
    if vpath.exists():
        vj = json.loads(vpath.read_text())
        H.append(f"<h2>Grain variants V0-V4 (measured against the references)</h2><p class=small>Frames "
                 f"{', '.join(vj['frames'])}; {len(VARIANT_FILMS)} films whose references are of high or medium confidence. "
                 "Median absolute error against the references' mean, and how many films lie within the references' "
                 "&plusmn;1 sd (references n &ge; 2). Grain: mid-tone noise, luma code values. rho1: correlation at "
                 "1 px. Chroma: colour/luminance noise (colour films). Bins: noise per tone bin (count of bins).</p>"
                 "<table><tr><th class=l>variant</th><th>grain err</th><th>in</th><th>rho1 err</th><th>in</th>"
                 "<th>chroma err</th><th>in</th><th>bins err</th><th>in</th><th class=l>what</th></tr>")
        for vn, V in vj["variants"].items():
            sm = V["summary"]
            win = " class=ok" if vn == vj.get("winner") else ""
            H.append(f"<tr><td class=l{win}>{vn}{' (winner)' if win else ''}</td>" + "".join(
                f"<td>{fmt(sm[m]['mae'])}</td><td>{sm[m]['inside']}/{sm[m]['of']}</td>"
                for m in ("grain", "rho1", "chroma", "bins")) + f"<td class=l>{V['about']}</td></tr>")
        H.append("</table><table><tr><th class=l>film</th>" + "".join(
            f"<th>{vn} grain / rho1 / chroma</th>" for vn in vj["variants"]) + "<th>real</th></tr>")
        for k in VARIANT_FILMS:
            cells = []
            ref = None
            for vn, V in vj["variants"].items():
                sc = V["films"][k]["score"]
                ref = sc
                cells.append("<td>" + " / ".join(
                    (f"<span class={'ok' if sc[m]['inside'] else 'flag'}>{fmt(sc[m]['ours'])}</span>" if m in sc else "–")
                    for m in ("grain", "rho1", "chroma")) + f"<br><span class=small>{V['films'][k]['values']}</span></td>")
            rtxt = " / ".join(f"{fmt(ref[m]['ref'])}&plusmn;{fmt(ref[m]['sd'])}" if m in ref else "–"
                              for m in ("grain", "rho1", "chroma"))
            H.append(f"<tr><td class=l>{k}</td>{''.join(cells)}<td>{rtxt}</td></tr>")
        H.append("</table>")
        if vj.get("class_runs"):
            H.append(f"<p class=small>Class multipliers on every film with grain references, with "
                     f"{vj.get('winner')}'s darkroom settings, frames {', '.join(vj.get('class_frames', []))}:</p>"
                     "<table><tr><th class=l>set</th><th class=l>multipliers</th><th>grain err</th>"
                     "<th>films within &plusmn;1 sd</th><th>rho1 err</th><th>in</th><th>chroma err</th><th>in</th></tr>")
            for sn, C in vj["class_runs"].items():
                sm = C["summary"]
                H.append(f"<tr><td class=l>{sn}</td><td class=l>{C['multipliers']}</td><td>{fmt(sm['grain']['mae'])}</td>"
                         f"<td>{C['grain_inside']}/{C['grain_of']}</td><td>{fmt(sm['rho1']['mae'])}</td>"
                         f"<td>{sm['rho1']['inside']}/{sm['rho1']['of']}</td><td>{fmt(sm['chroma']['mae'])}</td>"
                         f"<td>{sm['chroma']['inside']}/{sm['chroma']['of']}</td></tr>")
            H.append("</table>")
    # per film
    for r in rows:
        key = r["key"]
        H.append(f"<h2 id={key}>{r['title']} <span class=small>({key}; {'mono' if r['mono'] else 'colour'}"
                 f"{', slide' if r['slide'] else ''}; grain {r['params']['grain']}, grain_size {r['params']['grain_size']}, "
                 f"soft {r['params']['soft']}, halation {r['params']['halation']})</span></h2>")
        if r["note"]:
            H.append(f"<p class=small>References: {r['note']}</p>")
        H.append("<p class=small>" + ", ".join(f"{x['file']} {x['native']} (orig. {x['original']}, {x['format']}"
                                              f"{'' if x['grain_ok'] else ', not for grain'})" for x in r["refs"])
                 + ("" if r["refs"] else "no references") + "</p>")
        imgs = []
        ours_dir = a.out / "ours" / key
        op = sorted(ours_dir.glob("*.png"))[:3] if ours_dir.exists() else []
        for p in op:
            imgs.append(f"<img title='ours {p.stem}' src='{thumb_b64(Image.open(p).convert('RGB'))}'>")
        refs_files = [a.refs / key / x["file"] for x in r["refs"]][:3]
        for p in refs_files:
            try:
                im = Image.fromarray(np.clip(to_common(crop_borders(load_ref(p))[0]), 0, 255).astype(np.uint8))
                imgs.append(f"<img title='real {p.name}' style='border-color:#36c' src='{thumb_b64(im)}'>")
            except Exception:
                pass
        H.append("<div class=imgs>" + "".join(imgs) + "</div>")
        crops = []
        for p in op[:2]:
            rgb = load_png(p)
            crops.append(f"<img title='ours {p.stem} grain' src='{thumb_b64(rgb, crop=flat_crop(rgb), q=92)}'>")
        for x in r["refs"]:
            if not x["grain_ok"] or len(crops) >= 4:
                continue
            rgb = to_common(crop_borders(load_ref(a.refs / key / x["file"]))[0])
            crops.append(f"<img title='real {x['file']} grain' style='border-color:#36c' "
                         f"src='{thumb_b64(rgb, crop=flat_crop(rgb), q=92)}'>")
        if crops:
            H.append("<div class=imgs><span class=small>grain crops (ours, then real, blue border):</span><br>"
                     + "".join(crops) + "</div>")
        H.append("<table><tr><th class=l>measure</th><th>ours (mean &plusmn; sd, n)</th><th>real (mean &plusmn; sd, n)</th>"
                 "<th>difference</th><th>confidence</th><th>weighted ref (n)</th><th class=l>reference checks</th></tr>")
        for name, m in r["metrics"].items():
            if m["ours"] is None and m["ref"] is None:
                continue
            cls = "flag" if m["flag"] else ("ok" if m["diff"] is not None else "")
            H.append(f"<tr><td class=l>{m['label']}</td><td>{fmt(m['ours'])} &plusmn; {fmt(m['ours_sd'])} ({m['ours_n']})</td>"
                     f"<td>{fmt(m['ref'])} &plusmn; {fmt(m['ref_sd'])} ({m['ref_n']})</td><td class={cls}>{fmt(m['diff'])}</td>"
                     f"<td class=conf-{m['confidence']}>{m['confidence']}{' (stand-in)' if m['standin'] else ''}</td>"
                     + (f"<td>{fmt(m.get('ref_w'))} &plusmn; {fmt(m.get('ref_w_sd'))} ({m.get('ref_w_n')})</td>"
                        f"<td class='l{' flag' if (m.get('checks') or {}).get('evidence') == 'weak' else ''}'>"
                        f"{checks_text(m.get('checks'))}</td>" if m.get("checks") else "<td></td><td></td>") + "</tr>")
        if key in hal:
            h = hal[key]
            H.append(f"<tr><td class=l>lamp test: red excess beside lamps / half-width px</td>"
                     f"<td>{fmt(h.get('red_peak'))} / {fmt(h.get('half_px'))}</td><td colspan=3 class=l>synthetic</td></tr>")
        H.append("</table>")
    H.append("</body></html>")
    (a.out / "report.html").write_text("\n".join(H))
    print("report written:", a.out / "report.html", a.out / "results.csv")


# ------------------------------------------------------------------ main

def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("command", choices=["all", "cache", "verify", "develop", "validate", "halation", "measure",
                                        "calibrate", "variants", "chroma", "daylight", "dayreport", "report", "archive",
                                        "weighted", "iso", "wall"])
    ap.add_argument("--out", type=Path, required=True, help="where everything is written")
    ap.add_argument("--refs", type=Path, help="the real photographs: a folder per film key, and SOURCES.md")
    ap.add_argument("--card", type=Path, help="the camera card (DCIM/*/IMG_nnnn.CR2), only read")
    ap.add_argument("--frames", nargs="*", default=FRAMES, help="the RAW frames used (names without .CR2)")
    ap.add_argument("--films", nargs="*", help="only these films (default: all)")
    ap.add_argument("--variant", action="append", help="develop a film with changed values, e.g. hp5:grain=0.02")
    ap.add_argument("--workers", type=int, default=3, help="processes at a time (default 3)")
    ap.add_argument("--demosaic", default="AHD", help="LibRaw's demosaicing, as develop.py (default AHD)")
    ap.add_argument("--force", action="store_true", help="do again what is already done")
    ap.add_argument("--scale", type=float, default=1.0,
                    help="develop the frames this much smaller (0.5: half the RAW's width), as the preview is")
    ap.add_argument("--then-daylight", action="store_true", help="variants: then the daylight frames (cmd_daylight)")
    ap.add_argument("--run", type=Path, help="archive: the folder the variants are kept in")
    a = ap.parse_args()
    a.out.mkdir(parents=True, exist_ok=True)
    steps = {"cache": cmd_cache, "verify": cmd_verify, "develop": cmd_develop, "validate": cmd_validate,
             "halation": cmd_halation, "measure": cmd_measure, "calibrate": cmd_calibrate, "variants": cmd_variants,
             "report": cmd_report, "archive": cmd_archive, "daylight": cmd_daylight, "dayreport": cmd_dayreport, "chroma": cmd_chroma, "weighted": cmd_weighted, "iso": cmd_iso, "wall": cmd_wall}
    order = ["cache", "verify", "develop", "validate", "halation", "measure", "calibrate", "variants", "report"]
    for s in (order if a.command == "all" else [a.command]):
        t0 = time.time()
        print(f"== {s}", flush=True)
        steps[s](a)
        print(f"== {s} done in {time.time() - t0:.0f} s", flush=True)


if __name__ == "__main__":
    main()
