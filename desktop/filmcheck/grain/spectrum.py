#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov
"""The grain as its whole spectrum: how strong it is at every size, in cycles per mm of film, measured in the original files and
in our finished ones at their own pixels, so that no resampling comes between. One curve says it all: its height is the strength,
its slope is the size. fit() brings our curve onto that of the scans at every size and in every tone.

python3 spectrum.py FILM --profile runs/profiles/FILM [--settings cal.json ...]    what the scans say, and how far ours is from it"""
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter as gf

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from common import LUMA, SIDE, films, load_scan, source_of                  # noqa: E402
from fingerprint import SIGMA, ZONES, core_fp, tent, workers                # noqa: E402

Image.MAX_IMAGE_PIXELS = None
PPM = SIDE / 36.0
EDGES = np.array([3, 5, 7, 9, 12, 15, 18, 21, 24, 27, 30, 33, 36, 39, 42, 46, 50, 55, 60, 66.0])      # cycles per mm
MID = (EDGES[:-1] + EDGES[1:]) / 2
AREA = np.pi * np.diff(EDGES ** 2)
BODY = (MID > 8) & (MID < 25)                   # the sizes that make most of what is seen: the level is taken here
PIECE = 1.1265                                  # mm of film


def power(Y, ppm, piece=None):
    """(cycles/mm)^-2 power of an even tile between every two EDGES; nan where its pixels do not reach. piece: the side of the
    windows it is averaged over, mm of film"""
    n = int(round((piece or PIECE) * ppm / 2)) * 2
    f = np.hypot(*np.meshgrid(np.fft.fftfreq(n), np.fft.fftfreq(n))) * ppm
    w = np.outer(np.hanning(n), np.hanning(n))
    m = [(f >= a) & (f < b) if b <= 0.47 * ppm else None for a, b in zip(EDGES, EDGES[1:])]
    a = np.asarray(Y, np.float64)
    a, R = a - gf(a, 0.14 * ppm), []
    for y in range(0, a.shape[0] - n + 1, n // 2):
        for x in range(0, a.shape[1] - n + 1, n // 2):
            t = a[y:y + n, x:x + n]
            F = np.abs(np.fft.fft2((t - t.mean()) * w)) ** 2 / (w ** 2).sum() / ppm ** 2
            R.append([F[q].mean() if q is not None else np.nan for q in m])
    return np.mean(R, 0) if R else np.full(len(MID), np.nan)


def level(A):
    return np.exp(np.log(np.asarray(A)[..., BODY]).mean(-1))


def size_um(A):
    """half a wave at the frequency that halves the power up to 42 cycles per mm: the grain's size in micrometres of film"""
    k = MID < 42
    p = (np.asarray(A) ** 2 * AREA)[k]
    return float(500 / np.interp(0.5, np.r_[0, np.cumsum(p) / p.sum()], EDGES[:k.sum() + 1]))


def of_scans(profile):
    """({photographer: {zone: amplitude}}, {zone: the tone its places really have}) of the accepted scans, from the original files,
    at the contrast of our print; kept"""
    memo = profile / "assess" / "spectrum.json"
    F = [f for f in json.load(open(profile / "assess" / "files.json")) if not f["why"]]
    stamp = [sorted([f["file"], len(f["windows"]), *([f["method"]] if f.get("method", 0) > 4 else [])] for f in F), EDGES.tolist(), "tones"]
    if memo.exists():
        d = json.loads(memo.read_text())
        if d["stamp"] == json.loads(json.dumps(stamp)):
            return {a: {int(z): np.array(v, float) for z, v in q.items()} for a, q in d["scans"].items()}, {int(z): t for z, t in d["tones"].items()}
    black, white = json.load(open(profile / "assess" / "result.json"))["print"]
    disk, out = {p.name: p for p in Path((profile / "folder.txt").read_text().strip()).rglob("*") if p.is_file()}, {}
    tone = {}
    for f in F:
        if f["file"] not in disk or not f.get("ppm"):
            continue
        a, info = load_scan(disk[f["file"]], float(f["mm"]))
        im, k = Image.open(disk[f["file"]]).convert("RGB"), info["scale"]
        lo, hi = (f.get("black") if f.get("black") is not None else 0.0), (f.get("white") if f.get("white") is not None else 250.0)
        ppm = PPM * k                            # original pixels in a mm of film
        for w in f["windows"]:
            if w.get("odd") not in (None, "", "no real black or white in the picture", "no even mid tone in the picture"):
                continue
            x, y, n = info["box"][2] + w["x"] * k, info["box"][0] + w["y"] * k, w["size"] * k
            t = np.asarray(im.crop([round(v) for v in (x, y, x + n, y + n)]), np.float32) @ LUMA
            s = a[w["y"]:w["y"] + w["size"], w["x"]:w["x"] + w["size"]] @ LUMA
            if abs(float(t.mean()) - float(s.mean())) > 4:
                raise SystemExit(f"{f['file']}: the place in the original is not the place that was measured ({t.mean():.0f}, {s.mean():.0f})")
            tone.setdefault(w["zone"], {}).setdefault(f["author"], []).append(w["tone"])
            out.setdefault(f["author"], {}).setdefault(w["zone"], []).append(power(t * (white - black) / (hi - lo), ppm))
    S = {a: {z: np.sqrt(np.exp(np.median(np.log(q), 0))) for z, q in Z.items()} for a, Z in out.items()}
    tone = {z: float(np.mean([np.mean(v) for v in q.values()])) for z, q in tone.items()}
    memo.write_text(json.dumps(dict(stamp=stamp, tones=tone, scans={a: {z: v.tolist() for z, v in Z.items()} for a, Z in S.items()})))
    return S, tone


def together(S):
    """(zones, amplitude per zone): what the photographers have in common. The level per tone (check.polished) and the shape apart,
    so that a strong scan does not change the size and a soft one does not change the strength. The shape is one for all tones:
    the median of the photographers, one vote each; no scan shows a change with the tone that another one confirms"""
    from check import polished
    n = len(ZONES)
    seen = [z for z in range(n) if sum(z in q for q in S.values()) >= 2]
    S = {a: q for a, q in S.items() if set(q) & set(seen)}               # one that shares no tone with anybody cannot be compared
    lev = polished({a: {z: float(level(v)) for z, v in q.items()} for a, q in S.items()}, n)
    each = np.array([np.exp(np.mean([np.log(v / level(v)) for z, v in q.items() if z in seen], 0)) for q in S.values()])
    enough = (~np.isnan(each)).sum(0) >= 3
    shape = np.where(enough, np.nanmedian(each, 0), np.nan)
    good = np.flatnonzero(enough)
    fall = np.polyfit(np.log(MID[good[-5:]]), np.log(shape[good[-5:]]), 1)
    shape[~enough] = np.exp(np.polyval(fall, np.log(MID[~enough])))      # too few scans reach that far: the fall goes on as before
    return seen, (shape / level(shape))[None] * np.array(lev)[:, None]


def target(profile, tones, share=None):
    """the amplitude our print should have at these tones. Between the zones that two photographers show: straight lines; beyond
    them the shape stays and the strength fades as the share says"""
    S, tone = of_scans(profile)
    seen, A = together(S)
    black, white = json.load(open(profile / "assess" / "result.json"))["print"]
    c = np.array([tone[z] for z in seen])       # not the middle of the zone: the light places of real scans are at 175, not at 190
    L = np.log(A[seen])
    T = np.array([[np.interp(t, c, L[:, j]) for j in range(len(MID))] for t in tones])
    if share:
        sx, sy = np.array(share).T
        # other photographers at every step: their jumps are not the film's. By the values, not by their logs: those would pull the last steps down
        sy = np.r_[sy[0], (sy[:-2] + 2 * sy[1:-1] + sy[2:]) / 4, sy[-1]]
        f = lambda t: np.interp((t - black) / (white - black), np.r_[0, sx, 1], np.r_[1e-3, sy, 1e-3])
        for i, t in enumerate(tones):
            e = c[0] if t < c[0] else c[-1] if t > c[-1] else None
            if e is not None:
                T[i] += np.log(f(t) / f(e))
    return np.exp(T)


def _print(job):
    from check import colour_share
    from ours import develop
    from scipy.ndimage import gaussian_filter
    d, ev = job
    a, ppm = develop(d, ev, native=True)
    Y = a @ LUMA
    c = develop(d, ev)
    h = c @ LUMA
    h = gaussian_filter(h - gaussian_filter(h, 2.0), 0.5)[8:-8, 8:-8]
    return power(Y, ppm), colour_share(c), float((h ** 3).mean()), float((h * h).mean())


def fit(film, base, profile, fp, sv, rounds=20, strength=1.0):
    """the film's grain settings whose print has the spectrum, the colour and the specks of the scans in every tone"""
    from common import kind
    from fingerprint import _exposure
    black, white = sv["print"]
    tones = sorted({float(t) for t in (black + 2, black + 4, black + 7, black + 11, black + 18, 40, 55, 72, 90, 110, 130, 150, 170, 185, 197, 208, 222, white - 13, white - 8, white - 4) if t < white - 1})
    tones = np.array([t for i, t in enumerate(tones) if i == 0 or t - tones[i - 1] > 1.5])
    goal = target(profile, tones, sv.get("share")) * strength
    bare = dict({a: v for a, v in base.items() if not a.startswith("grain")}, grain=0.0)
    coloured = "shared" in fp and kind(base) != 2
    zones = np.array([(lo + hi) / 2 for lo, hi in ZONES])
    zones[-1] = min(zones[-1], white - 5)
    tint = np.interp(tones, zones, sv["colour"]) if coloured and sv.get("colour") else None
    lean = np.interp(tones, *np.array(sv["skew"]).T) if sv.get("skew") else None
    nb = len(SIGMA) - 1
    reach = lambda s: np.exp(-2 * (np.pi * s / PPM * MID) ** 2)
    H = np.array([reach(SIGMA[j]) - reach(SIGMA[j + 1]) for j in range(nb)]) ** 2
    H = H * (EDGES[1:] - EDGES[:-1])
    felt = H.sum(1) > 0.02 * H.sum(1).max()     # the coarser bands are longer than a piece: they follow the last one that is measured
    H = H / H.sum(1, keepdims=True)
    mult, gain, lev, bend = np.ones((4, nb)), np.ones(len(tones)), base.get("grain", 0.05), np.zeros(4)
    q0 = np.array(fp["q"])
    own = np.sqrt(np.clip(1 - (np.atleast_1d(fp["shared"]) * np.ones(4)) ** 2, 0.05, 1)) if coloured else None
    keep = {x: base[x] for x in ("grain_rgb", "grain_shared") if x in base}
    Wt, x = np.array([tent(t) for t in tones]), (tones - black) / (white - black)
    seen = (x > .05) & (x < .97)
    use = MID > 5                               # below: the light and shade of the scene, not grain

    def film_():
        f = dict(fp, q=(q0 + bend[:, None] * (q0 ** 2 - 1)).tolist())
        if coloured:
            f["shared"] = np.sqrt(1 - own ** 2)
        line = [[float(black), 0.0], *[[float(t), float(g)] for t, g in zip(tones, gain)], [float(white), 0.0]]
        return dict(bare, **keep, grain=lev, grain_fp=core_fp(f, mult, None), grain_tone_curve=line)

    hist, best = [], None
    with workers() as pool:
        evs = pool.map(_exposure, [(bare, t, 0.0) for t in tones], chunksize=1)
        floor = np.array([v[0] for v in pool.map(_print, [(bare, e) for e in evs], chunksize=1)])
        for r in range(rounds):
            d = film_()
            got = pool.map(_print, [(d, e) for e in evs], chunksize=1)
            A = np.sqrt(np.maximum(np.array([v[0] for v in got]) - floor, 1e-3 * goal ** 2))
            E = np.log(goal / A)
            up = E[:, BODY].mean(1)              # the strength of every tone
            S = np.clip(E - up[:, None], -0.7, 0.7) * use
            col, skew = np.array([v[1] for v in got]), np.array([v[2] / v[3] ** 1.5 for v in got])
            h = dict(round=r + 1, strength=float(np.sqrt((up[seen] ** 2).mean())), spectrum=float(np.sqrt((S[seen][:, use] ** 2).mean())),
                     size=float(np.exp(np.mean([np.log(size_um(a) / size_um(g)) for a, g in zip(A[seen], goal[seen])])) - 1),
                     colour=float(np.sqrt((np.log(tint / col)[seen] ** 2).mean())) if tint is not None else None)
            hist.append(h)
            print(f"FIT {film} round {r + 1:2d} strength off by {100 * h['strength']:.1f} %, spectrum by {100 * h['spectrum']:.1f} %, size {100 * h['size']:+.1f} %" + (f", colour by {100 * h['colour']:.1f} %" if tint is not None else ""), flush=True)
            score = h["strength"] + h["spectrum"] + abs(h["size"]) + 0.5 * (h["colour"] or 0)
            if best is None or score < best[0]:
                best = (score, d, A, col, skew)
            step = 0.9 if r < rounds * 0.6 else 0.5
            for a in range(4):
                w = Wt[:, a] * seen
                w = w / w.sum()
                e = H @ (w @ S)
                e[~felt] = e[felt][-1]
                mult[a] *= np.exp(1.6 * step * e)
                mult[a] /= np.exp(np.log(mult[a][felt]).mean())
                if tint is not None:
                    own[a] = np.clip(own[a] * np.exp(0.8 * step * (w @ np.log(tint / col))), 0.1, 0.999)
                if lean is not None:
                    v = Wt[:, a] * (tones > black + 5) * (tones < white - 9)
                    bend[a] = np.clip(bend[a] + 0.12 * step * (v @ np.clip(lean - skew, -1, 1)) / v.sum(), -0.3, 0.3)
            gain = gain * np.exp(step * np.clip(up, -0.7, 0.7))
            m = float(np.median(gain))
            lev, gain = lev * m, gain / m
    return dict(settings={k: v for k, v in best[1].items() if k.startswith("grain")}, history=hist, tones=tones.tolist(), evs=evs, goal=goal.tolist(), ours=best[2].tolist(), colour=best[3].tolist())


def compare(film, d, profile, share=None, tones=(32, 70, 110, 150, 190)):
    """[(tone, how far our spectrum is from the scans', our size, theirs, our strength against theirs)]"""
    from ours import develop, ev_for
    goal, R = target(profile, tones, share), []
    bare = dict({k: v for k, v in d.items() if not k.startswith("grain")}, grain=0.0)
    for t, g in zip(tones, goal):
        ev = ev_for(bare, t)
        P = [power(*(lambda a, p: (a @ LUMA, p))(*develop(q, ev, native=True))) for q in (d, bare)]
        a = np.sqrt(np.maximum(P[0] - P[1], 1e-3 * g ** 2))
        e = np.log(a / g)
        k = MID > 5
        R.append((t, float(np.sqrt(np.mean((e - e[BODY].mean())[k] ** 2))), size_um(a), size_um(g), float(np.exp(e[BODY].mean()))))
    return R
