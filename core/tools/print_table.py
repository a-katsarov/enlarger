#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
"""Gives a black-and-white film's table the tones of a real print: the film's own characteristic curve, printed on a real
paper by the paper's own curve. Both are the makers' measurements (print_curves.json: where from, and the points).

    core/tools/print_table.py KEY [--table M-Film's LOOKnn.LUT]   writes core/data/tables/LOOKnn.LUT and its line in TABLES.txt
    core/tools/print_table.py --all                               every film of print_curves.json (update_from_mfilm.sh runs it)

How: ISO 6 puts mid grey 12.5 times above the film's speed point, and the print is exposed so that mid grey comes out as
18 % of the paper's white. From there every stop of light has its density on the negative, and that its density on the paper.
The paper's black and white are put where the table's were. What M-Film's table says about colours (which are light and which
dark in black and white) stays; only the tones move, and the tone of mid grey does not. The exposure is not touched.
"""
import argparse
import hashlib
import json
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
DATA = HERE.parent / "data"
GRID, CIN_BLACK = 33, 0.0108                       # as in core/src/params.h


def enc(v):
    return 255 * np.where(v <= .0031308, 12.92 * v, 1.055 * np.maximum(v, 1e-9) ** (1 / 2.4) - .055)


def dec(t):
    t = np.asarray(t, float) / 255
    return np.where(t <= .04045, t / 12.92, ((t + .055) / 1.055) ** 2.4)


def print_tones(film, paper, black, white):
    """(stops from mid grey, tone 0..255) of the print"""
    (fe, fd), (ph, pd) = np.array(film["curve"]).T, np.array(paper["curve"]).T
    mid = float(np.interp(fd[0] + 0.1, fd, fe)) + np.log10(12.5)
    stops = np.arange(-12, 12.001, 0.01)
    neg = np.interp(mid + stops * np.log10(2), fe, fd)
    grey = float(np.interp(-np.log10(0.18) + pd[0], pd, ph)) + float(np.interp(mid, fe, fd))       # how long the paper is lit
    r = 10.0 ** -np.interp(grey - neg, ph, pd)
    lo, hi = dec(black), dec(white)
    return stops, enc(lo + (hi - lo) * (r - r.min()) / (r.max() - r.min()))


def light(i):
    """the light of a table's node: Cineon code 0..1023 over the grid (core/src/darkroom.cpp cineon_pos)"""
    return np.maximum((10.0 ** ((np.asarray(i, float) / (GRID - 1) * 1023 - 685) / 300) - CIN_BLACK) / (1 - CIN_BLACK), 0)


def remake(raw, film, paper):
    t = np.frombuffer(raw[8:], np.uint8).reshape(GRID, GRID, GRID, 3).astype(float)
    if np.abs(t - t[..., :1]).max() > 1:
        raise SystemExit("not a black-and-white table")
    n = np.arange(GRID)
    fine = np.linspace(0, GRID - 1, 6401)
    old = np.maximum.accumulate(np.interp(fine, n, t[n, n, n, 1])) + np.arange(len(fine)) * 1e-7
    stops, tone = print_tones(film, paper, t.min(), t.max())
    at = float(np.interp(np.interp(0, stops, tone), old, fine))                                      # mid grey stays where it was
    s = lambda i: np.log2(np.maximum(light(i), 1e-9) / light(at))
    new = np.interp(s(np.interp(t[..., 1], old, fine)), stops, tone)
    new[n, n, n] = np.interp(s(n), stops, tone)
    out = np.repeat(np.clip(np.round(new), 0, 255).astype(np.uint8)[..., None], 3, -1)
    return raw[:8] + out.tobytes()


def write(key, source=None):
    c = json.loads((HERE / "print_curves.json").read_text())
    f = next(x for x in json.loads((DATA / "films.json").read_text())["films"] if x["key"] == key)
    path, listing = DATA / "tables" / f"LOOK{f['index']:02d}.LUT", DATA / "tables" / "TABLES.txt"
    raw, film = Path(source or path).read_bytes(), c["films"][key]
    if hashlib.sha256(raw).hexdigest() != film["mfilm_table"]:
        raise SystemExit(f"{key}: {source or path} is not the M-Film table this was made for (already remade, or M-Film has a new one: check it, then change mfilm_table)")
    new = remake(raw, film, c["papers"][film["paper"]])
    path.write_bytes(new)
    lines = listing.read_text().split("\n")
    i = next(i for i, l in enumerate(lines) if l.startswith(path.name))
    lines[i] = lines[i][:-64] + hashlib.sha256(new).hexdigest()
    listing.write_text("\n".join(lines))
    print(f"{key}: {path.name} printed on {film['paper']}")


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("film", nargs="?")
    ap.add_argument("--table", type=Path)
    ap.add_argument("--all", action="store_true")
    a = ap.parse_args()
    if not a.film and not a.all:
        ap.error("which film?")
    for k in json.loads((HERE / "print_curves.json").read_text())["films"] if a.all else [a.film]:
        write(k, a.table)
