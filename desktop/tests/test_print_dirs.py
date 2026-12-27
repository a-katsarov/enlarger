# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
"""The folders of a roll's prints (develop.py print_tag, print_dirs, plan_prints; gui_api.py's scan and sources.py):
another film or the same film again never writes over the prints already there. The rules' cases are in
print_dirs.json, shared with the window's and the phone's tests; the runs are on a fake core (fake_core.py)."""
import json
import os
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import pytest

import fake_core

develop = fake_core.import_develop()
import gui_api  # noqa: E402
import sources  # noqa: E402
from fakes import FILM_LIST, print_jpeg  # noqa: E402

CASES = json.loads((Path(__file__).parent / "print_dirs.json").read_text())
ROLL = "001-2026-12-05"


@pytest.fixture
def core(monkeypatch):
    m = fake_core.fake_darkroom()
    monkeypatch.setattr(develop, "darkroom", m)
    monkeypatch.setattr(develop, "make_pool", lambda jobs, threads: ThreadPoolExecutor(1))
    monkeypatch.setattr(develop, "find_cards", lambda: [])
    monkeypatch.setattr(sources, "find_cards", lambda: [])
    return m


def run(capsys, *args):
    code = develop.main(["--json", *map(str, args)])
    return code, [json.loads(x) for x in capsys.readouterr().out.splitlines() if x.strip()]


def tree(d):
    """Every print under d, by its path from there."""
    return sorted(str(p.relative_to(d)) for p in Path(d).rglob("*.jpg"))


def test_the_film_a_print_names():
    films = [{"key": "portra160", "brand": "KODAK", "name": "Portra 160"}, {"key": "portra160nc", "brand": "KODAK", "name": "Portra 160NC"},
             {"key": "hp5", "brand": "ILFORD", "name": "HP5 Plus"}]
    named = lambda desc: develop.film_by_title(desc, films)
    assert named("Enlarger, like ILFORD HP5 Plus") == "hp5"
    assert named("Enlarger, like ILFORD HP5 Plus on a paper like KODAK Ektalure") == "hp5"
    assert named("ILFORD HP5 Plus") == "hp5"                      # up to 0.3.7
    assert named("Enlarger, like KODAK Portra 160NC") == "portra160nc" and named("KODAK Portra 160") == "portra160"
    assert named("KODAK Portra 160 on KODAK Endura Premier") == "portra160" and named("KODAK Portra 160 on a cloudy day") is None
    assert named("Soft") is None and named("") is None and named("Enlarger, like ") is None


# ------------------------------------------------------------------ the rules

@pytest.mark.parametrize("c", CASES["tags"], ids=lambda c: c["tag"])
def test_tag(c):
    assert develop.print_tag(c["film"], c["profile"], paper=c.get("paper", ""), filter=c.get("filter", "")) == c["tag"]


@pytest.mark.parametrize("c", CASES["titles"], ids=lambda c: c["desc"])
def test_the_film_through_a_filter(c):
    assert develop.film_by_title(c["desc"], develop.load_films()[0]["films"]) == c["film"]


def test_the_window_gets_the_papers():
    import gui_api
    papers = gui_api.paper_list()
    assert [p["key"] for p in papers if p.get("reference")] == ["ilford-multigrade-iv-rc", "kodak-portra-endura"]
    for p in papers:
        assert len(p["paperWhite"]) == 7 and p["paperWhite"][0] == "#"
        assert set(p["box"]) == {"line1", "line2", "mark", "ground", "ink", "band", "band_ink"} and "curves" not in p
        assert p["box"]["mark"] == ("RA-4" if p["kind"] == "colour" else "FB" if "fibre" in p["surface"] else "RC")


def test_the_window_gets_the_filters_of_each_film(tmp_path):
    res = gui_api.scan(None, tmp_path)
    filters, films = res["filters"], {f["key"]: f["filters"] for f in res["films"]}
    assert [f["key"] for f in filters] == ["8", "15", "21", "25", "11", "58", "47", "collodion"]
    assert all(f["name"] and f["factor"] >= 1 for f in filters)
    assert films["hp5"] == [f["key"] for f in filters] and films["portra400"] == films["velvia50"] == []


def test_tag_of_a_lut_without_a_profile():
    assert develop.print_tag("portra400", None, "/x/My Look.cube") == "portra400_my_look"


@pytest.mark.parametrize("c", CASES["names"], ids=lambda c: c["name"])
def test_names(c):
    assert develop.parse_print_dir(c["roll"], c["name"]) == ((c["tag"], c["k"]) if c["tag"] else None)
    if c["tag"]:
        assert develop.print_dir_name(c["roll"], c["tag"], c["k"]) == c["name"]
        assert develop.is_contact_sheet(c["name"] + "-contact.jpg")


@pytest.mark.parametrize("mode", ["skip", "new", "replace"])
@pytest.mark.parametrize("c", CASES["plans"], ids=lambda c: c["about"])
def test_plan(c, mode, tmp_path):
    d = tmp_path / ROLL
    versions = []
    for v in c["versions"]:
        tag, k = develop.parse_print_dir(ROLL, v["dir"]) if v["dir"] else (v["tag"], 0)
        versions.append(develop.PrintDir(d / v["dir"], tag, k, set(v["names"])))
    got = develop.plan_prints(d, c["tag"], versions, c["frames"], mode, any_film=c.get("any_film", False))
    assert got == {n: d / x for n, x in c[mode].items()}


@pytest.mark.parametrize("c", CASES["shown"], ids=lambda c: c["about"])
def test_shown_while_nothing_is_chosen(c, tmp_path):
    d = tmp_path / ROLL
    versions = [develop.PrintDir(d / v["dir"], *develop.parse_print_dir(ROLL, v["dir"]), set(v["names"])) for v in c["versions"]]
    path, developed = sources.shown_print(d, versions, c["film"], c["frame"])
    assert developed == (c["dir"] is not None)
    assert path == d / (c["dir"] or f"{ROLL}-{c['film']}") / f"{c['frame']}.jpg"


# ------------------------------------------------------------------ runs

def test_another_film_and_the_same_again(core, tmp_path, capsys):
    card, out = fake_core.make_card(tmp_path / "card", frames=2), tmp_path / "out"
    d = out / ROLL
    assert run(capsys, "--card", card, "--out", out)[0] == 0
    assert tree(d) == [f"{ROLL}-portra400/IMG_0001.jpg", f"{ROLL}-portra400/IMG_0002.jpg"]
    first = {p: (d / p).stat().st_mtime_ns for p in tree(d)}
    # another film: no --force, nothing written over
    assert run(capsys, "--card", card, "--out", out, "--film", "hp5")[0] == 0
    assert tree(d / f"{ROLL}-hp5") == ["IMG_0001.jpg", "IMG_0002.jpg"]
    # the same film again, one frame, with its contact sheet
    code, ev = run(capsys, "--card", card, "--out", out, "--force", "--only", "IMG_0002", "--contact-sheet")
    assert code == 0
    assert tree(d / f"{ROLL}-portra400-2") == [f"{ROLL}-portra400-2-contact.jpg", "IMG_0002.jpg"]
    assert {p: (d / p).stat().st_mtime_ns for p in first} == first
    # and in place of the old print, when that is asked: the newest one of the frame
    core.calls.clear()
    assert run(capsys, "--card", card, "--out", out, "--replace")[0] == 0
    assert [str(Path(c["jpg"]).relative_to(d)) for c in core.calls] == [
        f"{ROLL}-portra400/IMG_0001.jpg", f"{ROLL}-portra400-2/IMG_0002.jpg"]


def test_an_own_profile_has_its_folder(core, tmp_path, capsys):
    card, out = fake_core.make_card(tmp_path / "card", frames=1), tmp_path / "out"
    run(capsys, "--card", card, "--out", out)
    run(capsys, "--card", card, "--out", out, "--film", "portra400", "--profile-name", "Топъл портрет")
    assert tree(out / ROLL) == [f"{ROLL}-portra400/IMG_0001.jpg", f"{ROLL}-portra400_топъл_портрет/IMG_0001.jpg"]


def test_a_roll_developed_only_as_another_film_is_not_developed_by_itself(core, tmp_path, capsys):
    card, out = fake_core.make_card(tmp_path / "card", frames=2), tmp_path / "out"
    run(capsys, "--card", card, "--out", out, "--film", "hp5")
    core.calls.clear()
    assert run(capsys, "--card", card, "--out", out)[0] == 0
    assert core.calls == []
    (r,) = gui_api.scan(card, out)["rolls"]
    assert [f["developed"] for f in r["frames"]] == [True, True]
    assert Path(r["frames"][0]["jpg"]).parent.name == f"{ROLL}-hp5"
    # its own film, asked for by name
    run(capsys, "--card", card, "--out", out, "--film", "portra400")
    (r,) = gui_api.scan(card, out)["rolls"]
    assert Path(r["frames"][0]["jpg"]).parent.name == f"{ROLL}-portra400"
    assert [(p["tag"], p["k"], p["names"]) for p in r["prints"]] == [
        ("hp5", 1, ["IMG_0001", "IMG_0002"]), ("portra400", 1, ["IMG_0001", "IMG_0002"])]


def test_the_kept_raws_are_shared(core, tmp_path, capsys):
    card, out = fake_core.make_card(tmp_path / "card", frames=2), tmp_path / "out"
    run(capsys, "--card", card, "--out", out, "--keep-raw")
    run(capsys, "--card", out, "--out", out, "--film", "hp5")
    assert [str(p.relative_to(out)) for p in sorted(out.rglob("*.CR2"))] == [
        f"{ROLL}/RAW/IMG_0001.CR2", f"{ROLL}/RAW/IMG_0002.CR2"]
    assert len(tree(out / ROLL)) == 4


# ------------------------------------------------------------------ prints from before these folders

def test_prints_right_in_the_rolls_folder(core, tmp_path, capsys):
    """They stay where they are: read as the film their EXIF names, completed there, and never written over by
    another film or a new version."""
    card, out = fake_core.make_card(tmp_path / "card", frames=3), tmp_path / "out"
    d = out / ROLL
    old = print_jpeg(d / "IMG_0001.jpg", desc="KODAK Portra 400", when="2026:12:05 10:01:00")
    print_jpeg(d / "IMG_0002.jpg", desc="ILFORD HP5 Plus", when="2026:12:05 10:02:00")
    was = old.read_bytes()
    (r,) = gui_api.scan(card, out)["rolls"]
    assert [f["developed"] for f in r["frames"]] == [True, True, False]
    assert sorted((p["tag"], p["k"], p["names"]) for p in r["prints"]) == [
        ("hp5", 0, ["IMG_0002"]), ("portra400", 0, ["IMG_0001"])]
    run(capsys, "--card", card, "--out", out)
    assert tree(d) == ["IMG_0001.jpg", "IMG_0002.jpg", "IMG_0003.jpg"]
    run(capsys, "--card", card, "--out", out, "--force", "--only", "IMG_0001")
    run(capsys, "--card", card, "--out", out, "--film", "gold200", "--only", "IMG_0001")
    assert tree(d) == [f"{ROLL}-gold200/IMG_0001.jpg", f"{ROLL}-portra400/IMG_0001.jpg",
                       "IMG_0001.jpg", "IMG_0002.jpg", "IMG_0003.jpg"]
    assert old.read_bytes() == was


def test_a_second_roll_of_the_day_is_told_by_the_prints_folders(core, tmp_path, capsys):
    """With no print right in the roll's folder, the prints in the film's folder say whose it is."""
    out = tmp_path / "out"
    a = fake_core.make_card(tmp_path / "A", frames=2, loaded="2026-12-05 09:00:00")
    for i in (1, 2):
        core.shot[str(a / f"DCIM/100CANON/IMG_{i:04d}.CR2")] = f"2026:12:05 10:{i:02d}:00"
    run(capsys, "--card", a, "--out", out)
    b = fake_core.make_card(tmp_path / "B", frames=2, loaded="2026-12-05 15:00:00")
    text = (b / "DCIM/100CANON/ROLL_001.TXT").read_text().replace(" 10:0", " 16:0")
    (b / "DCIM/100CANON/ROLL_001.TXT").write_text(text)
    run(capsys, "--card", b, "--out", out)
    assert tree(out) == [f"{ROLL}-2/{ROLL}-2-portra400/IMG_0001.jpg", f"{ROLL}-2/{ROLL}-2-portra400/IMG_0002.jpg",
                         f"{ROLL}/{ROLL}-portra400/IMG_0001.jpg", f"{ROLL}/{ROLL}-portra400/IMG_0002.jpg"]


# ------------------------------------------------------------------ rolls with only their prints

def test_each_version_is_looked_at_apart(tmp_path):
    out = tmp_path / "Photos"
    d = out / "002-2026-12-06"
    print_jpeg(d / "IMG_1.jpg", desc="KODAK Portra 800")
    print_jpeg(d / f"{d.name}-hp5" / "IMG_1.jpg", desc="ILFORD HP5 Plus")
    print_jpeg(d / f"{d.name}-hp5" / f"{d.name}-hp5-contact.jpg")
    print_jpeg(d / f"{d.name}-hp5_soft-2" / "IMG_1.jpg", desc="Soft")
    print_jpeg(out / "003-2026-12-06" / "003-2026-12-06-hp5" / "IMG_2.jpg", desc="ILFORD HP5 Plus")
    assert [x.name for x in sources.computer_roll_dirs(out)] == ["002-2026-12-06", "003-2026-12-06"]
    rolls = sources.rawless_rolls(out, FILM_LIST)
    assert [(r["number"], r["film"], os.path.relpath(r["dir"], out), len(r["frames"]), r["k"], r["beside"]) for r in rolls] == [
        (2, "portra800", d.name, 1, 0, True), (2, "hp5", f"{d.name}/{d.name}-hp5", 1, 1, True),
        (2, "hp5", f"{d.name}/{d.name}-hp5_soft-2", 1, 2, True),
        (3, "hp5", "003-2026-12-06/003-2026-12-06-hp5", 1, 1, False)]
