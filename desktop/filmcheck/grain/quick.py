#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
"""A quick check of a film's grain, the same for every film. The real film is measured once and its numbers are kept; a trial
measures only our side.

  python3 quick.py reference FILM     once: the numbers of the accepted scans -> runs/profiles/FILM/reference.json. Done again only
                                      when the accepted groups or places change (their hash is in the file)
  python3 quick.py check FILM         after every trial, 10-20 s: ours on five grey patches against those numbers; PASS or which cells fail
          [--grain FILE]              films.json, grain.json, a file of settings, or a .py with grain(film, levels, seed) -> levels;
                                      without it: the films.json of the core
          [--lib CORE]                another core folder (with python/, data/, build/host/libmfdev.so)
          [--compare 0.4.0]           the shipped profile of that version beside it
          [--spoil HOW]               the grain made bad on purpose (weaker, finer, less-colour, more-colour): the check must fail it
  python3 quick.py full FILM          before an approval only: every tone, every place at its own tone, the resampling and leaving out of
                                      photographers, the size of the coloured patches; the pair of one scene too, where there is one

THE RULE, one for all films. Both sides are read at 85.2 pixels per mm of film, from the print's black to its white. Ours is
stored as every scan was (its pixels a mm, its contrast, its JPEG table and colour at half size). One vote a photographer: the
median of the places of a file, of his files, then of the photographers. What a scan may be used for in a tone: the "use" of the
groups file (knowledge/jpeg-and-grain.md). A tone counts with 3 photographers. A number FAILS
  - in one tone, when ours is farther from the median than the farthest photographer is from the others, and by more than allowed;
  - over all tones, when the mean of ln(ours / film) is more than allowed: a third of the spread between the photographers, and not
    less than the number in WHAT.
In the table ~ is inside the spread but farther than the typical photographer, ! is a failure. "form" (fine against coarse) and the
size of the coloured patches are shown and decide nothing.

WHAT THE QUICK CHECK DOES NOT SEE. For these look at the picture, run "full", or use another tool:
  1. How the picture looks: the places are even grey patches. Not faces, sky, edges, coloured surfaces, nor what happens where grain
     meets detail.
  2. The shape of single grains: clumps, bright against dark specks, worms, patterns that repeat or run in one direction. Only the
     strength, the mean size and the colour noise decide.
  3. The size of the coloured patches (only "full" shows it; it depends on the scanner).
  4. A tilt over the tones (darks a little too weak, lights a little too strong) that stays inside the spread of the photographers in
     every tone: the table shows it, the verdict does not.
  5. Tones between the five patches, the last levels before the black and the white, and tones with fewer than 3 photographers (the
     table says how many there are).
  6. Where the tones are cut. With 3 to 5 photographers in a tone another cut can turn a ~ into a !: Portra 160 with the grain by layers
     is x0.88 in 140-195 (inside) and x0.70 in 165-205 (outside).
  7. The hue: the mean colour of a patch, and which colour a speck has beyond red - green and blue - yellow.
  8. Anything closer than the scans know: photographers differ by about 35 % in strength and 50 % in colour noise. PASS means "not told
     apart from the scans by more than the allowed", not "equal to the film".
  9. Errors of the scans themselves: if the accepted places are bad, the reference is bad and this check repeats it.
 10. The rest of the program: whole photos, other camera sizes, papers, the phone against the desktop, speed.

runs/profiles/FILM/places.json: {"side": px, "print": [black, white], "groups": [files, from the profile's folder], "files":
{id: {"mm": long side of the frame, "black": the scan's own black, "z": the print's contrast / the scan's}}, "places": [[id, x, y]]}.
A place is a square, its corner in pixels of the WHOLE file at 85.2 px/mm (no border cut: common.load_scan cuts the border and
stretches the rest). Only places looked at by eye belong there.

Temporary files: $MF_GRAIN_QUICK, else ~/.cache/enlarger-work/quick."""
import os

for _n in ("OMP_NUM_THREADS", "OPENBLAS_NUM_THREADS"):          # before numpy: two processes, one thread each
    os.environ.setdefault(_n, "1")
import argparse                                                 # noqa: E402
import hashlib                                                  # noqa: E402
import importlib.util                                           # noqa: E402
import io                                                       # noqa: E402
import json                                                     # noqa: E402
import shutil                                                   # noqa: E402
import subprocess                                               # noqa: E402
import sys                                                      # noqa: E402
import time                                                     # noqa: E402
from datetime import date                                       # noqa: E402
from multiprocessing import get_context                         # noqa: E402
from pathlib import Path                                        # noqa: E402

if __name__ == "__main__" and "--lib" in sys.argv[:-1]:         # before common loads the library
    _core = Path(sys.argv[sys.argv.index("--lib") + 1]).resolve()
    os.environ["MFDEV_LIB"] = str(_core / "build" / "host" / "libmfdev.so")
    sys.path.insert(0, str(_core / "python"))
    import darkroom                                             # noqa: F401  common then takes this one

import numpy as np                                              # noqa: E402
from PIL import Image, JpegImagePlugin                          # noqa: E402
from scipy.ndimage import gaussian_filter as gf                 # noqa: E402

sys.path.insert(0, str(Path(__file__).resolve().parent))
from common import LUMA, REPO, SIDE, WALL, _as_rgb, darkroom, wall          # noqa: E402
from spectrum import AREA, EDGES, MID, power                    # noqa: E402

PROFILES = REPO / "desktop" / "filmcheck" / "runs" / "profiles"
WORK = Path(os.environ.get("MF_GRAIN_QUICK", Path.home() / ".cache" / "enlarger-work" / "quick"))
PPM = SIDE / 36.0
MEASURE = 2                                                     # another number when the measuring changes: the references are made again
# the tones of the analyses of Portra 160 and 400 of 27.12.2026 (portra400/model-trial: BINS), their two darkest together
ZONES = (("near black", 12, 45), ("shadow", 45, 85), ("mid", 85, 140), ("light", 140, 195), ("near white", 195, 240))
RAW_ZONES = (15, 50, 90, 130, 170, 210, 245)                    # the tones of the groups files, in the scan's own levels
# a number: what the scan must be good for, the least that is allowed over all tones (ln), and whether it decides.
# The allowed: strength and size as in the HP5 Plus rule of 27.12.2026 (form does not decide there either), the others a third of
# the spread in runs/profiles/jpeg-rule
WHAT = {"strength": ("strength", .08, True), "size": ("strength", .06, True), "form": ("form", .06, False), "colour": ("colour", .157, True),
        "red-green": ("colour", .20, True), "blue-yellow": ("colour", .226, True),
        "red-green size": ("rg", .08, False), "blue-yellow size": ("by", .145, False)}
LEAST_PEOPLE = 3
CROP, CUT, SMALL = 800, 60, 240                                 # our patch, its border left out, the patch the exposure is found on
SEEDS = 2                                                       # one patch errs by 0.5 % in strength and size, 1.5 % in form (measured with
                                                                # 10): the second one is there to print our own error every time
ENDS = (2.9, 2.8)                                               # levels from the print's black and white: nearer there is film without light,
                                                                # or paper without grain
TONES = (12, 14, 17, 20, 24, 30, 36, 44, 55, 70, 85, 105, 125, 145, 165, 180, 195, 205, 213, 221, 229, 238)       # of "full"
SPOIL = ("weaker", "finer", "less-colour", "more-colour")


# ------------------------------------------------------------ the measure (that of portra400/shadow-trial/code/shared.py)

def signals(a, patches=False):
    """What adds up for independent noise: the power of the high-passed lightness; for a colour picture the 1..4 px band of the
    lightness, of the colour, of red - green and of blue - yellow; the spectrum of the lightness (and of the two colours)"""
    Y = a if a.ndim == 2 else a @ LUMA
    y = Y - gf(Y, 6)
    out, spec = [float((y * y).mean())], [power(Y, PPM)]
    if a.ndim == 3:
        b = np.stack([(gf(a[..., c], 1.0) - gf(a[..., c], 4.0))[4:-4, 4:-4] for c in range(3)], -1)
        by, rg, yb = b @ LUMA, b[..., 0] - b[..., 1], b[..., 2] - (b[..., 0] + b[..., 1]) / 2
        out += [by.var(), np.mean([(b[..., c] - by).var() for c in range(3)]), rg.var(), yb.var()]
        if patches:
            spec += [power(a[..., 0] - a[..., 1], PPM), power(a[..., 2] - (a[..., 0] + a[..., 1]) / 2, PPM)]
    return np.r_[[len(out)], out, np.concatenate(spec)]


def grain_of(total, bare):
    """what the grain added to the patch's own texture"""
    n = 1 + round(total[0])
    return np.r_[total[:1], np.maximum(total[1:n] - bare[1:n], 1e-3 * total[1:n]), np.maximum(total[n:] - bare[n:], 2e-2 * total[n:])]


def size_um(P):
    """half a wave, in micrometres of film, at the frequency that halves the power up to 39 cycles a mm"""
    k = MID < 39
    p = (P * AREA)[k]
    return float(500 / np.interp(.5, np.r_[0, np.cumsum(p) / p.sum()], EDGES[:k.sum() + 1])) if np.isfinite(p).all() else np.nan


def numbers(m):
    n, F = 1 + round(m[0]), len(MID)
    P = m[n:n + F]
    s = float(np.sqrt(max(m[1], 1e-9)))
    mean = lambda lo, hi: P[(MID > lo) & (MID < hi)].mean()
    out = {"strength": s, "size": size_um(P), "form": float(np.sqrt(mean(18, 33) / mean(5, 12)))}
    if n > 2:
        for name, v in zip(("colour", "red-green", "blue-yellow"), m[3:6]):
            out[name] = s * float(np.sqrt(max(v, 0) / max(m[2], 1e-9)))
        if len(m) > n + F:
            out["red-green size"], out["blue-yellow size"] = size_um(m[n + F:n + 2 * F]), size_um(m[n + 2 * F:])
    return out


def zone_of(tone):
    return next((n for n, lo, hi in ZONES if lo <= tone < hi), None)


# ------------------------------------------------------------ the film's side

def groups_of(film, places):
    """{id: {file, author, use: {what: [raw zones] or bool}}} of the clean files that have places"""
    G, base = {}, PROFILES / film
    lists = [json.loads((base / g).read_text()) for g in places["groups"]]
    for name, f in (lists[0].get("files") or lists[0]).items():
        if f["group"] != "clean" or f["id"] not in places["files"]:
            continue
        u = f.get("use") or lists[1][f"{film}/{f['id']}"]["use"]
        zones = lambda q: [i if isinstance(i, int) else RAW_ZONES.index(int(i.split("-")[0])) for i in q]
        get = lambda *names: next(u[n] for n in names if n in u)
        G[f["id"]] = dict(file=name, author=f["author"], use=dict(
            strength=zones(get("strength_size", "grey_strength_and_size")), form=zones(get("spectrum", "grey_spectrum")), colour=bool(u["colour_strength"]),
            rg=bool(get("rg_patch", "red_green_patch_size")), by=bool(get("by_patch", "blue_yellow_patch_size"))))
    return G


def inputs(film):
    """(places, groups, their hash)"""
    p = PROFILES / film / "places.json"
    if not p.exists():
        raise SystemExit(f"{p} is missing: the accepted even places of this film (their form is in the head of quick.py)")
    P = json.loads(p.read_text())
    G = groups_of(film, P)
    return P, G, hashlib.sha256(json.dumps([MEASURE, ZONES, P["side"], P["print"], P["files"], P["places"], G], sort_keys=True).encode()).hexdigest()[:16]


def scaled(a, side):
    """a picture or one plane with its long side made `side`, Lanczos in floating point (as fc.to_common, but also up)"""
    h, w = a.shape[:2]
    s = side / max(h, w)
    one = lambda p: np.asarray(Image.fromarray(np.ascontiguousarray(p, np.float32), "F").resize((round(w * s), round(h * s)), Image.LANCZOS))
    return one(a) if a.ndim == 2 else np.stack([one(a[..., c]) for c in range(a.shape[2])], -1)


def at85(path, mm):
    """the whole file at 85.2 px/mm, in one step from its own pixels: a box reduction first, as in common.load_scan, makes the grain
    of a 325 px/mm scan 5 % weaker and 5 % larger. One colour at a time: such a file has 90 million pixels"""
    im = Image.open(path)
    side = round(PPM * mm)
    if im.mode.startswith("I"):
        return scaled(_as_rgb(im), side)
    im = im.convert("RGB")
    return np.stack([scaled(np.asarray(im.getchannel(c)), side) for c in range(3)], -1)


def _scan(job):
    """[(place, tone, raw zone, signals)] of one file, and how it is stored"""
    path, f, places, side, black, mono = job
    im = Image.open(path)
    jpeg = im.format == "JPEG"
    f = dict(f, ppm=max(im.size) / f["mm"], sub=max(JpegImagePlugin.get_sampling(im), 0) if jpeg else 0,
             tables=[list(im.quantization[i]) for i in sorted(im.quantization)] if jpeg else None)
    a, out = at85(path, f["mm"]), []
    for i, x, y in places:
        t = a[y:y + side, x:x + side]
        if mono:
            t = t @ LUMA
        raw = float((t if mono else t @ LUMA).mean())
        zone = int(np.searchsorted(RAW_ZONES, raw, "right")) - 1
        out.append((i, black + (raw - f["black"]) * f["z"], zone, signals((t * f["z"]).astype(np.float32), True)))
    return f, out


def reference(film, force=False):
    """runs/profiles/FILM/reference.json, measured only when the groups or the places are not those it was made from"""
    P, G, stamp = inputs(film)
    path = PROFILES / film / "reference.json"
    if path.exists() and not force:
        R = json.loads(path.read_text())
        if R["hash"] == stamp:
            return R, False
    disk = {p.name: p for p in Path((PROFILES / film / "folder.txt").read_text().strip()).rglob("*") if p.is_file()}
    gone = [g["file"] for g in G.values() if g["file"] not in disk]
    if gone:
        raise SystemExit(f"scans not on the disk: {', '.join(gone)}")
    mono = bool(entry_of(film)[0].get("mono"))
    black, white = P["print"]
    jobs = [(str(disk[g["file"]]), dict(P["files"][i], **g), [(n, x, y) for n, (q, x, y) in enumerate(P["places"]) if q == i], P["side"], black, mono)
            for i, g in G.items()]
    with get_context("fork").Pool(2, maxtasksperchild=4) as pool:
        got = pool.map(_scan, jobs, chunksize=1)
    files, places = {}, []
    for i, (f, rows) in zip(G, got):
        files[i] = f
        for n, tone, zone, m in rows:
            if black + ENDS[0] <= tone <= white - ENDS[1] and zone_of(tone):
                u = f["use"]
                good = [w for w in ("strength", "form") if zone in u[w]] + [w for w in ("colour", "rg", "by") if u[w] and not mono]
                places.append(dict(place=n, id=i, author=f["author"], tone=round(tone, 2), zone=zone_of(tone), good=good,
                                   numbers={k: round(v, 4) for k, v in numbers(m).items() if np.isfinite(v) and WHAT[k][0] in good}))
    places.sort(key=lambda p: p["place"])
    R = dict(film=film, made=str(date.today()), hash=stamp, print=[black, white], mono=mono, files=files, places=places)
    R["tones"] = {z: round(float(np.median([np.median([p["tone"] for p in places if p["zone"] == z and p["author"] == a]) for a in
                                             {p["author"] for p in places if p["zone"] == z}])), 1) for z, _, _ in ZONES if any(p["zone"] == z for p in places)}
    R["cells"] = {w: c for w in WHAT if (c := film_cells(places, w))}
    R["spread"], R["allowed"] = {}, {}
    for w, cells in R["cells"].items():
        s = [c["spread"] for c in cells.values() if len(c["by_author"]) >= LEAST_PEOPLE]
        if s:
            R["spread"][w] = round(float(np.mean(s)), 4)
            R["allowed"][w] = round(max(WHAT[w][1], R["spread"][w] / 3), 4)
    path.write_text(json.dumps(R, ensure_ascii=False, indent=1))
    return R, True


def known(film):
    R, new = reference(film)
    if new:
        print(f"the reference of {film} was measured now: there was none, or its groups or places have changed")
    return R


def votes(rows):
    """[(author, file, value)] -> {author: median over his files of the median over a file's places}"""
    out = {}
    for a, f, v in rows:
        if np.isfinite(v):
            out.setdefault(a, {}).setdefault(f, []).append(v)
    return {a: float(np.median([np.median(v) for v in q.values()])) for a, q in out.items()}


def film_cells(places, what):
    """{zone: the film's number, whose it is, how far the photographers are from each other (ln)}"""
    out = {}
    for z, _, _ in ZONES:
        q = [p for p in places if p["zone"] == z and what in p["numbers"]]
        by = votes([(p["author"], p["id"], p["numbers"][what]) for p in q])
        if by:
            v = np.log(list(by.values()))
            far = [abs(v[i] - np.median(np.delete(v, i))) for i in range(len(v))] if len(v) > 1 else [0.0]
            out[z] = dict(film=round(float(np.median(list(by.values()))), 4), spread=round(float(1.4826 * np.median(np.abs(v - np.median(v)))), 4),
                          typical=round(float(np.median(far)), 4), farthest=round(float(max(far)), 4),
                          by_author={a: round(x, 4) for a, x in by.items()}, places=[p["place"] for p in q])
    return out


# ------------------------------------------------------------ our side

def entry_of(film, source=None):
    """(the film's entry, the folder of the core's data, a python function or None) of a grain: None (the core's own films.json), a
    version ("0.4.0"), or a file"""
    pick = lambda text: next(f for f in json.loads(text)["films"] if f["key"] == film)
    own = pick((darkroom.DATA / "films.json").read_text())
    if source is None:
        return own, darkroom.DATA, None
    path = Path(source)
    if not path.exists():
        if path.suffix in (".json", ".py"):
            raise SystemExit(f"{path} is missing")
        return pick(subprocess.check_output(["git", "-C", str(REPO), "show", f"v{source}:core/data/films.json"], text=True)), darkroom.DATA, None
    if path.suffix == ".py":
        spec = importlib.util.spec_from_file_location("trial_grain", path.resolve())
        m = sys.modules["trial_grain"] = importlib.util.module_from_spec(spec)          # known by name to the processes too
        spec.loader.exec_module(m)
        return own, darkroom.DATA, m.grain
    text = path.read_text()
    d = json.loads(text)
    if "films" in d and isinstance(d["films"], list):
        return pick(text), darkroom.DATA, None
    if "kinds" in d:                                            # the grain by layers: core/data/grain.json
        if film not in d["films"]:
            raise SystemExit(f"{path}: no table of {film}")
        if b"grain_table" not in Path(darkroom._lib._name).read_bytes():
            raise SystemExit("this core does not know grain.json: give the one that does with --lib")
        data = WORK / "data" / hashlib.sha256(text.encode() + str(darkroom.DATA).encode()).hexdigest()[:12]
        data.mkdir(parents=True, exist_ok=True)
        for n in ("tables", "films.json", "papers.json"):
            if not (data / n).exists():
                (data / n).symlink_to((darkroom.DATA / n).resolve())
        shutil.copy(path, data / "grain.json")
        return dict(bare_of(own), grain_table=film, grain=own["grain"]), data, None
    s = d.get("settings", d)
    if "grain" not in s:
        raise SystemExit(f"{path}: neither films.json, nor grain.json, nor settings of the grain")
    return dict(bare_of(own), **{k: v for k, v in s.items() if k.startswith("grain")}), darkroom.DATA, None


def bare_of(d):
    return dict({k: v for k, v in d.items() if not k.startswith("grain")}, grain=0.0)


_tables = {}


def develop(d, exposure, seed=7, size=CROP):
    """the middle of the test wall as this film's print, H x W x 3 uint8, scaled as in a whole frame"""
    lin, info = wall()
    H, W = lin.shape[:2]
    y, x = (H - size) // 2, (W - size) // 2
    f = darkroom.Film(dict(d))
    key = str(darkroom.table_path(f))
    if key not in _tables:
        _tables[key] = darkroom.Table(key)
    ev, gain = exposure
    return darkroom.develop(str(WALL), f, _tables[key], ev_offset=float(ev), seed=seed, frame=(W, H, x, y),
                            linear_image=(np.ascontiguousarray(lin[y:y + size, x:x + size]) * np.asarray(gain, np.float32), info))[0]


def expose(bare, tone):
    """the exposure that prints the middle of the wall as an even grey of this tone (grain-model-v4/code/render4.py: solve), found on
    a small patch and set right on the whole one"""
    split = lambda p: (p[0], (2.0 ** p[1], 1.0, 2.0 ** p[2]))
    mean = lambda p, size=SMALL: develop(bare, split(p), size=size).reshape(-1, 3).mean(0)
    target = np.full(3, float(tone))
    best = (1e9, np.zeros(3))
    for start in ((0, 0, 0), (-2, 0, 0), (2, 0, 0), (-5, 0, 0)):
        p, lam = np.array(start, float), 30.0
        m = mean(p)
        for step in range(30):
            e = target - m
            if np.abs(e).max() < best[0]:
                best = np.abs(e).max(), p.copy()
            if best[0] < .4:
                break
            J = np.stack([(mean(p + d) - mean(p - d)) / .6 for d in np.eye(3) * .3], 1)
            q = np.clip(p + np.clip(np.linalg.solve(J.T @ J + lam * np.eye(3), J.T @ e), -1.2, 1.2), -9, 9)
            n = mean(q)
            if np.square(target - n).sum() < np.square(e).sum():
                p, m, lam = q, n, lam / 3
            else:
                lam *= 6
        if best[0] < .4:
            break
    p, gray = best[1], lambda size, ev: float((develop(bare, split(np.r_[ev, p[1:]]), size=size) @ LUMA).mean())
    ev = p[0]
    for _ in range(3):                                          # the whole patch is a little darker or lighter than its middle
        off = tone - gray(CROP, ev)
        if abs(off) < .4:
            break
        rise = (gray(SMALL, ev + .15) - gray(SMALL, ev - .15)) / .3
        ev += float(np.clip(off / max(rise, .5), -.5, .5))
    if best[0] > 1.5 or abs(tone - gray(CROP, ev)) > 1:
        raise ValueError(f"the wall can not be developed as an even grey of {tone}")
    return split(np.r_[ev, p[1:]])


def spoiled(how, d):
    """grain (levels, H x W x 3) made bad on purpose"""
    if how == "weaker":
        return d * .75
    if how == "finer":                                          # every grain a quarter smaller
        return scaled(d, round(d.shape[0] * .75))
    y = (d @ LUMA)[..., None]
    return y + (d - y) * {"less-colour": .7, "more-colour": 1.3}[how]


def patch(grain, exposure, seed, spoil=None):
    """an even grey patch, float levels at our print's own pixels; seed None: without the grain"""
    d, data, own = grain
    darkroom.DATA = data
    if seed is None:
        return develop(bare_of(d), exposure).astype(np.float32)
    size = round(CROP / .75) if spoil == "finer" else CROP
    if not own and not spoil:
        return develop(d, exposure, seed, size).astype(np.float32)
    bare = develop(bare_of(d), exposure, size=size).astype(np.float32)
    a = np.asarray(own(d["key"], bare, seed) if own else develop(d, exposure, seed, size), np.float32)
    if spoil:
        g = spoiled(spoil, a - bare)
        o = (size - len(g)) // 2
        a = np.clip(bare[o:o + len(g), o:o + len(g)] + g, 0, 255)
    return a


def as_scan(a, f, black):
    """our patch as this scan's file keeps it: its black and contrast, its pixels a mm (never more than ours), its JPEG table, colour
    at half size where the file has it so; read back as the scan is"""
    native = wall()[0].shape[1] / 36.0
    v = f["black"] + (a - black) / f["z"]
    if f["ppm"] < native:
        v = scaled(v, round(max(v.shape) * f["ppm"] / native))
    im = Image.fromarray(np.clip(v + .5, 0, 255).astype(np.uint8))
    if f["tables"]:
        b = io.BytesIO()
        im.save(b, "JPEG", qtables=f["tables"][:1] if a.ndim == 2 else f["tables"], **({} if a.ndim == 2 else dict(subsampling=f["sub"])))
        im = Image.open(b)
    v = scaled(np.asarray(im.convert("L" if a.ndim == 2 else "RGB"), np.float32), round(max(a.shape) * PPM / native))
    c = round(CUT * PPM / native)
    return (v[c:-c, c:-c] * f["z"]).astype(np.float32)


def _expose(job):
    return expose(*job)


def _patch(job):
    """the signals of one patch stored as every file"""
    grain, tone, exposure, seed, files, black, mono, spoil, sizes = job
    a = patch(grain, exposure, seed, spoil)
    a = a @ LUMA if mono else a
    return {i: signals(as_scan(a, f, black), sizes) for i, f in files.items()}


def ours(R, source, need, seeds, spoil=None, sizes=False):
    """{(tone, file): {seed, or None for all together: the signals of our grain}}; need: {tone: files}"""
    grain = entry_of(R["film"], source)
    use = darkroom.DATA
    darkroom.DATA = grain[1]
    darkroom.set_threads(1)
    bare = bare_of(grain[0])
    with get_context("fork").Pool(2) as pool:
        ex = dict(zip(need, pool.map(_expose, [(bare, t) for t in need], chunksize=1)))
        jobs = [(grain, t, ex[t], s, {i: R["files"][i] for i in files}, R["print"][0], R["mono"], spoil, sizes)
                for t, files in need.items() for s in (None, *range(1, seeds + 1))]
        got = dict(zip([(j[1], j[3]) for j in jobs], pool.map(_patch, jobs, chunksize=1)))
    darkroom.DATA = use
    out = {}
    for t, files in need.items():
        for i in files:
            one = {s: got[t, s][i] for s in range(1, seeds + 1)}
            out[t, i] = {s: grain_of(m, got[t, None][i]) for s, m in {**one, None: np.mean(list(one.values()), 0)}.items()}
    return out


# ------------------------------------------------------------ the verdict

def judge(R, value, what):
    """value(place, what) -> ours at that place. {what: {zone: cell, "all": over the tones}}; a cell: film, ours, ratio, people, where"""
    rows = {p["place"]: p for p in R["places"]}
    out = {}
    for w, cells in ((w, R["cells"][w]) for w in what if w in R["cells"]):
        res = {}
        for z, c in cells.items():
            by = votes([(rows[n]["author"], rows[n]["id"], value(rows[n], w)) for n in c["places"]])
            mine = float(np.median(list(by.values())))
            r = np.log(mine / c["film"])
            n = len(c["by_author"])
            where = ("few" if n < LEAST_PEOPLE else "typical" if abs(r) <= max(c["typical"], WHAT[w][1])
                     else "inside" if abs(r) <= max(c["farthest"], R["allowed"][w]) else "out")
            res[z] = dict(film=c["film"], ours=mine, ratio=float(np.exp(r)), people=n, where=where, by_author=by)
        k = [np.log(q["ratio"]) for q in res.values() if q["where"] != "few"]
        if k:
            res["all"] = dict(ratio=float(np.exp(np.mean(k))), tones=len(k), allowed=R["allowed"][w], ok=bool(abs(np.mean(k)) <= R["allowed"][w]))
        out[w] = res
    return out


def failures(J, R):
    """what fails, in words; a number that no tone can judge is a failure too, not a silent PASS"""
    out = []
    for w, (needs, _, decides) in WHAT.items():
        if decides and not (R["mono"] and needs == "colour"):
            res = J.get(w, {})
            out += [f"{w} in {z} x{c['ratio']:.2f}" for z, c in res.items() if c.get("where") == "out"]
            if "all" not in res:
                out.append(f"{w} not judged: under {LEAST_PEOPLE} photographers in every tone")
            elif not res["all"]["ok"]:
                t = np.exp(res["all"]["allowed"])
                out.append(f"{w} over all tones x{res['all']['ratio']:.2f} (allowed x{1 / t:.2f}-{t:.2f})")
    return out


def show(R, results):
    """the table: a row of the film and two of every grain; ~ inside the spread but farther than the typical photographer, ! outside"""
    zones = [z for z, _, _ in ZONES if z in R["tones"]]
    print(f"{'':25s}" + "".join(f"{z + ' ' + format(R['tones'][z], '.0f'):>15s}" for z in zones) + f"{'all tones':>19s}")
    for w in R["cells"]:
        if not any("all" in J.get(w, {}) for _, J in results):
            continue
        cell = lambda q, z, f: f(q[z]) if z in q and q[z]["where"] != "few" else f"({q[z]['people']} people)" if z in q else "-"
        film = lambda c: f"{c['film']:.2f}   "
        mine = lambda c: f"{c['ours']:.2f} x{c['ratio']:.2f}{dict(typical=' ', inside='~', out='!')[c['where']]}"
        print(f"{w:17s}{'film':>8s}" + "".join(f"{cell(results[0][1][w], z, film):>15s}" for z in zones) + ("" if WHAT[w][2] else "   (noted, decides nothing)"))
        for name, J in results:
            q = J[w]
            every = f"{'x' + format(q['all']['ratio'], '.2f') + (' ' if q['all']['ok'] else '!'):>11s}+-{100 * q['all']['allowed']:.0f} %" if "all" in q else ""
            print(f"{name:>25.25s}" + "".join(f"{cell(q, z, mine):>15s}" for z in zones) + every)


# ------------------------------------------------------------ the commands

def check(film, source=None, compare=None, spoil=None, seeds=SEEDS, quiet=False):
    """[(name, judgement, our own error: {what: (worst cell, over all tones)})] of the grain and of the shipped one"""
    R = known(film)
    need = {R["tones"][z]: sorted({p["id"] for p in R["places"] if p["zone"] == z and p["numbers"]}) for z in R["tones"]}
    out = []
    for name, src, sp in ([("ours", source, spoil)] + ([(compare, compare, None)] if compare else [])):
        M = {k: {s: numbers(m) for s, m in q.items()} for k, q in ours(R, src, need, seeds, sp).items()}
        at = lambda seed: judge(R, lambda p, w: M[R["tones"][p["zone"]], p["id"]][seed][w], [w for w in WHAT if WHAT[w][0] not in ("rg", "by")])
        J, S = at(None), [at(s) for s in range(1, seeds + 1)]
        sd = lambda f: float(np.std([np.log(f(j)) for j in S], ddof=1) / np.sqrt(seeds)) if seeds > 1 else np.nan
        error = {w: (max(sd(lambda j: j[w][z]["ratio"]) for z, c in q.items() if z != "all" and c["where"] != "few"), sd(lambda j: j[w]["all"]["ratio"]))
                 for w, q in J.items() if "all" in q}
        out.append((name, J, error))
    if not quiet:
        show(R, [(n, J) for n, J, _ in out])
        print("our own error, worst tone: " + ", ".join(f"{w} {100 * e[0]:.1f} %" for w, e in out[0][2].items()))
    return R, out


def full(film, source=None, compare=None, spoil=None):
    """every tone and every place at its own tone; then the photographers resampled and left out one by one"""
    R = known(film)
    lo, hi = R["print"][0] + ENDS[0], R["print"][1] - ENDS[1]
    T = [lo, *[t for t in TONES if lo + 1 < t < hi - 1], hi]
    def between(tone):
        i = int(np.clip(np.searchsorted(T, tone) - 1, 0, len(T) - 2))
        return i, float(np.clip((tone - T[i]) / (T[i + 1] - T[i]), 0, 1))
    need = {}
    for p in R["places"]:
        i, _ = between(p["tone"])
        for t in T[i:i + 2]:
            need.setdefault(t, set()).add(p["id"])
    results = []
    for name, src, sp in ([("ours", source, spoil)] + ([(compare, compare, None)] if compare else [])):
        M = ours(R, src, {t: sorted(need[t]) for t in sorted(need)}, SEEDS, sp, True)
        N = {}
        for p in R["places"]:
            i, k = between(p["tone"])
            N[p["place"]] = numbers((1 - k) * M[T[i], p["id"]][None] + k * M[T[i + 1], p["id"]][None])
        results.append((name, judge(R, lambda p, w: N[p["place"]][w], WHAT)))
    show(R, results)
    for name, J in results:
        print(f"\n{name}: how sure, and who carries it")
        for w, res in J.items():
            if "all" in res:
                lo, hi = resampled(R, w, res)
                print(f"  {w:17s} x{res['all']['ratio']:.2f}, 95 % x{lo:.2f}-{hi:.2f}; without one photographer {left_out(R, w, res)}")
    return R, results


def pooled(R, w, res, people):
    """the mean over the tones of ln(ours / film) of these photographers (with repeats)"""
    v = []
    for z, c in res.items():
        if z != "all" and c["where"] != "few":
            q = [a for a in people if a in c["by_author"]]
            if q:
                v.append(np.log(np.median([c["by_author"][a] for a in q]) / np.median([R["cells"][w][z]["by_author"][a] for a in q])))
    return float(np.mean(v)) if v else np.nan


def resampled(R, w, res, n=2000):
    who = sorted({a for z, c in res.items() if z != "all" for a in c["by_author"]})
    rng = np.random.default_rng(5)
    return np.exp(np.nanpercentile([pooled(R, w, res, rng.choice(who, len(who))) for _ in range(n)], [2.5, 97.5])).tolist()


def left_out(R, w, res):
    who = sorted({a for z, c in res.items() if z != "all" for a in c["by_author"]})
    v = sorted((pooled(R, w, res, [b for b in who if b != a]), a) for a in who) if len(who) > 1 else []
    if not v:
        return "-"
    bad = [a for x, a in v if (abs(x) <= R["allowed"][w]) != res["all"]["ok"]]
    return f"x{np.exp(v[0][0]):.2f} ({v[0][1]}) - x{np.exp(v[-1][0]):.2f} ({v[-1][1]})" + (f"; the verdict hangs on {', '.join(bad)}" if bad else "")


def pair(film, source):
    """a scan and our picture of a RAW of the same scene, where the profile has such a pair: runs/profiles/FILM/pair-exam with
    pair.json ({"raw": the RAW file, "ev": its exposure}) and code/exam.py, which measures the two. One scan does not decide"""
    base = PROFILES / film / "pair-exam"
    if not (base / "pair.json").exists():
        return None
    p, code = json.loads((base / "pair.json").read_text()), base / "code"
    raw = Path(p["raw"])
    if not (code / "exam.py").exists() or not raw.exists():
        return print("the pair of one scene is not on this computer")
    d, data, own = entry_of(film, source)
    if own:
        return print("the pair of one scene needs a grain the core itself makes")
    use, darkroom.DATA = darkroom.DATA, data
    darkroom.set_threads(2)
    WORK.mkdir(parents=True, exist_ok=True)
    out = WORK / f"pair-{os.getpid()}.jpg"
    darkroom.develop_frame(raw, out, d, quality=95, ev=p["ev"], frame_name=raw.name)
    darkroom.DATA = use
    run = (f"import sys, json; sys.dont_write_bytecode = True; sys.path.insert(0, {str(code)!r}); import exam\n"
           f"r = exam.judge(exam.load({str(out)!r}), exam.windows(), json.loads((exam.HERE / 'data' / 'limits.json').read_text()))\nprint(json.dumps(r['verdict']))")
    try:
        r = json.loads(subprocess.check_output([sys.executable, "-c", run], text=True).splitlines()[-1])
    finally:
        out.unlink()
    print("the pair of one scene, ours / scan (noted, one scan decides nothing): " + ", ".join(f"{k} x{v['ratio']:.2f}{'' if v['passes'] else '!'}" for k, v in r.items()))
    return r


def main():
    ap = argparse.ArgumentParser(description="a quick check of a film's grain (the head of the file says what it does not see)")
    ap.add_argument("command", choices=("reference", "check", "full"))
    ap.add_argument("film")
    ap.add_argument("--grain")
    ap.add_argument("--lib", help="another core folder")
    ap.add_argument("--compare", metavar="VERSION")
    ap.add_argument("--spoil", choices=SPOIL)
    o = ap.parse_args()
    t0 = time.time()
    if o.command == "reference":
        R, new = reference(o.film)
        print(f"{o.film}: {'measured' if new else 'unchanged'}, {len(R['places'])} places of {len({p['author'] for p in R['places']})} photographers, "
              f"{len(R['files'])} files; {time.time() - t0:.0f} s")
        for w, cells in R["cells"].items():
            print(f"{w:17s} " + "  ".join(f"{z} {c['film']:.2f} ({len(c['by_author'])})" for z, c in cells.items())
                  + (f"  allowed +-{100 * R['allowed'][w]:.0f} %" if w in R["allowed"] else ""))
        return 0
    print(f"{o.film}: {o.grain or darkroom.DATA / 'films.json'}{', made ' + o.spoil if o.spoil else ''}; core {darkroom._lib._name}")
    if o.command == "check":
        R, out = check(o.film, o.grain, o.compare, o.spoil)
    else:
        R, out = full(o.film, o.grain, o.compare, o.spoil)
        if not o.spoil:
            pair(o.film, o.grain)
    bad = failures(out[0][1], R)
    print(("FAIL: " + "; ".join(bad) if bad else "PASS") + f"   ({time.time() - t0:.0f} s)")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
