#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
"""Makes a film's table of the grain of its layers in data/grain.json (core/src/grain.h) from the maker's data sheet.

    core/tools/grain_table.py KNOWLEDGE KEY [--work DIR] [--jobs 2]

KNOWLEDGE is the folder with the particle model of the grain (grain-model-v2/grain_model.py and the curves read from the
data sheets, also grain-model-v3/data/); its files are only read. The film enters by its sheet alone: the characteristic
curves, and the numbers of SHEETS below. A new film of a kind that data/grain.json knows needs a line there, and the
field "grain_table" in its films.json entry.

What is worked out: each layer's dye clouds (its silver grains on a black-and-white film, which has one layer) are laid out
grain by grain at 18 exposures half a stop apart (90 x 90 pixels of 1/150 mm, 1/152 for silver, twice), and of the density of
those pixels come the mean, the standard deviation, the skewness and how alike two neighbours are. The constants of the scan
and of the kind (how strong the grain and each layer is against the model, the spread, the reader) are not here: they stand
once in grain.json and the core applies them. Then the scale of the print: the densities of the negative that the paper
prints as each level. The black and the white of a silver film's print are those of the film's own table (data/tables), on
the same paper, so its grain fades out where the picture ends. --work keeps the finished parts, so a stopped run goes on; they
are kept under a fingerprint of all they are made from, so a corrected curve, fit or model makes them anew. About 5 minutes
for a colour film with two jobs, seconds for silver.
"""
import argparse
import hashlib
import json
import multiprocessing
import os
import shutil
import sys
from pathlib import Path

import numpy as np

OUT = Path(__file__).resolve().parent.parent / "data" / "grain.json"
# colour: the sheet's curves in the model's files, the film's ISO, its "Log H Ref" (the exposure of mid grey), its Print Grain
# Index; silver: the sheet's curves, which of them (the developer), the diffuse rms granularity x 1000
SHEETS = {
    "portra400": dict(kind="c41", sheet="portra400", speed=400, grey_logH=-1.44, pgi="portra400",
                      source="KODAK PROFESSIONAL PORTRA 400 (E-4050): characteristic curves, Log H Ref, Print Grain Index 59 (135, 8 x 10 in)"),
    "hp5": dict(kind="silver", sheet="hp5plus", curve="ilfotec_hc", rms=16,
                source="ILFORD HP5 PLUS, Technical Information (Nov 2018), page 5: characteristic curve, ILFOTEC HC 1+31, "
                       "6 1/2 min at 20 C; ILFORD HP5 Plus motion picture film, Fact Sheet: rms granularity 16 (D-96), "
                       "taken for the still film too"),
}
LAYERS = {"c41": "RGB", "silver": "S"}
PPM = {"c41": 150, "silver": 152}                 # pixels a mm of film that the layers are looked at with
STOPS = np.arange(-4.5, 4.01, 0.5)                # exposures against mid grey
PIXELS, TILES = 90, 2
PRINT_STEP = 0.025                                # density of the green layer between two rows of the print's scale
FIT_OFF = 0.05                                    # a fit farther than this density from its sheet's curve is not of that curve


def files(knowledge):
    """the model's own files: the program with its curves, the later curves, the fits"""
    v2, v3 = Path(knowledge) / "grain-model-v2", Path(knowledge) / "grain-model-v3" / "data"
    return ([v2 / "grain_model.py", *sorted(v2.glob("curves*.json"))], sorted(v3.glob("curves*.json")),
            [*sorted(v2.glob("fit_*.json")), *sorted((v3 / "fit").glob("fit_*.json"))])


def fingerprint(knowledge, kind):
    """of everything the parts are made from: this tool with its SHEETS, the model's files and the kind's mix"""
    h = hashlib.sha256(json.dumps(kind["mix"]).encode())
    for p in [Path(__file__), *(p for group in files(knowledge) for p in group)]:
        h.update(f"{p.name} {p.stat().st_size} ".encode() + p.read_bytes())
    return h.hexdigest()[:12]


def model(knowledge, work, kind):
    """the particle model with every sheet it knows, its fits kept in the work folder"""
    sys.dont_write_bytecode = True
    program, curves, fits = files(knowledge)
    sys.path.insert(0, str(program[0].parent))
    import grain_model as gm
    for p in curves:
        gm.CURVES.update(json.loads(p.read_text()))
    for p in fits:
        if not (work / p.name).exists():
            shutil.copy(p, work)
    gm.HERE = work
    gm.use("v2", lens=False)
    if len(kind["mix"]) == 3 and not np.allclose(gm.mix(), kind["mix"]):
        sys.exit("the model's layers are mixed otherwise than grain.json says for this kind")
    return gm


def film_of(gm, key):
    s = SHEETS[key]
    if s["kind"] == "silver":
        return gm.Silver(**{k: s[k] for k in ("sheet", "curve", "rms")})
    return gm.Colour(**{k: s[k] for k in ("sheet", "speed", "grey_logH", "pgi")})


def part(job):
    """one layer at one exposure: [mean density, its standard deviation, skewness, correlation of neighbours]"""
    knowledge, work, key, c, k, kind = job
    out = work / f"{c}-{k}.json"
    if out.exists():
        return json.loads(out.read_text())
    gm = model(knowledge, work, kind)
    f = film_of(gm, key)
    px = 1000 / PPM[SHEETS[key]["kind"]]
    cells = round(px / .333)
    step, n = px / cells, PIXELS * cells
    logH = gm.mid_logH(f) + STOPS[k] * np.log10(2)
    slices = f.slices(logH) if c == "S" else f.slices(c, logH)
    v, near = [], []
    for tile in range(TILES):
        rng = np.random.default_rng(1000 + 37 * k + tile)
        d = gm.density_field(rng, n, step, slices)
        p = -np.log10(np.maximum(gm.block_mean(np.exp(-np.float32(gm.LN10) * d), cells), 1e-6))
        e = p - p.mean()
        near.append(.5 * ((e * np.roll(e, 1, 0)).mean() + (e * np.roll(e, 1, 1)).mean()) / e.var())
        v.append(p.ravel())
    v = np.concatenate(v).astype(np.float64)
    e = v - v.mean()
    r = [float(v.mean()), float(e.std()), float((e ** 3).mean() / e.std() ** 3), float(np.mean(near))]
    tmp = out.with_suffix(f".{os.getpid()}")
    tmp.write_text(json.dumps(r))
    os.replace(tmp, out)
    print(key, c, f"{STOPS[k]:+.1f} stops", np.round(r, 4).tolist(), flush=True)
    return r


def table_ends(key):
    """the darkest and the lightest grey that the film's own table prints"""
    films = json.loads((OUT.parent / "films.json").read_text())["films"]
    index = next(f["index"] for f in films if f["key"] == key)
    a = np.frombuffer((OUT.parent / "tables" / f"LOOK{index:02d}.LUT").read_bytes()[8:], np.uint8)
    n = round((len(a) / 3) ** (1 / 3))
    grey = a.reshape(n, n, n, 3)[range(n), range(n), range(n)]
    return float(grey.min()), float(grey.max())


def print_scale(gm, f, ends=None):
    """[level, density of the negative in each colour] for greys from the paper's black to its white (ends: brought to these)"""
    n = np.arange(-0.3, 4.0005, 0.001)
    lv = gm.print_positive(f, n)[:, None] if ends else gm.print_positive(f, np.repeat(n[:, None], 3, 1))
    if ends:
        lv = ends[0] + (lv - lv.min()) * (ends[1] - ends[0]) / (lv.max() - lv.min())
    curve = []
    for c in range(lv.shape[1]):                  # from the deepest black to the brightest white, never back (the drawn ends waver)
        a, b = int(lv[:, c].argmin()), int(lv[:, c].argmax())
        curve.append((np.maximum.accumulate(lv[a:b + 1, c]) + np.arange(b + 1 - a) * 1e-9, n[a:b + 1]))
    green, dens = curve[len(curve) // 2]
    at = np.append(np.arange(dens[0], dens[-1], PRINT_STEP), dens[-1])
    levels = np.round(np.interp(at, dens, green), 2)
    levels = levels[np.append(True, np.diff(levels) > 0)]
    return np.stack([levels, *(np.interp(levels, *q) for q in curve)], 1)


def rows(a, digits):
    return "[" + ", ".join("[" + ", ".join(f"{x:.{d}f}".rstrip("0").rstrip(".") for x, d in zip(r, digits)) + "]" for r in a) + "]"


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("knowledge", type=Path)
    ap.add_argument("key", choices=sorted(SHEETS))
    ap.add_argument("--work", type=Path, default=Path.home() / ".cache" / "enlarger-grain-table")
    ap.add_argument("--jobs", type=int, default=2)
    a = ap.parse_args()
    data = json.loads(OUT.read_text())
    silver = SHEETS[a.key]["kind"] == "silver"
    kind, names = data["kinds"][SHEETS[a.key]["kind"]], LAYERS[SHEETS[a.key]["kind"]]
    work = a.work / f"{a.key}-{fingerprint(a.knowledge, kind)}"
    work.mkdir(parents=True, exist_ok=True)
    gm = model(a.knowledge, work, kind)
    f = film_of(gm, a.key)                        # a new film's layers are fitted to its sheet here, once
    if not silver:                                # a fit in the model's folder may be older than its curve
        at = gm.mid_logH(f) + STOPS * np.log10(2)
        off = max(float(np.abs([f.mean(c, x) - f.net_sheet(c, x) for x in at]).max()) for c in "RGB")
        if off > FIT_OFF:
            sys.exit(f"the fit of {a.key} in the model's folder is {off:.3f} density from the sheet's curve: remove it, to be fitted anew")
    jobs = [(a.knowledge, work, a.key, c, k, kind) for c in names for k in range(len(STOPS))]
    with multiprocessing.get_context("spawn").Pool(max(1, a.jobs)) as pool:
        got = np.array(pool.map(part, jobs, 1)).reshape(len(names), len(STOPS), 4)
    layers = []
    for q in got:
        dens = np.maximum.accumulate(q[:, 0]) + np.arange(len(q)) * 1e-5
        layers.append(f'{{"neighbour": {np.average(q[:, 3], weights=q[:, 1] ** 2):.4f}, "tones": '
                      + rows(np.c_[dens, q[:, 1:3]], (5, 5, 3)) + "}")
    base = [f.base] if silver else [f.base[c] for c in "RGB"] - gm.mix() @ [f.fog(c, -9.0)["D"] for c in "RGB"]
    scale = print_scale(gm, f, table_ends(a.key) if silver else None)
    entry = (f'{{"kind": {json.dumps(SHEETS[a.key]["kind"])}, "source": {json.dumps(SHEETS[a.key]["source"])},\n'
             f'      "base": {json.dumps([round(float(x), 5) for x in base])},\n'
             f'      "print": {rows(scale, (2,) + (4,) * len(names))},\n'
             '      "layers": [\n        ' + ",\n        ".join(layers) + "]}")
    # the film's entry replaced or added, the rest of the file left as it is written
    text = OUT.read_text()
    head, tail = text[:text.index('"films": {')] + '"films": {', "\n  }\n}\n"
    films = {k: None for k in data["films"]}
    films[a.key] = entry
    old = text[len(head):]
    for k in films:
        if films[k] is None:                      # as it stands
            i = old.index(f'"{k}": ') + len(k) + 4
            films[k] = old[i:i + json.JSONDecoder().raw_decode(old[i:])[1]]
    new = head + ",".join(f'\n    "{k}": {v}' for k, v in films.items()) + tail
    json.loads(new)
    tmp = OUT.with_suffix(".part")
    tmp.write_text(new)
    os.replace(tmp, OUT)
    print(f"{a.key} written to {OUT}")


if __name__ == "__main__":
    main()
