# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
"""For test_develop.py: a stand-in for the core (core/python/darkroom.py) that writes a small JPEG for each frame
and remembers what it was asked, and a card of empty RAW files with a roll log. No real RAW is read.

develop.py is imported with the real darkroom when the core is built (core/tools/build_host.sh, or $MFDEV_LIB),
and the stand-in is put in its place only inside these tests (monkeypatch). Without the core it stands in
for the darkroom module itself, so these tests run anyway.
"""
import sys
import types
from pathlib import Path

DESKTOP = Path(__file__).resolve().parent.parent
CORE_DATA = DESKTOP.parent / "core" / "data"


def fake_darkroom():
    m = types.ModuleType("darkroom")
    m.DATA = CORE_DATA
    m.calls = []
    m.portrait = set()          # frames (by RAW name) whose print comes out upright
    m.shot = {}                 # RAW path -> when it was shot ("YYYY:MM:DD HH:MM:SS"), into the print's EXIF as the core does

    def develop_frame(raw, out_jpg, film, **kw):
        from PIL import Image
        m.calls.append({"raw": Path(raw).name, "jpg": out_jpg, "film": film["key"], **kw})
        size = (40, 60) if Path(raw).name in m.portrait else (60, 40)
        im = Image.new("RGB", size, (200, 120, 60))
        when = m.shot.get(str(raw))
        if when:
            ex = Image.Exif()
            ex.get_ifd(0x8769)[0x9003] = when
            im.save(out_jpg, "JPEG", exif=ex)
        else:
            im.save(out_jpg, "JPEG")
        return {"w": size[0], "h": size[1], "ev": 0.1, "clip": 1.0, "secs": 0.01, "has_wb": True}

    m.develop_frame = develop_frame
    m.set_threads = lambda n: None
    # own LUTs and profiles: the core's own check and reading of a .cube and its profile ranges (no pixels), when
    # the core is built
    real = real_darkroom()
    if real is not None:
        for name in ("LUT_INPUTS", "LutError", "Lut", "lut_check", "load_lut", "Table", "load_table", "table_path",
                     "Film", "Profile", "PROFILE_LIMITS", "papers", "paper_kind", "filters"):
            setattr(m, name, getattr(real, name))
    return m


def real_darkroom():
    """core/python/darkroom.py with the built core, or None when the core is not built."""
    m = sys.modules.get("darkroom")
    if m is not None and hasattr(m, "_lib"):
        return m
    for p in (DESKTOP.parent / "core/python",):
        if str(p) not in sys.path:
            sys.path.insert(0, str(p))
    if m is None:
        try:
            import darkroom
            return darkroom
        except ImportError:
            return None
    return None


def import_develop():
    """develop (and gui_api), with the real darkroom if the core is built, else with the stand-in."""
    for p in (DESKTOP.parent / "core/python", DESKTOP):
        if str(p) not in sys.path:
            sys.path.insert(0, str(p))
    try:
        import darkroom  # noqa: F401
    except ImportError:                       # the core is not built: the library is missing
        sys.modules["darkroom"] = fake_darkroom()
    import develop
    return develop


def make_card(root, roll=1, film="portra400", frames=4, loaded="2026-12-05 10:00:00"):
    """A card with one roll: DCIM/100CANON/ROLL_nnn.TXT and an empty IMG_000n.CR2 for each frame."""
    d = Path(root) / "DCIM" / "100CANON"
    d.mkdir(parents=True, exist_ok=True)
    lines = [f"film = {film}", "exposures = 36", f"loaded = {loaded}"]
    for i in range(1, frames + 1):
        name = f"IMG_{i:04d}.CR2"
        (d / name).write_bytes(b"not a raw")
        lines.append(f"{i} {name} 2026-12-05 10:{i:02d}:00 f/2.8")
    (d / f"ROLL_{roll:03d}.TXT").write_text("\n".join(lines) + "\n")
    return Path(root)
