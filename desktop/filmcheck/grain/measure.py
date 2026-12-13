#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
"""The grain of one tile, factor by factor, and the deviation of ours from a scan.

A tile (luminance and, for colour films, colour) is dequantised, detrended (a quadratic surface takes
the scene's gradients away) and Hann-windowed; then (luminance in 0..255 code values):

  strength   сила          RMS of the grain, wavelengths < 8 px
  size       размер        correlation length: half-width of the autocorrelation (px), wavelengths < 16 px
  coarse     едрина        amplitude 4-8 px / amplitude 2-4 px (spectral slope; higher = coarser)
  soft       мекота        amplitude 2-4 px / amplitude < 2 px (higher = softer edges)
  kurt       бучки         Moors' octile kurtosis of the grain (Gaussian 1.233; higher = discrete clumps)
  skew       светли/тъмни точки   octile skewness (+ bright specks, - dark specks)
  mottle     петна         RMS in the 12-100 px band: blotches from the size of a few clumps up to a third
                           of the tile. It starts at 12 px, above the largest grain clumps (size <= 6 px), so soft
                           or coarse grain does not count as mottle; the windows are chosen free of scene
                           structure at these scales (sample.py: lf, slope), so in a scan it is the film's own
  cstrength  цвят — сила    chroma RMS / luminance RMS
  csize      цвят — размер  half-width of the chroma's autocorrelation (px); only when both tiles keep
                           the full chroma resolution (PNG or 4:4:4 JPEG)
  ccorr      цвят следва бучките  correlation of the local chroma energy with the local luminance energy
  specks     изолирани точки  share of the grain in isolated pixels: RMS of the grain minus its 3 x 3 median,
                           over the grain's RMS (single-pixel specks: high; clumps of a few pixels: low)
  edge       острота на ръба  mean gradient magnitude of the grain over its RMS (hard, pixel-sharp edges: high)
  cover      покритие      share of the area where the grain, smoothed by 1 px, is beyond 1 sd of itself
                           (Gaussian 0.32; sparse islands on a flat ground: low; touching clumps: higher)
  spread     дълбочина — спектър  how many octaves the grain's energy spreads over: exp of the entropy of
                           the band energies <2, 2-4, 4-8, 8-16, 16-32 px (one scale: low; layered: high)
  hetero     дълбочина — локален контраст  coefficient of variation of the grain's local RMS in 12 px
                           windows (a flat, uniform layer: low; clumps of several sizes overlapping: high)
  peak_hi    светли върхове  the grain's 99th percentile over its sd (a clipped bright tail: low)
  peak_lo    тъмни върхове   minus the 1st percentile over the sd
  area_hi    светла площ     share of the area above +1 sd
  area_lo    тъмна площ      share of the area below -1 sd
  sshape     форма на спектъра  RMS distance between the scan's and our log radial power spectrum over
                           1.5-40 px, each with its mean removed (the shape, not the level); a scan's value is 0
  period     видим размер  the spectrum's centroid wavelength (px): exp of the mean log wavelength
                           weighted by the energy per log band, 1.5-40 px. Blur moves it, so blur and size
                           cannot trade unseen
The last eleven catch grain that has the right strength and spectrum slope but the wrong look: pixel noise,
sparse specks, one flat layer. Their tolerances are not widened by disagreement between scans.

Second-order statistics (the power spectrum) determine a Gaussian texture completely (Galerne,
Gousseau, Morel, "Random Phase Textures: Theory and Synthesis", IEEE TIP 20(1), 2011); the marginal
statistics on top follow Portilla and Simoncelli, "A Parametric Texture Model Based on Joint
Statistics of Complex Wavelet Coefficients", IJCV 40(1), 2000. Moors' kurtosis: J. J. A. Moors,
"A quantile alternative for kurtosis", The Statistician 37, 1988.
"""
from functools import lru_cache

import numpy as np
from PIL import Image, JpegImagePlugin
from scipy.ndimage import gaussian_filter

FACTORS = ["strength", "size", "coarse", "soft", "kurt", "skew", "mottle", "cstrength", "csize", "ccorr",
           "specks", "edge", "cover", "spread", "hetero", "peak_hi", "peak_lo", "area_hi", "area_lo", "sshape", "period"]
BG = {"strength": "сила", "size": "размер", "coarse": "едрина", "soft": "мекота", "kurt": "бучки",
      "skew": "светли/тъмни точки", "mottle": "петна", "cstrength": "цвят — сила",
      "csize": "цвят — размер", "ccorr": "цвят следва бучките", "specks": "изолирани точки",
      "edge": "острота на ръба", "cover": "покритие", "spread": "дълбочина — спектър",
      "hetero": "дълбочина — локален контраст", "peak_hi": "светли върхове", "peak_lo": "тъмни върхове",
      "area_hi": "светла площ", "area_lo": "тъмна площ", "sshape": "форма на спектъра", "period": "видим размер"}
EN = {"strength": "strength", "size": "grain size", "coarse": "coarseness", "soft": "softness", "kurt": "clumps",
      "skew": "bright/dark specks", "mottle": "mottle", "cstrength": "colour strength",
      "csize": "colour size", "ccorr": "colour follows clumps", "specks": "isolated specks",
      "edge": "edge sharpness", "cover": "clump coverage", "spread": "depth: spread over scales",
      "hetero": "depth: local contrast", "peak_hi": "bright peaks", "peak_lo": "dark peaks",
      "area_hi": "bright area", "area_lo": "dark area", "sshape": "spectrum shape", "period": "apparent size"}
RATIO = {"strength", "size", "coarse", "soft", "mottle", "cstrength", "csize", "specks", "edge", "spread", "hetero",
         "peak_hi", "peak_lo", "period"}
# the smallest tolerance of each factor: ln of the ratio for ratio factors, absolute otherwise
BASE_TOL = {"strength": np.log(1.15), "size": np.log(1.15), "coarse": np.log(1.15), "soft": np.log(1.20),
            "mottle": np.log(1.25), "cstrength": np.log(1.20), "csize": np.log(1.20),
            "kurt": 0.05, "skew": 0.05, "ccorr": 0.15,
            "specks": np.log(1.15), "edge": np.log(1.12), "cover": 0.03, "spread": np.log(1.10), "hetero": np.log(1.15),
            "peak_hi": np.log(1.10), "peak_lo": np.log(1.10), "area_hi": 0.012, "area_lo": 0.012,
            "sshape": 0.15, "period": np.log(1.10)}
# factors whose tolerance scan-to-scan disagreement does not widen (disagreement must not license pixel
# noise or flat grain), and how far softness may be widened at most
NO_WIDEN = {"specks", "edge", "cover", "spread", "hetero", "peak_hi", "peak_lo", "area_hi", "area_lo", "sshape", "period"}
SOFT_CAP = 1.25
# weights of the summary D, each factor in its own tolerance units (agreed with an eye review of 51 films)
W = {"strength": 1.0, "size": 0.25, "coarse": 0.75, "soft": 0.75, "mottle": 1.0,
     "cstrength": 0.5, "csize": 0.25, "ccorr": 1.0,
     "specks": 1.0, "edge": 1.0, "cover": 1.0, "spread": 0.5, "hetero": 1.0,
     "sshape": 1.0, "period": 1.0}
# the grain's value distribution is one property measured six ways: together they weigh 1
for _k in ("kurt", "skew", "peak_hi", "peak_lo", "area_hi", "area_lo"):
    W[_k] = 1 / 6
WORDS = {"strength": ("too strong", "too weak"), "size": ("grain too big", "grain too small"),
         "coarse": ("too coarse", "too fine"), "soft": ("too soft", "too crisp"),
         "kurt": ("too clumpy", "not clumpy enough"), "skew": ("too many bright specks", "too many dark specks"),
         "mottle": ("blotchy (mottle)", "less mottle than the scan"),
         "cstrength": ("too much colour", "too little colour"), "csize": ("colour too coarse", "colour too fine"),
         "ccorr": ("colour follows clumps more than in the scan", "colour does not follow the clumps (confetti)"),
         "specks": ("isolated pixel specks", "fewer isolated specks than the scan"),
         "edge": ("edges too hard (pixel noise)", "edges softer than the scan"),
         "cover": ("clumps cover more than in the scan", "sparse islands (clumps do not cover)"),
         "spread": ("spread over more scales than the scan", "flat: one scale (no depth)"),
         "hetero": ("local contrast more uneven than the scan", "flat: uniform local contrast (no depth)"),
         "peak_hi": ("bright peaks higher than the scan", "bright peaks clipped"),
         "peak_lo": ("dark peaks deeper than the scan", "dark peaks clipped"),
         "area_hi": ("more bright area than the scan", "less bright area than the scan"),
         "area_lo": ("more dark area than the scan", "less dark area than the scan"),
         "sshape": ("spectrum shape unlike the scan's", "spectrum shape unlike the scan's"),
         "period": ("grain looks bigger (coarser texture)", "grain looks smaller (finer texture)")}


@lru_cache(maxsize=4)
def geometry(n):
    y, x = np.mgrid[0:n, 0:n] / (n - 1) * 2 - 1
    A = np.stack([np.ones(n * n), x.ravel(), y.ravel(), (x * x).ravel(), (y * y).ravel(), (x * y).ravel()], 1)
    w1 = np.hanning(n)
    win = np.outer(w1, w1)
    win /= np.sqrt((win ** 2).mean())
    fr = np.sqrt(np.fft.fftfreq(n)[:, None] ** 2 + np.fft.fftfreq(n)[None, :] ** 2)
    edges = [(1 / 2, 1.0), (1 / 4, 1 / 2), (1 / 8, 1 / 4), (1 / 100, 1 / 12)]    # <2, 2-4, 4-8 px; 12-100 px
    bands = [(fr > lo) & (fr <= hi) for lo, hi in edges]
    ry, rx = np.mgrid[0:n, 0:n]
    ry, rx = np.minimum(ry, n - ry), np.minimum(rx, n - rx)
    rad = np.sqrt(rx ** 2 + ry ** 2)
    rings = [(rad >= r - 0.5) & (rad < r + 0.5) for r in range(16)]
    return A, np.linalg.pinv(A), win, bands, fr > 1 / 16, rings


@lru_cache(maxsize=4)
def octaves(n):
    fr = np.sqrt(np.fft.fftfreq(n)[:, None] ** 2 + np.fft.fftfreq(n)[None, :] ** 2)
    return [(fr > lo) & (fr <= hi) for lo, hi in ((1 / 2, 1.0), (1 / 4, 1 / 2), (1 / 8, 1 / 4), (1 / 16, 1 / 8), (1 / 32, 1 / 16))]


@lru_cache(maxsize=4)
def rings_log(n, nb=24):
    fr = np.sqrt(np.fft.fftfreq(n)[:, None] ** 2 + np.fft.fftfreq(n)[None, :] ** 2)
    e = np.geomspace(1 / 40, 1 / 1.5, nb + 1)
    return [(fr >= lo) & (fr < hi) for lo, hi in zip(e[:-1], e[1:])], np.sqrt(e[:-1] * e[1:])


def radial(P, n):
    """log radial power spectrum over 1.5-40 px (mean removed) and its centroid wavelength"""
    ms, fc = rings_log(n)
    p = np.array([P[m].mean() for m in ms]) + 1e-20
    lp = np.log(p)
    w = p * fc ** 2                               # energy per log band: P(f) * f^2 (2-D)
    per = float(np.exp((w * np.log(1 / fc)).sum() / w.sum()))
    return (lp - lp.mean()).tolist(), per


def _spectrum(a, n):
    A, P, win, *_ = geometry(n)
    d = a - (A @ (P @ a.ravel())).reshape(n, n)
    F = np.fft.fft2(d * win)
    return np.abs(F) ** 2 / (n * n) ** 2, F


def _halfwidth(P, n):
    *_, gp, rings = geometry(n)
    acf = np.real(np.fft.ifft2(P * gp))
    prof = np.array([acf[m].mean() for m in rings])
    prof /= prof[0]
    i = int(np.argmax(prof < 0.5))
    if i == 0:
        return 15.0
    return float(i - 1 + (prof[i - 1] - 0.5) / (prof[i - 1] - prof[i]))


def full_chroma(im):
    return im.format != "JPEG" or JpegImagePlugin.get_sampling(im) == 0


def _as_array(x, mode):
    if isinstance(x, np.ndarray):
        return x.astype(np.float64), True
    im = Image.open(x) if not isinstance(x, Image.Image) else x
    return np.asarray(im.convert(mode), np.float64), full_chroma(im)


def feats(lum_tile, col_tile=None):
    """factors of one tile; lum_tile and col_tile are paths, PIL images or arrays (grey: H x W or
    H x W x 3, colour: H x W x 3)"""
    rng = np.random.default_rng(1)
    Lm, _ = _as_array(lum_tile, "L")
    if Lm.ndim == 3:
        Lm = Lm @ np.array([0.2126, 0.7152, 0.0722])
    n = min(Lm.shape[:2])
    Lm = Lm[:n, :n] + rng.uniform(-0.5, 0.5, (n, n))
    A, Pi, win, bands, gp, _ = geometry(n)
    P, F = _spectrum(Lm, n)
    b = np.array([P[m].sum() for m in bands])
    g = np.real(np.fft.ifft2(F * gp)) / win.clip(0.2)
    e = max(8, n // 15)
    g = g[e:-e, e:-e]
    q = np.quantile(g, [1 / 8, 2 / 8, 3 / 8, 4 / 8, 5 / 8, 6 / 8, 7 / 8])
    f = {"n": n, "band": b.tolist(),
         "strength": float(np.sqrt(b[:3].sum())),
         "size": _halfwidth(P, n),
         "coarse": float(np.sqrt(b[2] / b[1])),
         "soft": float(np.sqrt(b[1] / max(b[0], 1e-12))),
         "kurt": float(((q[6] - q[4]) + (q[2] - q[0])) / (q[5] - q[1])),
         "skew": float((q[6] + q[0] - 2 * q[3]) / (q[6] - q[0])),
         "mottle": float(np.sqrt(b[3]))}
    from scipy.ndimage import median_filter, uniform_filter
    sdg = float(g.std()) + 1e-9
    f["specks"] = float(np.sqrt(((g - median_filter(g, 3)) ** 2).mean()) / sdg)
    gy, gx = np.gradient(g)
    f["edge"] = float(np.sqrt(gx * gx + gy * gy).mean() / sdg)
    gs1 = gaussian_filter(g, 1.0)
    f["cover"] = float((np.abs(gs1) > gs1.std()).mean())
    oct_ = np.array([P[m].sum() for m in octaves(n)])
    pr = oct_ / max(oct_.sum(), 1e-12)
    f["spread"] = float(np.exp(-(pr * np.log(np.maximum(pr, 1e-12))).sum()))
    ls = np.sqrt(np.maximum(uniform_filter(g * g, 12), 0))[6:-6, 6:-6]
    f["hetero"] = float(ls.std() / (ls.mean() + 1e-9))
    lp, per = radial(P, n)
    f["spec"], f["period"] = lp, per
    z = (g - g.mean()) / sdg
    p1, p99 = np.quantile(z, [0.01, 0.99])
    f["peak_hi"], f["peak_lo"] = float(p99), float(-p1)
    f["area_hi"], f["area_lo"] = float((z > 1).mean()), float((z < -1).mean())
    if col_tile is not None:
        C, f["col444"] = _as_array(col_tile, "RGB")
        C = C[:n, :n] + rng.uniform(-0.5, 0.5, (n, n, 3))
        r, gg, bb = C[..., 0], C[..., 1], C[..., 2]
        P1, F1 = _spectrum(r - gg, n)
        P2, F2 = _spectrum((r + gg) / 2 - bb, n)
        Pc = P1 + P2
        cb = np.array([Pc[m].sum() for m in bands])
        f["cstrength"] = float(np.sqrt(cb[:3].sum()) / f["strength"])
        f["csize"] = _halfwidth(Pc, n)
        iw = 1 / win.clip(0.2)
        bp = lambda X: np.real(np.fft.ifft2(X * gp)) * iw
        k = max(20, n // 7)
        el = gaussian_filter(bp(F) ** 2, 2)[k:-k, k:-k]
        ec = gaussian_filter(bp(F1) ** 2 + bp(F2) ** 2, 2)[k:-k, k:-k]
        f["ccorr"] = float(np.corrcoef(el.ravel(), ec.ravel())[0, 1])
    return f


def dev(k, s, o):
    """deviation of ours from the scan: ln ratio for ratio factors, the difference otherwise"""
    return float(np.log(o / s)) if k in RATIO else float(o - s)


def pct(k, d):
    return float(100 * (np.exp(d) - 1)) if k in RATIO else None


def compare(s, o, tol=None, w=None):
    """per factor: scan, ours, deviation, %, tolerance, match; and the summary D in % (1 tolerance of
    strength = 15 %)"""
    tol, w = tol or {}, w or W
    out, z = {}, 0.0
    for k in FACTORS:
        if k == "sshape":
            if "spec" not in s or "spec" not in o:
                continue
            e = np.array(s["spec"]) - np.array(o["spec"])
            d = float(np.sqrt((e * e).mean()))
            out[k] = {"scan": 0.0, "ours": d, "dev": d, "pct": None, "tol": float(BASE_TOL[k]), "ok": bool(d <= BASE_TOL[k])}
            z += w[k] * (d / BASE_TOL[k] * np.log(1.15)) ** 2
            continue
        if k not in s or k not in o:
            continue
        d = dev(k, s[k], o[k])
        t = max(BASE_TOL[k], tol.get(k, 0))
        out[k] = {"scan": s[k], "ours": o[k], "dev": d, "pct": pct(k, d), "tol": float(t), "ok": bool(abs(d) <= t)}
        if k == "csize" and not (s.get("col444") and o.get("col444")):
            out[k].update(ok=None, note="chroma subsampled in a tile: not measurable")
            continue
        z += w[k] * (d / BASE_TOL[k] * np.log(1.15)) ** 2
    return {"D": float(100 * (np.exp(np.sqrt(z)) - 1)), "f": out}


def explain(f, top=3):
    bad = sorted((k for k in f if f[k]["ok"] is False), key=lambda k: -abs(f[k]["dev"]) / f[k]["tol"])
    out = []
    for k in bad[:top]:
        x = f[k]
        out.append(WORDS[k][0 if x["dev"] > 0 else 1] +
                   (f" {abs(x['pct']):.0f} %" if x["pct"] is not None else f" {abs(x['dev']):.2f}"))
    return "; ".join(out) or "match"


# ------------------------------------------------------------------ noise floor and tolerances

def floors(windows, scan_feats):
    """per film and per kind: median |deviation| of each factor between windows of DIFFERENT scans of
    one film at tones within 20 levels. windows: list of dicts with film, scan, tone, kind; scan_feats:
    the scan factors of each window, same order."""
    import itertools
    film, cls = {}, {}
    by = {}
    for wd, f in zip(windows, scan_feats):
        by.setdefault(wd["film"], []).append((wd, f))
    for k, L in by.items():
        for (a, fa), (b, fb) in itertools.combinations(L, 2):
            if a["scan"] == b["scan"] or abs(a["tone"] - b["tone"]) > 20:
                continue
            for x in FACTORS:
                if x in fa and x in fb:
                    d = abs(dev(x, fa[x], fb[x]))
                    film.setdefault(k, {}).setdefault(x, []).append(d)
                    cls.setdefault(a["kind"], {}).setdefault(x, []).append(d)
    return film, cls


def tolerance(k, kind, film_fl, cls_fl):
    """a film's one set of values sits between its scans, so the best a window can reach is about half
    the scan-to-scan spread: the film's floor with >= 2 pairs, the kind's otherwise; capped at twice
    the base tolerance (a bigger conflict needs a decision, not a free pass)"""
    t = {}
    for x in FACTORS:
        v = film_fl.get(k, {}).get(x, [])
        src = v if len(v) >= 2 else cls_fl.get(kind, {}).get(x, [])
        t[x] = min(0.5 * float(np.median(src)), 2 * float(BASE_TOL[x])) if src else 0.0
        if x in NO_WIDEN:
            t[x] = 0.0
        elif x == "soft":
            t[x] = min(t[x], SOFT_CAP * float(BASE_TOL[x]))
    return t
