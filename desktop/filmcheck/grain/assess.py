#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
"""Are these scans enough for a film's profile? Looks at a folder of scans before any of them is registered and writes only
into its own output folder.

  1. Is it film grain at all? A file that is too small, smeared in one direction, full of single-pixel noise (sharpened) or of
     JPEG blocks is left out, for the strength too (places.is_grain).
  2. Hundreds of even places in every file, without those where the grain is stretched (places.measure, straight).
  3. The film's curve (places.film_curve): the tone of every scan from its own black to its own white, its noise in the black
     taken off, its grain held against its own mid tones; then medians of the files and of the photographers. No scan decides
     anything alone, and a soft or a sharpened one is not refused.
  4. Every sample is compared with that curve, one by one: a file apart from the others in a tone, and a place of another
     strength, grain size or direction, is not taken as a sample (places.outliers).
  5. The verdict per tone band: even areas from 2 different photographers.
  6. zoom.png: every file, left out or not, in every tone, enlarged and at one contrast; samples.png: every sample by tone,
     those that do not match the group in red with the reason. Look at both: the eye finds what the numbers miss.

python3 assess.py FILM FOLDER --out OUT [--sources sources.json]
    sources.json: {"part of the file name": {"author": "...", "mm": 56, "scanner": "..."}}; mm is 36 when not given
"""
import argparse
import json
import shutil
import sys
from multiprocessing import Pool
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont, JpegImagePlugin
from scipy.fft import dctn
from scipy.ndimage import gaussian_filter

sys.path.insert(0, str(Path(__file__).resolve().parent))
import fingerprint as FP                                                                                 # noqa: E402
import places as PL                                                                                     # noqa: E402
import quality                                                                                          # noqa: E402
from common import BANDS, KIND_NAME, LUMA, REGISTRY, REPO, RUN, SIDE, WORKERS, films, good_scans, img, kind, load_scan, lum_tile, scan_path    # noqa: E402
from fingerprint import ZONES, anchors_of, curve, group, total                                # noqa: E402

Image.MAX_IMAGE_PIXELS = None
PER_ZONE = 6                                    # areas looked at in every file and tone zone; at most 3 of a source are used
METHOD = 5                                      # another number when places.py or the scale measures otherwise: every file is looked at again
EXT = (".jpg", ".jpeg", ".tif", ".tiff", ".png")
PPM = SIDE / 36.0
RUN_ROOT = REPO / "desktop" / "filmcheck" / "runs"
TILT = 0.12                                     # neighbours across and down this different: smeared (round grain: under 0.07)
GREY, SMOOTH = 0.985, 0.93                       # the colours share this much of the grain: no colour at all; colour noise taken away
EATEN = 0.45                                    # JPEG set this share of the grain to zero: what is left are its threads and squares
                                                # (HP5 Plus and Portra 400: up to 0.34 in the scans that show grain, 0.48 and more in the others)
APART = 1.5                                     # two sources further apart than this in a tone: the strength there is uncertain
key = lambda f: f"{f['author']} {'' if f['mm'] == 36 else '%d mm' % f['mm']}".strip()


def look(job):
    """one file: is it grain, its places, its areas (tiles of 200 px)"""
    path, src, out, colour = job
    mm = float(src.get("mm") or 36.0)
    ppm = max(Image.open(path).size) / mm
    f = dict(method=METHOD, file=path.name, id=src["id"], author=src["author"], scanner=src.get("scanner"), mm=mm, ppm=ppm, registered=src.get("registered"), windows=[], places=0)
    if ppm < PPM * 0.95:
        return dict(f, why=f"too small: {ppm:.0f} px/mm, {PPM:.0f} needed"), None
    n = quality.native(path)
    a, _ = load_scan(path, mm)
    P = PL.measure(a)
    why = PL.is_grain(P, n["block"])
    if not why:
        P = PL.straight(P)
    h, w = a.shape[:2]
    for z, x, y, t, e in PL.areas(P, ZONES, PER_ZONE):
        q = a[y - PL.S:y + PL.S, x - PL.S:x + PL.S]
        name = f"{f['id'].strip('#')}_{z}_x{x - PL.S}_y{y - PL.S}"
        img(lum_tile(q)).save(out / "tiles" / f"{name}.png")
        if colour:                               # its mean colour moved to grey, as sample.py does
            img(q - q.reshape(-1, 3).mean(0) + float((q @ LUMA).mean())).save(out / "tiles" / f"{name}_col.png")
        f["windows"].append(dict(name=name, zone=z, tone=t, x=x - PL.S, y=y - PL.S, size=2 * PL.S, uneven=e, fx=2 * x / w - 1, fy=2 * y / h - 1))
    np.savez(out / "looked" / f"{f['id'].strip('#')}.npz", **P)
    return dict(f, why=why, jpeg=n["block"], halo=n["acf_min"], places=len(P["tone"])), None


def direction(job):
    """[across, down]: how alike neighbours 6 um apart are in the original file. Real grain is round, so the two are equal;
    a scan smeared along one side shows it here even when the measuring scale hides it"""
    path, f = job
    im, k, C = Image.open(path).convert("L"), f["ppm"] / PPM, []
    d = max(1, round(0.006 * f["ppm"]))
    for w in f["windows"][::max(1, len(f["windows"]) // 8)]:
        L = np.asarray(im.crop([round(v * k) for v in (w["x"], w["y"], w["x"] + w["size"], w["y"] + w["size"])]), np.float32)
        h = L - gaussian_filter(L, 0.0235 * f["ppm"])
        C.append([float((h * np.roll(h, d, ax)).mean() / h.var()) for ax in (1, 0)])
    return f["id"], np.median(C, 0).tolist()


def eaten(job):
    """the share of the grain that JPEG set to zero, among the details as big on the film as those we measure. The squares at
    its 8 px grid (quality.native) say less: a big scan may show them and still have all of the grain"""
    path, f = job
    im = Image.open(path)
    if im.format != "JPEG":
        return f["id"], 0.0
    q, k, lost = np.array(im.quantization[0], np.float64).reshape(8, 8), f["ppm"] / PPM, []
    u, v = np.mgrid[:8, :8]
    m = (np.hypot(u, v) / 16 * k >= 0.12) & (np.hypot(u, v) / 16 * k <= 0.45)
    im = im.convert("L")
    for w in f["windows"][::max(1, len(f["windows"]) // 6)]:
        x, y, n = (int(w[c] * k) // 8 * 8 for c in ("x", "y", "size"))
        L = np.asarray(im.crop((x, y, x + n, y + n)), np.float64) - 128
        lost.append((np.abs(dctn(L.reshape(n // 8, 8, n // 8, 8).swapaxes(1, 2), axes=(2, 3), norm="ortho")) < q / 2)[:, :, m].mean())
    return f["id"], float(np.median(lost))


def tile_of(film, name):
    """a registered area's tile, from this run or the newest one that has it"""
    for r in (RUN, *sorted(RUN_ROOT.glob("*/"), reverse=True), *RUN_ROOT.glob("profiles/*/run")):
        p = r / film / f"{name}_scan_lum.jpg"
        if p.exists():
            return p
    return None


def from_tiles(film, F, s, out):
    """a registered scan whose file is not on disk: its places come from its tiles"""
    f = dict(file=s["file"], id=f"#{s['idx']}", author=s.get("author") or f"#{s['idx']}", scanner=s.get("scanner"), mm=float(s.get("mm") or 36), ppm=None, registered=True, windows=[], why="")
    R = []
    for w in F["windows"]:
        p = tile_of(film, w["name"])
        if w["use"] and w["scan"] == s["idx"] and w.get("tone") is not None and p:
            for q in p.parent.glob(f"{w['name']}_scan_*"):        # kept here: the trial's own folder is made anew each time
                if not (out / "tiles" / q.name).exists():
                    shutil.copy(q, out / "tiles")
            p = out / "tiles" / p.name
            a = np.asarray(Image.open(p).convert("RGB"), np.float32)
            P = PL.measure(np.pad(a, ((60, 60), (60, 60), (0, 0)), mode="reflect"))
            P["x"], P["y"], P["px"] = P["x"] * 0, P["y"] * 0, P["px"] + 10000 * len(R)      # every tile's places apart
            P["black"], P["white"], P["noise"] = P["black"] * np.nan, P["white"] * np.nan, P["noise"] * 0      # a tile is one tone: no black in it
            R.append(P)
            f["windows"].append(dict(name=w["name"], zone=next((i for i, (_, hi) in enumerate(ZONES) if w["tone"] < hi), 5), tone=float(w["tone"]), size=a.shape[0], fx=0.0, fy=0.0, tile=str(p)))
    if not R:
        return None
    P = {k: np.concatenate([q[k] for q in R]) for k in R[0]}
    np.savez(out / "looked" / f"{s['idx']}.npz", **P)
    return dict(f, places=len(P["tone"]), why=PL.is_grain(P))


EDGE = lambda black, white: (black + 1, black + 4, black + 8, black + 14, black + 22, white - 14, white - 6, white - 2)


def print_ends(film):
    """the black and the white of our own print of the film"""
    from ours import develop
    d = dict({k: v for k, v in films()[film].items() if not k.startswith("grain")}, grain=0.0)
    return tuple(float((develop(d, ev) @ LUMA).mean()) for ev in (-12, 12))


def told(f):
    """can the file say how the grain changes with the tone? One that is only sharpened or smeared still can: whatever its
    scanner did, it did in every tone alike. It has no vote on how strong, how sharp or how big the grain is."""
    return not f["why"] or f["why"].startswith(("single-pixel", "smeared"))


def compare(film, files, out):
    """the common curve of all files with grain, what every source alone says about it, and the verdict"""
    black, white = print_ends(film)
    at = anchors_of(black, white)
    P = {f["id"]: PL.own(dict(np.load(out / "looked" / f"{f['id'].strip('#')}.npz")), black, white) for f in files if told(f)}
    zone = lambda t: next((i for i, (_, hi) in enumerate(ZONES) if t < hi), len(ZONES) - 1)
    for f in files:                              # an area's tone on the print's scale, too
        for w in f["windows"]:
            q = np.load(out / "looked" / f"{f['id'].strip('#')}.npz")
            lo, hi = (float(q["black"][0]), float(q["white"][0])) if len(q["black"]) else (np.nan, np.nan)
            f["black"], f["white"] = (None if v != v else round(v, 1) for v in (lo, hi))
            w["raw"] = w.get("raw", w["tone"])
            x = (w["raw"] - (lo if lo == lo else black)) / ((hi if hi == hi else 250.0) - (lo if lo == lo else black))
            w["tone"] = float(black + min(max(x, 0), 1) * (white - black))
            w["zone"] = zone(w["tone"])
            w["unknown"] = bool((lo != lo and x < 0.36) or (hi != hi and x > 0.8))
    for f in files:
        if f["id"] in P and "tile" not in (f["windows"] or [{}])[0]:
            P[f["id"]] = PL.joined(P[f["id"]])
    for f in files:
        if not f["why"] and len(P[f["id"]]["tone"]) < 8:
            f["why"] = "almost no even place that says its tone"
    noisy = {f["id"] for f in files if told(f) and "tile" not in (f["windows"] or [{}])[0] and PL.loud(dict(np.load(out / "looked" / f"{f['id'].strip('#')}.npz")))}
    for f in files:
        if f["id"] in noisy and not f["why"]:
            f["why"] = "the scanner's own noise hides the film"
    for f in files:                              # what is left of its mid tones without the noise it has in the black
        if f["id"] in P and not f["why"] and "tile" not in (f["windows"] or [{}])[0]:
            q, r = dict(np.load(out / "looked" / f"{f['id'].strip('#')}.npz")), P[f["id"]]
            m = (r["tone"] > 60) & (r["tone"] < 200)
            if m.sum() >= 8 and q["noise"][0][:10].sum() > 0.6 * np.median((np.exp(2 * (r["L"][m][:, :10] - np.log(r["scale"][m])[:, None]))).sum(1) + q["noise"][0][:10].sum()):
                f["why"] = "the scanner's own noise hides the film"
                noisy.add(f["id"])
    G = {f["id"]: (key(f), P[f["id"]]) for f in files if told(f) and f["id"] not in noisy and len(P[f["id"]]["tone"]) >= 8}
    vote = [f["id"] for f in files if not f["why"]]
    F, C, says, voters = PL.film_curve(G, at, set(vote))
    lost = [f for f in files if f["id"] in G and f["id"] not in C]       # no even mid tone to hold it against
    G = {k: v for k, v in G.items() if k in C}
    keep, why, apart = PL.outliers(G, F, C, at)
    odd = {}
    for f in files:
        if f["id"] not in keep:
            continue
        q, k = P[f["id"]], keep[f["id"]]
        for n, w in enumerate(f["windows"]):     # an area counts when at least two thirds of its places do
            x, y, e = (10000 * n, 0, w["size"] + 120) if "tile" in w else (w["x"], w["y"], w["size"])
            m = (q["px"] >= x) & (q["px"] <= x + e) & (q["py"] >= y) & (q["py"] <= y + e)
            r = why[f["id"]][m & ~k].tolist()
            w["odd"] = "no real black or white in the picture" if w["unknown"] else max(set(r), key=r.count) if m.sum() and k[m].mean() < 2 / 3 else ""
        odd[f["id"]] = dict(places=int(len(k)), out=int((~k).sum()))
    W = [w for f in files if not f["why"] for w in f["windows"]]
    tile = lambda w: np.asarray(Image.open(w.get("tile") or out / "tiles" / f"{w['name']}.png").convert("L"))
    for w, r in zip(W, PL.uneven_samples([PL.evenness(tile(w)) for w in W])):
        w["odd"] = w.get("odd") or r
    for f in lost:
        for w in f["windows"]:
            w["odd"] = w.get("odd") or "no even mid tone in the picture"
    mids = [(lo + hi) / 2 for lo, hi in ZONES]
    rel = lambda S, t: float(np.exp(np.nanmean([np.interp(t, at[~np.isnan(S[:, j])], S[~np.isnan(S[:, j]), j], left=np.nan, right=np.nan) for j in range(10)]))) if (~np.isnan(S[:, 0])).sum() > 1 else np.nan
    rows = []
    for w, S in says.items():
        ids = [k for k, (src, _) in G.items() if PL.author(src) == w]
        rows.append(dict(source=w, files=ids, vote=any(n in vote for n in ids), level=float(np.sqrt((np.exp(2 * voters[w][:13])).sum())) if w in voters else None, black={round(t): rel(S, t) for t in EDGE(black, white)},
                         zones=[i for i, (lo, hi) in enumerate(ZONES) if sum(((G[n][1]["tone"] >= lo) & (G[n][1]["tone"] < hi)).sum() for n in ids) >= 8],
                         says={i: rel(S, m) for i, m in enumerate(mids) if rel(S, m) == rel(S, m)}))
    voters = {w: float(np.exp(np.mean(v[:10]) - np.mean(np.median(np.array(list(voters.values())), 0)[:10]))) for w, v in voters.items()}
    verdict = {}
    for b, lo, hi in BANDS:
        zs = [i for i, z in enumerate(ZONES) if lo <= z[0] < hi]
        take = [(PL.author(key(f)), w) for f in files if f["id"] in G and not f["why"] for w in f["windows"] if w["zone"] in zs and not w["odd"]]
        who, n = {s for s, _ in take}, len(take)       # only scans that are grain: one left out may tell the shape of the curve, but gives no area
        verdict[b] = dict(areas=n, sources=sorted(who), ok=n >= 3 and len(who) >= 2, empty=[ZONES[i] for i in zs if not any(i in r["zones"] for r in rows)])
    level = {i: total(curve(F, m, at)) for i, m in enumerate(mids)}
    size = {i: group(curve(F, m, at))[0] / group(curve(F, m, at))[1] for i, m in enumerate(mids)}
    return dict(film=film, voters=voters, F=F.tolist(), C={k: v.tolist() for k, v in C.items()}, ref=vote, rows=rows, verdict=verdict, level=level, size=size,
                at=at.tolist(), print=[black, white], ends={f"{t:.0f}": total(curve(F, t, at)) for t in EDGE(black, white)}, odd=odd, apart=apart)


def sheets(files, out):
    """zoom.png: every file in every tone zone, 80 px enlarged 3 times, at one contrast; files.png: where the areas are"""
    f = ImageFont.truetype("DejaVuSans.ttf", 14)
    s = Image.new("RGB", (230 + len(ZONES) * 250, len(files) * 250 + 24), "white")
    d = ImageDraw.Draw(s)
    for i, z in enumerate(ZONES):
        d.text((230 + i * 250, 4), f"tone {z[0]}-{z[1]}", fill="black", font=f)
    for r, x in enumerate(files):
        t = [x["author"][:26], x["id"], f"{x['ppm']:.0f} px/mm" if x["ppm"] else "tiles only", *(["LEFT OUT:"] + [x["why"][i:i + 28] for i in range(0, len(x["why"]), 28)] if x["why"] else ["grain"])]
        for n, l in enumerate(t):
            d.text((4, r * 250 + 40 + n * 18), l, fill="#b00000" if x["why"] else "black", font=f)
        for i in range(len(ZONES)):
            w = next((w for w in x["windows"] if w["zone"] == i), None)
            if w:
                a = np.asarray(Image.open(w.get("tile") or out / "tiles" / f"{w['name']}.png").convert("L"), np.float64)
                c = (a - gaussian_filter(a, 25))[60:140, 60:140]
                s.paste(Image.fromarray(np.clip(115 + c * 32 / max(c.std(), 0.1), 0, 255).astype(np.uint8)).resize((240, 240), Image.NEAREST), (230 + i * 250, r * 250 + 24))
    s.save(out / "zoom.png")


def samples(files, out):
    """samples.png: every sample alone, by tone, at one contrast; red with the reason when it does not match the group"""
    f, C, n = ImageFont.truetype("DejaVuSans.ttf", 11), 150, 8
    BG = (("the file is apart in this tone:", "целият файл:"), ("stretched in one direction", "разтеглено"), ("uneven background", "неравен фон"), ("uneven strength", "неравна сила"),
          ("strength", "сила"), ("coarse part", "едра част"), ("grain size", "едрина"), ("direction", "посока"))      # the page is the owner's

    def told(t):
        for a, b in BG:
            t = t.replace(a, b)
        return t[:26]
    rows = []
    for i, (lo, hi) in enumerate(ZONES):
        W = sorted(((bool(w["odd"]), x["author"], w["tone"], x, w) for x in files if not x["why"] for w in x["windows"] if w["zone"] == i), key=lambda q: q[:3])
        rows += [(f"тон {lo}–{hi}" if j == 0 else "", W[j:j + n]) for j in range(0, max(len(W), 1), n)]
    s = Image.new("RGB", (90 + n * (C + 8), len(rows) * (C + 48)), "white")
    d = ImageDraw.Draw(s)
    for r, (t, W) in enumerate(rows):
        d.text((4, r * (C + 48) + 60), t, fill="black", font=f)
        for c, (bad, who, tone, x, w) in enumerate(W):
            a = np.asarray(Image.open(w.get("tile") or out / "tiles" / f"{w['name']}.png").convert("L"), np.float64)
            a = (a - gaussian_filter(a, 25))[40:40 + C, 40:40 + C]
            X, Y = 90 + c * (C + 8), r * (C + 48)
            s.paste(Image.fromarray(np.clip(118 + a * 34 / max(a.std(), 0.1), 0, 255).astype(np.uint8)), (X, Y + 32))
            d.text((X, Y + 2), f"{who[:12]} {x['id'][-4:]}, {tone:.0f}", fill="#b00000" if bad else "black", font=f)
            if bad:
                d.text((X, Y + 16), told(w["odd"]), fill="#b00000", font=f)
                d.rectangle((X, Y + 32, X + C - 1, Y + 31 + C), outline="#e00000", width=4)
    s.save(out / "samples.png")


def assess(film, folder, out, src):
    for d in ("tiles", "looked"):
        (out / d).mkdir(parents=True, exist_ok=True)
    F = json.load(open(REGISTRY))["films"].get(film, {"scans": [], "windows": []})
    P = sorted(p for p in folder.rglob("*") if p.suffix.lower() in EXT and p.parent.name != "Anomalies")      # put away by anomalies.py
    S = [(p, dict(next((v for k, v in src.items() if k in p.name), {}), id=p.stem.split("_")[0])) for p in P]
    S = [(p, dict(v, author=v.get("author") or p.stem)) for p, v in S]
    here, tiles = {p.name for p in P}, []
    bad = {s["idx"] for s in F["scans"] if not (s.get("quality") or {}).get("pass", True)}     # a scan with two entries: both must be good
    for s in {s["idx"]: s for s in F["scans"] if s["idx"] in good_scans(F) - bad}.values():   # the scans on record count too
        q = scan_path(film, s["file"])
        if s["file"] not in here and any(w["use"] and w["scan"] == s["idx"] for w in F["windows"]):
            if q:
                S.append((q, dict(id=f"#{s['idx']}", author=s.get("author") or f"#{s['idx']}", mm=s.get("mm"), scanner=s.get("scanner"), registered=True)))
            else:
                tiles.append(s)
    colour, done = kind(films()[film]) != 2, {}
    note = lambda v: out / "looked" / f"{v['id'].strip('#')}.json"
    for p, v in S:                               # another film format is another scale: such a file is looked at again
        if note(v).exists() and (n := json.load(open(note(v))))["mm"] == float(v.get("mm") or 36.0) and n.get("method") == METHOD:
            done[v["id"]] = dict(json.load(open(note(v))), author=v["author"], scanner=v.get("scanner"))
    for big, n in ((False, min(WORKERS, 4)), (True, 1)):     # a 6x7 scan takes about 3 GB: the large formats go one by one
        todo = [(p, v, out, colour) for p, v in S if v["id"] not in done and ((v.get("mm") or 36) > 45) == big]
        if todo:
            with Pool(n, maxtasksperchild=1) as pool:
                for r, _ in pool.imap_unordered(look, todo, chunksize=1):
                    done[r["id"]] = r
                    json.dump(r, open(out / "looked" / f"{r['id'].strip('#')}.json", "w"))
    todo = [(p, done[v["id"]]) for p, v in S if done[v["id"]]["windows"] and "eaten" not in done[v["id"]] and (not done[v["id"]]["why"] or done[v["id"]]["why"].startswith("JPEG"))]
    if todo:
        with Pool(min(WORKERS, 4)) as pool:
            for i, e in pool.imap_unordered(eaten, todo, chunksize=1):
                f = done[i]
                if e > EATEN:
                    f["why"] = f"JPEG took {e * 100:.0f} % of the grain"
                elif f["why"]:                   # squares at the grid, but the grain is there
                    q = PL.straight(dict(np.load(out / "looked" / f"{i.strip('#')}.npz")))
                    np.savez(out / "looked" / f"{i.strip('#')}.npz", **q)
                    f.update(why="", places=len(q["tone"]))
                f["eaten"] = e
                json.dump(f, open(out / "looked" / f"{i.strip('#')}.json", "w"))
    if colour:
        for p, v in S:
            f = done[v["id"]]
            if f["why"] or "shared" in f:
                continue
            c = [FP.colour(np.asarray(Image.open(q).convert("RGB"), np.float32)) for w in f["windows"] for q in [out / "tiles" / f"{w['name']}_col.png"] if q.exists()]
            im = Image.open(p)
            half = im.format == "JPEG" and im.mode != "L" and JpegImagePlugin.get_sampling(im) != 0
            f["shared"] = float(np.median([x[0] for x in c if x])) if any(c) else None      # how much of the grain the colours share: 1 is a grey picture
            f["chroma"] = f["ppm"] / (2 if half else 1)                                     # px/mm of its colour
            json.dump(f, open(note(v), "w"))
    for f in done.values():
        if colour and not f["why"] and (f.get("shared") or 0) > GREY:
            f["why"] = "a black and white picture on a colour film"
        f["colour_ok"] = bool(colour and f.get("shared") and f["shared"] < SMOOTH and f["chroma"] >= PPM * 0.95)
    for f in done.values():                      # a file looked at before, with a rule that has changed since
        d = f.get("direction")
        if d and not f["why"] and abs(d[0] - d[1]) > TILT:
            f["why"] = f"smeared in one direction in the original (neighbours {d[0]:.2f} across, {d[1]:.2f} down)"
    todo = [(p, done[v["id"]]) for p, v in S if not done[v["id"]]["why"] and done[v["id"]]["windows"] and "direction" not in done[v["id"]]]
    if todo:
        with Pool(min(WORKERS, 4)) as pool:
            for i, d in pool.imap_unordered(direction, todo, chunksize=1):
                done[i]["direction"] = d
                if abs(d[0] - d[1]) > TILT:
                    done[i]["why"] = f"smeared in one direction in the original (neighbours {d[0]:.2f} across, {d[1]:.2f} down)"
                json.dump(done[i], open(out / "looked" / f"{i.strip('#')}.json", "w"))
    files = [done[v["id"]] for _, v in S] + [t for t in (from_tiles(film, F, s, out) for s in tiles) if t]
    files.sort(key=lambda f: (bool(f["why"]), f["author"].lower(), f["id"]))
    for f in files:
        print(f"{f['author'][:24]:24s} {f['id']:>12s} {'%4.0f px/mm' % f['ppm'] if f['ppm'] else ' tiles only'}  "
              + (f"LEFT OUT: {f['why']}" if f["why"] else f"{f['places']:4d} places, areas per zone {[sum(w['zone'] == i for w in f['windows']) for i in range(6)]}"))
    if not any(not f["why"] for f in files):
        sys.exit("no file with film grain")
    res = compare(film, files, out)
    json.dump(res, open(out / "result.json", "w"), indent=1)
    json.dump(files, open(out / "files.json", "w"), indent=1)
    sheets(files, out)
    samples(files, out)
    print("\nnot like the group, left out:")
    for f in files:
        if f["id"] in res["odd"] and res["odd"][f["id"]]["out"]:
            o, b = res["odd"][f["id"]], [w for w in f["windows"] if w["odd"]]
            print(f"  {f['author'][:20]:20s} {f['id']:>12s} {o['out']:4d} of {o['places']:4d} places, {len(b)} of {len(f['windows'])} areas" + (": " + "; ".join(f"tone {w['tone']:.0f} {w['odd']}" for w in b) if b else ""))
    for k, i, what, v in res["apart"]:
        lo, hi = (0, *PL.CUTS)[i], (*PL.CUTS, 256)[i]
        print(f"  the whole file {k} in {lo}-{hi}: {what} {(np.exp(v) - 1) * 100:+.0f} % from the others")
    print("\ntone zones                       " + "".join(f"{lo}-{hi}".rjust(9) for lo, hi in ZONES))
    for r in res["rows"]:
        print(f"{r['source'][:24]:24s}{'    ' if r['vote'] else ' (t)'}    " + "".join((f"{r['says'][i]:9.2f}" if i in r["says"] else "        -") for i in range(6)))
    full = np.mean([total(curve(np.array(res["F"]), t, np.array(res["at"]))) for t in (100, 130, 160)])
    print(f"{'the film':32s}" + "".join(f"{res['level'][i] / full:9.2f}" for i in range(6)) + "\n(share of the grain in the mid tones; (t) no tiles are taken from it)")
    E = list(res["ends"])
    print("\nto the black and to the white" + "".join(t.rjust(7) for t in E))
    for r in res["rows"]:
        print(f"{r['source'][:28]:29s}" + "".join(("-" if v != v else f"{v:.2f}").rjust(7) for v in r["black"].values()))
    print(f"{'the film':29s}" + "".join(f"{v / full:.2f}".rjust(7) for v in res["ends"].values()) + "\n")
    print("sharpened by a machine, no vote on the strength:", ", ".join(r["source"] for r in res["rows"] if r["source"] not in res["voters"]) or "none")
    print(f"strength and sharpness: the median of {len(res['voters'])} photographers: {', '.join(f'{k} x{v:.2f}' for k, v in res['voters'].items())}" + ("" if len(res["voters"]) >= 3 else "   NOT ENOUGH, 3 are needed"))
    print(f"{'all together, strength':32s} " + "".join(f"{res['level'][i]:9.2f}" for i in range(6)))
    print(f"{'fine / medium (less = coarser)':32s} " + "".join(f"{res['size'][i]:9.2f}" for i in range(6)))
    for i, z in enumerate(ZONES):
        v = [r["says"][i] for r in res["rows"] if i in r["says"]]
        if len(v) > 1 and max(v) / min(v) > APART:
            print(f"UNCERTAIN in {z[0]}-{z[1]}: the sources say {min(v):.1f} to {max(v):.1f}; the middle is taken")
    for b, v in res["verdict"].items():
        print(f"{b:5s} {'ENOUGH' if v['ok'] else 'NOT ENOUGH'}: {v['areas']} areas, sources {v['sources']}" + (f", nothing in {v['empty']}" if v["empty"] else ""))
    return res


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("film")
    ap.add_argument("folder", type=Path)
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--sources", type=Path)
    a = ap.parse_args()
    assess(a.film, a.folder, a.out, json.load(open(a.sources)) if a.sources else {})
