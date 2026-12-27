#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
"""The colour filters for black-and-white film: writes core/data/filters.json and filters.bin.

    core/tools/filter_table.py                 both files (about a minute on 3 cores)

What a filter does to a pixel is one ratio: the film's exposure with the filter over its exposure without, both from the
same spectrum. The spectrum of a colour is the locally weighted linear estimate from measured reflectances of nearby
colour that returns the picture's three numbers exactly; then light x spectrum x Wratten filter x the film's spectral
sensitivity. The ratio depends on the chromaticity alone, so the tables are two-dimensional.
The three numbers are linear sRGB balanced to the light, taken through BASIS; the "sensitivities" that go with them are
those of the standard observer (what a camera's colour matrix aims at). No camera's measurements enter.

Sources, all free to redistribute the numbers made from them (M_FILM_KNOWLEDGE, default ../../../knowledge):
USGS Spectral Library 7 (public domain; also mixed in pairs, as paints are), NIST reference skin reflectance, sky light measured by Kider et al. 2014
(Apache-2.0), CIE daylight and observer, KODAK's published filter curves, the film makers' sheets (filter_films.json).
"""
import csv, io, json, os, sys, zipfile
from multiprocessing import get_context
from pathlib import Path

import numpy as np

HERE = Path(__file__).resolve().parent
DATA = HERE.parent / "data"
K = Path(os.environ.get("M_FILM_KNOWLEDGE", HERE.parents[2] / "knowledge"))
SRC = K / "sources/filters-model"
WL = np.arange(380, 720.01, 5.0)                    # 1 and 5 nm give the same to 0.01 stop
H = 0.02                                            # width of "nearby colour", in chromaticity
N = 81                                              # nodes a side of a table
SCALE = 2048                                        # int16 = round(log2(ratio) * SCALE)
RANGE = (-6.0, 4.0)                                  # log2 of the ratio; 6 stops under "no filter" prints black anyway
FILTERS = ["8", "15", "21", "25", "11", "58", "47", "collodion"]
LIGHTS = {"2850": ("P", 2850), "day": ("D", 5503), "7500": ("D", 7504)}                        # by kelvin
DARK = 0.001                                         # linear; added to each number before the chromaticity
BASIS = np.array([[0.39438, 0.51062, 0.09500], [0.07818, 0.79490, 0.12692], [0.02193, 0.17150, 0.80657]])  # set below


def res(x, y):
    return np.interp(WL, x, y)


def planck(t):
    l = WL * 1e-9
    e = 1 / (l ** 5 * (np.exp(1.4388e-2 / (l * t)) - 1))
    return e / np.interp(560, WL, e)


def daylight(t):
    t = t * 1.4388 / 1.4380
    x = (-4.6070e9 / t**3 + 2.9678e6 / t**2 + 0.09911e3 / t + 0.244063) if t <= 7000 else (-2.0064e9 / t**3 + 1.9018e6 / t**2 + 0.24748e3 / t + 0.237040)
    y = -3 * x * x + 2.87 * x - 0.275
    m = 0.0241 + 0.2562 * x - 0.7341 * y
    m1, m2 = (-1.3515 - 1.7703 * x + 5.9114 * y) / m, (0.0300 - 31.4424 * x + 30.0717 * y) / m
    b = np.array([[float(v) for v in l.split(",")] for l in open(SRC / "CIE_illum_Dxx_comp.csv").read().split()])
    e = res(b[:, 0], b[:, 1] + m1 * b[:, 2] + m2 * b[:, 3])
    return e / np.interp(560, WL, e)


def light(spec):
    return daylight(spec[1]) if spec[0] == "D" else planck(spec[1])


XYZ_RGB = np.array([[0.412453, 0.357580, 0.180423], [0.212671, 0.715160, 0.072169], [0.019334, 0.119193, 0.950227]])
_c = (np.array([7034, -804, -1014, -4420, 12564, 2058, -851, 1994, 5758]).reshape(3, 3) / 1e4) @ XYZ_RGB
BASIS = _c / _c.sum(1, keepdims=True)               # a fixed, invertible mix of linear sRGB with no negative parts


def cmf():
    g = lambda m, a, b: np.exp(-0.5 * ((WL - m) / np.where(WL < m, a, b)) ** 2)        # Wyman, Sloan, Shirley 2013
    return np.array([1.056 * g(599.8, 37.9, 31) + 0.362 * g(442, 16, 26.7) - 0.065 * g(501.1, 20.4, 26.2),
                     0.821 * g(568.8, 46.9, 40.5) + 0.286 * g(530.9, 16.3, 31.1),
                     1.217 * g(437, 11.8, 36) + 0.681 * g(459, 26, 13.8)])


def sensitivities(e):
    """3 x wavelengths: what BASIS @ linear sRGB sees under light e, a flat grey giving 1, 1, 1"""
    m = (np.linalg.inv(XYZ_RGB) @ cmf()) * e
    return BASIS @ (m / m.sum(1, keepdims=True))


# ---------------- spectra
def usgs(chapters="VASCMOL"):
    """the measured spectra of the chosen chapters that cover 420..700 nm"""
    z = zipfile.ZipFile(SRC / "splib07a.zip")
    names = [n for n in z.namelist() if n.endswith(".txt")]
    load = lambda n: np.array(z.read(n).split(b"\n", 1)[1].split(), float)
    axes = {}
    for key in ("ASD", "BECK", "AVIRIS"):
        x = load(next(n for n in names if f"splib07a_Wavelengths_{key}" in n)) * 1000
        axes[len(x)] = x
    out = []
    for n in sorted(names):
        if not any(f"Chapter{c}_" in n for c in chapters) or "errorbars" in n:
            continue
        v = load(n)
        x = axes.get(len(v))
        if x is None:
            continue
        ok = (v > -1) & (x >= 340) & (x <= 900)
        if ok.sum() >= 20 and x[ok].min() <= 420 and x[ok].max() >= 700:
            out.append(np.clip(res(x[ok], v[ok]), 0, 1.2))
    return np.array(out)


def mixes(n, seed, a, b, white, power):
    """two measured paints or coatings mixed the subtractive way (weighted geometric mean), with some white: smooth
    reflectances of every colour, as pigment chips are, made of measurements free to use"""
    rng = np.random.default_rng(seed)
    a, b = np.maximum(a, 0.005), np.maximum(b, 0.005)
    i, j = rng.integers(0, len(a), n), rng.integers(0, len(b), n)
    w = rng.uniform(0.15, 0.85, n)[:, None]
    m = np.exp(w * np.log(a[i]) + (1 - w) * np.log(b[j]))
    wh = rng.uniform(0, white, n)[:, None] ** power
    return m * (1 - wh) + wh * 0.9


def skin():
    r = list(csv.reader(open(SRC / "nist_skin.csv", encoding="latin1")))
    h = next(i for i, row in enumerate(r) if row[0].startswith("Wavelength"))
    cols = [c for c, s in enumerate(r[h]) if s.strip() == "Average"]
    rows = [row for row in r[h + 1:] if row[0].strip()]
    x = np.array([float(row[0]) for row in rows])
    return np.array([res(x, np.array([float(row[c]) for row in rows])) for c in cols])


def skies():
    s = np.load(K / "filters-reference/data/sky.npz", allow_pickle=True)
    d55 = daylight(5503)
    out = [res(s["wl"], e) / d55 for e in s["E"]]
    out += [daylight(t) / d55 for t in (7500, 9000, 11000, 14000, 18000, 25000)] + [(WL / 550) ** -p for p in (1, 2, 3, 4)]
    return np.array([r * 0.25 / np.mean(r[(WL > 500) & (WL < 600)]) for r in out])


def library():
    """what a colour may be: measured reflectances, skin three times over, sky light, greys, and mixes of the measured
    paints (chosen by measuring against spectra that are not here: knowledge/filters-benchmark/coredata/libs*.py)"""
    paint = usgs("AC")
    c = paint @ sensitivities(daylight(5503)).T
    d = np.abs(c / c.sum(1)[:, None] - 1 / 3).sum(1)
    vivid = paint[d > np.percentile(d, 50)]
    s = skin()
    return np.vstack([usgs(), s, s, s, skies(), np.outer([0.03, 0.09, 0.18, 0.36, 0.72], np.ones_like(WL)),
                      mixes(4000, 3, vivid, paint, 0.9, 1), mixes(2000, 5, paint, paint, 0.6, 2)])


# ---------------- films and filters
def films():
    return json.loads((HERE / "filter_films.json").read_text())


def sensitivity(f):
    """per unit energy, 380..720 nm"""
    x, y = np.array(f["nm"], float), np.array(f["log10"], float)
    if f["kind"] == "wedge-2850K":
        slope = min((y[-1] - y[-3]) / (x[-1] - x[-3]), -0.02)       # the falling flank goes on
        h = np.where(WL > x[-1], y[-1] + slope * (WL - x[-1]), np.interp(WL, x, y))
        s = np.where(WL < x[0], 0, 10 ** h) / planck(2850) ** f.get("lamp_power", 0.42)
    else:                                            # "log10": log sensitivity at equal energy
        s = np.where((WL < x[0]) | (WL > x[-1]), 0, 10 ** np.interp(WL, x, y))
    s = s / (1 + np.exp(-(WL - 385) / 7))
    return s / s.max()


def filters():
    curves = json.loads((K / "filters/curves.json").read_text())
    t = {}
    for brand in ("Kodak Wratten (B-3)", "Kodak Wratten 2"):     # the second wins where both exist
        for c in curves:
            if c["brand"] == brand:
                t[c["designation"]] = res(c["wavelength_nm"], c["transmittance"])
    return t


def collodion():
    """wet collodion, bromide/iodide 40/60 (Hertel et al. 1997, fig. 4), through an old glass lens cutting near 350 nm"""
    return res([380, 390, 400, 410, 420, 430, 440, 450, 460, 470, 480, 490, 500, 510],
               [1, 1.02, 1.05, 1.02, .89, .65, .35, .20, .12, .09, .07, .03, .01, 0]) / (1 + np.exp(-(WL - 350) / 6))


def functionals(s, e):
    """(1 + filters) x wavelengths: each sums to 1, so a flat grey reads its reflectance; row 0 is "no filter\""""
    t = filters()
    rows = [e * s] + [e * collodion() if f == "collodion" else e * s * t[f] for f in FILTERS]
    return np.array([r / r.sum() for r in rows])


# ---------------- the estimate
class Estimate:
    def __init__(self, lib, a):
        c = lib @ a.T
        keep = c.sum(1) > 0.02
        lib, c = lib[keep], c[keep]
        s = c.sum(1)
        self.a, self.q, self.s = a, c / s[:, None], lib / s[:, None]
        self.p = (self.s.T @ self.s / len(lib)) @ a.T
        self.p = self.p @ np.linalg.inv(a @ self.p)
        qr, qb = self.q[:, 0], self.q[:, 2]
        self.m = np.c_[np.ones_like(qr), qr, qb, qr * qr, qr * qb, qb * qb]
        self.s1, self.s2 = self.s * qr[:, None], self.s * qb[:, None]

    def spectra(self, q, h=H):
        """one spectrum (per unit of r + g + b) for each chromaticity q"""
        qr, qb = self.q[:, 0], self.q[:, 2]
        w = np.exp(-((q[:, 0][:, None] - qr[None]) ** 2 + (q[:, 2][:, None] - qb[None]) ** 2) / (2 * h * h)) + 2e-3 / 100
        w /= w.sum(1)[:, None]
        m, mean = w @ self.m, w @ self.s
        mr, mb = m[:, 1], m[:, 2]
        cov = np.empty((len(q), 2, 2))
        cov[:, 0, 0] = m[:, 3] - mr * mr + 1e-6
        cov[:, 0, 1] = cov[:, 1, 0] = m[:, 4] - mr * mb
        cov[:, 1, 1] = m[:, 5] - mb * mb + 1e-6
        cr, cb = w @ self.s1 - mean * mr[:, None], w @ self.s2 - mean * mb[:, None]
        z = np.linalg.solve(cov, np.c_[q[:, 0] - mr, q[:, 2] - mb][:, :, None])[:, :, 0]
        r = mean + cr * z[:, :1] + cb * z[:, 1:]
        for _ in range(30):                          # no negative reflectance, the three numbers exact
            r = np.maximum(r, 0)
            r = r + (q - r @ self.a.T) @ self.p.T
        return np.maximum(r, 0)

    def ratios(self, q, f, h=H):
        """log2(exposure with filter / without) for chromaticities q: len(q) x filters, a neutral grey exactly 0"""
        q = np.vstack([q, [1 / 3, 1 / 3, 1 / 3]])
        y = np.concatenate([self.spectra(q[i:i + 1000], h) @ f.T for i in range(0, len(q), 1000)])
        y = np.maximum(y, 1e-5)
        x = np.log2(y[:, 1:] / y[:, :1])
        return np.clip(x[:-1] - x[-1], *RANGE)


def ratio(rgb, filter, kelvin, film="hp5", about=None, tables=None):
    """What the core does, from the two files (the reference for its tests): rgb (n x 3) linear sRGB after the exposure,
    balanced to the light of `kelvin`; returns the number that multiplies all three channels."""
    about = about or json.loads((DATA / "filters.json").read_text())
    if tables is None:
        tables = np.fromfile(DATA / "filters.bin", "<i2").reshape(len(about["groups"]), len(about["lights"]), about["n"], about["n"], len(about["filters"]))
    c = np.maximum(np.atleast_2d(rgb) @ np.array(about["basis"]).T, 0) + about["dark"]
    q = c / c.sum(1)[:, None]
    g = about["groups"].index(about["films"][film])
    f = [x["key"] for x in about["filters"]].index(filter)
    m = [1e6 / l["kelvin"] for l in about["lights"]]                              # falling
    t = min(max(1e6 / kelvin, m[-1]), m[0])
    i = next(i for i in range(len(m) - 1) if m[i] >= t >= m[i + 1])
    w = (m[i] - t) / (m[i] - m[i + 1])
    d = [about["domain"][k] for k in ("u_min", "u_max", "v_min", "v_max")]
    x = (1 - w) * lookup(tables[g, i] / about["scale"], d, q)[:, f] + w * lookup(tables[g, i + 1] / about["scale"], d, q)[:, f]
    return 2.0 ** x


def nodes(domain, n):
    """chromaticities of the table's nodes, row = red share u, column = blue share v"""
    u = np.linspace(domain[0], domain[1], n)
    v = np.linspace(domain[2], domain[3], n)
    u, v = (a.ravel() for a in np.meshgrid(u, v, indexing="ij"))
    over = np.maximum(u + v, 1.0)
    u, v = u / over, v / over
    return np.c_[u, 1 - u - v, v]


def domain_of(est):
    """the box the measured colours fill, with a margin"""
    u, v = est.q[:, 0], est.q[:, 2]
    r = lambda x: (max(0.0, float(np.floor((x.min() - 0.01) * 50) / 50)), min(1.0, float(np.ceil((x.max() + 0.01) * 50) / 50)))
    return r(u) + r(v)


def lookup(table, domain, q):
    n = table.shape[0]
    x = np.clip((q[:, 0] - domain[0]) / (domain[1] - domain[0]), 0, 1) * (n - 1)
    y = np.clip((q[:, 2] - domain[2]) / (domain[3] - domain[2]), 0, 1) * (n - 1)
    i, j = np.minimum(x.astype(int), n - 2), np.minimum(y.astype(int), n - 2)
    fx, fy = (x - i)[:, None], (y - j)[:, None]
    return (table[i, j] * (1 - fx) * (1 - fy) + table[i + 1, j] * fx * (1 - fy)
            + table[i, j + 1] * (1 - fx) * fy + table[i + 1, j + 1] * fx * fy)


_G = {}


def _one(name):
    """every group's table under one light: the spectra depend on the light alone"""
    e = light(LIGHTS[name])
    est = Estimate(_G["lib"], sensitivities(e))
    q = np.vstack([nodes(_G["domain"], N), [1 / 3, 1 / 3, 1 / 3]])
    r = np.concatenate([est.spectra(q[i:i + 1000]) for i in range(0, len(q), 1000)])
    out = []
    for group in _G["groups"]:
        y = np.maximum(r @ functionals(sensitivity(_G["films"][group]), e).T, 1e-5)
        x = np.log2(y[:, 1:] / y[:, :1])
        out.append(np.clip(x[:-1] - x[-1], *RANGE).reshape(N, N, len(FILTERS)))
    return np.array(out)


# for showing only; the calculation does not use them
FACTORS = {"8": (2, "KODAK Tri-X (F-9) and the makers' general figure, daylight; the median of KODAK's film sheets is lower, 1.5"),
           "15": (2.5, "KODAK Tri-X (F-9) and the makers' general figure, daylight; the median of KODAK's film sheets is lower, 2"),
           "21": (4, "the makers' general figure; Fujifilm Neopan Acros AF3-095E, daylight"),
           "25": (8, "KODAK film sheets, daylight"),
           "11": (4, "KODAK Tri-X (F-9) and the makers' general figure, daylight; the median of KODAK's film sheets is lower, 3"),
           "58": (6, "KODAK film sheets, daylight, median"),
           "47": (8, "KODAK film sheets, daylight, median"),
           "collodion": (1, "not a filter; no factor")}
NAMES = {"8": "yellow", "15": "deep yellow", "21": "orange", "25": "red", "11": "yellow-green", "58": "green",
         "47": "blue", "collodion": "wet collodion"}


def main():
    _G["lib"] = library()
    j = films()
    _G["films"] = j["films"]
    groups = list(j["groups_of_films"])                   # each named by the film whose curve its table is made with
    a, b = (domain_of(Estimate(_G["lib"], sensitivities(light(LIGHTS[k])))) for k in ("2850", "7500"))
    _G["domain"] = (min(a[0], b[0]), max(a[1], b[1]), min(a[2], b[2]), max(a[3], b[3]))
    _G["groups"] = groups
    with get_context("fork").Pool(len(LIGHTS)) as pool:
        tables = np.stack(pool.map(_one, list(LIGHTS)), axis=1)      # group, light, u, v, filter
    raw = np.clip(np.round(tables * SCALE), -32768, 32767).astype("<i2").tobytes()
    (DATA / "filters.bin").write_bytes(raw)
    about = {"format": 1, "table": "filters.bin", "type": "int16 little-endian", "scale": SCALE,
             "value": "log2(exposure with filter / without)", "order": "group, light, u, v, filter",
             "n": N, "dark": DARK, "range": list(RANGE), "domain": {"u_min": _G["domain"][0], "u_max": _G["domain"][1], "v_min": _G["domain"][2], "v_max": _G["domain"][3]},
             "basis": [[round(float(v), 8) for v in row] for row in BASIS],
             "lights": [{"key": k, "kelvin": v[1]} for k, v in LIGHTS.items()], "groups": groups,
             "films": {f: g for g, v in j["groups_of_films"].items() for f in v},
             "filters": [{"key": f, "name": NAMES[f], "factor": FACTORS[f][0], "factor_source": FACTORS[f][1]} for f in FILTERS]}
    (DATA / "filters.json").write_text(json.dumps(about, indent=1) + "\n")
    print("filters.bin", len(raw), "bytes,", len(groups), "group(s), domain", _G["domain"])


if __name__ == "__main__":
    main()
