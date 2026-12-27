#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
"""The grain of a scan at hundreds of places of the frame, and the film's tone curve from many scans.

Every even place of 100 px (1.2 mm) is measured. own() counts its tone from the scan's own black to its own white and
takes off the noise the scanner has in the black, which is not grain. film_curve() holds every file against its own mid tones
and takes medians: of a photographer's files, then of the photographers. No scan sets anything alone.

is_grain() first asks if it is film grain at all. Real grain is the same in every direction and every grain is wider
than one measuring pixel. Smeared rows, single-pixel noise (sharpening, digital noise) and JPEG blocks are not grain, and
such a scan is left out altogether, also for the strength.

outliers() then finds every place, and every file in every tone, that does not match the film's curve.
"""
import re
import sys
import warnings
from pathlib import Path

import numpy as np
from scipy.ndimage import gaussian_filter as gf, uniform_filter as uf

sys.path.insert(0, str(Path(__file__).resolve().parent))
from common import LUMA                                                                  # noqa: E402
from fingerprint import GROUPS, SIGMA, ZONES                                          # noqa: E402

S, STEP = 100, 50
SOFT = 0.14
NB = len(SIGMA) - 1
CUTS = (15, 25, *(hi for _, hi in ZONES[:-1]), 235)   # the tone zones, with the black and the white apart
ODD = 3.5           # robust z-score of an outlier (B. Iglewicz, D. Hoaglin, How to Detect and Handle Outliers, ASQC 1993)
WHAT = ("strength", "coarse part", "grain size", "direction")
LEAST = (0.05, 0.08, 0.035, 0.03)                # the scatter of places of one good scan: the spread is never taken as less
FAR = np.log(1.3)                                # a file is apart from the others in a tone when at least this far


def measure(a):
    """every even place of a scan at the measuring scale: tone, x, y (-1..1), log bands, neighbour correlations"""
    Y = (a @ LUMA).astype(np.float32)
    h, w = Y.shape
    ys, xs = np.mgrid[S:h - S:STEP, S:w - S:STEP]
    at = lambda m: m[ys, xs].ravel()
    tone = at(uf(Y, S))
    hp = Y - gf(Y, 2.0)
    v = uf(hp * hp, S) + 1e-6
    cor = [at(uf(hp * np.roll(hp, s, ax), S) / v) for ax in (1, 0) for s in (1, 2)]            # across 1, 2, down 1, 2
    b = gf(Y, 3)
    uneven = at(np.sqrt(np.maximum(uf((b - gf(b, 12)) ** 2, S), 0)))
    clip = at(uf(((Y <= 0.5) | (Y >= 253.5)).astype(np.float32), S))      # cut by the scanner or by the photographer
    g, L = gf(Y, SIGMA[0]), []
    for s in SIGMA[1:]:
        n = gf(Y, s)
        d = g - n
        L.append(at(np.sqrt(np.maximum(uf(d * d, S) - uf(d, S) ** 2, 1e-8))))
        g = n
    ok = (uneven < 0.25 * np.sqrt(at(v)) + 0.5) & (tone > 1) & (tone < 254)
    black, white, noise = ends(Y)
    n = int(ok.sum())
    return dict(black=np.full(n, black), white=np.full(n, white), noise=np.tile(noise, (n, 1)), clip=clip[ok], tone=tone[ok], x=(2 * xs.ravel() / w - 1)[ok], y=(2 * ys.ravel() / h - 1)[ok], L=np.log(np.array(L).T[ok]), cor=np.array(cor).T[ok],
                px=xs.ravel()[ok], py=ys.ravel()[ok], uneven=uneven[ok])


def ends(Y, w=40):
    """(black, white, the power of the noise in the black by band) of a scan. Its black is a tone at which the picture piles
    up: film that got no light. There is almost no grain there, so what varies is the scanner's and the JPEG's own noise,
    which is in every tone alike and is not grain. nan where the picture has no real black or white."""
    at = lambda m: m[w::20, w::20]
    t = at(uf(Y, w))
    lo, hi = np.percentile(t, 0.1), np.percentile(t, 99.95)
    k = t < lo + 2.5
    black, white = lo if k.mean() > 0.01 and k.sum() >= 12 else np.nan, hi if (t > hi - 2.5).mean() > 0.003 and hi > 225 else np.nan
    g, N = gf(Y, SIGMA[0]), []
    for s in SIGMA[1:]:
        n = gf(Y, s)
        d = g - n
        N.append(float(np.median(at(uf(d * d, w))[k])) if black == black else 0.0)
        g = n
    return black, white, np.array(N)


def own(P, black, white):
    """the places with their tone counted from the scan's own black to its own white, put on the print's (black, white), and
    with the scanner's constant noise taken off. One scan's black is 5, another's 21: at the same number one shows film
    without light and the other a lit shadow. A scan without a real black says nothing about the shadows, one without a
    real white nothing about the lights."""
    lo, hi = float(P["black"][0]), float(P["white"][0])
    x = (P["tone"] - (lo if lo == lo else black)) / ((hi if hi == hi else 250.0) - (lo if lo == lo else black))
    m = x > min(0.36, np.sort(x)[-min(8, len(x))]) - 1e-6      # a scanner as noisy in the black as the film is in the light tells nothing there
    quiet = m.sum() >= 4 and np.sqrt(P["noise"][0][:10].sum() / np.exp(2 * P["L"][m][:, :10]).sum(1).mean()) < 0.35
    k = (x > -0.01) & (x < 1.01) & ((lo == lo and quiet) | (x > 0.36)) & ((hi == hi) | (x < 0.8)) & ((P["clip"] < 0.01) | (x < 0.03))
    p = np.exp(2 * P["L"]) - P["noise"]
    top = np.median(p[m if m.sum() >= 8 else np.ones(len(x), bool)], 0)
    scale = (white - black) / ((hi if hi == hi else 250.0) - (lo if lo == lo else black))      # a flat scan's grain is flat too
    Q = dict(P, raw=P["tone"], tone=black + np.clip(x, 0, 1) * (white - black), scale=np.full(len(x), scale),
             L=0.5 * np.log(np.maximum(p, 0.02 ** 2 * np.maximum(top, 1e-6))) + np.log(scale))
    return {n: v[k] for n, v in Q.items()}


def straight(P):
    """without the places where the grain is stretched more than in the rest of the frame (the edge of the lens a negative
    was photographed with, or a picture straightened after the scan), and without those out of focus: much softer than the
    sharpest tenth of the same frame. There the grain looks bigger than it is (the corner of a film that did not lie flat)."""
    d = P["cor"][:, 0] - P["cor"][:, 2]
    k = np.abs(d - np.median(d)) < 0.10
    s = (P["cor"][:, 0] + P["cor"][:, 2]) / 2      # the softness of a place: neighbours alike
    k &= s < np.quantile(s, 0.10) + SOFT
    return {n: v[k] for n, v in P.items()}


def joined(P):
    """without the lone places: one that has fewer than 5 even neighbours of 8 is a gap between things, not an even area"""
    at = set(zip(P["px"].tolist(), P["py"].tolist()))
    k = np.array([sum((x + dx, y + dy) in at for dx in (-STEP, 0, STEP) for dy in (-STEP, 0, STEP)) >= 6 for x, y in zip(P["px"].tolist(), P["py"].tolist())], bool)
    return {n: v[k] for n, v in P.items()}


def is_grain(P, block=None):
    """"" when the places show film grain, else what they show instead"""
    if len(P["tone"]) < 8:
        return "almost no even place"
    a1, a2, d1, d2 = np.median(P["cor"], 0)
    if abs(a2 - d2) > 0.25:
        return f"smeared in one direction (correlation at 2 px: {a2:.2f} across, {d2:.2f} down)"
    if (a1 + d1) / 2 < 0.12:
        return f"single-pixel noise, not grain (correlation of neighbours {(a1 + d1) / 2:.2f}; film 0.2 and more)"
    if block and block > 1.3:
        return f"JPEG blocks (x{block:.2f} at the 8 px grid)"
    return ""


def areas(P, zones, per):
    """[(zone, x, y, tone, unevenness)]: the most even squares of 2 S, up to `per` in every tone zone, not overlapping"""
    at = {(int(x), int(y)): i for i, (x, y) in enumerate(zip(P["px"], P["py"]))}
    C = []
    for (x, y), i in at.items():                 # the square's nine places are all even
        n = [at.get((x + dx, y + dy)) for dx in (-STEP, 0, STEP) for dy in (-STEP, 0, STEP)]
        if None not in n:
            t = P["tone"][n]
            if np.ptp(t) > 14:                   # a gradient, not an even area
                continue
            C.append((float(P["uneven"][n].mean() / np.exp(P["L"][n][:, 5]).mean() + np.ptp(t) / 20), x, y, float(t.mean())))
    out = []
    for z, (lo, hi) in enumerate(zones):
        k = 0
        for q, x, y, t in sorted(C):
            if k < per and lo <= t < hi and not any(abs(x - u) < 2 * S and abs(y - v) < 2 * S for _, u, v, *_ in out):
                out.append((z, x, y, t, q))
                k += 1
    return out


def author(source):
    """"name 56 mm" and "name" are one photographer"""
    return re.sub(r" \d+ mm$", "", source)


def sharpened(power):
    """is this mid-tone grain (band powers) more than a film can show? Grain without any size at all, every pixel for itself,
    has fine / medium 3.25 and medium / coarse 2.3 here; above that a machine has sharpened the scan (minilabs do)"""
    f, m, c = (np.sqrt(np.asarray(power)[a:b].sum()) for a, b in GROUPS)
    return bool(f / m > 3.35 or m / c > 2.35)


def loud(P):
    """has the scanner so much noise that it hides the film? Its darkest places, where a film has almost no grain, are then
    not much quieter than its mid tones. When the scan has a real black, the noise is measured there and taken off."""
    if P["black"][0] == P["black"][0] or P["tone"].min() > 45:
        return False
    p = np.exp(2 * P["L"][:, :10]).sum(1)
    k, m = np.argsort(P["tone"])[:8], (P["tone"] > 90) & (P["tone"] < 180)
    return bool(m.sum() >= 4 and np.sqrt(np.median(p[k]) / np.median(p[m])) > 0.5)


def film_curve(files, anchors, vote, least=4):
    """files: {name: (source, places after own())}. (F, C, says, level): the film's log bands at the anchors, what every file
    adds to them, what every photographer alone says, and every photographer's own level.

    Only medians, so that no scan can move the result by itself. Every file is first held against its own mid tones, where
    there is most grain: how sharp, how contrasty or how sharpened the scan is then drops out, and what is left is how the
    grain changes with the tone. The median of a photographer's files, then the median of the photographers, is the film. How
    strong the grain is in the mid tones, band by band, is the median of the photographers whose scans no machine has
    sharpened, out of the files in `vote`: a smeared one tells how the grain changes with the tone, not how strong it is."""
    edges = (anchors[1:] + anchors[:-1]) / 2
    shape, level, C0 = {}, {}, {}
    for k, (src, P) in files.items():
        m = (P["tone"] > 86) & (P["tone"] < 173)
        if m.sum() < least:
            continue
        mid = np.median(P["L"][m], 0)
        z = np.digitize(P["tone"], edges)
        w = author(src)
        shape.setdefault(w, []).append(np.array([np.median(P["L"][z == a], 0) - mid if (z == a).sum() >= least else np.full(NB, np.nan) for a in range(len(anchors))]))
        if k in vote and not sharpened(np.exp(2 * mid)):
            level.setdefault(w, []).append(mid)
        C0[k] = mid - np.log(P["scale"][0])
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")
        says = {w: np.nanmedian(np.array(v), 0) for w, v in shape.items()}
        R = np.nanmedian(np.array(list(says.values())), 0)
    for j in range(NB):                             # a tone nobody shows is read between its neighbours
        ok = ~np.isnan(R[:, j])
        R[:, j] = np.interp(anchors, anchors[ok], R[ok, j])
    for k, (src, P) in files.items():               # a dark picture has no mid tones: its strength is read from the tones it has
        t = (P["tone"] > 50) & (P["tone"] < 200)
        if k in vote and k not in C0 and t.sum() >= 8:
            mid = np.median(P["L"][t] - np.array([np.interp(P["tone"][t], anchors, R[:, j]) for j in range(NB)]).T, 0)
            if not sharpened(np.exp(2 * mid)):
                level.setdefault(author(src), []).append(mid)
    level = {w: np.median(np.array(v), 0) for w, v in level.items()}
    mid = np.median(np.array(list(level.values())), 0)
    return mid + R, {k: np.r_[(c - mid)[None], np.zeros((5, NB))] for k, c in C0.items()}, says, level


def constant(C, x, y):
    """what a file adds to the film's curve, at a place of its frame"""
    return np.array([1, x, y, x * x, y * y, x * y]) @ C


def cut(P, k):
    return {n: v[k] for n, v in P.items()}


def outliers(files, F, C, anchors):
    """({name: which places count}, {name: [why a place does not]}, [(name, tone zone, how far)] of whole files): what does not
    match the film's curve. It does not move the curve, which is of medians; such places are only not taken as samples."""
    keep, why, apart = {}, {}, []
    X = {}
    for k, (_, P) in files.items():
        r = P["L"] - np.log(P["scale"][0]) - np.array([np.interp(P["tone"], anchors, F[:, j]) for j in range(NB)]).T - C[k][0]
        d = P["cor"][:, 0] - P["cor"][:, 2]
        X[k] = np.c_[r[:, :10].mean(1), r[:, 10:].mean(1), r[:, :6].mean(1) - r[:, 6:10].mean(1), d - np.median(d)]
    for k, (_, P) in files.items():
        keep[k], why[k] = np.ones(len(P["tone"]), bool), np.full(len(P["tone"]), "", object)
        zone = np.digitize(P["tone"], CUTS)
        for i in range(len(CUTS) + 1):
            z = zone == i
            if not z.any():
                continue
            edge = 3 if i < 2 or i == len(CUTS) else 1                  # little grain there, more scatter
            v = float(np.median(X[k][z, 0]))
            if z.sum() >= 8 and abs(v) > FAR * edge:
                apart.append((k, i, WHAT[0], v))
                why[k][z], keep[k][z] = f"the file is apart in this tone: {WHAT[0]}", False
                continue
            for j in range(len(WHAT)):
                s = max(1.4826 * float(np.median(np.abs(X[k][z, j] - np.median(X[k][z, j])))), LEAST[j]) * edge
                far = z & (np.abs(X[k][:, j] - (0 if j == 0 else np.median(X[k][z, j]))) > max(ODD * s, 0.2 if j == 0 else 0))
                why[k][far] = [f"{WHAT[j]} {'+' if u > 0 else '-'}{abs(np.exp(abs(u)) - 1) * 100:.0f} %" if j < 3 else "stretched in one direction" for u in X[k][far, j]]
                keep[k] &= ~far
    return keep, why, apart


def evenness(L):
    """(background, strength) of a sample: how much its background varies next to its grain, and how much the grain's strength
    varies over it (log, between squares of 50 px). A blurred thing behind the grain or the edge of another tone raises them."""
    L = np.asarray(L, np.float64)
    hp = L - gf(L, 2.0)
    n = L.shape[0] // 50
    q = np.array([[hp[i * 50:i * 50 + 50, j * 50:j * 50 + 50].std() for j in range(n)] for i in range(n)])
    return float(gf(L, 8)[12:-12, 12:-12].std() / hp.std()), float(np.log(np.maximum(q, 1e-3)).std())


def uneven_samples(E):
    """the reason for every sample whose background or strength varies much more than in the other samples, or an empty text"""
    E, out = np.array(E), []
    m = np.median(E, 0)
    s = np.maximum(1.4826 * np.median(np.abs(E - m), 0), (0.04, 0.02))
    for e in (E - m) / s:
        out.append("uneven background" if e[0] > ODD else "uneven strength" if e[1] > ODD else "")
    return out
