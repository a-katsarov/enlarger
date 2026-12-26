# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
"""sources.py and its commands in gui_api.py, on fake cards, photos folders and cameras."""

import json
import os
import subprocess
import sys
from pathlib import Path

import develop
import gui_api
import sources
from fakes import FILMS, FILM_LIST, log, mfilm_card, print_jpeg, sony_card, touch, NoCameras

DESKTOP = Path(__file__).resolve().parent.parent


# ------------------------------------------------------------------ cards

def test_find_cards_linux(tmp_path, monkeypatch):
    media = tmp_path / "media" / "me"
    mfilm_card(media / "EOS_DIGITAL")
    (media / "USB_STICK").mkdir(parents=True)               # no DCIM: not a card
    sony_card(tmp_path / "run" / "me" / "SONY")
    monkeypatch.setattr(sources, "card_roots", lambda: [media, tmp_path / "run" / "me", tmp_path / "gone"])
    monkeypatch.setattr(sources.sys, "platform", "linux")
    cards = sources.find_cards()
    assert [c.name for c in cards] == ["EOS_DIGITAL", "SONY"]
    assert sources.card_name(cards[0]) == "EOS_DIGITAL"


def test_card_roots_by_system(monkeypatch):
    monkeypatch.setenv("USER", "anna")
    monkeypatch.setattr(sources.sys, "platform", "linux")
    assert sources.card_roots() == [Path("/media/anna"), Path("/run/media/anna")]
    monkeypatch.setattr(sources.sys, "platform", "darwin")
    assert sources.card_roots() == [Path("/Volumes")]


class FakeKernel32:
    """ctypes.windll.kernel32 of a Windows with C: (the system), D: (a card reader, empty) and E: (a card)."""
    def __init__(self):
        self.modes = []

    def SetErrorMode(self, m):
        self.modes.append(m)

    def GetLogicalDrives(self):
        return 0b11100                                     # C, D, E

    def GetVolumeInformationW(self, root, buf, n, *rest):
        if root.startswith("E"):
            buf.value = "EOS_DIGITAL"
            return 1
        return 0


def test_windows_drives(monkeypatch):
    import ctypes
    k = FakeKernel32()
    monkeypatch.setattr(ctypes, "windll", type("W", (), {"kernel32": k})(), raising=False)
    monkeypatch.setenv("SystemDrive", "C:")
    assert [str(p) for p in sources._windows_drives()] == ["D:\\", "E:\\"]
    assert k.modes == [1]                                   # no "insert a disk" box for the empty reader
    monkeypatch.setattr(sources.sys, "platform", "win32")
    assert sources.card_name(Path("E:\\")) == "EOS_DIGITAL (E:)"
    assert sources.card_name(Path("D:\\")) == "D:"


def test_find_cards_windows(tmp_path, monkeypatch):
    mfilm_card(tmp_path / "E")
    (tmp_path / "D").mkdir()
    monkeypatch.setattr(sources.sys, "platform", "win32")
    monkeypatch.setattr(sources, "_windows_drives", lambda: [tmp_path / "D", tmp_path / "E", tmp_path / "F"])
    assert sources.find_cards() == [tmp_path / "E"]


def test_find_cards_macos(tmp_path, monkeypatch):
    vols = tmp_path / "Volumes"
    mfilm_card(vols / "NO NAME")
    vols.mkdir(exist_ok=True)
    (vols / "Macintosh HD").symlink_to("/")
    monkeypatch.setattr(sources.sys, "platform", "darwin")
    monkeypatch.setattr(sources, "card_roots", lambda: [vols])
    assert sources.find_cards() == [vols / "NO NAME"]
    assert sources.card_name(vols / "NO NAME") == "NO NAME"


def test_roll_numbers(tmp_path):
    card = mfilm_card(tmp_path / "C")
    log(card / "DCIM" / "101CANON", 2, "portra800", [(3, "IMG_0004.CR2")])     # past IMG_9999: one roll, two logs
    log(card / "DCIM" / "101CANON", 5, "hp5", [])
    assert sources.roll_numbers(card) == {2, 5}


# ------------------------------------------------------------------ photos in no roll

def test_unrolled_mfilm_card(tmp_path):
    card = mfilm_card(tmp_path / "C")
    groups = sources.unrolled(card)
    # the logged frames (also the one the log names IMG_ and the camera saved as _MG_) and the prints are not there
    assert [(Path(g["dir"]).name, [f["name"] for f in g["files"]]) for g in groups] == [("100CANON", ["IMG_0003.CR2"])]


def test_unrolled_other_brand(tmp_path):
    card, files = sony_card(tmp_path / "S")
    (g,) = sources.unrolled(card)
    assert [f["name"] for f in g["files"]] == ["DSC01000.ARW", "DSC01001.ARW", "DSC01002.ARW"]
    f = g["files"][0]
    assert f["jpg"].endswith("DSC01000.JPG") and g["files"][1]["jpg"] is None
    assert f["bytes"] == 64 and len(f["mtime"]) == 19
    assert sources.unrolled(tmp_path / "nothing") == []


# ------------------------------------------------------------------ rolls loaded by hand

def test_load_roll(tmp_path):
    card, files = sony_card(tmp_path / "S", n=3)
    rolls, out = tmp_path / "data" / "rolls", tmp_path / "Photos"
    (out / "007-2026-12-01").mkdir(parents=True)          # a roll folder already there: the number goes past it
    r = sources.load_roll(rolls, card, "portra400", [str(f) for f in files], out, FILMS)
    assert "error" not in r, r
    assert r["manual"] and r["id"] == r["number"] == 8
    assert r["film"] == "portra400" and r["known"] and r["exposures"] == 3
    # in the order they were shot (their times), not by name
    assert [f["name"] for f in r["frames"]] == ["DSC01002", "DSC01001", "DSC01000"]
    assert [f["no"] for f in r["frames"]] == [1, 2, 3]
    assert all(f["state"] == "ok" and not f["developed"] for f in r["frames"])
    assert Path(r["dir"]).parent == out and Path(r["dir"]).name.startswith("008-")
    # a roll log develop.py reads as it reads RAWs kept on the computer: develop.py --card SRC --roll 8
    (rr,) = develop.read_rolls(Path(r["src"]))
    assert rr.number == 8 and rr.film == "portra400" and [Path(f.path) for f in rr.frames] == files[::-1]
    assert rr.rewound and rr.exposures == 3
    # the photos are in a roll now, and the next roll gets the next number
    assert sources.unrolled(card, sources.manual_rolls(rolls, card)) == []
    touch(card / "DCIM" / "100MSDCF" / "DSC01100.ARW")
    r2 = sources.load_roll(rolls, card, "hp5", [str(card / "DCIM" / "100MSDCF" / "DSC01100.ARW")], out, FILMS)
    assert r2["number"] == 9
    # the card itself is not changed
    assert sorted(p.name for p in (card / "DCIM" / "100MSDCF").iterdir()) == [
        "DSC01000.ARW", "DSC01000.JPG", "DSC01001.ARW", "DSC01002.ARW", "DSC01100.ARW", "DSC09999.JPG"]


def test_load_roll_refuses(tmp_path):
    card, files = sony_card(tmp_path / "S", n=2)
    rolls, out = tmp_path / "rolls", tmp_path / "Photos"
    other = touch(tmp_path / "elsewhere" / "DSC05555.ARW")
    jpg = card / "DCIM" / "100MSDCF" / "DSC09999.JPG"
    f = [str(x) for x in files]
    assert sources.load_roll(rolls, card, "nofilm", f, out, FILMS)["error"] == "unknown_film"
    assert sources.load_roll(rolls, card, "portra400", [], out, FILMS)["error"] == "no_files"
    assert sources.load_roll(rolls, card, "portra400", f * 19, out, FILMS)["error"] == "too_many"
    assert sources.load_roll(rolls, card, "portra400", [str(other)], out, FILMS)["error"] == "bad_file"
    assert sources.load_roll(rolls, card, "portra400", [str(jpg)], out, FILMS)["error"] == "bad_file"
    assert sources.load_roll(rolls, card, "portra400", [f[0] + "x"], out, FILMS)["error"] == "not_found"
    assert sources.load_roll(rolls, tmp_path / "gone", "portra400", f, out, FILMS)["error"] == "no_source"
    twin = touch(card / "DCIM" / "101MSDCF" / files[0].name)
    assert sources.load_roll(rolls, card, "portra400", [f[0], str(twin)], out, FILMS)["error"] == "same_name"
    assert not rolls.exists()                              # nothing written for a refused roll
    assert "error" not in sources.load_roll(rolls, card, "portra400", f[:1], out, FILMS)
    assert sources.load_roll(rolls, card, "portra400", f, out, FILMS)["error"] == "in_a_roll"
    mcard = mfilm_card(tmp_path / "C")                    # a frame an M-Film log names
    logged = str(mcard / "DCIM" / "100CANON" / "IMG_0001.CR2")
    assert sources.load_roll(rolls, mcard, "portra400", [logged], out, FILMS)["error"] == "in_a_roll"


def test_load_roll_up_to_36(tmp_path):
    card, files = sony_card(tmp_path / "S", n=37)
    f = [str(x) for x in files]
    assert sources.load_roll(tmp_path / "r", card, "portra400", f, tmp_path / "o", FILMS)["error"] == "too_many"
    assert sources.load_roll(tmp_path / "r", card, "portra400", f[:36], tmp_path / "o", FILMS)["exposures"] == 36


def test_load_roll_path_with_space(tmp_path):
    card, files = sony_card(tmp_path / "NO NAME")         # macOS names a FAT card so
    rolls = tmp_path / "rolls"
    r = sources.load_roll(rolls, card, "portra400", [str(files[0])], tmp_path / "o", FILMS)
    assert "error" not in r, r
    (rr,) = develop.read_rolls(Path(r["src"]))
    assert rr.frames[0].path.exists() and rr.frames[0].path.resolve() == files[0].resolve()
    assert r["frames"][0]["cr2"] == str(files[0].resolve())


def test_unload_roll(tmp_path):
    card, files = sony_card(tmp_path / "S", n=2)
    rolls, out = tmp_path / "rolls", tmp_path / "Photos"
    r = sources.load_roll(rolls, card, "portra400", [str(x) for x in files], out, FILMS)
    assert sources.unload_roll(rolls, card, 99)["error"] == "not_found"
    assert sources.unload_roll(rolls, card, r["id"]) == {"ok": True, "id": r["id"]}
    assert sources.manual_rolls(rolls, card) == []
    assert all(x.exists() for x in files)                  # the photos stay
    assert len(sources.unrolled(card)[0]["files"]) == 2


def test_manual_roll_developed(tmp_path):
    card, files = sony_card(tmp_path / "S", n=2)
    rolls, out = tmp_path / "rolls", tmp_path / "Photos"
    r = sources.load_roll(rolls, card, "portra400", [str(x) for x in files], out, FILMS)
    assert r["developed_all"] is False
    for f in r["frames"]:
        touch(Path(f["jpg"]))
    (rr,) = sources.manual_rolls(rolls, card)
    e = sources.roll_entry(rr, r["src"], out, True, FILMS, manual=True)
    assert e["developed_all"] is True and all(f["developed"] for f in e["frames"])


# ------------------------------------------------------------------ the photos folder

def test_jpeg_info(tmp_path):
    p = print_jpeg(tmp_path / "a.jpg")
    assert sources.jpeg_info(p) == {"desc": "KODAK Portra 800", "when": "2026-12-06 18:03:58", "shutter": "1/10",
                                    "iso": 800, "fstop": "5"}
    assert sources.film_by_title("kodak  portra 800", FILM_LIST) == "portra800"
    assert sources.film_by_title("Something else", FILM_LIST) is None


def photos_folder(out):
    """002: prints only (its RAWs never kept); 001: kept RAWs with the log; 004: prints with no description,
    and a contact sheet; other folders that are not rolls."""
    print_jpeg(out / "002-2026-12-06" / "_MG_8996.jpg", when="2026:12:06 18:04:52")
    print_jpeg(out / "002-2026-12-06" / "_MG_8994.jpg", when="2026:12:06 18:03:58")
    print_jpeg(out / "002-2026-12-06" / "IMG_9100.jpg", when="2026:12:06 19:00:00")
    raw = out / "001-2026-12-05" / "RAW"
    touch(raw / "IMG_0001.CR2")
    log(raw, 1, "portra400", [(1, "IMG_0001.CR2")], loaded="2026-12-05 10:00:00")
    print_jpeg(out / "001-2026-12-05" / "IMG_0001.jpg", desc="KODAK Portra 400")
    print_jpeg(out / "004-2026-12-09" / "DSC01000.jpg", desc=None, when=None)
    print_jpeg(out / "004-2026-12-09" / "contact-sheet.jpg")
    print_jpeg(out / "holiday" / "x.jpg")
    (out / "003-2026-12-07").mkdir()                       # empty


def test_rawless_rolls(tmp_path):
    out = tmp_path / "Photos"
    photos_folder(out)
    assert [d.name for d in sources.computer_roll_dirs(out)] == ["001-2026-12-05", "002-2026-12-06", "004-2026-12-09"]
    rolls = sources.rawless_rolls(out, FILM_LIST, cache=tmp_path / "cache")
    assert [r["number"] for r in rolls] == [2, 4]
    r2, r4 = rolls
    assert r2["rawless"] and r2["film"] == "portra800" and r2["known"] and r2["film_title"] == "KODAK Portra 800"
    assert r2["loaded"] == "2026-12-06" and r2["exposures"] == 3
    assert [f["name"] for f in r2["frames"]] == ["_MG_8994", "_MG_8996", "IMG_9100"]   # in the order shot
    f = r2["frames"][0]
    assert f["cr2"] == f["jpg"] and f["developed"] and f["raw"] is False
    assert (f["shutter"], f["iso"], f["fstop"], f["when"]) == ("1/10", 800, "5", "2026-12-06 18:03:58")
    assert r4["film"] == "" and not r4["known"] and [f["name"] for f in r4["frames"]] == ["DSC01000"]
    assert (tmp_path / "cache" / "jpeg-exif.json").exists()


def test_scan_computer(tmp_path):
    out = tmp_path / "Photos"
    photos_folder(out)
    res = gui_api.scan_computer(out, tmp_path / "cache")
    assert "error" not in res and res["source"] == "kept" and res["computer"] and res["unrolled"] == []
    assert [(r["number"], bool(r.get("rawless"))) for r in res["rolls"]] == [(1, False), (2, True), (4, True)]
    assert res["rolls"][0]["frames"][0]["kept"] is True
    empty = gui_api.scan_computer(tmp_path / "nothing", None)
    assert empty["error"] == "no_rolls" and empty["rolls"] == []


def test_scan_computer_two_rolls_of_one_number(tmp_path, monkeypatch):
    """001 from an old card and 001 from a new one, both kept in the photos folder: two rolls, each with its own
    folder, film and frames; with the new card in, its 001 and the old kept one are two rolls too."""
    monkeypatch.setattr(sources, "find_cards", lambda: [])
    out = tmp_path / "Photos"
    for loaded, film, n in (("2025-06-01 09:00:00", "portra400", 2), ("2026-02-10 11:00:00", "hp5", 3)):
        d = out / f"001-{loaded[:10]}" / develop.RAW_DIR
        names = [touch(d / f"IMG_{i:04d}.CR2", loaded.encode()).name for i in range(1, n + 1)]
        log(d, 1, film, [(i, x) for i, x in enumerate(names, 1)], loaded=loaded)
    res = gui_api.scan_computer(out, None)
    got = [(r["number"], r["film"], len(r["frames"]), Path(r["dir"]).name) for r in res["rolls"]]
    assert got == [(1, "portra400", 2, "001-2025-06-01"), (1, "hp5", 3, "001-2026-02-10")]
    assert {Path(f["cr2"]).parent.parent.name for f in res["rolls"][1]["frames"]} == {"001-2026-02-10"}
    card = mfilm_card(tmp_path / "card")                    # roll 2 on it
    newer = out / "002-2026-11-01" / develop.RAW_DIR            # an older roll 2, from another card
    log(newer, 2, "portra800", [(1, "IMG_0001.CR2")], loaded="2026-11-01 10:00:00")
    touch(newer / "IMG_0001.CR2")
    res = gui_api.scan(card, out)
    assert sorted((r["number"], Path(r["dir"]).name, r["on_card"]) for r in res["rolls"]) == [
        (1, "001-2025-06-01", False), (1, "001-2026-02-10", False), (2, "002-2026-11-01", False),
        (2, "002-2026-12-06", True)]


# ------------------------------------------------------------------ scan with the photos in no roll

def test_scan_unrolled_and_manual(tmp_path, monkeypatch):
    monkeypatch.setattr(sources, "find_cards", lambda: [])
    card, files = sony_card(tmp_path / "S", n=3)
    rolls, out = tmp_path / "rolls", tmp_path / "Photos"
    res = gui_api.scan_source(card, out, tmp_path / "cache", rolls)
    assert res["source"] == "card" and res["rolls"] == []
    assert [f["name"] for f in res["unrolled"][0]["files"]] == ["DSC01000.ARW", "DSC01001.ARW", "DSC01002.ARW"]
    sources.load_roll(rolls, card, "portra400", [str(files[0]), str(files[1])], out, FILMS)
    res = gui_api.scan_source(card, out, tmp_path / "cache", rolls)
    (m,) = res["rolls"]
    assert m["manual"] and m["exposures"] == 2 and m["frames"][0]["shutter"] == ""
    assert [f["name"] for f in res["unrolled"][0]["files"]] == ["DSC01002.ARW"]
    # without --rolls (an older main.js): the same as before, plus unrolled
    assert len(gui_api.scan_source(card, out, None, None)["unrolled"][0]["files"]) == 3


def test_scan_mfilm_card_unchanged(tmp_path, monkeypatch):
    card = mfilm_card(tmp_path / "C")
    monkeypatch.setattr(sources, "find_cards", lambda: [card])
    res = gui_api.scan_source(None, tmp_path / "Photos", None, tmp_path / "rolls")   # the one card opens by itself
    assert res["card"] == str(card) and res["cards"] == [str(card)]
    assert [r["number"] for r in res["rolls"]] == [2] and not res["rolls"][0].get("manual")
    assert [f["name"] for f in res["unrolled"][0]["files"]] == ["IMG_0003.CR2"]
    # the rest is scan()'s own answer (cards: there, of the real computer, develop.find_cards; free: the disk's free
    # space, which changes from one scan to the next)
    old = gui_api.scan(card, tmp_path / "Photos")
    own = ("unrolled", "cards", "free")
    assert {k: v for k, v in res.items() if k not in own} == {k: v for k, v in old.items() if k not in own}


# ------------------------------------------------------------------ sources() and the command line

def test_sources(tmp_path, monkeypatch):
    mcard, (scard, files) = mfilm_card(tmp_path / "EOS"), sony_card(tmp_path / "SONY")
    out = tmp_path / "Photos"
    photos_folder(out)
    monkeypatch.setattr(sources, "find_cards", lambda: [mcard, scard])
    rolls = tmp_path / "rolls"
    sources.load_roll(rolls, scard, "portra400", [str(files[0])], out, FILMS)
    res = sources.sources(out, rolls, layer=NoCameras())
    assert res["cards"] == [
        {"path": str(mcard), "name": "EOS", "rolls": 1, "free": res["cards"][0]["free"], "photos": 1},
        {"path": str(scard), "name": "SONY", "rolls": 1, "free": res["cards"][1]["free"], "photos": 2}]
    assert res["cards"][0]["free"] > 0
    assert res["computer"] == {"path": str(out), "rolls": 3} and res["cameras"] == []
    assert sources.sources(tmp_path / "empty", rolls, layer=NoCameras())["computer"] is None


def api(*args, env=None):
    r = subprocess.run([sys.executable, str(DESKTOP / "gui_api.py"), *map(str, args)], capture_output=True,
                       text=True, env={**os.environ, **(env or {})}, timeout=60)
    assert r.returncode == 0, r.stderr
    return json.loads(r.stdout)


def test_command_line(tmp_path):
    card, files = sony_card(tmp_path / "S", n=2)
    rolls, out = tmp_path / "rolls", tmp_path / "Photos"
    r = api("load-roll", "--rolls", rolls, "--source", card, "--film", "portra400", "--out", out, "--", *files)
    assert r["manual"] and r["exposures"] == 2 and "shutter" in r["frames"][0]
    s = api("scan", "--card", card, "--out", out, "--rolls", rolls)
    assert [x["number"] for x in s["rolls"]] == [r["number"]] and s["unrolled"] == []
    assert api("unload-roll", "--rolls", rolls, "--source", card, "--roll", r["id"])["ok"]
    assert api("load-roll", "--rolls", rolls, "--source", tmp_path / "gone", "--film", "x", "f")["error"] == "no_source"
    d = api("camera-diag")
    assert d["lines"][0]["code"] == "system"
    assert set(api("sources", "--out", out, "--rolls", rolls)) == {"cards", "computer", "cameras"}
    assert api("scan-computer", "--out", out)["error"] == "no_rolls"


def test_camera_is_only_read(tmp_path, monkeypatch, capsys):
    card = mfilm_card(tmp_path / "C")
    before = (card / "DCIM" / "100CANON" / "ROLL_002.TXT").read_text()
    monkeypatch.setattr(sources, "is_camera_path", lambda p: True)
    for argv in (["delete", "--card", card, "--roll", "2"], ["rewind", "--card", card, "--roll", "2"],
                 ["reopen", "--card", card, "--roll", "2"]):
        monkeypatch.setattr(sys, "argv", ["gui_api.py", *map(str, argv)])
        assert gui_api.main() == 0
        assert json.loads(capsys.readouterr().out)["error"] == "readonly"
    assert (card / "DCIM" / "100CANON" / "ROLL_002.TXT").read_text() == before
    assert (card / "DCIM" / "100CANON" / "IMG_0001.CR2").exists()
