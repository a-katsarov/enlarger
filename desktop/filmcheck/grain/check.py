#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
"""Is a film's profile right? The answer in numbers, before anybody is asked to look.

Our own RAW photos are developed as the apps do it, with the profile's grain and without any. The prints and every scan of the
film go through the same instrument: from the picture's own black (0) to its own white (1), in 16 steps,
  strength   the grain's, as a share of that in the mid tones (the noise the scanner has in the black taken off)
  skew       light specks on black (+) or dark specks on white (-)
  darkest, lightest   how dark and how light the specks themselves are: the outermost 1 % of the grain on either side, as a
             share of that in the mid tones. In the shadows they stay dark, in the lights they stay light
  level      the strength itself, not a share: our prints against every scan
  spectrum   the grain at every size from 5 to 66 cycles per mm of film, against the photographers' common curve (spectrum.py):
             size, sharpness and strength in one. The summaries above let a grain of the wrong size pass; this does not
  colour     how strong the colour of the grain is beside its grey part, tone by tone (colour films)
and in the mid tones how strong the grain is and how alike neighbours are (its size).
A scan is only ever measured. It is never developed, cleaned or changed: that is done to RAW files alone.
Then every real scan goes through the same check against the others: the profile passes when our prints are outside the scans no
more often and no further than they are outside each other, and never in strength or size in the mid tones.
A photographer's scans count as one. A scan sharpened by a machine says nothing about the strength and the size, and one whose
scanner is louder than the film says nothing at all.

python3 check.py FILM --profile runs/profiles/FILM [--photo RAW ...]     (from_folder.py try runs it; exit code 1 when it fails)
"""
import argparse
import json
import sys
import warnings
from multiprocessing import get_context
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter as gf, uniform_filter as uf

sys.path.insert(0, str(Path(__file__).resolve().parent))
warnings.filterwarnings("ignore", "(All-NaN|Mean of empty)", RuntimeWarning)
from fingerprint import SIGMA                                                                          # noqa: E402
import spectrum as SP                                                                                 # noqa: E402
from places import sharpened                                                                           # noqa: E402
from common import LUMA, REPO, SIDE, darkroom, fc, films, load_scan                                      # noqa: E402

Image.MAX_IMAGE_PIXELS = None
STEPS = (0, .012, .03, .055, .09, .14, .2, .28, .4, .6, .7, .8, .87, .92, .96, .985, 1.0001)
TOL = dict(strength=0.10, skew=0.20, darkest=0.12, lightest=0.12, mid=0.15, size=0.15)      # strength: 0.03 in the black and the white
SP_OFF = (0.10, 0.03, 0.08)                     # the spectrum's shape, the size, the strength: how far from the scans' in any tone
W = 40
DAY = REPO / "desktop/filmcheck/frames/DCIM/DAY"
PHOTOS = [DAY / f"{n}.CR2" for n in ("D03_70D_MG_4083", "D06_70D_MG_5827")]
VERSION = 9                                     # another number when measure() or the scale changes


def skewness(h):
    return float((h ** 3).mean() / (h * h).mean() ** 1.5)


def measure(Y, bare=None, ends=None):
    """the instrument: one picture at the measuring scale -> its strength and skew by step, its black, white, mid and size.
    `bare`: for our print, the same picture printed by us without any grain. It is taken off point by point, and what is left
    is our grain and nothing else.
    `ends`: our print's black and white, which not every photo reaches"""
    ours = bare is not None
    Y = np.asarray(Y, np.float32)
    grain = Y - np.asarray(bare, np.float32) if ours else Y            # ours is known without the picture: leaves and cloth are no grain
    h = gf(grain - gf(grain, 2.0), 0.5)
    at = lambda m: m[W::20, W::20]
    b = gf(Y, 3)
    t, p, q = at(uf(Y, W)), np.maximum(at(uf(h * h, W)), 1e-6), at(uf(h ** 3, W))
    ok = np.sqrt(np.maximum(at(uf((b - gf(b, 12)) ** 2, W)), 0)) < 0.3 * np.sqrt(p) + 0.4
    alike = at((uf(h * np.roll(h, 1, 0), W) + uf(h * np.roll(h, 1, 1), W)) / 2)
    lo, hi = np.percentile(t, 0.1), np.percentile(t, 99.95)
    black, white = (t < lo + 2.5).mean() > 0.01, (t > hi - 2.5).mean() > 0.003 and hi > 225
    if ours:
        (lo, hi), black, white = ends, True, True
    hi = hi if white or ours else max(hi, 250.0)                       # no white in the picture: where it would be
    x, k = (t - lo) / max(hi - lo, 1), ok & (t < lo + 2.5)
    noise = float(np.median(p[k])) if black and k.sum() >= 5 and not ours else 0.0
    m = ok & (x > .33) & (x < .7)
    dark = np.argsort(np.where(ok, t, 999).ravel())[:6]                # as places.loud: no real black, and the darkest places not quiet
    loud = not ours and not black and m.sum() > 5 and t.ravel()[dark].max() < 60 and np.sqrt(np.median(p.ravel()[dark]) / np.median(p[m])) > 0.5
    sharp = False
    if m.sum() > 5 and not ours:
        g, V = gf(Y, SIGMA[0]), []
        for s in SIGMA[1:]:
            n = gf(Y, s)
            v = at(uf((g - n) ** 2, W))
            V.append(max(np.median(v[m]) - (np.median(v[k]) if noise else 0), 0))
            g = n
        sharp = sharpened(V)
    mid = float(np.sqrt(np.median(p[m]) - noise)) if m.sum() > 5 else np.nan
    c5 = gf(Y, 5)
    even, xx, dd = np.hypot(*np.gradient(gf(Y, 6))) < 0.12, (c5 - lo) / max(hi - lo, 1), gf(grain, .5) - (gf(grain, 5) if ours else c5)
    q1 = []
    for a, z in zip(STEPS, STEPS[1:]):
        c = even & (xx >= a) & (xx < z)
        q1.append(np.percentile(dd[c], [1, 99]) if c.sum() > 3000 else (np.nan, np.nan))
    q1 = np.array(q1, float)
    q1[:0 if black and noise ** 0.5 < 0.35 * mid else 8], q1[10 if not white and not ours else 99:] = np.nan, np.nan
    q1 = np.abs(q1) / np.nanmean(np.abs(q1[8]))
    S, K, X, N = [], [], [], []
    for i, (a, z) in enumerate(zip(STEPS, STEPS[1:])):
        c = ok & (x >= a) & (x < z)
        seen = c.sum() >= 5 and (black and noise ** 0.5 < 0.35 * mid or i >= 8) and (white or i < 10)       # too noisy for the shadows
        X.append(float(x[c].mean()) if seen else np.nan)
        N.append(int(c.sum()) if seen else 0)
        S.append(float(np.sqrt(max(np.median(p[c]) - noise, 0)) / mid) if seen else np.nan)
        K.append(float(np.median(q[c] / p[c] ** 1.5)) if seen else np.nan)
    return dict(sharp=bool(sharp), loud=bool(loud), black=float(lo), white=float(hi), real=[bool(black), bool(white)], noise=noise ** 0.5, mid=float(mid * 235 / max(hi - lo, 1)), size=float(np.median(alike[m] / p[m])) if m.sum() > 5 else np.nan, strength=S, at=X, places=N, skew=K, darkest=[float(v) for v in q1[:, 0]], lightest=[float(v) for v in q1[:, 1]])


def scan(job):
    p, mm = job
    return measure((load_scan(p, mm)[0] @ LUMA)[30:-30, 30:-30])


def photo(job):
    """one RAW, developed as the apps do it with the film's grain and without any -> measured"""
    raw, film, ends = job
    lin, out = darkroom.linear(str(raw)), []
    for d in (film, dict({k: v for k, v in film.items() if not k.startswith("grain")}, grain=0.0)):
        f = darkroom.Film(d)
        im = np.asarray(darkroom.develop(str(raw), f, darkroom.Table(darkroom.table_path(f)), linear_image=lin, seed=7)[0], np.float32)
        out.append(fc.to_common(im, SIDE) @ LUMA)
    return measure(*out, ends=ends)


def together(M):
    """several photos as one; how strong and at what tone: by the number of places in each"""
    m = {k: np.nanmedian(np.array([x[k] for x in M], float), 0).tolist() for k in ("mid", "size", "skew", "darkest", "lightest")}
    n = np.array([x["places"] for x in M], float)
    mean = lambda k: (np.nansum(n * np.array([x[k] for x in M], float), 0) / np.where(n.sum(0) > 0, n.sum(0), np.nan)).tolist()
    return m | dict(strength=mean("strength"), at=mean("at"), places=n.sum(0).tolist(), sharp=False, loud=False)


def at_tones(m, x):
    """the strength of a measured picture at the tones x, not at its own: towards the white it falls so fast that the
    middle of a step in one picture is not the middle in another"""
    a, v = np.array(m["at"], float), np.array(m["strength"], float)
    k, x = ~np.isnan(a) & ~np.isnan(v), np.array(x, float)
    if k.sum() < 2:
        return np.full(len(x), np.nan)
    near = np.array([np.nan if q != q else np.abs(a[k] - q).min() for q in x])
    o = np.interp(x, a[k], v[k])
    o[(x < a[k][0] - 0.01) | (x > a[k][-1] + 0.01) | ~(near < 0.08)] = np.nan
    return o


def tolerance(what, step):
    return 0.03 if what == "strength" and (step < .06 or step > .99) else TOL[what]


def verdict(ours, who):
    """[(what, step, ours, lowest, highest, ok)] against {photographer: [measured scans]}"""
    R = []
    for what in ("strength", "skew", "darkest", "lightest"):
        see = (lambda m: at_tones(m, ours["at"])) if what == "strength" else (lambda m: m[what])
        A = np.array([np.nanmedian(np.array([see(m) for m in v], float), 0) for v in who.values()])
        for i in range(len(STEPS) - 1):
            a = A[:, i][~np.isnan(A[:, i])]
            o = ours[what][i]
            tol = tolerance(what, STEPS[i + 1])
            if len(a) >= 2 and o == o and not (what == "skew" and ours["strength"][i] < 0.1):       # no grain, no specks
                R.append((what, STEPS[i + 1], o, float(a.min()), float(a.max()), bool(a.min() - tol <= o <= a.max() + tol)))
    for what in ("mid", "size"):
        a = np.array([np.nanmedian([m[what] for m in v if not m["sharp"]] or [np.nan]) for v in who.values()])
        a = a[~np.isnan(a)]
        c = float(np.median(a))                  # not only between them: near the middle photographer
        R.append((what, None, ours[what], c * (1 - TOL[what]), c * (1 + TOL[what]), bool(abs(ours[what] / c - 1) <= TOL[what])))
    return R


def honest(who):
    """[(photographer, measured scan)] of the scans that say how strong the grain is"""
    ok = [(a, m) for a, v in who.items() for m in v if not m["sharp"] and m["mid"] == m["mid"]]
    mid = np.median([np.median([m["mid"] for b, m in ok if b == a]) for a in {a for a, _ in ok}])
    return [(a, m) for a, m in ok if m["mid"] < 2 * mid]               # stronger still: sharpened, though the bands do not show it


def steps_of_two(ok):
    """the steps at which at least two photographers say how strong the grain is: no one decides alone"""
    return {STEPS[i + 1] for i in range(len(STEPS) - 1) if len({a for a, m in ok if m["strength"][i] == m["strength"][i]}) > 1}


def between_scans(who):
    """(share, {what: largest}): how often, and by how much, a real scan falls outside the other photographers by the very
    same rules, and two real scans outside each other in level. Our print has to match the scans at least as well as they
    match each other; nothing can match all of them better than that. Sharpened scans are left out: they differ by machine"""
    n, off, far = 0, 0, {}
    def count(R):
        nonlocal n, off
        for r in R:
            n, off = n + 1, off + (not r[-1])
            if not r[-1]:
                far[r[0]] = max(far.get(r[0], 0.0), beyond(r))
    ok = honest(who)
    for a, m in ok:
        rest = {b: v for b, v in who.items() if b != a}
        if len(rest) > 1:
            count([r for r in verdict(m, rest) if r[0] not in ("mid", "size")])
    for i, (_, m) in enumerate(ok):
        for _, o in ok[i + 1:]:
            count([r for r in levels("level", m, o) if r[1] in steps_of_two(ok)])
    return off / max(n, 1), far


def beyond(r):
    """how far a row of the verdict lies outside its limits"""
    tol = 0.0 if r[0] in ("level", "mid", "size") else tolerance(r[0], r[1])
    return max(r[3] - tol - r[2], r[2] - r[4] - tol, 0.0)


def photographers(folder, src, out):
    """({photographer: [measured scans]}, {file: measured}, [paths]); what is measured once is kept"""
    out.mkdir(parents=True, exist_ok=True)
    J = [(p, next((v for k, v in src.items() if k in p.name), {})) for p in sorted(folder.rglob("*")) if p.suffix.lower() in (".jpg", ".jpeg", ".tif", ".tiff", ".png") and p.parent.name != "Anomalies"]
    J = [(p, s) for p, s in J if max(Image.open(p).size) / float(s.get("mm") or 36) > 80 and float(s.get("mm") or 36) < 60]
    judged = out.parent / "assess" / "files.json"     # what assess.py left out has no word here either
    if judged.exists():
        good = {f["file"] for f in json.loads(judged.read_text()) if not f["why"] or f["why"].startswith(("single-pixel", "smeared"))}
        J = [(p, s) for p, s in J if p.name in good]      # nor has a file it has not looked at yet
    memo = out / f"scans-{VERSION}.json"
    known = json.loads(memo.read_text()) if memo.exists() else {}
    todo = [(p, s) for p, s in J if p.name not in known]
    if todo:
        for big, n in ((False, 4), (True, 1)):   # a 6x6 scan takes much memory: alone
            now = [(p, float(s.get("mm") or 36)) for p, s in todo if (float(s.get("mm") or 36) > 45) == big]
            if now:
                with get_context("spawn").Pool(n, maxtasksperchild=2) as pool:
                    for (p, _), m in zip(now, pool.map(scan, now, chunksize=1)):
                        known[p.name] = m
        memo.write_text(json.dumps(known, indent=1))
    who = {}
    for p, s in J:
        if not known[p.name]["loud"]:
            who.setdefault(s.get("author") or p.stem, []).append(known[p.name])
    return who, known, [p for p, s in J if float(s.get("mm") or 36) < 45]


def middle(who, what, least=2):
    """[(step, value)]: the median photographer, where at least two show it"""
    A = np.array([np.nanmedian(np.array([m[what] for m in v], float), 0) for v in who.values()])
    return [((a + b) / 2, float(np.nanmedian(A[:, i]))) for i, (a, b) in enumerate(zip(STEPS, STEPS[1:])) if (~np.isnan(A[:, i])).sum() >= least]


def levels(name, a, b):
    """the strength itself of b against that of a, black to white = 235, step by step"""
    R, s = [], at_tones(a, b["at"])
    for i in range(len(STEPS) - 1):
        u, v = float(s[i]) * a["mid"], b["strength"][i] * b["mid"]
        if u == u and v == v:
            R.append((name, STEPS[i + 1], v, max(0.0, u * 0.8 - 0.3), u * 1.2 + 0.3, bool(u * 0.8 - 0.3 <= v <= u * 1.2 + 0.3)))
    return R


def colour_share(a):
    """how strong the colour of the grain is beside its grey part, between 1 and 4 px: finer than that a JPEG with half-size
    colour has none, so every scan can be compared"""
    a = np.asarray(a, np.float32)
    f = lambda x: (gf(x, 1.0) - gf(x, 4.0))[24:-24, 24:-24]
    Y = a @ LUMA
    return float(np.sqrt(np.mean([f(a[..., c] - Y).var() for c in range(3)])) / max(f(Y).std(), 1e-6))


def polished(T, zones):
    """[value of every zone] from {photographer: {zone: value}}: what the photographers have in common, when hardly any of
    them shows every tone (Tukey's median polish of the logs). None with fewer than 3 photographers"""
    if len(T) < 3:
        return None
    A = np.array([[np.log(z[i]) if i in z else np.nan for i in range(zones)] for z in T.values()])
    rows, cols = np.zeros(len(A)), np.zeros(zones)
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")
        for _ in range(8):
            rows += np.nan_to_num(np.nanmedian(A - rows[:, None] - cols, 1))
            c = np.nanmedian(A - rows[:, None] - cols, 0)
            cols += np.where((~np.isnan(A)).sum(0) >= 2, np.nan_to_num(c), 0)      # one photographer says nothing about a tone
    return [float(np.exp(np.median(rows) + c)) for c in cols]


def scans_say(profile):
    """how strong the colour of the grain is in the even places of the scans, {photographer: {zone: v}}. A sharpened or a smeared
    one has a word here, its machine did the same to every colour; not one whose colour noise was smoothed away
    (assess.SMOOTH), nor one hidden by its scanner's noise or by JPEG"""
    from assess import SMOOTH
    from fingerprint import colour
    p, out = profile / "assess" / "files.json", {}
    for f in json.loads(p.read_text()) if p.exists() else []:
        if f["why"] and not f["why"].startswith(("single-pixel", "smeared", "almost no even")):
            continue
        tile = lambda w, end: profile / "assess" / "tiles" / f"{w['name']}{end}.png"
        T = [(w, np.asarray(Image.open(tile(w, "_col")).convert("RGB"), np.float32)) for w in f["windows"] if tile(w, "_col").exists()]
        shared = [c[0] for c in (colour(a) for _, a in T) if c]
        if shared and np.median(shared) < SMOOTH:
            for w, a in T:
                out.setdefault(f["author"], {}).setdefault(w["zone"], []).append(colour_share(a))
    return {a: {z: float(np.median(v)) for z, v in Z.items()} for a, Z in out.items()}


def even_prints(film, d):
    """an even tile of ours in every tone zone"""
    from assess import print_ends
    from fingerprint import ZONES
    from ours import develop, ev_for
    white = print_ends(film)[1]
    return [np.asarray(develop(d, ev_for(d, min((lo + hi) / 2, white - 5))), np.float32) for lo, hi in ZONES]


def colours(film, d, profile, say=None, ours=None):
    """[(zone, ours, {photographer: scans})]: the colour of the grain, tone by tone"""
    from fingerprint import kind
    if kind(d) == 2 or not (profile / "assess" / "files.json").exists():
        return []
    S = say or scans_say(profile)
    return [(i, colour_share(a), {k: z[i] for k, z in S.items() if i in z}) for i, a in enumerate(ours or even_prints(film, d))]


def colour_limits(v):
    """the middle half of the photographers, 15 % more on either side; None with fewer than 3 of them: they do not decide"""
    if len(v) < 3:
        return None
    lo, hi = np.percentile(list(v.values()), [25, 75])
    return float(lo / 1.15), float(hi * 1.15)


def run(film, d, folder, src, out, photos=None):
    from assess import print_ends
    who, known, _ = photographers(folder, src, out)
    ends, photos = print_ends(film), [Path(p) for p in photos or PHOTOS]
    with get_context("spawn").Pool(2, maxtasksperchild=2) as pool:
        M = pool.map(photo, [(p, d, ends) for p in photos], chunksize=1)
    ours = together(M)
    R = verdict(ours, who)
    R = [r for _, m in honest(who) for r in levels("level", m, ours) if r[1] in steps_of_two(honest(who))] + R
    share, far = between_scans(who)
    miss = [r for r in R if not r[-1]]
    C = colours(film, d, out.parent)
    bad = [i for i, o, v in C if colour_limits(v) and not colour_limits(v)[0] <= o <= colour_limits(v)[1]]
    curve = out.parent / "run" / "_grain" / "fp" / f"{film}.curve.json"
    B = SP.compare(film, d, out.parent, json.loads(curve.read_text()).get("share") if curve.exists() else None) if (out.parent / "assess" / "files.json").exists() else []
    blur = [t for t, off, a, b, s in B if off > SP_OFF[0] or abs(a / b - 1) > SP_OFF[1] or abs(s - 1) > SP_OFF[2]]
    ok = not bad and not blur and not any(r[0] in ("mid", "size") for r in miss) and len(miss) <= share * len(R) and all(beyond(r) <= far.get(r[0], 0.0) for r in miss)
    (out / "check.json").write_text(json.dumps(dict(film=film, photos=[p.name for p in photos], ours=ours, rows=R, between_scans=share, colours=C, spectrum=B, ok=bool(ok)), indent=1))
    print(f"CHECK {film} on {', '.join(p.stem for p in photos)}; photographers {', '.join(who)}")
    lev = [(z, [r for r in R if r[0] == "level" and r[1] == z]) for z in STEPS[1:]]
    lev = [(z, q) for z, q in lev if q]
    print("  level    " + "".join(f"{z:7.2f}" for z, _ in lev) + "\n    scans  " + "".join(f"{np.median([(max(r[3], 0) + 0.3) / 0.8 for r in q]):7.2f}" for _, q in lev) + "\n    ours   " + "".join(f"{q[0][2]:7.2f}" for _, q in lev))
    for w in ("strength", "skew", "darkest", "lightest"):
        if not any(r[0] == w for r in R):
            continue
        q = [r for r in R if r[0] == w]
        print(f"  {w:9s}" + "".join(f"{r[1]:7.2f}" for r in q) + "\n    lowest " + "".join(f"{r[3]:7.2f}" for r in q) + "\n    ours   " + "".join(f"{r[2]:6.2f}{' ' if r[5] else '!'}" for r in q) + "\n    highest" + "".join(f"{r[4]:7.2f}" for r in q))
    for r in R[-2:]:
        print(f"  {r[0]:9s} ours {r[2]:.2f}, the middle photographer {r[3]:.2f} to {r[4]:.2f} {'' if r[5] else '!'}")
    print(f"outside the scans in {len(miss)} of {len(R)} ({100 * len(miss) / len(R):.0f} %); a real scan is outside the others in {100 * share:.0f} %")
    for r in miss:
        print(f"    {r[0]} {r[1] or ''}: by {beyond(r):.2f}, real scans by up to {far.get(r[0], 0.0):.2f}")
    for i, o, v in C:
        l = colour_limits(v)
        print(f"  colour    zone {i}: ours {o:.2f}{'!' if i in bad else ' '} " + (f"scans {np.median(list(v.values())):.2f}, limits {l[0]:.2f} to {l[1]:.2f}, " if l else "too few to decide, ") + f"{len(v)} photographers")
    for t, off, a, b, z in B:
        print(f"  spectrum  tone {t:3d}: off by {100 * off:4.1f} %, size {a:.1f} um, the scans {b:.1f} ({100 * (a / b - 1):+.1f} %), strength {100 * (z - 1):+.0f} %{' !' if t in blur else ''}")
    print("CHECK", "PASSED" if ok else "FAILED")
    return bool(ok)


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("film")
    ap.add_argument("--profile", type=Path, required=True, help="runs/profiles/FILM")
    ap.add_argument("--settings", type=Path, help="a cal.json with the trial's settings; default films.json")
    ap.add_argument("--photo", nargs="+", type=Path, help="RAW files of our own to develop; default PHOTOS")
    a = ap.parse_args()
    d = films()[a.film]
    if a.settings:
        d = dict({k: v for k, v in d.items() if not k.startswith("grain")}, **json.load(open(a.settings))["settings"])
    folder = Path((a.profile / "folder.txt").read_text().strip())
    sys.exit(0 if run(a.film, d, folder, json.load(open(a.profile / "sources.json")), a.profile / "check", a.photo) else 1)
