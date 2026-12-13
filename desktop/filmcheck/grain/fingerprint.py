#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
"""The grain fingerprint of a film: its grain as measured from scans, not a parametric shape.

Per film and tone (the anchors 32/96/160/224, windows weighted by a tent in tone), from the good scans
only, every statistic direction-averaged:
  bands   the amplitude of the grain in NB band-pass bands: a difference of gaussians G(s_j) - G(s_j+1) of
          the detrended window, s from SIGMA[0] to SIGMA[-1] measuring px (wavelengths ~1.5-40 px), its sd
  quant   the grain's value distribution: quantiles of the residual (structure above ~40 px removed) over
          its sd, at the probabilities P
  shared  for colour films: how much of the grain the colours share, sqrt of the mean correlation
          between the colours' residuals (full-chroma tiles only)
  rgb     each colour's grain over their mean
Each scan counts the same (its windows are averaged first); the spread between scans is reported per
band. A new scan therefore moves the fingerprint toward the film and away from any one scanner.

The core makes grain from it (grain_fp): the same bands of one noise, weighted by these amplitudes at
each pixel's tone, its values mapped to these quantiles. The app's own transform (tone curve, table,
JPEG) changes the grain on the way, so calibrate() fits only per-band multipliers and the strength per
tone until ours measures like the fingerprint; the shape itself is never fitted.

Random-phase textures: B. Galerne, Y. Gousseau, J.-M. Morel, "Random Phase Textures: Theory and
Synthesis", IEEE Transactions on Image Processing 20(1), 2011. Matching a texture's band spectrum and
value histogram: D. J. Heeger, J. R. Bergen, "Pyramid-Based Texture Analysis/Synthesis", SIGGRAPH 1995.

python3 fingerprint.py <film>               estimate only
python3 fingerprint.py <film> --render      estimate, calibrate, tiles and the 21 factors for every window
python3 fingerprint.py <film> --write       the same, then into core/data/films.json if not worse
"""
import argparse
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter

sys.path.insert(0, str(Path(__file__).resolve().parent))
import measure as M                                                     # noqa: E402
from common import KIND_NAME, REGISTRY, RUN, WORKERS, films, good_scans, img, jpeg, kind, lum_tile    # noqa: E402

SIGMA = [float(x) for x in np.geomspace(0.3, 10.0, 17)]              # 16 narrow bands (~1/3 octave), ~1.2-40 px
LP = 0.5            # the value map on the grain blurred by this (measuring px): soft peaks stay soft
P = [0.005, 0.02, 0.05, 0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9, 0.95, 0.98, 0.995]
T = np.array([32.0, 96.0, 160.0, 224.0])
OUT = RUN / "_grain" / "fp"


def solve_gain(gain, tones, ratios, wts, lam=0.3, tol=np.log(1.15)):
    """log gain at the 4 tones so that our strength x gain matches the scans': least squares on the
    log ratio with tent weights in tone, Huber-reweighted (a window far off does not drag the curve),
    pulled to the current curve where no window says anything"""
    lg = np.log(gain)
    A = np.array([[np.interp(t, T, np.eye(4)[i]) for i in range(4)] for t in tones])
    b = A @ lg + np.log(ratios)
    w = np.array(wts, float)
    sol = lg
    for _ in range(4):
        W = np.diag(w)
        reg = lam * max(w.sum(), 1e-6) / 4
        sol = np.linalg.solve(A.T @ W @ A + reg * np.eye(4), A.T @ W @ b + reg * lg)
        r = np.abs(A @ sol - b) / tol
        w = np.array(wts, float) * np.minimum(1.0, 1.0 / np.maximum(r, 1e-9))
    return np.exp(np.clip(sol, np.log(0.2), np.log(8.0)))


def detrend(a):
    a = np.asarray(a, np.float64)
    n = min(a.shape[:2])
    a = a[:n, :n]
    A, Pi, *_ = M.geometry(n)
    return a - (A @ (Pi @ a.ravel())).reshape(n, n)


def bands(L):
    """the band amplitudes of a grey tile (sd of each difference of gaussians, edges trimmed)"""
    d = detrend(L)
    g = [gaussian_filter(d, s) for s in SIGMA]
    e = 24
    return np.array([float((g[j] - g[j + 1])[e:-e, e:-e].std()) for j in range(len(SIGMA) - 1)])


def quantiles(L):
    d = detrend(L)
    r = (d - gaussian_filter(d, SIGMA[-1]))[24:-24, 24:-24]
    r = (r - r.mean()) / (r.std() + 1e-9)
    return np.quantile(r, P)


def colour(C):
    """(shared, rgb) of a full-chroma tile; None when a colour has no grain to correlate (a clipped or
    flat channel would give NaN)"""
    d = [detrend(np.asarray(C, np.float64)[..., c]) for c in range(3)]
    r = [(x - gaussian_filter(x, SIGMA[-1]))[24:-24, 24:-24].ravel() for x in d]
    sd = np.array([x.std() for x in r])
    if not np.all(np.isfinite(sd)) or sd.min() < 1e-6:
        return None
    rho = np.mean([np.corrcoef(r[a], r[b])[0, 1] for a, b in ((0, 1), (1, 2), (0, 2))])
    if not np.isfinite(rho):
        return None
    return float(np.sqrt(max(rho, 0.0))), (sd / sd.mean()).tolist()


def finite(v):
    """every number in a nested list / dict is finite"""
    if isinstance(v, dict):
        return all(finite(x) for x in v.values())
    if isinstance(v, (list, tuple, np.ndarray)):
        return all(finite(x) for x in v)
    if isinstance(v, (bool, str)) or v is None:
        return True
    return bool(np.isfinite(v))


def tent(t):
    """weights of a tone at the four anchors (linear between, flat beyond)"""
    w = np.zeros(4)
    if t <= T[0]:
        w[0] = 1
    elif t >= T[-1]:
        w[-1] = 1
    else:
        i = int(np.searchsorted(T, t)) - 1
        u = (t - T[i]) / (T[i + 1] - T[i])
        w[i], w[i + 1] = 1 - u, u
    return w


def estimate(k):
    reg = json.load(open(REGISTRY))
    F = reg["films"][k]
    good = good_scans(F)
    colour_film = kind(films()[k]) != 2
    per_scan = {}
    for w in F["windows"]:
        if not w["use"] or w["scan"] not in good or w.get("tone") is None:
            continue
        lp = RUN / k / f"{w['name']}_scan_lum.jpg"
        if not lp.exists():
            continue
        L = np.asarray(Image.open(lp).convert("L"), np.float64)
        rec = {"tone": float(w["tone"]), "bands": bands(L), "quant": quantiles(L)}
        if not finite(rec) or min(rec["bands"]) <= 0:     # a flat or clipped window has no grain to measure
            continue
        cp = RUN / k / f"{w['name']}_scan_col444.png"
        if not cp.exists():                       # a JPEG written without chroma subsampling serves too
            cj = RUN / k / f"{w['name']}_scan_col.jpg"
            cp = cj if cj.exists() and M.full_chroma(Image.open(cj)) else cp
        if colour_film and cp.exists():
            c = colour(np.asarray(Image.open(cp).convert("RGB"), np.float64))
            if c is not None:
                rec["shared"], rec["rgb"] = c
        per_scan.setdefault(w["scan"], []).append(rec)
    # per scan: anchor values (tent-weighted means of its windows), then the scans averaged equally
    anchors = {}
    for s, recs in per_scan.items():
        W = np.array([tent(r["tone"]) for r in recs])                # windows x 4
        for a in range(4):
            if W[:, a].sum() < 0.05:
                continue
            wa = W[:, a] / W[:, a].sum()
            lb = np.log(np.array([r["bands"] for r in recs]))
            anchors.setdefault(a, []).append({"scan": s, "bands": np.exp(wa @ lb), "quant": wa @ np.array([r["quant"] for r in recs])})
    have = sorted(anchors)
    if not have:
        raise SystemExit(f"{k}: no window from a good scan")
    out = {"film": k, "sigma": SIGMA, "p": P, "anchors": {}, "gain": [], "q": [], "spread": []}
    for a in range(4):
        src = anchors.get(a) or anchors[min(have, key=lambda b: abs(b - a))]     # an empty anchor takes the nearest
        lb = np.log(np.array([x["bands"] for x in src]))
        g = np.exp(lb.mean(0))
        q = np.array([x["quant"] for x in src]).mean(0)
        out["gain"].append([float(v) for v in g / g.max()])          # the shape (relative amplitudes)
        out["q"].append([float(v) for v in q])
        out["spread"].append([float(v) for v in (np.exp(lb.max(0) - lb.min(0)) if len(src) > 1 else np.ones(len(g)))])
        out["anchors"][str(int(T[a]))] = {"scans": [x["scan"] for x in src], "measured": a in anchors}
    if colour_film:
        # per tone anchor, like the bands: each scan's windows tent-weighted, then the scans averaged
        sh, rg = [], []
        for a in range(4):
            vals = []
            for s_, recs in per_scan.items():
                cs = [r for r in recs if "shared" in r]
                W = np.array([tent(r["tone"])[a] for r in cs])
                if cs and W.sum() >= 0.05:
                    vals.append((W @ np.array([r["shared"] for r in cs]) / W.sum(), W @ np.array([r["rgb"] for r in cs]) / W.sum()))
            sh.append(vals)
        have_c = [a for a in range(4) if sh[a]]
        if have_c:
            out["shared"], out["rgb"] = [], []
            for a in range(4):
                src = sh[a] or sh[min(have_c, key=lambda b: abs(b - a))]
                out["shared"].append(float(np.mean([v[0] for v in src])))
                out["rgb"].append([float(x) for x in np.mean([v[1] for v in src], 0)])
    out["scans"] = sorted(per_scan)
    if not finite(out):
        raise SystemExit(f"{k}: the fingerprint has a value that is not a finite number")
    OUT.mkdir(parents=True, exist_ok=True)
    json.dump(out, open(OUT / f"{k}.json", "w"), indent=1)
    return out


def core_fp(fp, mult=None, lp=None, kmul=None):
    """the film's grain_fp for the core, band amplitudes times the calibration's per-band multipliers"""
    nb = len(fp["sigma"]) - 1
    m = np.ones((4, nb)) if mult is None else np.asarray(mult).reshape(-1, nb) * np.ones((4, 1))
    d = {"sigma": fp["sigma"], "p": fp["p"], "q": fp["q"], "lp": LP if lp is None else lp,
         "gain": [[float(v) for v in np.asarray(g) * m[a]] for a, g in enumerate(fp["gain"])]}
    if "shared" in fp:
        sh = np.atleast_1d(fp["shared"]) * np.ones(4)
        if kmul is not None:   # the colour's own share sqrt(1 - k^2), scaled per tone by the calibration
            own = np.clip(np.sqrt(np.clip(1 - sh ** 2, 0, 1)) * np.asarray(kmul), 0, 0.999)
            sh = np.sqrt(1 - own ** 2)
        d["shared"], d["rgb"] = [float(v) for v in sh], fp["rgb"]
    return d


def calibrate(k, rounds=4, tag="", lp=None):
    """per-band multipliers, the strength per tone and (colour films) the colour's strength per tone, so
    that ours measures like the fingerprint"""
    from ours import develop, ev_for, tone as tone_of
    fp = json.load(open(OUT / f"{k}.json"))
    colour_film = "shared" in fp
    base = films()[k]
    reg = json.load(open(REGISTRY))
    good = good_scans(reg["films"][k])
    wins = [w for w in reg["films"][k]["windows"] if w["use"] and w["scan"] in good and (RUN / k / f"{w['name']}_scan_lum.jpg").exists()]
    target = {w["name"]: bands(np.asarray(Image.open(RUN / k / f"{w['name']}_scan_lum.jpg").convert("L"), np.float64)) for w in wins}
    sstr = {w["name"]: M.feats(RUN / k / f"{w['name']}_scan_lum.jpg")["strength"] for w in wins}
    scol = {}
    if colour_film:
        for w in wins:
            cp = RUN / k / f"{w['name']}_scan_col444.png"
            cp = cp if cp.exists() else RUN / k / f"{w['name']}_scan_col.jpg"
            scol[w["name"]] = (M.feats(RUN / k / f"{w['name']}_scan_lum.jpg", cp)["cstrength"], cp)
    kmul = np.ones(4)
    nb = len(fp["sigma"]) - 1
    mult = np.ones((4, nb))             # per tone anchor: the app's transform differs between dark and light
    gain = np.ones(4)
    keep = {x: base[x] for x in ("grain", "grain_rgb", "grain_shared") if x in base}
    mk = lambda: dict({kk: v for kk, v in base.items() if not kk.startswith("grain")}, **keep,
                      grain_fp=core_fp(fp, mult, lp, kmul if colour_film else None), grain_tone_gain=[float(g) for g in gain])
    for w in wins:
        if w.get("ev") is None or abs(tone_of(develop(base, w["ev"])) - w["tone"]) > 4:
            w["ev"] = ev_for(base, w["tone"], ev0=w.get("ev") or 0.0)
    hist = []
    for r in range(rounds):
        d = mk()
        ratios, tones, rs, cr = [], [], [], []
        for w in wins:
            a = develop(d, w["ev"])
            sz = w.get("size") or 300
            L = np.asarray(jpeg(lum_tile(a, w["tone"])).convert("L"), np.float64)[:sz, :sz]
            ob = bands(L)
            tb = target[w["name"]]
            ratios.append((tb / tb.sum()) / (ob / ob.sum()))
            tones.append(w["tone"])
            if colour_film:
                from ours import as_scan
                fo = M.feats(L, as_scan(a[:sz, :sz], scol[w["name"]][1]))
                cr.append(scol[w["name"]][0] / max(fo["cstrength"], 1e-6))
            else:
                fo = M.feats(L)
            rs.append(sstr[w["name"]] / fo["strength"])
        lr = np.log(np.array(ratios))                                   # windows x bands
        Wt = np.array([tent(t) for t in tones])                          # windows x 4
        for a in range(4):
            if Wt[:, a].sum() >= 0.05:
                mult[a] *= np.exp(Wt[:, a] @ lr / Wt[:, a].sum())
            mult[a] /= np.exp(np.log(mult[a]).mean())
        if colour_film:   # the colour's strength per tone: the colours' own share, tent-weighted per anchor
            lc = np.log(np.array(cr))
            for a in range(4):
                if Wt[:, a].sum() >= 0.05:
                    kmul[a] *= float(np.exp(0.8 * (Wt[:, a] @ lc) / Wt[:, a].sum()))
            kmul = np.clip(kmul, 0.2, 5.0)
        gain = solve_gain(gain, np.array(tones), np.array(rs), np.ones(len(rs)) / len(rs), tol=np.log(1.10))
        sc = float(np.exp(np.log(gain).mean()))      # the overall level goes into the film's strength,
        keep["grain"] = keep.get("grain", 0.05) * sc   # so the per-tone gains stay near 1 (within their bounds)
        gain = gain / sc
        hist.append({"round": r + 1, "band_error": float(np.sqrt((np.log(np.array(ratios)) ** 2).mean())),
                     "strength_error": float(np.sqrt((np.log(np.array(rs)) ** 2).mean())),
                     "colour_error": float(np.sqrt((np.log(np.array(cr)) ** 2).mean())) if cr else None})
        ce = hist[-1]["colour_error"]
        print(f"FP {k}{tag} round {r + 1} band error {hist[-1]['band_error']:.3f} strength error {hist[-1]['strength_error']:.3f}"
              + ("" if ce is None else f" colour error {ce:.3f}"), flush=True)
    res = {"film": k, "settings": {kk: v for kk, v in mk().items() if kk.startswith("grain")}, "mult": np.asarray(mult).tolist(),
           "history": hist, "windows": [{kk: w.get(kk) for kk in ("name", "scan", "tone", "ev", "size")} for w in wins]}
    json.dump(res, open(OUT / f"{k}{tag}.cal.json", "w"), indent=1)
    return res


def render(k, tag="", left=None):
    """every window of the film: our fingerprint tiles (<window>_fp<tag>_lum.jpg / _col444.png) and the
    left-hand tiles (`left`: a variant's tag whose tiles exist, else the committed profile rendered now
    as <window>_cur_*), and the factors of both against the scan -> _grain/<film>_fp<tag>_vs_left.json"""
    from ours import develop, ev_for, tone as tone_of
    cal = json.load(open(OUT / f"{k}{tag}.cal.json"))
    base = films()[k]
    d = dict({kk: v for kk, v in base.items() if not kk.startswith("grain")}, **cal["settings"])
    colour_film = "shared" in cal["settings"]["grain_fp"]
    reg = json.load(open(REGISTRY))
    good = good_scans(reg["films"][k])
    fl = json.load(open(RUN / "_grain" / "floors.json"))
    kd = {0: "neg", 1: "slide", 2: "mono"}[kind(base)]
    tol = M.tolerance(k, kd, fl["film"], fl["kind"])
    lt = left if left and all((RUN / k / f"{w['name']}_{left}_lum.jpg").exists() for w in reg["films"][k]["windows"]
                              if w["use"] and (RUN / k / f"{w['name']}_scan_lum.jpg").exists()) else "cur"
    rows = []
    for w in reg["films"][k]["windows"]:
        if not w["use"] or w.get("tone") is None or not (RUN / k / f"{w['name']}_scan_lum.jpg").exists():
            continue
        nm, sz = w["name"], w.get("size") or 300
        ev = w.get("ev") if w.get("ev") is not None else 0.0
        if abs(tone_of(develop(base, ev)) - w["tone"]) > 4:
            ev = ev_for(base, w["tone"], ev0=ev)
        a = develop(d, ev)[:sz, :sz]
        img(lum_tile(a, w["tone"])).save(RUN / k / f"{nm}_fp{tag}_lum.jpg", quality=95)
        if colour_film:
            img(a).save(RUN / k / f"{nm}_fp{tag}_col444.png")
        if lt == "cur":
            b = develop(base, ev)[:sz, :sz]
            img(lum_tile(b, w["tone"])).save(RUN / k / f"{nm}_cur_lum.jpg", quality=95)
            if colour_film:
                img(b).save(RUN / k / f"{nm}_cur_col444.png")
        cp = RUN / k / f"{nm}_scan_col444.png"
        cp = cp if cp.exists() else RUN / k / f"{nm}_scan_col.jpg"
        fs = M.feats(RUN / k / f"{nm}_scan_lum.jpg", cp if colour_film else None)
        out = {"name": nm, "tone": w["tone"], "scan": w["scan"], "ref": w["scan"] in good, "left_tag": lt}
        for side, t in (("left", lt), ("fp", f"fp{tag}")):
            fo = M.feats(RUN / k / f"{nm}_{t}_lum.jpg", (RUN / k / f"{nm}_{t}_col444.png") if colour_film else None)
            out[side] = M.compare(fs, fo, tol)
        rows.append(out)
    json.dump(rows, open(RUN / "_grain" / f"{k}_fp{tag}_vs_left.json", "w"), indent=1)
    band = lambda t: "dark" if t < 90 else "mid" if t <= 170 else "light"
    with open(RUN / "_grain" / "fp_run.log", "a") as f:
        for b in ("dark", "mid", "light"):
            X = [r for r in rows if r["ref"] and band(r["tone"]) == b]
            if X:
                D = float(np.median([r["fp"]["D"] for r in X]))
                okn = int(np.median([sum(1 for q in r["fp"]["f"].values() if q["ok"]) for r in X]))
                n = int(np.median([sum(1 for q in r["fp"]["f"].values() if q["ok"] is not None) for r in X]))
                f.write(f"FP {k}{tag} {b} done D {D:.0f} ok {okn}/{n}\n")
                f.flush()
    return rows


def _scan_feats(p):
    return M.feats(*p)


def floors():
    """the tolerances' floors: per film and kind, how far apart different good scans of one film measure
    at the same tone (measure.floors), over every film's windows; a window whose strength is more than x2
    off the same scan's other windows within 25 levels is left out. Written to RUN/_grain/floors.json."""
    from multiprocessing import Pool
    reg, FL = json.load(open(REGISTRY)), films()
    rows = []
    for k, f in reg["films"].items():
        colour = kind(FL[k]) != 2
        good = good_scans(f)
        for w in f["windows"]:
            lp = RUN / k / f"{w['name']}_scan_lum.jpg"
            if not w["use"] or w.get("tone") is None or not lp.exists():
                continue
            cp = RUN / k / f"{w['name']}_scan_col444.png"
            cp = (cp if cp.exists() else RUN / k / f"{w['name']}_scan_col.jpg") if colour else None
            rows.append(dict(film=k, kind=KIND_NAME[kind(FL[k])], scan=w["scan"], tone=float(w["tone"]),
                             ref=w["scan"] in good, paths=(str(lp), str(cp) if cp else None)))
    with Pool(WORKERS) as pool:
        for r, f in zip(rows, pool.map(_scan_feats, [r["paths"] for r in rows], chunksize=4)):
            r["sf"] = f
    for r in rows:
        nb = [q["sf"]["strength"] for q in rows if q is not r and q["film"] == r["film"] and q["scan"] == r["scan"]
              and abs(q["tone"] - r["tone"]) <= 25]
        if len(nb) >= 2 and not 0.5 <= r["sf"]["strength"] / float(np.median(nb)) <= 2:
            r["ref"] = False
    ref = [r for r in rows if r["ref"]]
    film_fl, cls_fl = M.floors(ref, [r["sf"] for r in ref])
    json.dump({"film": film_fl, "kind": cls_fl}, open(RUN / "_grain" / "floors.json", "w"))


def decide(k):
    """the film's median D over its tones (the median per tone over the windows of good scans), with the
    committed profile and with the fingerprint; the fingerprint is written only if it is not worse"""
    rows = [r for r in json.load(open(RUN / "_grain" / f"{k}_fp_vs_left.json")) if r["ref"]]
    if not rows or rows[0].get("left_tag") != "cur":
        raise SystemExit(f"{k}: no comparison with the committed profile (fingerprint.py {k} --render)")
    band = lambda t: "dark" if t < 90 else "mid" if t <= 170 else "light"
    per = {}
    for b in ("dark", "mid", "light"):
        X = [r for r in rows if band(r["tone"]) == b]
        if X:
            per[b] = (float(np.median([r["left"]["D"] for r in X])), float(np.median([r["fp"]["D"] for r in X])))
    cur, fp = float(np.median([v[0] for v in per.values()])), float(np.median([v[1] for v in per.values()]))
    if not np.isfinite(fp):
        raise SystemExit(f"{k}: the fingerprint's D is not a finite number")
    return {"current": cur, "fp": fp, "write": fp <= cur, "tones": per}


def write(k):
    """the film's grain_fp, grain_tone_gain and grain into core/data/films.json, in the file's own format
    (one line per film, nothing else changed)"""
    import darkroom
    path = darkroom.DATA / "films.json"
    st = json.load(open(OUT / f"{k}.cal.json"))["settings"]
    r4 = lambda v, n=4: [r4(x, n) for x in v] if isinstance(v, list) else round(float(v), n)
    fp = st["grain_fp"]
    g = {"sigma": r4(fp["sigma"]), "p": fp["p"], "gain": r4(fp["gain"]), "q": r4(fp["q"], 3)}
    if "lp" in fp:
        g["lp"] = fp["lp"] if not isinstance(fp["lp"], list) else r4(fp["lp"], 3)
    if "shared" in fp:
        g["shared"], g["rgb"] = r4(fp["shared"]), r4(fp["rgb"])
    lines = path.read_text().split("\n")
    for i, l in enumerate(lines):
        if l.lstrip().startswith('{"index"') and json.loads(l.strip().rstrip(","))["key"] == k:
            f = json.loads(l.strip().rstrip(","))
            f["grain"] = round(float(st["grain"]), 5)
            f["grain_tone_gain"] = r4(st["grain_tone_gain"])
            f["grain_fp"] = g
            if not finite([f["grain"], f["grain_tone_gain"], g]):
                raise SystemExit(f"{k}: not written, a value is not a finite number")
            lines[i] = "    " + json.dumps(f, separators=(", ", ": "), ensure_ascii=False, allow_nan=False) + ("," if l.rstrip().endswith(",") else "")
            path.write_text("\n".join(lines))
            json.loads(path.read_text())
            return True
    raise SystemExit(f"{k}: not in {path}")


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("film")
    ap.add_argument("--calibrate", action="store_true")
    ap.add_argument("--render", action="store_true", help="calibrate, then tiles and factors for every window")
    ap.add_argument("--tag", default="", help="a variant's suffix for the results (e.g. 3: fp3)")
    ap.add_argument("--lp", default=None, help="the value map's blur, one value or four per tone anchor: 0.8,0.5,0.5,0.5")
    ap.add_argument("--left", default=None, help="tiles to show left of the scan (a variant's tag); default the committed profile")
    ap.add_argument("--write", action="store_true", help="calibrate, render, then write the fingerprint into films.json if it is not worse than the committed profile")
    a = ap.parse_args()
    if a.lp is not None:
        v = [float(x) for x in a.lp.split(",")]
        a.lp = v[0] if len(v) == 1 else v
    fp = estimate(a.film)
    print(f"FINGERPRINT {a.film}: scans {fp['scans']}, anchors {fp['anchors']}")
    for i, t in enumerate(T):
        print(f"  tone {int(t)}: bands {np.round(fp['gain'][i], 3).tolist()}  spread {np.round(fp['spread'][i], 2).tolist()}")
        print(f"            quantiles {np.round(fp['q'][i], 2).tolist()}")
    if "shared" in fp:
        print(f"  colour: shared by tone {np.round(fp['shared'], 3).tolist()} rgb by tone {np.round(fp['rgb'], 3).tolist()}")
    if a.write and (a.tag or a.left):
        raise SystemExit("--write takes the film's own fingerprint against the committed profile: no --tag, no --left")
    if a.write:
        floors()                                    # a new scan moves the scan-to-scan floors
    if a.calibrate or a.render or a.write:
        calibrate(a.film, rounds=14, tag=a.tag, lp=a.lp)
    if a.render or a.write:
        render(a.film, tag=a.tag, left=a.left)
    if a.write:
        d = decide(a.film)
        dp = RUN / "_grain" / "fp_decisions.json"
        allp = json.load(open(dp)) if dp.exists() else {}
        allp[a.film] = d
        json.dump(allp, open(dp, "w"), indent=1)
        print(f"DECIDE {a.film}: median D committed profile {d['current']:.0f} %, fingerprint {d['fp']:.0f} % -> "
              f"{'written to films.json' if d['write'] else 'kept the committed profile'}")
        if d["write"]:
            write(a.film)
