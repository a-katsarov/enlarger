# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
"""develop.py: the roll's EV added to each frame's, the film of a roll, the contact sheet, the speed, own LUTs,
stopping after the frames in the tray.

    python -m pytest -p no:cacheprovider desktop/tests/test_develop.py
"""
import json
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import pytest
from PIL import Image

from fake_core import fake_darkroom, import_develop, make_card, real_darkroom

develop = import_develop()
needs_core = pytest.mark.skipif(real_darkroom() is None, reason="the core is not built (core/tools/build_host.sh)")

GB = 2**30


@pytest.fixture
def core(monkeypatch):
    """The stand-in core in develop's hands, the frames developed one at a time in this process."""
    dr = fake_darkroom()
    monkeypatch.setattr(develop, "darkroom", dr)
    monkeypatch.setattr(develop, "make_pool", lambda jobs, threads: ThreadPoolExecutor(1))
    return dr


@pytest.fixture
def card(tmp_path):
    return make_card(tmp_path / "card")


def run(capsys, *args):
    """develop.py --json with args: (exit code, its events)."""
    code = develop.main(["--json", *map(str, args)])
    events = [json.loads(line) for line in capsys.readouterr().out.splitlines() if line.strip()]
    return code, events


def roll_of(jpg):
    """The roll's folder of a print developed (the film's folder is in it)."""
    return Path(jpg).parent.parent


def of(events, kind):
    return [e for e in events if e.get("event") == kind]


# ------------------------------------------------------------------ EV

def test_roll_ev_adds_to_frame_ev(core, card, tmp_path, capsys):
    out = tmp_path / "out"
    code, ev = run(capsys, "--card", card, "--out", out, "--ev", 1, "--frame-ev", "IMG_0002=-0.5",
                   "--frame-ev", "IMG_0003=0.3")
    assert code == 0
    got = {c["raw"]: c["ev"] for c in core.calls}
    assert got == {"IMG_0001.CR2": 1.0, "IMG_0002.CR2": 0.5, "IMG_0003.CR2": 1.3, "IMG_0004.CR2": 1.0}
    start = of(ev, "start")[0]
    assert {Path(f["cr2"]).name: f["ev_offset"] for f in start["frames"]} == got
    assert {Path(f["cr2"]).name: f["ev_offset"] for f in of(ev, "frame")} == got


def test_frame_ev_alone_and_adobe_rgb_name(core, card, tmp_path, capsys):
    code, _ = run(capsys, "--card", card, "--out", tmp_path / "out", "--frame-ev", "_MG_0004=-1")
    assert code == 0
    assert {c["raw"]: c["ev"] for c in core.calls}["IMG_0004.CR2"] == -1.0
    assert {c["raw"]: c["ev"] for c in core.calls}["IMG_0001.CR2"] == 0.0


# ------------------------------------------------------------------ the film

def test_the_rolls_own_film(core, card, tmp_path, capsys):
    assert run(capsys, "--card", card, "--out", tmp_path / "out")[0] == 0
    assert {c["film"] for c in core.calls} == {"portra400"}


def test_another_film(core, card, tmp_path, capsys):
    assert run(capsys, "--card", card, "--out", tmp_path / "out", "--film", "hp5")[0] == 0
    assert {c["film"] for c in core.calls} == {"hp5"}
    assert len(core.calls) == 4


def test_unknown_film_stops(core, card, tmp_path, capsys):
    with pytest.raises(SystemExit):
        run(capsys, "--card", card, "--out", tmp_path / "out", "--film", "no-such-film")
    assert core.calls == []


# ------------------------------------------------------------------ the photographic paper

@pytest.mark.skipif(real_darkroom() is None, reason="the core is not built")
def test_another_paper(core, card, tmp_path, capsys):
    out = tmp_path / "out"
    assert run(capsys, "--card", card, "--out", out, "--only", "IMG_0001")[0] == 0
    core.calls.clear()
    # developed as the film already: on another paper it is developed all the same, into a folder of its own
    code, ev = run(capsys, "--card", card, "--out", out, "--only", "IMG_0001", "--paper", "kodak-endura-premier", "--contact-sheet")
    assert code == 0 and [c["raw"] for c in core.calls] == ["IMG_0001.CR2"]
    assert core.calls[0]["lut"].options() == {"paper": "kodak-endura-premier"}
    assert Path(core.calls[0]["jpg"]).parent.name == "001-2026-12-05-portra400_on_kodak_endura_premier"
    assert of(ev, "start")[0]["paper"] == "kodak-endura-premier" and len(of(ev, "contact")) == 1
    # and not again
    core.calls.clear()
    run(capsys, "--card", card, "--out", out, "--only", "IMG_0001", "--paper", "kodak-endura-premier")
    assert core.calls == []


@pytest.mark.skipif(real_darkroom() is None, reason="the core is not built")
def test_the_usual_paper_is_no_paper(core, card, tmp_path, capsys):
    assert run(capsys, "--card", card, "--out", tmp_path / "out", "--paper", "kodak-portra-endura")[0] == 0
    assert all("lut" not in c for c in core.calls) and len(core.calls) == 4
    assert {Path(c["jpg"]).parent.name for c in core.calls} == {"001-2026-12-05-portra400"}


@pytest.mark.skipif(real_darkroom() is None, reason="the core is not built")
@pytest.mark.parametrize("film, paper", [("portra400", "kodak-azo"), ("hp5", "kodak-endura-premier"), ("velvia50", "kodak-azo")])
def test_a_paper_not_for_the_film(core, card, tmp_path, capsys, film, paper):
    code, ev = run(capsys, "--card", card, "--out", tmp_path / "out", "--film", film, "--paper", paper)
    assert code == 0 and core.calls == [] and any("is not a paper for" in e["text"] for e in ev)


@pytest.mark.skipif(real_darkroom() is None, reason="the core is not built")
def test_an_unknown_paper_stops(core, card, tmp_path, capsys):
    with pytest.raises(SystemExit):
        run(capsys, "--card", card, "--out", tmp_path / "out", "--paper", "no-such-paper")
    assert core.calls == []


# ------------------------------------------------------------------ the filter, and frames with a look of their own

@pytest.fixture
def bw(tmp_path):
    return make_card(tmp_path / "bw", film="hp5")


def folders(out):
    """The prints under out: the end of each folder's name after the roll's -> its prints."""
    got = {}
    for p in sorted(Path(out).rglob("IMG_*.jpg")):
        got.setdefault(p.parent.name.removeprefix("001-2026-12-05"), []).append(p.stem[-1])
    return got


@needs_core
def test_through_a_filter(core, bw, tmp_path, capsys):
    out = tmp_path / "out"
    run(capsys, "--card", bw, "--out", out, "--only", "IMG_0001")
    core.calls.clear()
    code, ev = run(capsys, "--card", bw, "--out", out, "--filter", "25", "--paper", "kodak-ektalure", "--contact-sheet")
    assert code == 0 and {json.dumps(c["lut"].options()) for c in core.calls} == {'{"filter": "25", "paper": "kodak-ektalure"}'}
    assert folders(out) == {"-hp5": ["1"], "-hp5__f25_on_kodak_ektalure": ["1", "2", "3", "4"]}
    assert (of(ev, "start")[0]["filter"], of(ev, "start")[0]["paper"]) == ("25", "kodak-ektalure")
    assert Path(of(ev, "contact")[0]["path"]).name == "001-2026-12-05-hp5__f25_on_kodak_ektalure-contact.jpg"


@needs_core
def test_no_filter_is_as_before(core, bw, tmp_path, capsys):
    run(capsys, "--card", bw, "--out", tmp_path / "out", "--filter", "none")
    assert len(core.calls) == 4 and all("lut" not in c for c in core.calls)
    assert folders(tmp_path / "out") == {"-hp5": ["1", "2", "3", "4"]}


@needs_core
def test_three_looks_on_a_roll(core, bw, tmp_path, capsys):
    """Each goes to its folder; a second run does nothing; another look for one frame develops it alone; one contact
    sheet for the roll, in its folder."""
    out, roll = tmp_path / "out", tmp_path / "out" / "001-2026-12-05"
    looks = ["--frame-look", "IMG_0002=8:", "--frame-look", "_MG_0003=collodion:kodak-azo", "--contact-sheet"]
    code, ev = run(capsys, "--card", bw, "--out", out, *looks)
    assert code == 0 and folders(out) == {"-hp5": ["1", "4"], "-hp5__f8": ["2"], "-hp5__collodion_on_kodak_azo": ["3"]}
    assert {c["raw"][7]: c["lut"].options() for c in core.calls if "lut" in c} == {
        "2": {"filter": "8"}, "3": {"filter": "collodion", "paper": "kodak-azo"}}
    assert [(f.get("filter"), f.get("paper")) for f in of(ev, "start")[0]["frames"]] == [
        (None, None), ("8", None), ("collodion", "kodak-azo"), (None, None)]
    assert "filter" not in of(ev, "start")[0]
    sheet = roll / "001-2026-12-05-contact.jpg"
    assert [e["path"] for e in of(ev, "contact")] == [str(sheet)] and [str(p) for p in out.rglob("*-contact.jpg")] == [str(sheet)]
    assert prints_on(sheet) == [True] * 4
    core.calls.clear()
    run(capsys, "--card", bw, "--out", out, *looks)
    assert core.calls == []
    run(capsys, "--card", bw, "--out", out, "--frame-look", "IMG_0002=8:", "--frame-look", "IMG_0003=8:")
    assert [c["raw"] for c in core.calls] == ["IMG_0003.CR2"]
    assert folders(out)["-hp5__f8"] == ["2", "3"] and folders(out)["-hp5__collodion_on_kodak_azo"] == ["3"]


@needs_core
def test_a_new_version_of_each_look_apart_and_in_place(core, bw, tmp_path, capsys):
    out, looks = tmp_path / "out", ["--frame-look", "IMG_0002=25:", "--frame-look", "IMG_0003=25:"]
    run(capsys, "--card", bw, "--out", out, *looks)
    run(capsys, "--card", bw, "--out", out, *looks, "--force", "--only", "IMG_0002", "--only", "IMG_0004")
    assert folders(out) == {"-hp5": ["1", "4"], "-hp5-2": ["4"], "-hp5__f25": ["2", "3"], "-hp5__f25-2": ["2"]}
    core.calls.clear()
    run(capsys, "--card", bw, "--out", out, *looks, "--replace", "--only", "IMG_0002", "--only", "IMG_0003")
    assert [Path(c["jpg"]).parent.name[14:] + c["jpg"][-5] for c in core.calls] == ["-hp5__f25-22", "-hp5__f253"]


@needs_core
def test_the_contact_sheet_has_the_frames_not_developed_now(core, bw, tmp_path, capsys):
    out, looks = tmp_path / "out", ["--frame-look", "IMG_0002=25:", "--frame-look", "IMG_0003=8:"]
    run(capsys, "--card", bw, "--out", out, *looks, "--only", "IMG_0001", "--only", "IMG_0002")
    code, ev = run(capsys, "--card", bw, "--out", out, *looks, "--only", "IMG_0004", "--contact-sheet")
    assert prints_on(of(ev, "contact")[0]["path"]) == [True, True, True, False]       # 1, 2 and 4; 3 has none yet


@needs_core
def test_developed_as_another_film_but_not_through_the_filter(core, bw, tmp_path, capsys):
    out = tmp_path / "out"
    run(capsys, "--card", bw, "--out", out, "--film", "trix400")
    core.calls.clear()
    run(capsys, "--card", bw, "--out", out, "--frame-look", "IMG_0002=25:")
    assert [c["raw"] for c in core.calls] == ["IMG_0002.CR2"]


@needs_core
def test_a_name_with_an_equals_sign_and_one_that_is_not_there(core, bw, tmp_path, capsys):
    log = bw / "DCIM/100CANON/ROLL_001.TXT"
    log.write_text(log.read_text().replace("IMG_0002.CR2", "a=b.CR2"))
    (bw / "DCIM/100CANON/IMG_0002.CR2").rename(bw / "DCIM/100CANON/a=b.CR2")
    code, ev = run(capsys, "--card", bw, "--out", tmp_path / "out", "--frame-look", "a=b=25:", "--frame-ev", "a=b=0.5",
                   "--frame-look", "IMG_0009=8:")
    got = {c["raw"]: (c["ev"], c["lut"].options() if "lut" in c else None) for c in core.calls}
    assert code == 0 and got["a=b.CR2"] == (0.5, {"filter": "25"}) and got["IMG_0001.CR2"] == (0.0, None) and len(got) == 4
    said = [e["text"] for e in ev if "--frame-look" in e["text"]]
    assert said == ["--frame-look IMG_0009: no such frame in these rolls"]


@needs_core
@pytest.mark.parametrize("args, why", [
    (["--filter", "99"], "no filter 99: none, 8,"), (["--frame-look", "IMG_0001=99:"], "no filter 99"),
    (["--frame-look", "IMG_0001=8:no-such"], "no paper no-such"), (["--frame-look", "IMG_0001=8"], "give NAME=FILTER:PAPER"),
    (["--frame-look", "=8:"], "give NAME=FILTER:PAPER")])
def test_a_look_that_cannot_be(core, bw, tmp_path, capsys, args, why):
    with pytest.raises(SystemExit):
        run(capsys, "--card", bw, "--out", tmp_path / "out", *args)
    assert why in capsys.readouterr().err and core.calls == []


@needs_core
@pytest.mark.parametrize("args", [["--filter", "25"], ["--frame-look", "IMG_0001=25:"]])
def test_a_colour_film_has_no_filter(core, card, tmp_path, capsys, args):
    code, ev = run(capsys, "--card", card, "--out", tmp_path / "out", *args)
    assert code == 0 and core.calls == [] and any("cannot be shot through a colour filter" in e["text"] for e in ev)


def prints_on(sheet):
    """Whether each of the sheet's first four places has a print (they are orange, the sheet dark)."""
    cw, ch = develop.CONTACT_CELL
    x0, y0 = develop.CONTACT_MARGIN + cw // 2, develop.CONTACT_MARGIN + develop.CONTACT_CAPTION + ch // 2
    with Image.open(sheet) as im:
        im = im.convert("RGB")
        return [im.getpixel((x0 + i * (cw + develop.CONTACT_GAP), y0))[0] > 100 for i in range(4)]


@needs_core
@pytest.mark.parametrize("look, text", [
    (("", ""), ""), (("25", ""), "  ·  through a red filter"), (("21", ""), "  ·  through an orange filter"),
    (("collodion", "kodak-ektalure"), "  ·  like wet collodion  ·  on a paper like KODAK Ektalure")])
def test_the_look_on_the_contact_sheet(look, text):
    assert develop.Look(*look).text() == text


# ------------------------------------------------------------------ the contact sheet

def test_contact_sheet(core, card, tmp_path, capsys):
    out = tmp_path / "out"
    core.portrait.add("IMG_0002.CR2")
    code, ev = run(capsys, "--card", card, "--out", out, "--contact-sheet")
    assert code == 0
    roll = out / "001-2026-12-05" / "001-2026-12-05-portra400"
    sheet = roll / "001-2026-12-05-portra400-contact.jpg"
    assert sheet.exists() and develop.is_contact_sheet(sheet.name)
    assert of(ev, "contact") == [{"event": "contact", "roll": 1, "ok": True, "path": str(sheet),
                                  "text": f"roll 001 contact sheet: {sheet}"}]
    assert of(ev, "done")[0]["contact_sheets"] == [str(sheet)]
    assert not list(roll.glob("*.part"))
    with Image.open(sheet) as im:
        w, h = im.size
        assert w == 2 * develop.CONTACT_MARGIN + 6 * develop.CONTACT_CELL[0] + 5 * develop.CONTACT_GAP
        # four prints: one row; the middle of the first cell is the (orange) print
        cw, ch = develop.CONTACT_CELL
        x0, y0 = develop.CONTACT_MARGIN, develop.CONTACT_MARGIN + develop.CONTACT_CAPTION
        r, g, b = im.convert("RGB").getpixel((x0 + cw // 2, y0 + ch // 2))
        assert r > 150 and 80 < g < 160 and b < 100
        # the upright print (second cell) leaves the cell's sides dark
        r, g, b = im.convert("RGB").getpixel((x0 + cw + develop.CONTACT_GAP + 5, y0 + ch // 2))
        assert max(r, g, b) < 40
        # the fifth cell is empty
        r, g, b = im.convert("RGB").getpixel((x0 + 4 * (cw + develop.CONTACT_GAP) + cw // 2, y0 + ch // 2))
        assert max(r, g, b) < 40


def test_contact_sheet_when_nothing_is_left_to_develop(core, card, tmp_path, capsys):
    out = tmp_path / "out"
    run(capsys, "--card", card, "--out", out, "--only", "IMG_0001")
    core.calls.clear()
    code, ev = run(capsys, "--card", card, "--out", out, "--only", "IMG_0001", "--contact-sheet")
    assert code == 0 and core.calls == []
    assert of(ev, "done")[0]["contact_sheets"] == [
        str(out / "001-2026-12-05" / "001-2026-12-05-portra400" / "001-2026-12-05-portra400-contact.jpg")]


def test_no_contact_sheet_unless_asked(core, card, tmp_path, capsys):
    out = tmp_path / "out"
    code, ev = run(capsys, "--card", card, "--out", out)
    assert code == 0 and of(ev, "contact") == [] and "contact_sheets" not in of(ev, "done")[0]
    assert not list(out.rglob("*-contact.jpg"))


def test_contact_sheet_is_not_a_frame():
    assert develop.is_contact_sheet("001-2026-12-05-contact.jpg")
    assert not develop.is_contact_sheet("IMG_0001.jpg")
    assert not develop.is_contact_sheet("contact.jpg")


# ------------------------------------------------------------------ the speed

@pytest.mark.parametrize("cores, memory, frames, want", [
    # 4 CPUs, 6 GB free: (6 - 1) / 1.5 = 3 frames fit
    (4, 6 * GB, None, {"light": (1, 1), "medium": (2, 1), "fast": (3, 1)}),
    # 16 CPUs, plenty of memory: the CPUs decide
    (16, 64 * GB, None, {"light": (1, 4), "medium": (8, 1), "fast": (16, 1)}),
    # 16 CPUs, 4 GB free: the memory decides (two frames), their threads share the CPUs
    (16, 4 * GB, None, {"light": (1, 4), "medium": (2, 4), "fast": (2, 8)}),
    # hardly any memory: still one frame
    (8, 0.5 * GB, None, {"light": (1, 2), "medium": (1, 4), "fast": (1, 8)}),
    # memory unknown: no more than the old default of 3
    (16, None, None, {"light": (1, 4), "medium": (3, 2), "fast": (3, 5)}),
    # one frame to develop: one at a time, with the speed's CPUs
    (8, 64 * GB, 1, {"light": (1, 2), "medium": (1, 4), "fast": (1, 8)}),
    # one CPU
    (1, 64 * GB, None, {"light": (1, 1), "medium": (1, 1), "fast": (1, 1)}),
])
def test_speed_plan(cores, memory, frames, want):
    got = {s: tuple(develop.speed_plan(s, cores, memory, frames).values()) for s in develop.SPEEDS}
    assert got == want


def test_speed_info():
    info = develop.speed_info(cores=4, memory=6 * GB)
    assert (info["light"], info["medium"], info["fast"]) == (1, 2, 3)
    assert info["cores"] == 4 and info["memory"] == 6 * GB and info["frame_memory"] == int(1.5 * GB)
    now = develop.speed_info()
    assert 1 <= now["light"] <= now["medium"] <= now["fast"] <= max(1, now["cores"])


def test_available_memory_here():
    m = develop.available_memory()
    assert m is None or m > 0


def test_speed_option(core, card, tmp_path, capsys, monkeypatch):
    monkeypatch.setattr(develop, "cpu_count", lambda: 8)
    monkeypatch.setattr(develop, "available_memory", lambda: 64 * GB)
    pools = []
    real = develop.make_pool
    monkeypatch.setattr(develop, "make_pool", lambda jobs, threads: pools.append((jobs, threads)) or real(jobs, threads))
    code, ev = run(capsys, "--card", card, "--out", tmp_path / "out", "--speed", "fast")
    assert code == 0
    start = of(ev, "start")[0]
    assert (start["jobs"], start["threads"], start["speed"]) == (4, 2, "fast")     # 4 frames: 4 at once
    assert pools == [(4, 2)]


def test_jobs_without_speed(core, card, tmp_path, capsys):
    code, ev = run(capsys, "--card", card, "--out", tmp_path / "out", "--jobs", 2)
    assert code == 0 and of(ev, "start")[0]["jobs"] == 2 and of(ev, "start")[0]["speed"] is None


# ------------------------------------------------------------------ own LUTs
#
# The .cube is read and checked by the core (darkroom.lut_check, load_lut): these tests need it built.

def cube(path, size=2, title="Test", body=None, head=""):
    lines = [f'TITLE "{title}"', "# a comment", head, f"LUT_3D_SIZE {size}", ""]
    if body is None:
        n = size - 1
        body = [f"{r / n:.6f} {g / n:.6f} {b / n:.6f}" for b in range(size) for g in range(size) for r in range(size)]
    path.write_text("\n".join(lines + body) + "\n")
    return path


def lut_calls(core):
    """(file, input) of the own LUT each frame was developed with, or None."""
    return [(x["lut"].path, x["lut"].input) if x.get("lut") is not None else None for x in core.calls]


def test_lut_inputs_are_the_cores():
    real = real_darkroom()
    if real is not None:
        assert develop.LUT_INPUTS == real.LUT_INPUTS


@needs_core
def test_read_cube_3d_and_1d(tmp_path):
    info = develop.read_cube(cube(tmp_path / "a.cube", size=3))
    assert info["title"] == "Test" and info["kind"] == "3d" and info["size"] == 3
    one = tmp_path / "one.cube"
    one.write_text("LUT_1D_SIZE 3\n0 0 0\n0.5 0.5 0.5\n1 1 1\n")
    assert develop.read_cube(one, "srgb")["kind"] == "1d"


@needs_core
def test_read_cube_domain_and_resolve_range(tmp_path):
    info = develop.read_cube(cube(tmp_path / "a.cube", head="DOMAIN_MIN 0 0 0\nDOMAIN_MAX 2 2 2"))
    assert info["domain_max"] == [2, 2, 2]
    info = develop.read_cube(cube(tmp_path / "b.cube", head="LUT_3D_INPUT_RANGE 0.0 1.5"))
    assert info["domain_min"] == [0, 0, 0] and info["domain_max"] == [1.5, 1.5, 1.5]


@needs_core
@pytest.mark.parametrize("kw, code", [
    ({"body": ["0 0 0"] * 7}, "data_count"),
    ({"body": ["0 0 0"] * 9}, "data_count"),
    ({"body": ["0 0 0"] * 6 + ["0 0", "0 0 0"]}, "number"),
    ({"body": ["0 0 0"] * 6 + ["0 x 0", "0 0 0"]}, "number"),
    ({"size": 1, "body": ["0 0 0"]}, "size_range"),
    ({"size": 257, "body": []}, "size_range"),
    ({"head": "DOMAIN_MIN 1 1 1\nDOMAIN_MAX 0 1 1"}, "domain"),
    ({"head": "DOMAIN_MIN 0 0"}, "domain"),
    ({"head": "LUT_1D_SIZE 2"}, "both_sizes"),
])
def test_read_cube_refuses(tmp_path, kw, code):
    with pytest.raises(develop.CubeError) as e:
        develop.read_cube(cube(tmp_path / "a.cube", **kw))
    assert e.value.code == code
    assert e.value.json()["error"] == code


@needs_core
def test_read_cube_refuses_other_files(tmp_path):
    p = tmp_path / "x.cube"
    p.write_text("0 0 0\n1 1 1\n")
    with pytest.raises(develop.CubeError) as e:
        develop.read_cube(p)
    assert e.value.code == "size_missing"
    p.write_text('TITLE "x"\n')
    with pytest.raises(develop.CubeError) as e:
        develop.read_cube(p)
    assert e.value.code == "size_missing"
    with pytest.raises(develop.CubeError) as e:
        develop.read_cube(tmp_path / "missing.cube")
    assert e.value.code == "open"
    with pytest.raises(develop.CubeError) as e:
        develop.read_cube(cube(tmp_path / "a.cube"), "nope")
    assert e.value.code == "input"


@needs_core
def test_lut_reaches_the_core(core, card, tmp_path, capsys):
    c = cube(tmp_path / "a.cube")
    code, ev = run(capsys, "--card", card, "--out", tmp_path / "out", "--lut", c, "--lut-input", "logc3",
                   "--contact-sheet")
    assert code == 0
    assert lut_calls(core) == [(str(c), "logc3")] * 4
    assert all(f["lut"] == str(c) for f in of(ev, "start")[0]["frames"])
    assert of(ev, "contact")[0]["ok"]


def test_lut_not_checked_when_nothing_is_developed(core, card, tmp_path, capsys):
    out = tmp_path / "out"
    c = cube(tmp_path / "a.cube")
    run(capsys, "--card", card, "--out", out, "--lut", c, "--lut-input", "srgb")
    core.calls.clear()
    Path(c).write_text("no longer a LUT")
    code, ev = run(capsys, "--card", card, "--out", out, "--lut", c, "--lut-input", "srgb", "--contact-sheet")
    assert code == 0 and core.calls == [] and of(ev, "error") == [] and of(ev, "contact")[0]["ok"]


@needs_core
def test_bad_lut_stops_before_developing(core, card, tmp_path, capsys):
    c = cube(tmp_path / "a.cube", body=["0 0 0"] * 3)
    code, ev = run(capsys, "--card", card, "--out", tmp_path / "out", "--lut", c, "--lut-input", "logc3")
    assert code == 2 and core.calls == []
    err = of(ev, "error")[0]
    assert err["code"] == "lut_invalid" and err["error"] == "data_count" and err["file"] == str(c)


def test_lut_options_must_pair(core, card, tmp_path, capsys):
    with pytest.raises(SystemExit):
        run(capsys, "--card", card, "--out", tmp_path / "out", "--lut", "a.cube")
    with pytest.raises(SystemExit):
        run(capsys, "--card", card, "--out", tmp_path / "out", "--lut", "a.cube", "--lut-input", "nope")


# ------------------------------------------------------------------ own profiles

def profile_calls(core):
    """The options of the own profile each frame was developed with ({} for the film as it is)."""
    return [x["lut"].options() if x.get("lut") is not None else {} for x in core.calls]


@needs_core
def test_profile_reaches_the_core(core, card, tmp_path, capsys):
    code, ev = run(capsys, "--card", card, "--out", tmp_path / "out", "--film", "hp5", "--grain-size", 1.5,
                   "--grain-amount", 0.5, "--halation", 2, "--softness", 0, "--kelvin", 4300, "--no-grain",
                   "--profile-name", "Моят HP5")
    assert code == 0 and {c["film"] for c in core.calls} == {"hp5"}
    assert profile_calls(core) == [{"grain_size": 1.5, "grain_amount": 0.5, "halation": 2.0, "softness": 0.0,
                                    "kelvin": 4300.0, "no_grain": True}] * 4
    assert of(ev, "start")[0]["profile"] == "Моят HP5"
    # the film's own table under the profile: films.json is not changed, only scaled in the core
    assert core.calls[0]["lut"].base.path.endswith(".LUT")


@needs_core
def test_profile_with_a_lut(core, card, tmp_path, capsys):
    c = cube(tmp_path / "a.cube")
    code, _ = run(capsys, "--card", card, "--out", tmp_path / "out", "--lut", c, "--lut-input", "slog3sg3",
                  "--halation", 0.5)
    assert code == 0
    assert profile_calls(core) == [{"lut": str(c), "lut_input": "slog3sg3", "halation": 0.5}] * 4


@needs_core
def test_profile_out_of_range_stops(core, card, tmp_path, capsys):
    for bad in (["--grain-size", 9], ["--kelvin", 100], ["--halation", -1]):
        with pytest.raises(SystemExit):
            run(capsys, "--card", card, "--out", tmp_path / "out", *bad)
    assert core.calls == []


def test_no_profile_is_the_film_as_it_is(core, card, tmp_path, capsys):
    assert run(capsys, "--card", card, "--out", tmp_path / "out")[0] == 0
    assert [c.get("lut") for c in core.calls] == [None] * 4


@needs_core
def test_a_roll_loaded_by_hand_takes_the_films_white_balance(core, tmp_path, capsys):
    card = make_card(tmp_path / "card", frames=2)
    log = card / "DCIM/100CANON/ROLL_001.TXT"
    log.write_text(develop.BY_HAND + " (the camera keeps no roll log)\n" + log.read_text())
    (r,) = develop.read_rolls(card)
    assert r.by_hand and not r.rewound
    code, _ = run(capsys, "--card", card, "--out", tmp_path / "out")
    assert code == 0 and profile_calls(core) == [{"film_wb": True}] * 2
    # a profile's own white balance wins over the film's
    code, _ = run(capsys, "--card", card, "--out", tmp_path / "out2", "--kelvin", 3200)
    assert code == 0 and profile_calls(core)[2:] == [{"kelvin": 3200.0, "film_wb": True}] * 2
    assert core.calls[2]["lut"].kelvin({"kelvin": 5500}) == 3200.0
    assert core.calls[0]["lut"].kelvin({"kelvin": 5500}) == 5500


@needs_core
def test_an_m_film_roll_keeps_the_cameras_white_balance(core, card, tmp_path, capsys):
    (r,) = develop.read_rolls(card)
    assert not r.by_hand
    code, _ = run(capsys, "--card", card, "--out", tmp_path / "out", "--grain-size", 2)
    assert code == 0 and profile_calls(core) == [{"grain_size": 2.0}] * 4
    assert core.calls[0]["lut"].kelvin({"kelvin": 5500}) is None
    # --film-wb asks for the film's on any roll
    code, _ = run(capsys, "--card", card, "--out", tmp_path / "out2", "--film-wb")
    assert code == 0 and profile_calls(core)[4:] == [{"film_wb": True}] * 4


@needs_core
def test_contact_sheet_names_the_profile(core, card, tmp_path, capsys, monkeypatch):
    captions = []
    real = develop.make_contact_sheet
    monkeypatch.setattr(develop, "make_contact_sheet", lambda r, d, caption: captions.append(caption) or real(r, d, caption))
    code, ev = run(capsys, "--card", card, "--out", tmp_path / "out", "--grain-size", 2, "--profile-name",
                   "Топъл Portra", "--contact-sheet")
    assert code == 0 and of(ev, "contact")[0]["ok"]
    assert captions == ["001  ·  Топъл Portra (like KODAK Portra 400)  ·  2026-12-05"]


def test_caption_font_has_cyrillic():
    f = develop._font(34)
    # a font with Cyrillic draws "Д" and "Ж" differently; one without draws the same box for both
    assert f.getmask("Д").getbbox() != f.getmask("Ж").getbbox() or f.getmask("Д").size != f.getmask("Ж").size


# ------------------------------------------------------------------ gui_api.py's part

@needs_core
def test_gui_api_lut_check(tmp_path):
    import gui_api
    c = cube(tmp_path / "a.cube")
    ok = gui_api.lut_check(c, "portra400", "logc3")
    assert ok["ok"] is True and ok["size"] == 2 and ok["kind"] == "3d"
    assert gui_api.lut_check(c, "no-such-film", "logc3")["error"] == "bad_film"
    assert gui_api.lut_check(c, "portra400", "nope")["error"] == "bad_input"
    bad = cube(tmp_path / "b.cube", body=["0 0 0"])
    assert gui_api.lut_check(bad)["error"] == "data_count"


@needs_core
def test_gui_api_preview_lut(tmp_path):
    import gui_api
    assert gui_api.preview_lut(None, None) == (None, "")
    c = cube(tmp_path / "a.cube")
    lut, tag = gui_api.preview_lut(c, "logc3")
    assert (lut.path, lut.input) == (str(c), "logc3") and tag.startswith("-lut")
    assert gui_api.preview_lut(c, "srgb")[1] != tag           # another input, another preview
    with pytest.raises(develop.CubeError) as e:
        gui_api.preview_lut(tmp_path / "missing.cube", "srgb")
    assert e.value.code == "open"
    with pytest.raises(develop.CubeError) as e:
        gui_api.preview_lut(cube(tmp_path / "b.cube", body=["0 0 0"]), "srgb")
    assert e.value.code == "data_count"


# ------------------------------------------------------------------ stopping after the frames in the tray

def test_stop_after_the_frames_in_the_tray(core, card, tmp_path, capsys, monkeypatch):
    # two frames in the tray at once (--jobs 2, two workers); "finish" comes while both are being developed:
    # both are finished, the other two are not started
    import threading
    monkeypatch.setattr(develop, "make_pool", lambda jobs, threads: ThreadPoolExecutor(jobs))
    dev, second = core.develop_frame, threading.Event()

    def finish_while_two_are_in(raw, out_jpg, film, **kw):
        if Path(raw).name == "IMG_0001.CR2":
            assert second.wait(10)
            develop.request_finish()
        else:
            second.set()
            assert develop.FINISH.wait(10)      # not done before the stop is asked: else a third frame comes in
        return dev(raw, out_jpg, film, **kw)

    monkeypatch.setattr(core, "develop_frame", finish_while_two_are_in)
    code, ev = run(capsys, "--card", card, "--out", tmp_path / "out", "--jobs", 2, "--contact-sheet")
    assert code == 0
    assert sorted(c["raw"] for c in core.calls) == ["IMG_0001.CR2", "IMG_0002.CR2"]
    assert len(of(ev, "finishing")) == 1 and len(of(ev, "frame")) == 2
    done = of(ev, "done")[0]
    assert done["stopped"] == "finish"
    assert [Path(f["cr2"]).name for f in done["not_started"]] == ["IMG_0003.CR2", "IMG_0004.CR2"]
    assert done["contact_sheets"] == [] and of(ev, "contact") == []      # the roll is not all there yet
    assert not (tmp_path / "out/001-2026-12-05/IMG_0003.jpg").exists()


def test_finish_when_every_frame_is_in_the_tray(core, card, tmp_path, capsys, monkeypatch):
    # all four in the tray (a pool that starts a frame only when asked for its result): all are finished
    from concurrent.futures import Future

    class Later:
        def __init__(self):
            self.todo = []

        def submit(self, fn, *args):
            fu = Future()
            self.todo.append((fu, fn, args))
            return fu

        def __enter__(self):
            return self

        def __exit__(self, *exc):
            return False

    pool = Later()
    monkeypatch.setattr(develop, "make_pool", lambda jobs, threads: pool)

    def wait(fs, return_when=None):
        develop.request_finish()                # every frame is in the tray by now
        for fu, fn, args in pool.todo:
            fu.set_result(fn(*args))
        pool.todo = []
        return set(fs), set()

    monkeypatch.setattr(develop, "wait", wait)
    code, ev = run(capsys, "--card", card, "--out", tmp_path / "out", "--jobs", 4, "--contact-sheet")
    assert code == 0 and len(core.calls) == 4
    done = of(ev, "done")[0]
    assert done["stopped"] == "finish" and done["not_started"] == [] and len(done["contact_sheets"]) == 1


def test_a_new_run_is_not_stopped(core, card, tmp_path, capsys):
    develop.FINISH.set()                        # left over from an earlier run in this process
    code, ev = run(capsys, "--card", card, "--out", tmp_path / "out")
    assert code == 0 and len(core.calls) == 4 and "stopped" not in of(ev, "done")[0]


def test_listen_reads_finish(monkeypatch):
    import io
    asked = []
    monkeypatch.setattr(develop, "request_finish", lambda: asked.append(1))
    develop.listen(io.StringIO("hello\n  FINISH \nfinish\n"))
    assert asked == [1, 1]                      # request_finish says it only once itself

    class Closed:
        def __iter__(self):
            raise ValueError("I/O operation on closed file")
    develop.listen(Closed())                    # a closed stdin ends the listening quietly


def test_two_rolls_two_sheets(core, tmp_path, capsys):
    card = make_card(tmp_path / "card", roll=1, frames=2)
    make_card(tmp_path / "card", roll=2, film="hp5", frames=0, loaded="2026-12-06 09:00:00")
    log = card / "DCIM/100CANON/ROLL_002.TXT"
    log.write_text(log.read_text() + "1 IMG_0101.CR2 2026-12-06 09:01:00 f/4\n")
    (card / "DCIM/100CANON/IMG_0101.CR2").write_bytes(b"x")
    code, ev = run(capsys, "--card", card, "--out", tmp_path / "out", "--contact-sheet")
    assert code == 0
    assert [Path(p).name for p in of(ev, "done")[0]["contact_sheets"]] == [
        "001-2026-12-05-portra400-contact.jpg", "002-2026-12-06-hp5-contact.jpg"]


@needs_core
def test_gui_api_profile_check(tmp_path):
    import gui_api
    assert gui_api.profile_check("portra400") == {"ok": True}
    assert gui_api.profile_check("portra400", adjust={"grain_size": 2, "no_grain": True}) == {"ok": True}
    assert gui_api.profile_check("no-such-film")["error"] == "bad_film"
    bad = gui_api.profile_check("portra400", adjust={"kelvin": 50})
    assert bad["error"] == "bad_profile" and "kelvin" in bad["detail"]
    c = cube(tmp_path / "a.cube", size=3)
    ok = gui_api.profile_check("portra400", c, "slog3sg3", {"halation": 0.5})
    assert ok["ok"] is True and ok["size"] == 3
    assert gui_api.profile_check("portra400", c, "nope")["error"] == "bad_input"
    assert gui_api.profile_check("portra400", cube(tmp_path / "b.cube", body=["0 0 0"]), "srgb")["error"] == "data_count"


@needs_core
def test_gui_api_preview_takes_the_profile(tmp_path, monkeypatch, capsys):
    # what preview() is given for an own profile, from the same options as develop.py's (no RAW is read here)
    import sys
    import gui_api
    got = []
    monkeypatch.setattr(gui_api, "preview", lambda *a: got.append(a) or tmp_path / "pv.jpg")
    c = cube(tmp_path / "a.cube")
    monkeypatch.setattr(sys, "argv", ["gui_api.py", "preview", str(tmp_path), "--film", "portra400", "--ev", "0.5",
                                      "--lut", str(c), "--lut-input", "logc3", "--grain-size", "2", "--film-wb",
                                      "IMG_1.CR2"])
    assert gui_api.main() == 0
    assert got == [("IMG_1.CR2", "portra400", 0.5, tmp_path, str(c), "logc3", {"grain_size": 2.0, "film_wb": True})]
    assert json.loads(capsys.readouterr().out)["preview"] == str(tmp_path / "pv.jpg")


# ------------------------------------------------------------------ two rolls of one number on the computer

def kept_roll(out, roll, loaded, film, frames):
    """A roll developed with its RAWs kept: out/NNN-YYYY-MM-DD/RAW/ROLL_nnn.TXT and its RAWs."""
    d = Path(out) / f"{roll:03d}-{loaded[:10]}" / develop.RAW_DIR
    d.mkdir(parents=True, exist_ok=True)
    lines = [f"film = {film}", "exposures = 36", f"loaded = {loaded}"]
    for i in range(1, frames + 1):
        (d / f"IMG_{i:04d}.CR2").write_bytes(f"{loaded} {i}".encode())
        lines.append(f"{i} IMG_{i:04d}.CR2 {loaded[:10]} 10:{i:02d}:00 f/2.8")
    (d / f"ROLL_{roll:03d}.TXT").write_text("\n".join(lines) + "\n")
    return d.parent


def test_two_rolls_of_one_number_stay_apart(core, tmp_path, capsys):
    """The camera counts from 001 again on a new card: 001-2025-06-01 and 001-2026-02-10 in the photos folder are
    two rolls, each with its film, its frames and its folder."""
    out = tmp_path / "Photos"
    old = kept_roll(out, 1, "2025-06-01 09:00:00", "portra400", 2)
    new = kept_roll(out, 1, "2026-02-10 11:00:00", "hp5", 3)
    rolls = develop.read_rolls(out)
    assert [(r.number, r.film, len(r.frames), develop.roll_dir(out, r)) for r in rolls] == [
        (1, "portra400", 2, old), (1, "hp5", 3, new)]
    # one of them, by its folder: only its frames, as its film, into its folder
    code, ev = run(capsys, "--card", out, "--out", out, "--roll", 1, "--roll-dir", new)
    assert code == 0
    assert sorted((c["film"], roll_of(c["jpg"])) for c in core.calls) == [("hp5", new)] * 3
    # both: neither writes into the other's folder
    core.calls.clear()
    code, ev = run(capsys, "--card", out, "--out", out, "--force", "--contact-sheet")
    assert code == 0
    assert sorted((c["film"], roll_of(c["jpg"]).name) for c in core.calls) == \
        [("hp5", new.name)] * 3 + [("portra400", old.name)] * 2
    assert sorted(roll_of(p) for p in of(ev, "done")[0]["contact_sheets"]) == [old, new]


def test_a_cards_roll_and_a_kept_roll_of_one_number(core, tmp_path, capsys):
    """A new card's 001 is developed into its own folder, next to the 001 kept from the old card."""
    out = tmp_path / "Photos"
    old = kept_roll(out, 1, "2025-06-01 09:00:00", "portra400", 2)
    card = make_card(tmp_path / "card", roll=1, film="hp5", frames=3, loaded="2026-02-10 11:00:00")
    code, _ = run(capsys, "--card", card, "--out", out, "--roll", 1, "--roll-dir", out / "001-2026-02-10")
    assert code == 0
    assert {roll_of(c["jpg"]).name for c in core.calls} == {"001-2026-02-10"}
    assert not any(old.rglob("*.jpg"))


# ------------------------------------------------------------------ two rolls of one number and day: -2 and on

def shot_card(core, root, loaded, film, times):
    """A card with roll 001 loaded at loaded, its frames shot at times (HH:MM:SS of loaded's day), and the
    fake core told when each was shot (it writes that into the print's EXIF, as the core copies the RAW's)."""
    card = make_card(root, roll=1, film=film, frames=len(times), loaded=loaded)
    log = card / "DCIM/100CANON/ROLL_001.TXT"
    day = loaded[:10]
    lines = [ln for ln in log.read_text().splitlines() if not ln[:1].isdigit()]
    for i, t in enumerate(times, 1):
        lines.append(f"{i} IMG_{i:04d}.CR2 {day} {t} f/2.8")
        raw = card / f"DCIM/100CANON/IMG_{i:04d}.CR2"
        core.shot[str(raw)] = f"{day.replace('-', ':')} {t}"
    log.write_text("\n".join(lines) + "\n")
    return card


def prints_in(d, film):
    """The names in the film's folder of the roll's folder d."""
    return sorted(p.name for p in (Path(d) / f"{Path(d).name}-{film}").glob("*.jpg"))


def test_two_rolls_of_one_number_and_day_get_two_folders(core, tmp_path, capsys):
    """Two cards, each with its roll 001 loaded on the same day: the second goes to NNN-YYYY-MM-DD-2, and the
    first one's prints are not touched."""
    out = tmp_path / "Photos"
    a = shot_card(core, tmp_path / "A", "2026-02-10 09:00:00", "portra400", ["09:01:00", "09:02:00"])
    b = shot_card(core, tmp_path / "B", "2026-02-10 15:00:00", "hp5", ["15:01:00", "15:02:00", "15:03:00"])
    assert run(capsys, "--card", a, "--out", out)[0] == 0
    print1 = out / "001-2026-02-10" / "001-2026-02-10-portra400" / "IMG_0001.jpg"
    first = print1.read_bytes()
    core.calls.clear()
    code, ev = run(capsys, "--card", b, "--out", out, "--contact-sheet")
    assert code == 0
    assert {roll_of(c["jpg"]).name for c in core.calls} == {"001-2026-02-10-2"}
    assert prints_in(out / "001-2026-02-10", "portra400") == ["IMG_0001.jpg", "IMG_0002.jpg"]
    assert print1.read_bytes() == first
    assert prints_in(out / "001-2026-02-10-2", "hp5") == ["001-2026-02-10-2-hp5-contact.jpg", "IMG_0001.jpg", "IMG_0002.jpg", "IMG_0003.jpg"]
    assert develop.is_contact_sheet("001-2026-02-10-2-contact.jpg")
    # each card's roll is found in its own folder again: nothing to develop for either
    for card in (a, b):
        core.calls.clear()
        assert run(capsys, "--card", card, "--out", out)[0] == 0
        assert core.calls == []
    # a third roll 001 of that day: -3
    c = shot_card(core, tmp_path / "C", "2026-02-10 20:00:00", "portra400", ["20:01:00"])
    core.calls.clear()
    assert run(capsys, "--card", c, "--out", out, "--roll", 1, "--roll-dir", out / "001-2026-02-10-3")[0] == 0
    assert {roll_of(x["jpg"]).name for x in core.calls} == {"001-2026-02-10-3"}


def test_the_same_roll_again_stays_in_its_folder(core, tmp_path, capsys):
    """The same roll developed again (its prints, or its kept RAWs, say it is the same) goes to its own folder,
    never to a -2."""
    out = tmp_path / "Photos"
    a = shot_card(core, tmp_path / "A", "2026-02-10 09:00:00", "portra400", ["09:01:00", "09:02:00"])
    assert run(capsys, "--card", a, "--out", out)[0] == 0
    core.calls.clear()
    assert run(capsys, "--card", a, "--out", out, "--force")[0] == 0
    assert {roll_of(c["jpg"]).name for c in core.calls} == {"001-2026-02-10"}
    # with its RAWs kept: told by its log, even with no print left
    k = shot_card(core, tmp_path / "K", "2026-03-01 09:00:00", "hp5", ["09:01:00"])
    assert run(capsys, "--card", k, "--out", out, "--keep-raw")[0] == 0
    (out / "001-2026-03-01" / "001-2026-03-01-hp5" / "IMG_0001.jpg").unlink()
    core.calls.clear()
    assert run(capsys, "--card", k, "--out", out)[0] == 0
    assert {roll_of(c["jpg"]).name for c in core.calls} == {"001-2026-03-01"}
    assert sorted(p.name for p in out.iterdir()) == ["001-2026-02-10", "001-2026-03-01"]


def test_a_folder_nothing_tells_about_is_taken(core, tmp_path, capsys):
    """An empty folder of the name (a run stopped before its first print) is taken, not passed over."""
    out = tmp_path / "Photos"
    (out / "001-2026-02-10").mkdir(parents=True)
    a = shot_card(core, tmp_path / "A", "2026-02-10 09:00:00", "portra400", ["09:01:00"])
    assert run(capsys, "--card", a, "--out", out)[0] == 0
    assert sorted(p.name for p in out.iterdir()) == ["001-2026-02-10"]


def test_scan_shows_the_second_roll_in_its_folder(core, tmp_path, capsys, monkeypatch):
    """The window's scan of the second card and of the photos folder: each roll with its own folder."""
    import gui_api
    import sources
    monkeypatch.setattr(sources, "find_cards", lambda: [])
    monkeypatch.setattr(develop, "find_cards", lambda: [])
    out = tmp_path / "Photos"
    a = shot_card(core, tmp_path / "A", "2026-02-10 09:00:00", "portra400", ["09:01:00", "09:02:00"])
    b = shot_card(core, tmp_path / "B", "2026-02-10 15:00:00", "hp5", ["15:01:00"])
    assert run(capsys, "--card", a, "--out", out)[0] == 0
    res = gui_api.scan(b, out)
    (r,) = res["rolls"]
    assert Path(r["dir"]).name == "001-2026-02-10-2" and not r["frames"][0]["developed"]
    assert run(capsys, "--card", b, "--out", out)[0] == 0
    comp = gui_api.scan_computer(out)
    assert sorted((Path(x["dir"]).name, len(x["frames"])) for x in comp["rolls"]) == [
        ("001-2026-02-10-2-hp5", 1), ("001-2026-02-10-portra400", 2)]
