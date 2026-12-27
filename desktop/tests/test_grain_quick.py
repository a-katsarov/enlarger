# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
"""filmcheck/grain/quick.py on made-up scans: the film's side is measured once and again only when the groups or the places
change; the same grain passes and grain made bad on purpose fails; one vote a photographer. No real scan and no RAW is read.
Needs scipy, which the rest of the desktop does not: skipped without it."""
import json
import os
import sys
import tempfile
from pathlib import Path

import pytest

pytest.importorskip("scipy")
_tmp = tempfile.TemporaryDirectory()
os.environ.setdefault("MF_GRAIN_RUN", _tmp.name)                 # before common makes its folder in the repository
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "filmcheck" / "grain"))
import numpy as np  # noqa: E402
import quick as Q  # noqa: E402
from PIL import Image  # noqa: E402
from scipy.ndimage import gaussian_filter  # noqa: E402

BLACK, WHITE = 8.0, 243.0
LEVELS = {"near black": 28, "shadow": 65, "mid": 112, "light": 168, "near white": 215}
FILM, MM, SIDE = "portra400", 14.0, 130
NATIVE = 152.0


def grain(rng, shape, ppm, strength=6.0, um=10.0, colour=4.0):
    """noise of the same size and strength on the film whatever the pixels: grey, and some of each colour's own"""
    s = um * ppm / 1000
    one = lambda: gaussian_filter(rng.normal(size=shape), s) * 2 * np.sqrt(np.pi) * s
    return np.stack([one() * colour for _ in range(3)], -1) + (one() * strength)[..., None]


def scan(path, seed, ppm, contrast=1.0, quality=None, strength=6.0):
    """five even bands of the five tones, as a photographer's scan with its own pixels and contrast"""
    w, h = round(MM * ppm), round(2.6 * ppm)
    a = np.repeat(np.repeat(np.array(list(LEVELS.values()), float), w // 5 + 1)[:w][None], h, 0)[..., None]
    a = a + grain(np.random.default_rng(seed), (h, w), ppm, strength)
    a = 12 + (a - BLACK) / contrast
    im = Image.fromarray(np.clip(a + .5, 0, 255).astype(np.uint8))
    im.save(path, **({} if quality is None else dict(quality=quality, subsampling=0)))
    return dict(mm=MM, black=12.0, z=contrast)


@pytest.fixture(scope="module")
def scans(tmp_path_factory):
    """four photographers, one of them with two scans"""
    folder, files, groups, places = tmp_path_factory.mktemp("scans"), {}, {}, []
    every = [f"{a}-{b}" for a, b in zip(Q.RAW_ZONES, Q.RAW_ZONES[1:])]
    for i, (who, ppm, contrast, quality, strength) in enumerate((("Ann", 100, 1.0, None, 6.0), ("Ann", 150, 1.05, None, 6.2), ("Bob", 120, .95, 97, 5.8),
                                                                  ("Eve", 170, 1.0, None, 6.4), ("Dan", 110, 1.1, 98, 5.6))):
        name = f"{i}_{who}.{'png' if quality is None else 'jpg'}"
        files[str(i)] = scan(folder / name, i, ppm, contrast, quality, strength)
        groups[name] = dict(id=str(i), author=who, group="clean", use=dict(grey_strength_and_size=every, grey_spectrum=every, colour_strength=True,
                                                                          red_green_patch_size=True, blue_yellow_patch_size=True))
        places += [[str(i), round((k + .5) * MM / 5 * Q.PPM - SIDE / 2), 40] for k in range(5)]
    return dict(folder=folder, groups=dict(files=groups), places=dict(side=SIDE, print=[BLACK, WHITE], groups=["groups.json"], files=files, places=places))


@pytest.fixture
def film(scans, tmp_path, monkeypatch):
    """the profile's folder of those scans; ours is made up too: no core, no test wall"""
    base = tmp_path / FILM
    base.mkdir()
    (base / "folder.txt").write_text(str(scans["folder"]))
    (base / "groups.json").write_text(json.dumps(scans["groups"]))
    (base / "places.json").write_text(json.dumps(scans["places"]))

    def patch(_, tone, seed, spoil=None):
        size = Q.CROP * 4 // 3 if spoil == "finer" else Q.CROP
        g = grain(np.random.default_rng(100 + (seed or 0)), (size, size), NATIVE) if seed else np.zeros((size, size, 3))
        g = Q.spoiled(spoil, g) if spoil else g
        return np.clip(tone + g + .5, 0, 255).astype(np.uint8).astype(np.float32)
    monkeypatch.setattr(Q, "PROFILES", tmp_path)
    monkeypatch.setattr(Q, "CROP", 440)
    monkeypatch.setattr(Q, "patch", patch)
    monkeypatch.setattr(Q, "expose", lambda bare, tone: tone)
    monkeypatch.setattr(Q, "wall", lambda: (np.empty((1, round(NATIVE * 36), 0)), {}))
    return base


def edit(path, change):
    d = json.loads(path.read_text())
    change(d)
    path.write_text(json.dumps(d))


def test_the_film_is_measured_once(film):
    R, new = Q.reference(FILM)
    assert new and len(R["places"]) == 25 and set(R["tones"]) == set(LEVELS)
    for z, c in R["cells"]["strength"].items():                  # what was put in, whatever the scan's pixels and contrast
        assert set(c["by_author"]) == {"Ann", "Bob", "Eve", "Dan"} and len(c["places"]) == 5
        assert abs(np.log(c["film"] / np.hypot(6.0, 4.0 * np.sqrt((Q.LUMA ** 2).sum())))) < .12, z
        assert abs(R["tones"][z] - LEVELS[z]) < 2
    stamp = (film / "reference.json").stat().st_mtime_ns
    assert Q.reference(FILM)[1] is False and (film / "reference.json").stat().st_mtime_ns == stamp
    edit(film / "places.json", lambda d: d["places"].pop())      # a place refused
    R, new = Q.reference(FILM)
    assert new and len(R["places"]) == 24
    edit(film / "groups.json", lambda d: d["files"]["3_Eve.png"].update(group="bad"))          # a scan found bad
    R, new = Q.reference(FILM)
    assert new and "Eve" not in R["cells"]["strength"]["mid"]["by_author"]


def test_good_grain_passes_and_bad_grain_fails(film):
    said = {}
    for how in (None, *Q.SPOIL):
        R, out = Q.check(FILM, None, spoil=how, quiet=True)
        said[how] = " ".join(Q.failures(out[0][1], R))
        for w, (tone, every) in out[0][2].items():               # our own error stays under a third of what is allowed
            assert not Q.WHAT[w][2] or every < R["allowed"][w] / 3, (how, w)
    assert said[None] == ""
    assert "strength over all" in said["weaker"] and "size over all" not in said["weaker"]
    assert "size over all" in said["finer"] and "strength over all" not in said["finer"]
    for how in ("less-colour", "more-colour"):
        assert "colour over all" in said[how] and "strength" not in said[how] and "size" not in said[how]


def test_too_few_photographers_is_not_a_pass(film):
    edit(film / "groups.json", lambda d: [f.update(group="unclear") for f in d["files"].values() if f["author"] in ("Eve", "Dan")])
    R, out = Q.check(FILM, None, quiet=True)
    assert "strength not judged: under 3 photographers in every tone" in Q.failures(out[0][1], R)


def test_what_a_scan_may_not_be_used_for(film):
    edit(film / "groups.json", lambda d: d["files"]["2_Bob.jpg"]["use"].update(colour_strength=False, grey_strength_and_size=["90-130"], grey_spectrum=[]))
    cells = Q.reference(FILM)[0]["cells"]
    assert all("Bob" not in c["by_author"] for w in ("form", "colour", "red-green", "blue-yellow") for c in cells[w].values())
    assert [z for z, c in cells["strength"].items() if "Bob" in c["by_author"]] == ["mid"]


def test_one_vote_a_photographer():
    many = [("Ann", str(f), 10.0) for f in range(9) for _ in range(5)]
    assert Q.votes([*many, ("Bob", "x", 2.0), ("Bob", "x", 4.0), ("Bob", "y", 5.0), ("Bob", "y", float("nan"))]) == {"Ann": 10.0, "Bob": 4.0}
