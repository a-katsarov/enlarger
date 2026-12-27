#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov
"""Traces of processing inside one file, with no other file asked. What is taken from physics:
 - grain is dense dye clouds seen through a passive optical chain: its autocorrelation can only fall with distance (convolving symmetric
   decreasing kernels keeps them decreasing; Anderson, Proc. AMS 6, 1955, doi:10.1090/S0002-9939-1955-0069229-1). A dip and a return is
   sharpening; unsharp masking overshoots (Cao et al., IEEE Signal Process. Lett. 18(10), 2011, doi:10.1109/LSP.2011.2164791).
 - granularity is measured through a 48 um aperture, whose first zero is at 1.22 / 0.048 = 25 cycles per mm. A file whose Nyquist
   frequency is below that cannot show the grain.
 - all colours pass the same optics: colour that loses its fine part while the grey keeps it was smoothed (a mark, not a reason).
 - the three layers of a colour film have each their own grain: a colour film with no colour was made black and white.
 - a photographed edge is spread by the optics; a straight line exactly along the pixels across the whole frame was made by a program.
 - clouds are round: neighbours must be as alike across as down (assess.direction).
 - no film has weaker grain through a 48 um aperture than the finest the makers measure: below it the grain was taken away.
 - the strength of the grain can not be told from one file alone. Only there the others of the film are asked, and the answer is
   "suspicious", never a verdict.
What it can NOT see, as measured on copies spoiled on purpose: weak and most medium sharpening, most noise removal, enlarging that
leaves the grain above the limit, stronger contrast, most pictures joined with nothing between them, a signature written over the
picture.

python3 traces.py FILM [--seconds 60] [--workers 3]   measures what is not yet measured (kept in assess/traces-measured.json), and when
all files are there writes runs/profiles/FILM/traces.json and traces.html. Nothing is moved.
runs/profiles/FILM/owner-out.json, if there, holds the files the owner put out by eye, and seen-out.json those to be left in doubt
because they look smoothed: {id: reason}."""
import argparse
import html
import json
import sys
import time
from multiprocessing import Pool
from pathlib import Path

import numpy as np
from PIL import Image, JpegImagePlugin
from scipy.ndimage import convolve, find_objects, gaussian_filter, label, maximum_filter, minimum_filter

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from anomalies import OFF, OUT, SAYS, SHAPES, edges                          # noqa: E402
from places import author                                               # noqa: E402
from common import films, kind                                          # noqa: E402

Image.MAX_IMAGE_PIXELS = None
RUNS = HERE.parent / "runs"
LUMA = np.array([.299, .587, .114], np.float32)
PIECE, TILES = 1.1265, 160                                              # mm of film; most pieces read in one file
TONES = (18, 45, 75, 105, 135, 165, 195, 240)
STD = 3688 / 64                                                         # mean of the table of ITU-T T.81, annex K, table K.1
# thresholds; how each was set is beside it
NEED = 25.0                     # cycles per mm: first zero of the 48 um granularity aperture
DIP = 0.025                     # synthetic untouched grain (8 kinds of scanner, JPEG 90) reaches 0.021, 14 untouched real files 0.000
QUALITY = 70                    # at 100 px per mm, below it JPEG changes more than a tenth of synthetic grain at 15-25 cycles per mm
LEAST = 15.0                    # cycles per mm: the 48 um aperture answers one half at 14.7; grain gone before that does not show
SOFT = 25.0                     # gone before this: only the mark "soft" (soft optics are not processing)
CHROMA = 0.15                   # measured: untouched real files stay above, 13 of 14 copies with smoothed colour fall below (a mark)
CLIP = 0.20                     # a convention, not physics: a fifth of the frame at pure black or white; only a doubt
GREY = 3.0                      # levels of colour not following lightness: toned black and white copies reach 2.4, colour files start at 4.5
JOIN = 0.95                     # a building's straight edge across the whole frame reached 0.88; pictures joined with a strip give 1.00
TILT = 0.15                     # across minus down of neighbours 6 um apart, the limit of assess.py; scene stripes can reach it: a doubt
FLOOR = {1: 0.0047, 2: 0.007}   # weakest grain through 48 um, density: colour negative, Kodak Vision3 250D green; black and white, rms 7
FAITHFUL = 1.8                  # picture contrast per unit of negative density that gives the scene back: 1 over the slope 0.55 of the Portra 400 curve
EVEN = 6.0                      # levels left after averaging the grain away: 0.6 mm of synthetic pure grain reaches 5.8; above it is scene
VOTES, FAR = 8, 2.5             # photographers needed; robust deviations (Leys et al. 2013, doi:10.1016/j.jesp.2013.03.013)


def header(im):
    """(JPEG quality on the scale of the common library, colour subsampling)"""
    if im.format != "JPEG":
        return None, None
    s = 100 * np.mean(im.quantization[0]) / STD
    q = (200 - s) / 2 if s <= 100 else 5000 / s
    return round(float(q)), {0: "4:4:4", 1: "4:2:2", 2: "4:2:0"}.get(JpegImagePlugin.get_sampling(im), "?")


def grain(a, ppm):
    """what the quiet even pieces of a picture (uint8 rgb, its own pixels, ppm of them per mm of film) show; None if there are none"""
    n = int(round(PIECE * ppm / 2)) * 2
    n = min(max(n, 64), 256)
    n = min(n, min(a.shape[:2]) // 4 * 2)
    at, S = [(y, x) for y in range(0, a.shape[0] - n + 1, n) for x in range(0, a.shape[1] - n + 1, n)], []
    for y, x in at:                                     # a cheap pass: the tone and how much moves in the piece
        t = a[y:y + n:2, x:x + n:2].astype(np.float32) @ LUMA
        m = float(t.mean())
        if m < TONES[0] or m > TONES[-1] or ((t < 2) | (t > 253)).mean() > .02:
            S.append((m, np.inf))
            continue
        h, w = t.shape[0] // 8, t.shape[1] // 8
        b = t[:h * 8, :w * 8].reshape(h, 8, w, 8).mean((1, 3))
        S.append((m, float(b.std()) + .3 * float(t.std())))
    S, pick = np.array(S).reshape(-1, 2), []
    for lo, hi in zip(TONES, TONES[1:]):
        i = np.where((S[:, 0] >= lo) & (S[:, 0] < hi) & np.isfinite(S[:, 1]))[0]
        if len(i) >= 8:
            pick += list(i[np.argsort(S[i, 1])[:max(4, len(i) // 5)]])
    if len(pick) < 8:
        return None
    pick = sorted(pick, key=lambda i: S[i, 1])[:TILES]
    W = np.outer(np.hanning(n), np.hanning(n)).astype(np.float32)
    P = Q = 0
    level, at_tone, amp = [], [], []
    f = np.hypot(*np.meshgrid(np.fft.fftfreq(n), np.fft.rfftfreq(n), indexing="ij"))          # cycles per pixel
    two = np.full(f.shape, 2.0)
    two[:, 0] = two[:, -1] = 1
    band = (f * ppm >= 8) & (f * ppm < 18)
    for i in pick:
        y, x = at[i]
        t = a[y:y + n, x:x + n].astype(np.float32)
        t = t - t.mean((0, 1))
        g = t @ LUMA
        F = np.abs(np.fft.rfft2(g * W)) ** 2
        s = F.sum()
        if s <= 0:
            continue
        P = P + F / s
        c = t[..., 0] - t[..., 1]
        Q = Q + np.abs(np.fft.rfft2(c * W)) ** 2 / s
        level.append(float((F * two)[band].sum() / two[band].sum() / (W ** 2).sum() / ppm ** 2) if band.any() else np.nan)
        at_tone.append(int(np.searchsorted(TONES, S[i, 0], "right") - 1))
    if len(level) < 8:
        return None
    for tone in range(len(TONES) - 1):
        v = [p for p, t in zip(level, at_tone) if t == tone and p > 0]
        amp.append(round(float(.5 * np.log(np.median(v))), 3) if len(v) >= 4 else None)
    # autocorrelation by distance, up to 0.12 mm
    R = np.fft.fftshift(np.fft.irfft2(P, s=(n, n)))
    w = np.fft.fftshift(np.fft.irfft2(np.abs(np.fft.rfft2(W)) ** 2, s=(n, n)))
    R = R / np.maximum(w, w.max() * .05)
    d = np.hypot(*np.meshgrid(np.arange(n) - n // 2, np.arange(n) - n // 2, indexing="ij"))
    ac = np.array([R[(d >= r - .5) & (d < r + .5)].mean() for r in range(min(int(.12 * ppm), n // 2 - 2) + 1)])
    ac = ac / ac[0]
    dip = max((float(ac[r + 1:].max() - ac[r]) for r in range(1, len(ac) - 1)), default=0.0)
    ring = lambda Z, k, edge: np.array([Z[(k >= x) & (k < y)].mean() if ((k >= x) & (k < y)).any() else np.nan for x, y in zip(edge, edge[1:])])
    px = np.arange(.02, .5001, .02)
    pp, qq = ring(P, f, px), ring(Q, f, px)
    mid = lambda z, x, y: float(np.nanmean(z[(px[:-1] >= x - 1e-9) & (px[:-1] < y - 1e-9)]))
    chroma = (mid(qq, .12, .22) / max(mid(qq, .02, .08), 1e-20)) / max(mid(pp, .12, .22) / max(mid(pp, .02, .08), 1e-20), 1e-20)
    # where the grain ends: the last frequency still carrying a tenth of what is carried around 8-14 cycles per mm
    k = np.arange(8, .5 * ppm + 1e-6, 2.0)
    e = ring(P, f * ppm, k) if len(k) > 4 else np.array([np.nan])
    end = .5 * ppm
    if len(k) > 4:
        low = np.nanmean(e[:3])
        under = np.where(e < .1 * low)[0]
        end = float(k[under[0]]) if len(under) else .5 * ppm
    return dict(n=len(level), dip=round(dip, 4), chroma=round(float(chroma), 3), end=round(end, 1), amp=amp)


def measure(job):
    path, mm = job
    t = time.time()
    im = Image.open(path)
    q, sub = header(im)
    w, h = im.size
    ppm = max(w, h) / mm
    im = im.convert("RGB")
    small = im.copy()
    small.thumbnail((1200, 1200), Image.BOX)
    s = np.asarray(small).reshape(-1, 3)
    cut = float((s < 2).mean(0).max())
    white = float((s > 253).mean(0).max())
    E = edges(small)
    a = np.asarray(im)
    m = int(.02 * max(a.shape[:2]))
    a = a[m:a.shape[0] - m, m:a.shape[1] - m]
    return Path(path).name, dict(size=[w, h], mm=mm, ppm=round(ppm, 1), q=q, sub=sub, cut=round(cut, 4), white=round(white, 4), edges=E,
                                 g=grain(a, ppm), sec=round(time.time() - t, 1))


def chroma_left(a):
    """the colour that does not follow from the lightness (levels, 90th percentile): nothing for a picture made black and white, toned or not"""
    t = a[::4, ::4].reshape(-1, 3).astype(np.float32)
    t = t[(t.max(1) < 251) & (t.min(1) > 4)]
    if len(t) < 1000:
        return None
    y = t @ LUMA
    i, worst = y.astype(np.int32), 0.0
    n = np.maximum(np.bincount(i, minlength=256), 1)
    for c in (0, 2):
        d = t[:, c] - y
        worst = max(worst, float(np.percentile(np.abs(d - (np.bincount(i, d, 256) / n)[i]), 90)))
    return round(worst, 2)


def join(a):
    """the straightest, sharpest line across a whole picture (uint8 rgb, its own pixels): the share of its length where the step at one
    and the same pixel column (or row) is far above the steps beside it - [share, where as a part of the side, 0 = upright, 1 = level].
    A photographed edge is spread by the optics and is never exactly along the pixels; a joint made by a program is"""
    im = Image.fromarray(a)
    im.thumbnail((1200, 1200), Image.BOX)
    small, best = np.asarray(im, np.float32) @ LUMA, (0.0, 0.0, 0)
    for axis in (0, 1):
        b, full = (small, a) if axis == 0 else (small.T, a.swapaxes(0, 1))
        w = b.shape[1]
        d, C = np.abs(b[::3, 2:] - b[::3, :-2]), []
        for x in range(int(.15 * w), int(.85 * w)):
            near = np.median(d[:, np.r_[x - 11:x - 4, x + 3:x + 10]], 1)
            C.append((float((d[:, x - 1] > 2 * near + 4).mean()), x))
        H, W = full.shape[:2]
        done = []
        for _, x in sorted(C, reverse=True):
            if any(abs(x - o) < 8 for o in done):
                continue
            done.append(x)
            X, r = int(x * W / w), int(2 * W / w) + 4
            lo = max(X - r - 14, 0)
            y = full[int(.02 * H):int(.98 * H):2, lo:min(X + r + 14, W)].astype(np.float32) @ LUMA
            step = np.abs(y[:, 2:] - y[:, :-2])
            for i in range(13, step.shape[1] - 13):
                near = np.median(step[:, np.r_[i - 12:i - 3, i + 4:i + 13]], 1)
                share = float((step[:, i] > 2.5 * near + 4).mean())
                if share > best[0]:
                    best = (share, (lo + i + 1) / W, axis)
            if len(done) >= 4:
                break
    return [round(best[0], 3), round(best[1], 3), best[2]]


def strips(a):
    """the sides (0 top, 1 bottom, 2 left, 3 right) along which runs a strip of one colour, any colour, that ends in a sharp straight
    line: a frame or a banner. A sky is uneven at its end; a text on the strip leaves most of its rows whole"""
    out = []
    for side, b in enumerate((a, a[::-1], a.swapaxes(0, 1), a.swapaxes(0, 1)[::-1])):
        N = len(b)
        q = b[:int(.3 * N) + 8, ::2].astype(np.int16)
        c = np.median(q[1], 0)
        share = (np.abs(q - c).max(2) <= 10).mean(1)
        low = np.where(share[1:int(.3 * N)] < .6)[0]
        if len(low) == 0:
            continue
        d = int(low[0]) + 1
        if d >= max(6, .004 * N) and (share[:d] >= .93).mean() >= .5 and share[d + 2:d + 6].mean() < .4:
            out.append(side)
    return out


def labels(a):
    """how many small boxes with straight sharp sides, flat or nearly white, lie on the picture: a caption or a mark put on it. Optics
    spread the edge of anything photographed, and it is never exactly along the pixels"""
    y = np.clip(a[..., 0] * .299 + a[..., 1] * .587 + a[..., 2] * .114 + .5, 0, 255).astype(np.uint8)
    H, W, found = *y.shape, []
    for white in (False, True):
        lab, _ = label(y >= 236 if white else (maximum_filter(y, 3) - minimum_filter(y, 3)) <= 2)
        size = np.bincount(lab.ravel())              # drop the specks first: most of the thousands are
        keep = size >= max(64, .5 * max(8, .006 * min(H, W)) * .02 * W)
        keep[0] = False
        number = np.zeros(len(size), np.int32)
        number[keep] = np.arange(1, keep.sum() + 1)
        lab = number[lab]
        for i, box in enumerate(find_objects(lab)):
            y0, y1, x0, x1 = box[0].start, box[0].stop, box[1].start, box[1].stop
            h, w = y1 - y0, x1 - x0
            if h < .006 * min(H, W) or h < 8 or w < 2.5 * h or w < .02 * W or w > .6 * W or h > .15 * H or y0 < 6 or x0 < 6 or y1 > H - 6 or x1 > W - 6:
                continue
            m = lab[box] == i + 1
            if m.mean() < .5 or min(m[0:2].any(0).mean(), m[-2:].any(0).mean(), m[:, 0:2].any(1).mean(), m[:, -2:].any(1).mean()) < .95:
                continue
            c = float(np.median(y[box][m]))
            ring = np.concatenate([y[y0 - 4, x0:x1], y[y1 + 3, x0:x1], y[y0:y1, x0 - 4], y[y0:y1, x1 + 3]]).astype(float)
            if (np.abs(ring - c) <= (60 if white else 8)).mean() < .1 + .2 * (not white) and not any(abs(y0 - q) < h and abs(x0 - r) < w for q, r in found):
                found.append((y0, x0))
    return len(found)


def even_places(a, ppm):
    """places of 0.6 mm where the picture itself does the least, quietest first: [(score, x, y, side, tone)]. Judged in twice the side, so
    that a calm spot among branches or ripples does not pass; stripes of one direction count against a place"""
    k = max(16, int(round(.6 * ppm)))
    k = min(k, min(a.shape[:2]) // 4)
    H, W, R = a.shape[0], a.shape[1], []
    for y in range(k // 2, H - 2 * k, k):
        for x in range(k // 2, W - 2 * k, k):
            t = a[y - k // 2:y + k + k // 2, x - k // 2:x + k + k // 2]
            g = t[::2, ::2].astype(np.float32) @ LUMA
            m = float(g.mean())
            if m < 30 or m > 225 or ((g < 3) | (g > 252)).mean() > .01:
                continue
            h, w = g.shape[0] // 8, g.shape[1] // 8
            if h < 2 or w < 2:
                continue
            b = g[:h * 8, :w * 8].reshape(8, h, 8, w).mean((1, 3))
            gy, gx = np.gradient(b)
            jx, jy, jxy = (gx * gx).sum(), (gy * gy).sum(), (gx * gy).sum()
            coherence = float(np.hypot(jx - jy, 2 * jxy) / max(jx + jy, 1e-6))
            fine = float(np.median(np.abs(np.diff(g, axis=1))))
            R.append(((float(b.std()) + .5 * fine + .3) * (1 + coherence), x, y, k, m))
    return sorted(R)


def even(a, ppm):
    """on the even places: how alike neighbours 6 um apart are across and down (as in assess.direction), and the grain through a 48 um
    aperture as negative density for a picture of contrast 1 (green, middle tones); where the crop to show is"""
    R = even_places(a, ppm)
    out = dict(across=None, down=None, sigma=None, at=None, mids=0)
    if not R:
        return out
    mids = [r for r in R if 60 <= r[4] <= 185][:12]
    out["mids"] = len(mids)
    for _, x, y, k, _ in [r for r in R if 60 <= r[4] <= 185][:60] or R[:60]:
        g = gaussian_filter(a[y:y + k, x:x + k].astype(np.float32) @ LUMA, k / 60)[k // 10:-(k // 10), k // 10:-(k // 10)]
        if g.std() <= EVEN:
            out["at"] = [int(x), int(y), int(k)]
            break
    d, D = max(1, round(.006 * ppm)), .048 * ppm
    r = int(D // 2) + 1
    u, v = np.mgrid[-r:r + 1, -r:r + 1]
    disk = sum((np.hypot(u + i / 4, v + j / 4) <= D / 2).astype(float) for i in (-1.5, -.5, .5, 1.5) for j in (-1.5, -.5, .5, 1.5))
    disk /= disk.sum()
    C, S = [], []
    for _, x, y, k, _ in R[:12]:
        L = a[y:y + k, x:x + k].astype(np.float32) @ LUMA
        h = L - gaussian_filter(L, .0235 * ppm)
        if h.var() > 1e-3:
            C.append([float((h * np.roll(h, d, ax)).mean() / h.var()) for ax in (1, 0)])
    for _, x, y, k, _ in mids:
        g = a[y:y + k, x:x + k, 1].astype(np.float32)
        b = convolve(g, disk.astype(np.float32))[r:-r, r:-r]
        if min(b.shape) < 4:
            continue
        res = b - gaussian_filter(b, .1 * ppm)                     # the scene is slow, grain through the aperture is not
        s = float(np.clip(g.mean(), 1, 254)) / 255
        slope = 2.4 / 1.055 / ((s + .055) / 1.055) / 255 / np.log(10)          # d log10(light) / d level of sRGB
        S.append(float(res.std() * slope))
    if len(C) >= 4:
        out["across"], out["down"] = (round(float(c), 3) for c in np.median(C, 0))
    if len(S) >= 4:
        out["sigma"] = round(float(np.percentile(S, 25)), 5)        # the scene only adds
    return out


def more(job):
    path, ppm = job
    im = Image.open(path).convert("RGB")
    a = np.asarray(im)
    m = int(.04 * max(a.shape[:2]))
    inner = a[m:a.shape[0] - m, m:a.shape[1] - m]
    e = even(inner, ppm)
    if e["at"]:
        e["at"] = [e["at"][0] + m, e["at"][1] + m, e["at"][2]]
    return Path(path).name, dict(e, left=chroma_left(inner), join=join(a), strips=strips(a), labels=labels(a))


def checks(r, film):
    """(what was done to the file, what is in doubt, marks) - from the file alone"""
    bad, doubt, mark, g = [], [], [], r["g"]
    a, S = max(r["size"]) / min(r["size"]), SHAPES.get(round(r["mm"]), (1.5,))
    shape = min(abs(a / s - 1) for s in S) > OFF
    lines = [e[2] for e in r["edges"] if e[1] > .8]
    border = sum(e[0] > .008 for e in r["edges"]) >= 3 or (len(lines) >= 3 and np.ptp(sorted(lines)[:3]) < .03 and min(lines) > .008)
    clip = max(r["cut"], r["white"])
    if r["ppm"] / 2 < NEED:
        bad.append(("small", "твърде малко пиксели, за да се види зърно"))
    if clip > CLIP:
        doubt.append(("clip", f"{clip * 100:.0f} % от кадъра е чисто {'черно' if r['cut'] >= r['white'] else 'бяло'}: може да е нощна или много светла снимка, а може и да е обработка"))
    x = r["x"]
    if film == 1 and x["left"] is not None and x["left"] < GREY:
        bad.append(("grey", "цветен филм без цвят: преобразувана в черно-бяла"))
    if x["strips"]:
        bad.append(("strip", "добавена рамка или ивица в един цвят"))
    if x["labels"]:
        bad.append(("label", "добавена табелка с надпис върху снимката"))
    if x["at"] is None:
        doubt.append(("noeven", "няма равно място, на което да се провери зърното на око"))
    if x["join"][0] >= JOIN:
        bad.append(("join", "права линия през целия кадър: сглобени снимки или добавена рамка"))
    if x["across"] is not None and abs(x["across"] - x["down"]) > TILT:
        doubt.append(("tilt", f"зърното е разтеглено {'хоризонтално' if x['across'] > x['down'] else 'вертикално'} (или самата сцена има такива черти)"))
    if x["sigma"] is None:
        doubt.append(("mids", "няма равни места в средните тонове, на които да се провери зърното"))
    elif x["sigma"] < FLOOR[film]:
        bad.append(("lost", "зърното липсва: по-слабо е от това на най-финия филм"))
    elif x["sigma"] < FLOOR[film] * FAITHFUL:
        doubt.append(("washed", "зърното е много слабо: може да е изгладено, а може сканирането да е меко или с нисък контраст"))
    if shape and border:
        bad.append(("added", "необичаен кадър с рамки: сглобено изображение или добавени елементи"))
    elif shape:
        doubt.append(("shape", "необичайна форма на кадъра: изрязван е и мащабът не се знае"))
    elif border:
        doubt.append(("border", "рамка или добавени елементи"))
    if r["q"] is not None and r["q"] < QUALITY:
        bad.append(("jpeg", "записан със силна JPEG компресия"))
    if g is None:
        doubt.append(("flat", "няма достатъчно равни места, на които да се види зърното"))
        return bad, doubt, mark
    if g["dip"] > DIP:
        bad.append(("sharp", "изострян"))
    if g["end"] < LEAST:
        bad.append(("soft", "зърното не се вижда: детайлът свършва твърде рано"))
    elif g["end"] < SOFT:
        mark.append(("soft", "меко сканиране"))
    if g["chroma"] < CHROMA:
        mark.append(("chroma", "цветът е изгладен (при обработка или при записа); сивото зърно не е засегнато от това"))
    return bad, doubt, mark


def compare(M, name, V):
    """grain stronger or weaker than the other photographers' in the same tone: only a doubt"""
    for n in M:
        zs, ds = [], []
        for t in range(len(TONES) - 1):
            if not M[n]["g"] or M[n]["g"]["amp"][t] is None:
                continue
            A = {}
            for o in M:
                if name[o] != name[n] and M[o]["g"] and M[o]["g"]["amp"][t] is not None and V[o]["group"] != "bad":
                    A.setdefault(name[o], []).append(M[o]["g"]["amp"][t])
            if len(A) < VOTES:
                continue
            o = np.array([np.median(v) for v in A.values()])
            d = M[n]["g"]["amp"][t] - np.median(o)
            zs.append(d / max(1.4826 * np.median(np.abs(o - np.median(o))), .05))
            ds.append(d)
        if not zs:
            continue
        z, x = float(np.median(zs)), float(np.exp(np.median(ds)))
        V[n]["z"], V[n]["times"] = round(z, 2), round(x, 2)
        if abs(z) > FAR and V[n]["group"] != "bad":
            V[n]["group"] = "doubt"
            V[n]["why"].append(("far", f"подозрително: зърното е {'много по-силно' if z > 0 else 'много по-слабо'} от това на другите; от един файл не може да се разбере защо"))


def judge(profile, M):
    src = json.load(open(profile / "sources.json"))
    who = {n: next((v for k, v in src.items() if k in n), {}) for n in M}
    name = {n: author(who[n].get("author") or n) for n in M}
    text = {}
    for p in sorted(RUNS.glob("*/data/photos.json")):
        text.update({i: f"{d.get('title', '')} {d.get('desc', '')}" for i, d in json.load(open(p)).items()})
    V, film = {}, 2 if kind(films()[profile.name]) == 2 else 1
    owner = profile / "owner-out.json"               # files the owner named by eye: {id: reason}
    owner = json.loads(owner.read_text()) if owner.exists() else {}
    seen = profile / "seen-out.json"                  # files that look smoothed to the eye and no check proves it: {id: reason}
    seen = json.loads(seen.read_text()) if seen.exists() else {}
    for n, r in M.items():
        i = n.split("_")[0]
        bad, doubt, mark = checks(r, film)
        if i in owner:
            bad.insert(0, ("owner", owner[i]))
            doubt = [d for d in doubt if d[0] != "clip"]
        if i in seen:
            doubt.insert(0, ("seen", seen[i]))
        if film == 2 or any(c == "grey" for c, _ in bad):    # no colour to smooth
            mark = [m for m in mark if m[0] != "chroma"]
        said = SAYS.search(" ".join(who[n].get("notes", [])) + " " + text.get(i, ""))
        if said:
            doubt.append(("said", f"авторът пише „{said.group(0)}“"))
        V[n] = dict(file=n, id=i, author=name[n], group="bad" if bad else "doubt" if doubt else "clean", why=bad + doubt, marks=mark, at=None)
    compare(M, name, V)
    return V


NAMES = {"clean": "Чисти: не са намерени следи от обработка", "bad": "Обработени или негодни", "doubt": "Неясни"}


def crop(path, ppm, at):
    """0.6 mm of film from the most even place of a middle tone, at one scale"""
    im = Image.open(path).convert("RGB")
    k = max(16, round(.6 * ppm))
    x, y, side = at
    x, y = x + (side - k) // 2, y + (side - k) // 2
    return im.crop((x, y, x + k, y + k)).resize((300, 300), Image.LANCZOS)


def picture(job):
    path, ppm, at, t, z = job
    if not t.exists():
        im = Image.open(path)
        im.draft("RGB", (1000, 1000))
        im = im.convert("RGB")
        im.thumbnail((420, 300))
        im.save(t, quality=85)
    if at and not z.exists():
        crop(path, ppm, at).save(z, quality=92)


def page(profile, V, moved):
    B, colour = [], kind(films()[profile.name]) != 2
    for g, title in NAMES.items():
        W = sorted((v["why"][0][0] if v["why"] else "", v["author"].lower(), n) for n, v in V.items() if v["group"] == g)
        B.append(f"<h2>{title} <small>{len(W)} от {len(V)}</small></h2><div class=g>")
        for _, _, n in W:
            v = V[n]
            note = "; ".join(t for _, t in v["why"])
            marks = "; ".join(t for _, t in v["marks"])
            B.append(f"<figure><div><img loading=lazy src='traces/{v['id']}.jpg'>" + ("<span class=z>няма равно място</span>" if any(c == "noeven" for c, _ in v["why"]) else f"<img loading=lazy class=z src='traces/{v['id']}_z.jpg'>") + f"</div><figcaption><b>{html.escape(v['author'])}</b> <i>{v['id']}</i>" + (f"<br>{html.escape(note)}" if note else "") + (f"<br><i>белег: {html.escape(marks)}</i>" if marks else "") + "</figcaption></figure>")
        B.append("</div>")
    title_ = films()[profile.name]["name"]
    left = sum(v["group"] == "bad" and v["id"] not in moved for v in V.values())
    where = "Нищо не е местено." if not moved else "Негодните са в папка Anomalies." + (f" Още {left} негодни не са преместени там." if left else "")
    counts = " · ".join(f"{t.split(':')[0]}: {sum(v['group'] == g for v in V.values())}" for g, t in NAMES.items()) + f" · общо {len(V)}"
    (profile / "traces.html").write_text(f"""<!DOCTYPE html><html lang=bg><meta charset=utf-8><title>Следи от обработка: {html.escape(title_)}</title><style>
body{{background:#1b1b1b;color:#ddd;font:15px/1.45 system-ui;margin:24px}}h1{{font-size:22px;margin:0 0 4px}}h2{{font-size:18px;margin:30px 0 10px}}small{{color:#999;font-weight:400}}p{{color:#aaa;max-width:900px;margin:4px 0}}p.top{{color:#eee;font-size:17px}}
.g{{display:flex;flex-wrap:wrap;gap:14px}}figure{{margin:0;background:#262626;border-radius:6px;padding:8px;width:420px}}figure div{{display:flex;gap:6px;height:200px}}img{{max-width:210px;max-height:200px;object-fit:contain}}img.z{{width:200px;height:200px}}span.z{{width:200px;height:200px;display:flex;align-items:center;justify-content:center;border:1px dashed #555;color:#999}}p.sum{{font-size:20px;color:#fff;margin:8px 0}}
figcaption{{font-size:13px;margin-top:6px}}i{{color:#888;font-style:normal}}</style><h1>Следи от обработка: {html.escape(title_)}</h1><p class=sum>{counts}</p><p class=top>„Чист“ значи само, че проверките не са намерили следи от обработка, а не че файлът със сигурност не е пипан.</p>
<p class=top>Хващат се силното изостряне, снимките, сглобени с ивица между тях, {"цветните снимки, направени черно-бели, " if colour else ""}силната JPEG компресия, твърде малките файлове и повечето размазване в една посока.</p>
<p class=top>Не се хващат слабото изостряне, повечето изчистване на шум, увеличаването, усиленият контраст и повечето снимки, сглобени без ивица.</p>
<p>Вляво е целият кадър, вдясно 0,6 mm от филма в еднакъв мащаб, от най-равното място. {where}</p>{''.join(B)}</html>""")


def run(film, seconds, workers):
    start = time.time()
    profile = RUNS / "profiles" / film
    folder, src = Path((profile / "folder.txt").read_text().strip()), json.load(open(profile / "sources.json"))
    disk = {p.name: p for p in folder.rglob("*") if p.suffix.lower() in (".jpg", ".jpeg", ".tif", ".tiff", ".png")}
    mm = lambda n: float(next((v.get("mm") or 36 for k, v in src.items() if k in n), 36))
    memo = profile / "assess" / "traces-measured.json"
    memo.parent.mkdir(exist_ok=True)
    M = json.loads(memo.read_text()) if memo.exists() else {}
    late = lambda: seconds and time.time() - start > seconds
    todo = [(str(p), mm(n)) for n, p in sorted(disk.items()) if n not in M]
    if todo:
        with Pool(workers, maxtasksperchild=4) as pool:
            for k in range(0, len(todo), workers):
                if late():
                    break
                for n, r in pool.map(measure, todo[k:k + workers]):
                    M[n] = r
                memo.write_text(json.dumps(M))
    if len([n for n in disk if n in M]) < len(disk):
        print(f"measured {len(M)} of {len(disk)}; run again")
        return
    todo = [(str(disk[n]), M[n]["ppm"]) for n in sorted(disk) if "x" not in M[n]]
    if todo:
        with Pool(workers, maxtasksperchild=4) as pool:
            for k in range(0, len(todo), workers):
                if late():
                    print(f"second pass left: {len(todo) - k}; run again")
                    return
                for n, r in pool.map(more, todo[k:k + workers]):
                    M[n]["x"] = r
                memo.write_text(json.dumps(M))
    M = {n: M[n] for n in sorted(disk)}
    V = judge(profile, M)
    (profile / "traces.json").write_text(json.dumps(V, indent=1, ensure_ascii=False))
    d = profile / "traces"
    d.mkdir(exist_ok=True)
    jobs = [(disk[n], M[n]["ppm"], M[n]["x"]["at"], d / f"{v['id']}.jpg", d / f"{v['id']}_z.jpg") for n, v in V.items()]
    jobs = [j for j in jobs if not (j[3].exists() and (j[4].exists() or not j[2]))]
    if jobs:
        with Pool(workers, maxtasksperchild=6) as pool:
            for k in range(0, len(jobs), workers):
                if late():
                    print(f"pictures left: {len(jobs) - k}; run again")
                    return
                pool.map(picture, jobs[k:k + workers])
    page(profile, V, {v["id"] for n, v in V.items() if disk[n].parent.name == OUT})
    for g, title in NAMES.items():
        L = [v for v in V.values() if v["group"] == g]
        why = {}
        for v in L:
            for c, _ in v["why"]:
                why[c] = why.get(c, 0) + 1
        print(f"{g}: {len(L)} of {len(V)}", why)
    print("marks:", {c: sum(c in [m for m, _ in v["marks"]] for v in V.values()) for c in ("chroma", "soft")})


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("film")
    ap.add_argument("--seconds", type=float, default=0)
    ap.add_argument("--workers", type=int, default=3)
    a = ap.parse_args()
    run(a.film, a.seconds, min(a.workers, 3))
