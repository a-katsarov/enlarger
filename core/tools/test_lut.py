# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
"""Own LUTs through python/darkroom.py (tools/test_host.sh runs it, on every system): lut_check(), load_lut() and a
develop() with a .cube in place of the film's table; own profiles, papers, colour filters, and the grain of a film's layers.

    MFDEV_LIB=core/build/host/libmfdev.so python core/tools/test_lut.py TMP_DIR
"""
import base64
import json
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "python"))
import darkroom  # noqa: E402

passed = failed = 0


def check(cond, what):
    global passed, failed
    if cond:
        passed += 1
    else:
        failed += 1
        print(f"FAIL {what}")


def write(path, text):
    Path(path).write_text(text)
    return str(path)


def table_cube(film):
    """The film's own table as a .cube over the Cineon code (input cineon)."""
    raw = Path(darkroom.table_path(film)).read_bytes()[8:]
    v = np.frombuffer(raw, np.uint8).reshape(-1, 3) / 255.0
    return "LUT_3D_SIZE 33\n" + "".join(f"{r:.9g} {g:.9g} {b:.9g}\n" for r, g, b in v)


def _rgb_to_xyz(xy):
    p = np.array([[x / y, 1.0, (1 - x - y) / y] for x, y in xy[:3]]).T
    xw, yw = xy[3]
    s = np.linalg.solve(p, np.array([xw / yw, 1.0, (1 - xw - yw) / yw]))
    return p * s


XY_709 = ((0.64, 0.33), (0.30, 0.60), (0.15, 0.06), (0.3127, 0.3290))
# ARRI's own matrix: linear ALEXA Wide Gamut RGB into ITU Rec. 709 RGB ("ALEXA Log C Curve - Usage in VFX")
AWG_TO_709 = np.array([[1.617523, -0.537287, -0.080237], [-0.070573, 1.334613, -0.26404],
                       [-0.021102, -0.226954, 1.248056]])
# S-Gamut3.Cine's primaries (Sony's technical summary)
SG3C_TO_709 = np.linalg.solve(_rgb_to_xyz(XY_709), _rgb_to_xyz(((0.766, 0.275), (0.225, 0.800), (0.089, -0.087),
                                                                (0.3127, 0.3290))))


def _srgb(x):
    x = np.clip(x, 0, 1)
    return np.where(x <= 0.0031308, 12.92 * x, 1.055 * np.power(x, 1 / 2.4) - 0.055)


def _grid(n):
    g = np.linspace(0, 1, n)
    b, gg, r = np.meshgrid(g, g, g, indexing="ij")
    return np.stack([r, gg, b], -1).reshape(-1, 3)    # red fastest


def _cube(rgb):
    n = round(len(rgb) ** (1 / 3))
    return f"LUT_3D_SIZE {n}\n" + "".join(f"{r:.8f} {g:.8f} {b:.8f}\n" for r, g, b in rgb)


def logc3_to_srgb_cube(n):
    t = _grid(n)
    cut, a, b, c, d, e, f = 0.010591, 5.555556, 0.052272, 0.247190, 0.385537, 5.367655, 0.092809
    lin = np.where(t > e * cut + f, (10 ** ((t - d) / c) - b) / a, (t - f) / e)
    return _cube(_srgb(lin @ AWG_TO_709.T))


def slog3_to_srgb_cube(n):
    t = _grid(n) * 1023
    lin = np.where(t >= 171.2102946929, 10 ** ((t - 420) / 261.5) * 0.19 - 0.01, (t - 95) * 0.01125 / (171.2102946929 - 95))
    return _cube(_srgb(lin @ SG3C_TO_709.T))


# grain_sample() as it is on Linux x86-64 (after a change to the grain, or to a step before it, --grain-sample prints it)
GRAIN_SAMPLE = """
EBQPEg8PCxEXFRkiIS0zQkVPRW52b4iJiaG5lLTBo8PUvs7Ww87X0djY0tbX1tnZDQ4SExMdFhcbEh8YKi45NktORF5uYn6GgaC4obXDq8fHusfTwdLS0NXTz9bV1djXDwwNDg0REA8QFBgkICovSEtFV2FpfIWDkJ2jo7O8sLjKusjPys7Zz9fYztjYz9jZDQsRDxAQHBgoGR4VLCwmSkZDTWRzgoiSipCiprLDuLm8wMbK1NTX0tXZ09jZ2NjXDxENEhENEg4VFBUYOTUoS0piZF1VfoeJlZekqq2qvsC4xMbMyc7U1NbX1tnY19raDA0RFBQQDxMQKBsTPDAoWVA+ZmBOeXyBrJ2eqq6ovbzDxMPE0NDU0tTX2NbY2NnZDg4ZFBEVFhkSIRUVOSclUUBAdlpfgnp1n5CbtrCqxMfIzMrG0dDF1dTT2NTW19jZFBEQDxAMFQ8QHBoXMCorVkBEWGhnjYFtnJ2Ot7Cew726z8zM1NDI2dPS2NfR2dfXEQ8NDxMhHRYXLhwXPSocYUQ2e1NYf3hxq5+Wt6yWxb2y0ci919LL2tbR2tbU2dbXFA4ODQ4VGBELGhcYOSkZYD8we2FDgXppq5qNtqaNx8Cv1MO618241tHK2tfK2NbVDg4LFQ4WHBUXJhUOQCwibkMueWlUmndosZOFup+Yzren0sO52dLL2dPL2NXJ2tbKDQ4SEA8OHg0LJhoSSDUiU0gtgFtClndfs5qGvqaOz76n1r+528671tLB2tTM2tfR
"""


def grain_sample(film, table):
    """A 16 x 12 sample of a small print with the grain of Portra 400's layers: every tenth pixel of a crop of a
    20 MP frame, dark to light across, warm above and cool below. Plain arithmetic makes the picture, the same on
    every system."""
    y, x = np.mgrid[0:120, 0:160].astype(np.float32)
    grey = 0.004 + (x / 160) * (x / 160) * (x / 160)
    lin = np.stack([grey * (0.7 + y / 200), grey, grey * (1.3 - y / 200)], -1).astype(np.float32)
    a, _ = darkroom.develop("frame", film, table, seed=11, linear_image=(lin, {"clip": 1.0}), frame=(5472, 3648, 2500, 1700))
    return a[5::10, 5::10]


def main(tmp):
    tmp = Path(tmp)
    check(darkroom.LUT_INPUTS == ("logc3", "slog3", "slog3sg3", "cineon", "rec709", "srgb", "linear"),
          f"inputs {darkroom.LUT_INPUTS}")

    bad = write(tmp / "bad.cube", "LUT_3D_SIZE 2\n0 0 0\n1 1\n")
    try:
        darkroom.lut_check(bad)
        check(False, "a bad .cube was taken")
    except darkroom.LutError as e:
        check(e.code == "number" and e.line == 3, f"bad: {e.code} {e.line} {e}")
    try:
        darkroom.load_lut(bad, "slog3")
        check(False, "load_lut took a bad .cube")
    except darkroom.LutError as e:
        check(e.code == "number", f"load_lut: {e.code}")

    ident = write(tmp / "ident.cube", 'TITLE "Identity"\nLUT_3D_SIZE 2\n' + "".join(
        f"{r} {g} {b}\n" for b in (0, 1) for g in (0, 1) for r in (0, 1)))
    info = darkroom.lut_check(ident, "srgb")
    check(info == {"title": "Identity", "kind": "3d", "size": 2, "domain_min": [0, 0, 0], "domain_max": [1, 1, 1],
                   "bytes": 96 + 431244}, f"info {info}")
    try:
        darkroom.load_lut(ident, "srgb", max_size=1)
        check(False, "a LUT over the maximum was taken")
    except darkroom.LutError as e:
        check(e.code == "too_big", f"max_size: {e.code}")
    check(darkroom.load_lut(ident, "srgb", max_size=64).options()["lut_max_size"] == 64, "max_size option")
    try:
        darkroom.load_lut(ident, "vlog")
        check(False, "an unknown input was taken")
    except darkroom.LutError as e:
        check(e.code == "input", f"input: {e.code}")
    lut = darkroom.load_lut(ident, "SRGB")
    check(lut.options() == {"lut": ident, "lut_input": "srgb"}, f"options {lut.options()}")

    # a frame developed with the .cube of the film's own table comes out as with the table
    films = json.loads((darkroom.DATA / "films.json").read_text())["films"]
    d = next(f for f in films if f["key"] == "portra400")
    film = darkroom.Film.of(d)
    own = darkroom.load_lut(write(tmp / "portra400.cube", table_cube(d)), "cineon")
    rng = np.random.default_rng(3)
    h, w = 120, 180
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    lin = np.stack([0.02 + 0.5 * xx / w, 0.02 + 0.4 * yy / h, 0.05 + 0.2 * (xx + yy) / (w + h)], -1).astype(np.float32)
    lin += rng.random(lin.shape, dtype=np.float32) * 0.01
    info = {"clip": 1.0, "wb": (2.0, 1.0, 1.5), "has_wb": True, "black": 2048.0, "white": 15000.0}
    a, ia = darkroom.develop("frame", film, darkroom.load_table(darkroom.table_path(d)), seed=4, linear_image=(lin, info))
    b, ib = darkroom.develop("frame", film, own, seed=4, linear_image=(lin, info))
    diff = np.abs(a.astype(int) - b.astype(int))
    check(diff.max() <= 1 and (diff > 0).mean() < 0.001, f"own table: max {diff.max()}, share {(diff > 0).mean():.5f}")
    check(ia["ev"] == ib["ev"], "the scanner's ev")
    # an identity on sRGB input: the light shown as it is, the grain still the film's
    c, _ = darkroom.develop("frame", film, lut, seed=4, linear_image=(lin, info))
    check(c.shape == a.shape and np.abs(c.astype(int) - a.astype(int)).mean() > 2, "the identity differs from the film")
    # a .cube that undoes LogC3 / S-Log3 (and their primaries) into sRGB prints as the identity
    # on sRGB input does: the encodings and primaries in the core match the ones written here. Without
    # grain: a strong grain moves single pixels by more than the encodings do
    bare = darkroom.Film.of(dict(d, grain=0.0))
    c0, _ = darkroom.develop("frame", bare, lut, seed=4, linear_image=(lin, info))
    for name, cube in (("logc3", logc3_to_srgb_cube(33)), ("slog3", slog3_to_srgb_cube(33))):
        lc = darkroom.load_lut(write(tmp / f"{name}.cube", cube), name)
        e, _ = darkroom.develop("frame", bare, lc, seed=4, linear_image=(lin, info))
        dd = np.abs(e.astype(int) - c0.astype(int))
        check(dd.mean() < 0.5 and dd.max() <= 6, f"{name} round trip: mean {dd.mean():.3f}, max {dd.max()}")
        print(f"{name} .cube undone into sRGB vs the sRGB identity: mean {dd.mean():.3f} levels, max {dd.max()}")
    # own profiles: nothing given is the base film exactly; no grain is grain_amount 0
    table = darkroom.load_table(darkroom.table_path(d))
    # the grain of the layers is the same on every system. The arithmetic is (no fused multiply-add, core/CMakeLists.txt),
    # but exp, log, erfc and cos are each system's own and may differ in the last bit, on ARM too: a value on the edge
    # between two levels may then fall to the other side, one level away
    was = np.frombuffer(base64.b64decode(GRAIN_SAMPLE), np.uint8).reshape(12, 16, 3).astype(int)
    now = grain_sample(film, table).astype(int)
    diff = np.abs(now - was)
    check(diff.max() <= 1 and (diff > 0).mean() < 0.01, f"the grain is not as on Linux x86-64: max {diff.max()}, share {(diff > 0).mean():.4f}")
    # a black-and-white .cube on a colour film: the grain is neutral too, and as strong in brightness
    luma = np.array([0.2126, 0.7152, 0.0722])
    grey = np.repeat((np.frombuffer(Path(darkroom.table_path(d)).read_bytes()[8:], np.uint8).reshape(-1, 3) / 255.0 @ luma)[:, None], 3, 1)
    bw = darkroom.load_lut(write(tmp / "bw.cube", _cube(grey)), "cineon")
    even, crop = np.full((200, 200, 3), 0.18, np.float32), (5472, 3648, 2500, 1700)
    sd = {}
    for name, t in (("film", table), ("bw", bw)):
        m, n = (darkroom.develop("frame", film, darkroom.Profile(t, no_grain=off), seed=4, linear_image=(even, info), frame=crop)[0].astype(int)
                for off in (False, True))
        sd[name] = ((m - n) @ luma).std(), (m[..., 0] - m[..., 1]).std(), (m[..., 2] - m[..., 1]).std()
    check(sd["film"][1] > 6 and sd["bw"][1] == sd["bw"][2] == 0 and abs(sd["bw"][0] / sd["film"][0] - 1) < 0.03,
          f"a black-and-white LUT (brightness, red-green, blue-green): {np.round(sd['bw'], 2)}, the film {np.round(sd['film'], 2)}")
    p0, _ = darkroom.develop("frame", film, darkroom.Profile(table), seed=4, linear_image=(lin, info))
    check(np.array_equal(p0, a), "an empty profile is the film")
    g0, _ = darkroom.develop("frame", film, darkroom.Profile(table, grain_amount=0), seed=4, linear_image=(lin, info))
    ng, _ = darkroom.develop("frame", film, darkroom.Profile(table, no_grain=True), seed=4, linear_image=(lin, info))
    check(np.array_equal(g0, ng) and not np.array_equal(ng, a), "no grain")
    gs, _ = darkroom.develop("frame", film, darkroom.Profile(own, grain_size=2.0, halation=0.5), seed=4, linear_image=(lin, info))
    check(not np.array_equal(gs, b), "a profile on an own LUT changes the print")
    for bad in ({"grain_size": 0.1}, {"kelvin": 20000}, {"softness": -1}, {"sharpness": 1}):
        try:
            darkroom.Profile(table, **bad)
            check(False, f"taken: {bad}")
        except ValueError:
            check(True, "")
    check(darkroom.Profile(table, film_wb=True).kelvin(d) == 5500 and darkroom.Profile(table, kelvin=3200).kelvin(d) == 3200
          and darkroom.Profile(table).kelvin(d) is None, "kelvin")
    check(darkroom.PROFILE_LIMITS["kelvin"] == [2000, 12000], f"limits {darkroom.PROFILE_LIMITS}")
    # another photographic paper: the reference changes nothing, another one does; the tones for the apps' choice
    ref = {p["kind"]: p["key"] for p in darkroom.papers() if p.get("reference")}
    check(ref == {"bw": "ilford-multigrade-iv-rc", "colour": "kodak-portra-endura"}, f"references {ref}")
    on, _ = darkroom.develop("frame", film, darkroom.Profile(table, paper=ref["colour"]), seed=4, linear_image=(lin, info))
    check(np.array_equal(on, a), "the film's own paper is the film")
    on, _ = darkroom.develop("frame", film, darkroom.Profile(table, paper="kodak-endura-premier"), seed=4, linear_image=(lin, info))
    tones = np.array(darkroom.paper_tones(d)["kodak-endura-premier"])
    shown = np.stack([tones[c][a[..., c]] for c in range(3)], -1)
    check(np.abs(on - a.astype(float)).mean() > 2 and np.abs(on - shown).mean() < 1.5,
          f"another paper: {np.abs(on - a.astype(float)).mean():.2f} from the film's own, {np.abs(on - shown).mean():.2f} from its tones")
    on, _ = darkroom.develop("frame", film, darkroom.Profile(own, paper="kodak-supra-endura"), seed=4, linear_image=(lin, info))
    check(not np.array_equal(on, b), "a paper on an own LUT")
    try:
        darkroom.develop("frame", film, darkroom.Profile(table, paper="kodak-azo"), seed=4, linear_image=(lin, info))
        check(False, "a black-and-white paper for a colour film")
    except RuntimeError as e:
        check("not for this kind of film" in str(e), str(e))
    # a colour filter before a black-and-white film: none changes nothing, nor does any on a colour film
    dm = next(f for f in films if f["key"] == "hp5")
    mono, bwt = darkroom.Film.of(dm), darkroom.load_table(darkroom.table_path(dm))
    have = darkroom.filters(dm)
    check([(f["key"], f["number"]) for f in have][:4] == [("8", "8"), ("15", "15"), ("21", "21"), ("25", "25")]
          and have[-1]["key"] == "collodion" and have[-1]["number"] == "" and all(f["name"] and f["factor"] >= 1 for f in have), f"filters {have}")
    check(darkroom.filters(film) == [], "filters for a colour film")
    dev = lambda f, t, **k: darkroom.develop("frame", f, darkroom.Profile(t, **k), seed=4, linear_image=(lin, info))
    m0, i0 = dev(mono, bwt)
    check(np.array_equal(m0, dev(mono, bwt, filter="none")[0]) and np.array_equal(m0, dev(mono, bwt, filter=None)[0]), "no filter is the film")
    check(np.array_equal(a, dev(film, table, filter="25")[0]), "a filter on a colour film")
    m1, i1 = dev(mono, bwt, filter="25")
    m2, _ = dev(mono, bwt, filter="25", paper="kodak-ektalure")
    check(np.abs(m1.astype(int) - m0).mean() > 2 and i1["ev"] == i0["ev"] and not np.array_equal(m1, m2), "red, and on a paper")
    try:
        dev(mono, bwt, filter="26")
        check(False, "a filter that is not there")
    except RuntimeError as e:
        check("no filter 26" in str(e), str(e))
    print(f"test_lut.py: {passed} passed, {failed} failed")
    return 1 if failed else 0


def print_grain_sample():
    d = next(f for f in json.loads((darkroom.DATA / "films.json").read_text())["films"] if f["key"] == "portra400")
    a = grain_sample(darkroom.Film.of(d), darkroom.load_table(darkroom.table_path(d)))
    print(base64.encodebytes(a.tobytes()).decode().replace("\n", "").strip())


if __name__ == "__main__":
    if sys.argv[1:] == ["--grain-sample"]:
        sys.exit(print_grain_sample())
    sys.exit(main(sys.argv[1] if len(sys.argv) > 1 else "/tmp"))
