#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
"""What the window (gui/) asks of the darkroom, answered as JSON on stdout.

    gui_api.py scan --out DIR [--card DIR] [--cache DIR]
                                             the cards, the rolls on one, each frame (its shutter speed and ISO
                                             too, kept in CACHE/exif.json) and whether it is developed
    gui_api.py thumbs CACHE [--size N] FILE...  a small picture of each frame (CR2) or print (JPEG), one JSON
                                             line each as it is made

    gui_api.py delete --card DIR --roll N [--roll N ...] [--out DIR] [--dry-run]
                                             delete rolls from the card (only rewound or broken ones):
                                             their logs, RAW files, RAW+JPEG JPEGs and the camera's prints

    gui_api.py preview CACHE --film KEY [--ev E] [--date DAY] [--large] [PROFILE] FILE...
                                             each frame developed small (PREVIEW_W on its longer side; --large:
                                             PREVIEW_LARGE_W) as the film, with the exposure correction (the
                                             roll's and the frame's, added up), DAY in its corner as develop.py
                                             --date puts it there and, for an own profile on the
                                             film, its options (develop.py's: --lut FILE
                                             --lut-input FORMAT --grain-size X --grain-amount X --halation X
                                             --softness X --kelvin K --no-grain --film-wb): what the print will
                                             look like; one JSON line each as it is made (a LUT that cannot be read:
                                             the film's own colours, and "lut_error" says why)

    gui_api.py serve CACHE                   the same previews for as long as the window is open, asked for as JSON
                                             lines on stdin (PreviewServer): the frames read small stay in memory, and
                                             the roll in the enlarger is read in the background

    gui_api.py speed                         frames at a time at each speed of developing (develop.py --speed)
    gui_api.py lut-check FILE [--film KEY] [--input FORMAT]
                                             whether a .cube file can stand in for a film's colour table
    gui_api.py profile-check --film KEY [PROFILE]
                                             whether an own profile can be made on the film with these options
                                             (and its LUT, if it has one, read)

    gui_api.py self-check                    whether everything developing opens is there: each film on a small grey
                                             picture (the builds run it on the frozen backend); exit 1 if not

    gui_api.py keep --card DIR --out DIR --roll N [--roll N ...]
                                             copy the rolls' RAWs and logs to their folders (NNN-YYYY-MM-DD/RAW/)
                                             without developing; one JSON line a frame

    gui_api.py rewind --card DIR --roll N [--dry-run]
                                             rewind the roll still in the camera, as the camera does: a
                                             "# rewound" line in its log and filmroll.loaded = 0 in the
                                             camera's ML/SETTINGS/FILMOS.CFG

    gui_api.py reopen --card DIR --roll N [--out DIR] [--dry-run]
                                             put the card's last roll back in the camera to shoot the rest:
                                             frames logged without a file and the "# rewound" line leave its
                                             log, and FILMOS.CFG loads it again with that many frames shot

Developing itself is develop.py --json. Only delete, rewind and reopen write to the card.
"""

import argparse
import functools
import time
import hashlib
import io
import itertools
import json
import os
import re
import shutil
import struct
import sys
import threading
from collections import OrderedDict, deque
from pathlib import Path

# develop.py finds the darkroom (core/python/darkroom.py, the shared C++ core) and its data
# (darkroom.DATA); in the frozen backend (tools/build_appimage.sh) everything sits next to this file
HERE = Path(getattr(sys, "_MEIPASS", None) or Path(__file__).resolve().parent)
sys.path.insert(0, str(HERE))
import develop  # noqa: E402
import darkroom  # noqa: E402

THUMB = 480          # the longer side of a thumbnail, in pixels


# ------------------------------------------------------------------ scan

def tables_source():
    """film key -> where its colour table comes from (lut, spektrafilm, look), from TABLES.txt."""
    out = {}
    p = darkroom.DATA / "tables/TABLES.txt"
    if p.exists():
        for line in p.read_text().splitlines():
            if line.startswith("#") or not line.strip():
                continue
            t = line.split()
            if len(t) >= 3:
                out[t[1]] = t[2]
    return out


def film_filters(film):
    """The filters a film can be shot through (their keys); none when their data cannot be read (filter_list)."""
    try:
        return [f["key"] for f in darkroom.filters(film)]
    except RuntimeError:
        return []


def _film_list():
    """films.json, and its films for the window: each with where its table comes from and its filters."""
    data, _ = develop.load_films()
    src = tables_source()
    return data, [{**f, "table": src.get(f["key"], ""), "filters": film_filters(f)} for f in data["films"]]


def free_bytes(path):
    p = Path(path)
    while not p.exists() and p != p.parent:
        p = p.parent
    try:
        return shutil.disk_usage(p).free
    except OSError:
        return None


def shot_exif(path):
    """The shutter speed (as the camera shows it: 1/60, 0.5", 30") and the ISO of a CR2, from its EXIF IFD:
    the TIFF structure at the head of the file is read, a few small reads, never the RAW."""
    with open(path, "rb") as f:
        def rd(off, n):
            f.seek(off)
            b = f.read(n)
            if len(b) < n:
                raise ValueError("short")
            return b
        bo = {b"II": "<", b"MM": ">"}.get(rd(0, 2))
        if not bo:
            return "", None
        u16 = lambda off: struct.unpack(bo + "H", rd(off, 2))[0]
        u32 = lambda off: struct.unpack(bo + "I", rd(off, 4))[0]

        def entries(off):
            n = u16(off)
            raw = rd(off + 2, 12 * n)
            for i in range(n):
                tag, typ, cnt = struct.unpack_from(bo + "HHI", raw, 12 * i)
                yield tag, typ, cnt, off + 2 + 12 * i + 8      # where the value (or its offset) is

        exif = next((u32(v) for tag, _, _, v in entries(u32(4)) if tag == 0x8769), None)
        if not exif:
            return "", None
        shutter, iso = "", None
        for tag, typ, cnt, v in entries(exif):
            if tag == 0x829A and typ == 5:                      # ExposureTime, a rational
                at = u32(v)
                num, den = u32(at), u32(at + 4)
                if num and den:
                    t = num / den
                    shutter = f"1/{round(1 / t)}" if t < 0.29 else f'{round(t, 1):g}"'
            elif tag == 0x8827 and typ in (3, 4):               # ISOSpeedRatings, the first of them
                iso = u16(v) if typ == 3 else u32(v)
        return shutter, iso


def shots_exif(paths, cache=None):
    """shot_exif of each path, by path; with cache, remembered there by path, size and time."""
    store, out, changed = {}, {}, False
    f = Path(cache) / "exif.json" if cache else None
    if f and f.exists():
        try:
            store = json.loads(f.read_text())
        except (OSError, ValueError):
            store = {}
    for p in paths:
        try:
            st = os.stat(p)
        except OSError:
            continue
        key = f"{os.path.abspath(p)}|{st.st_size}|{int(st.st_mtime)}"
        if key not in store:
            try:
                store[key] = list(shot_exif(p))
            except (OSError, ValueError, struct.error):
                store[key] = ["", None]
            changed = True
        out[p] = store[key]
    if f and changed:
        f.parent.mkdir(parents=True, exist_ok=True)
        tmp = f.with_suffix(".part")
        tmp.write_text(json.dumps(store))
        os.replace(tmp, f)
    return out


def scan(card, out, cache=None):
    data, film_list = _film_list()
    films = {f["key"] for f in film_list}
    cards = [str(c) for c in develop.find_cards()]
    res = {"mfilm_version": data.get("mfilm_version", "?"), "films": film_list, "cards": cards,
           "out": str(out), "free": free_bytes(out), "card": None, "rolls": [], "papers": paper_list(),
           "filters": filter_list()}
    if not card:
        if len(cards) != 1:
            return res
        card = Path(cards[0])
    card = Path(card)
    res["card"] = str(card)
    res["card_name"] = card.name
    # a card, or the folder the rolls were developed into with their RAWs kept (develop.py --keep-raw)
    on_card = develop.is_card(card)
    res["source"] = "card" if on_card else "kept"
    if not on_card and not develop.roll_logs(card):
        res["error"] = "no_dcim"
        return res
    def add(r, src, here):
        """here: the roll is read from the card (else from its RAWs kept in out)."""
        d = develop.roll_dir(out, r)
        versions = develop.print_dirs(d, data["films"], r.film)
        frames, size = [], 0
        for fr in r.frames:
            state = "ok"
            jpg, developed = sources.shown_print(d, versions, r.film, fr.path.stem)
            local = develop.kept_raw(out, r, fr.path) if here else fr.path
            kept = local.exists() and (not here or develop.same_file(fr.path, local) or not fr.path.exists())
            if fr.path.exists():
                size += fr.path.stat().st_size
            elif not kept:
                state = "jpeg" if fr.path.with_suffix(".JPG").exists() else "missing"
            # cr2: what is read for thumbnails and previews (the kept copy if there is one); card: the
            # path develop.py names in its progress, so a frame can be found by either
            frames.append({"no": fr.no, "name": fr.path.stem, "cr2": str(local if kept else fr.path), "card": str(fr.path),
                           "when": fr.when, "fstop": fr.fstop, "state": state, "jpg": str(jpg),
                           "developed": developed, "kept": kept})
        res["rolls"].append({"number": r.number, "film": r.film, "known": r.film in films,
                             "exposures": r.exposures, "loaded": r.loaded, "rewound": r.rewound,
                             "broken": r.broken, "note": r.note,
                             "dir": str(d), "bytes": size, "frames": frames,
                             "on_card": here, "src": str(src), "kept_roll": (d / develop.RAW_DIR).is_dir(),
                             "prints": sources.prints_json(versions)})

    seen = set()
    for r in develop.read_rolls(card):
        add(r, card, on_card)
        seen.add((r.number, r.loaded))
    # with a card: the rolls whose RAWs were kept on the computer and are no longer on the card
    if on_card and Path(out).is_dir() and develop.roll_logs(out):
        for r in develop.read_rolls(Path(out)):
            if (r.number, r.loaded) not in seen and not r.broken:
                add(r, out, False)
    # the shutter speed and ISO of each frame, which the roll's log does not have
    frames = [fr for r in res["rolls"] for fr in r["frames"] if fr["state"] == "ok"]
    ex = shots_exif([fr["cr2"] for fr in frames], cache)
    for fr in frames:
        fr["shutter"], fr["iso"] = ex.get(fr["cr2"], ["", None])
    return res


def filter_list():
    """The colour filters for the window's choice, in their order: [{"key", "name", "factor"}] (filters.json). None
    when it is not there or cannot be read: rolls are read and developed without them all the same, and self_check
    says what is wrong."""
    try:
        return [{k: f.get(k) for k in ("key", "name", "factor")} for f in develop.load_filters().values()]
    except (OSError, ValueError, KeyError, TypeError, AttributeError):
        return []


@functools.lru_cache(maxsize=1)
def paper_list():
    """The photographic papers for the window's choice (papers.json without its curves), each with paperWhite, its bare
    paper as the core prints it."""
    _, films = develop.load_films()
    tones = {**darkroom.paper_tones(films["hp5"]), **darkroom.paper_tones(films["portra400"])}

    def on(key, rgb):
        return "#" + "".join(f"{min(max(round(tones[key][c][v]), 0), 255):02x}" for c, v in enumerate(rgb))
    return [{**{k: v for k, v in p.items() if k not in ("curves", "source", "tint")},
             "paperWhite": on(p["key"], (243,) * 3 if p["kind"] == "bw" else (238,) * 3)} for p in darkroom.papers()]


# ------------------------------------------------------------------ thumbnails

def embedded_jpeg(cr2):
    """The big JPEG Canon puts in IFD0 of a CR2, and the frame's orientation,
    read without reading the RAW itself (a few MB, not 25)."""
    from PIL import Image
    with Image.open(cr2) as im:
        ex = im.getexif()
        off, n = ex.get(0x0111), ex.get(0x0117)
        orient = ex.get(0x0112, 1)
    if isinstance(off, tuple):
        off = off[0]
    if isinstance(n, tuple):
        n = n[0]
    if not off or not n:
        return None, orient
    with open(cr2, "rb") as f:
        f.seek(off)
        data = f.read(n)
    return (data if data[:2] == b"\xff\xd8" else None), orient


def thumb(cr2, cache, size=THUMB):
    """A small JPEG of a CR2 (its embedded picture) or of a developed print."""
    from PIL import Image
    st = os.stat(cr2)
    key = hashlib.sha1(f"{os.path.abspath(cr2)}|{st.st_size}|{int(st.st_mtime)}|{size}".encode()).hexdigest()[:20]
    out = Path(cache) / f"{key}.jpg"
    if out.exists():
        return out
    data, orient = None, 1
    if str(cr2).lower().endswith((".jpg", ".jpeg")):
        with open(cr2, "rb") as f:
            data = f.read()                       # a print: upright already
    else:
        try:
            data, orient = embedded_jpeg(cr2)
        except Exception:
            pass
    if data:
        im = Image.open(io.BytesIO(data))
        im.draft("RGB", (size, size))            # the JPEG decoder scales down as it reads: fast
    else:
        # no JPEG inside the RAW: the frame itself, read quickly (LINEAR) and shown as it was shot
        # (already turned upright by LibRaw)
        import numpy as np
        lin, _ = darkroom.linear(str(cr2), "LINEAR")
        h, w = lin.shape[:2]
        k = size / max(w, h)
        small = darkroom.shrink(lin, max(1, round(w * k)), max(1, round(h * k)))
        im = Image.fromarray((np.clip(small, 0, 1) ** (1 / 2.2) * 255 + 0.5).astype(np.uint8), "RGB")
        orient = 1
    im = im.convert("RGB")
    im.thumbnail((size, size), Image.LANCZOS)
    turn = {3: Image.Transpose.ROTATE_180, 6: Image.Transpose.ROTATE_270, 8: Image.Transpose.ROTATE_90}.get(orient)
    if turn:
        im = im.transpose(turn)
    out.parent.mkdir(parents=True, exist_ok=True)
    tmp = out.with_suffix(".part")
    im.save(tmp, "JPEG", quality=85)
    os.replace(tmp, out)
    return out


# ------------------------------------------------------------------ deleting rolls from the card
#
# The only thing that writes to the card, and only when the window asks. A roll still in the
# camera is refused: the camera keeps appending to its log, and a deleted log comes back without
# its header (a broken roll). The camera's roll number lives in its own config, not in files.

def _inside(p, dcim):
    """p itself (not a link) and every folder up to DCIM resolve to a file inside DCIM."""
    try:
        if p.is_symlink() or not p.is_file():
            return False
        rp = p.resolve(strict=True)
        return rp.is_relative_to(dcim) and rp != dcim
    except OSError:
        return False


def _print_rolls(folder):
    """The camera's own prints folder (DCIM/DECmmdd): {ROLLnnn.TXT: (roll, [listed names])}."""
    out = {}
    for t in sorted(folder.glob("ROLL[0-9][0-9][0-9].TXT")):
        roll, names = None, []
        try:
            for line in t.read_text(errors="replace").splitlines():
                line = line.strip()
                m = re.match(r"roll\s*=\s*(\d+)$", line)
                if m:
                    roll = int(m.group(1))
                elif re.match(r"^[\w-]+\.jpe?g$", line, re.I):
                    names.append(line.upper())
        except OSError:
            continue
        out[t] = (roll, names)
    return out


# The camera's prints folder for a day (fos_lab.c day_dir): "Sep0906 Portra400", "Sep0906 Portra400 2",
# or on a card without long names SEP0906, SEP0906B .. SEP0906Z. The month is the month of the day.
PRINTS_DIR = re.compile(r"(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)\d{4}([a-z]|\s.*)?", re.I)


def delete_plan(card, numbers, out):
    card = Path(card)
    dcim = (card / "DCIM").resolve()
    rolls = {r.number: r for r in develop.read_rolls(card)}
    decs = [d for d in sorted((card / "DCIM").iterdir() if (card / "DCIM").is_dir() else [])
            if PRINTS_DIR.fullmatch(d.name)
            and d.is_dir() and not d.is_symlink() and d.resolve().is_relative_to(dcim)]
    dec_txt = {d: _print_rolls(d) for d in decs}
    plan = []
    for n in numbers:
        r = rolls.get(n)
        e = {"number": n, "files": [], "bytes": 0, "raw": 0, "raw_bytes": 0, "jpegs": 0,
             "prints": 0, "logs": 0, "undeveloped": 0, "kept": 0, "dirs": []}
        plan.append(e)
        if r is None:
            e["error"] = "not_found"
            continue
        if not (r.rewound or r.broken):
            e["error"] = "in_camera"
            continue
        seen = set()

        def add(p, kind):
            if not _inside(p, dcim):
                return False
            rp = p.resolve()
            if rp in seen:
                return False
            seen.add(rp)
            size = p.stat().st_size
            e["files"].append(str(p))
            e["bytes"] += size
            e[kind] += 1
            if kind == "raw":
                e["raw_bytes"] += size
            return True

        for log in sorted((card / "DCIM").glob(f"*/ROLL_{n:03d}.TXT")):
            add(log, "logs")
        d = develop.roll_dir(out, r)
        printed = {n for v in develop.print_dirs(d, [], r.film) for n in v.names}      # as any film
        other = {fr.path.stem.upper() for o in rolls.values() if o.number != n for fr in o.frames}
        stems = set()
        for fr in r.frames:
            stem = fr.path.stem
            stems.add(stem.upper())
            kept = develop.same_file(fr.path, develop.kept_raw(out, r, fr.path))
            if add(fr.path, "raw"):
                e["kept"] += kept
                if not kept and stem not in printed:
                    e["undeveloped"] += 1
            for ext in (".JPG", ".jpg"):          # RAW+JPEG: the camera's JPEG beside the CR2
                add(fr.path.with_suffix(ext), "jpegs")
        # the camera's prints: MonMMDD/<stem>.JPG. A print another roll's log claims, or with a
        # name another roll on the card also has (the counter wrapped at 9999), stays.
        for dec in decs:
            mine, theirs, gone = set(), set(), []
            for t, (rn, names) in dec_txt[dec].items():
                (mine if rn == n else theirs).update(names)
            for p in sorted(dec.iterdir()):
                if p.suffix.lower() not in (".jpg", ".jpeg"):
                    continue
                name, stem = p.name.upper(), p.stem.upper()
                if stem not in stems or name in theirs:
                    continue
                if name not in mine and stem in other:
                    continue
                if add(p, "prints"):
                    gone.append(name)
            # its ROLLnnn.TXT goes too, once none of the prints it lists is left behind
            for t, (rn, names) in dec_txt[dec].items():
                if rn != n:
                    continue
                left = [x for x in names if x not in gone and (dec / x).exists()]
                if not left and add(t, "logs"):
                    e["dirs"].append(str(dec))
            if gone and str(dec) not in e["dirs"]:
                e["dirs"].append(str(dec))
    return plan


def delete(card, numbers, out, dry):
    card = Path(card)
    if not (card / "DCIM").is_dir():
        return {"error": "no_dcim", "rolls": [], "deleted": False}
    plan = delete_plan(card, numbers, out)
    res = {"rolls": plan, "deleted": False}
    if dry:
        for e in plan:
            e.pop("dirs")
        return res
    dcim = (card / "DCIM").resolve()
    for e in plan:
        dirs = e.pop("dirs")
        if "error" in e:
            continue
        failed = []
        for f in e["files"]:
            p = Path(f)
            if not _inside(p, dcim):             # checked again, just before
                failed.append(f)
                continue
            try:
                p.unlink()
            except OSError as ex:
                failed.append(f"{f}: {ex}")
        for dd in dirs:                          # a prints folder left empty
            p = Path(dd)
            try:
                if not p.is_symlink() and p.resolve().is_relative_to(dcim) and not any(p.iterdir()):
                    p.rmdir()
            except OSError:
                pass
        if failed:
            e["error"] = "failed"
            e["failed"] = failed
        res["deleted"] = True
    return res


# the preview's longer side, upright frames too, as on the phone: a quarter of the RAW's width. The grain and the
# softness are scaled with the frame's width (darkroom.develop), so they keep their size against the picture
PREVIEW_W = 1296
# the longer side of a preview looked at over the whole window (--large): sharp there on a screen of 2560 pixels, and the
# most the RAW read at half size gives (5184 / 2 = 2592); beyond it the RAW is read whole, which takes three times as long
PREVIEW_LARGE_W = 2560


def preview(cr2, film_key, ev, cache, lut=None, lut_input=None, adjust=None, small=None, cancel=None, large=False,
            date=None):
    """A small print of cr2 as film_key, ev stops brighter or darker; with lut (a .cube file, read as
    lut_input) in place of the film's colour table, and adjust, an own profile's changes to the film
    (darkroom.Profile's keys: develop.profile_adjust). Kept in cache (pv-*.jpg), so it is made once; its name says
    what made it too (darkroom.made_by), so after an update it is made again and the old picture is never shown.
    The RAW read small (the slow part) comes from small(path, kelvin, cancel) when given (the preview
    server's frames kept in memory, PreviewReads.get), else it is read here (darkroom.preview_linear, at
    half size, as the phone reads it); kelvin is the white balance it is read at: the camera's (None), or
    the profile's (its kelvin, or the film's with film_wb). cancel (darkroom.Cancel) stops it: it raises
    darkroom.Cancelled. large: PREVIEW_LARGE_W on its longer side; its RAW is read here and not kept in memory
    (four times the small one's), only the preview is kept. date: the day for the frame's corner, "YYYY-MM-DD"; a
    preview with it is kept beside the one without."""
    from PIL import Image

    cache = Path(cache)
    cache.mkdir(parents=True, exist_ok=True)
    st = os.stat(cr2)
    width = PREVIEW_LARGE_W if large else PREVIEW_W
    key = hashlib.sha1(f"{os.path.abspath(cr2)}|{st.st_size}|{int(st.st_mtime)}|{width}|{darkroom.made_by()}".encode()).hexdigest()[:20]
    data, films = develop.load_films()
    film = films[film_key]
    own, lut_tag = preview_lut(lut, lut_input)
    table = own if own is not None else darkroom.load_table(darkroom.table_path(film))
    adjust = dict(adjust or {})
    if adjust:
        table = darkroom.Profile(table, **adjust)
        lut_tag += "-p" + hashlib.sha1(json.dumps(adjust, sort_keys=True).encode()).hexdigest()[:10]
    kelvin = table.kelvin(film) if isinstance(table, darkroom.Profile) else None
    out = cache / f"pv-{key}-{film_key}{lut_tag}{'-large' if large else ''}{f'-d{date}' if date else ''}-{ev:+.2f}.jpg"
    if out.exists():
        return out
    lin, info = read_small(str(cr2), kelvin, cancel, PREVIEW_LARGE_W) if large else (small or read_small)(str(cr2), kelvin, cancel)
    rgb, _ = darkroom.develop(str(cr2), darkroom.Film.of(film), table, ev_offset=ev, linear_image=(lin, info),
                              when=date, cancel=cancel)
    tmp = out.with_suffix(".part")
    Image.fromarray(rgb, "RGB").save(tmp, "JPEG", quality=88)
    os.replace(tmp, out)
    return out


def read_small(path, kelvin=None, cancel=None, long_edge=PREVIEW_W):
    """The RAW read small for its preview, in the core (darkroom.preview_linear, PREVIEW_W on its longer side, as
    the phone reads it): (lin, info)."""
    return darkroom.preview_linear(path, long_edge, kelvin, cancel)


def preview_kelvin(film_key, adjust):
    """The white balance a frame is read at for a preview with these profile changes (None: the camera's)."""
    if not adjust:
        return None
    _, films = develop.load_films()
    film = films[film_key]
    return darkroom.Profile(darkroom.load_table(darkroom.table_path(film)), **adjust).kelvin(film)


def _day(s):
    """The day as YYYY-MM-DD (it goes into the preview's name); a roll log may have it with : or / too. Whether it is one
    of the calendar the core says: the print and its preview have it, or neither."""
    m = re.fullmatch(r"([0-9]{4})[^0-9]([0-9]{2})[^0-9]([0-9]{2})", s)
    if not m:
        raise argparse.ArgumentTypeError(f"{s}: give YYYY-MM-DD")
    return "-".join(m.groups())


def add_preview_args(ap):
    """The film, the exposure and the own profile of a preview (gui_api.py preview, and each group of serve's)."""
    ap.add_argument("--film", required=True)
    ap.add_argument("--ev", type=float, default=0.0)
    ap.add_argument("--date", type=_day, metavar="DAY", help="this day (YYYY-MM-DD) in the frame's corner")
    ap.add_argument("--large", action="store_true", help=f"{PREVIEW_LARGE_W} pixels on its longer side, not {PREVIEW_W}")
    develop.add_profile_args(ap)


def preview_lines(files, a, ap, cache, say, small=None, cancel=None):
    """The previews of files with the options a (add_preview_args), one event each through say: {"cr2", "ev",
    "preview"} or {"cr2", "ev", "error"}, with "lut_error" when the LUT could not be read (the film's own colours
    then). Stops at cancel (darkroom.Cancel) without a word for the frames left."""
    adjust = develop.profile_adjust(a, ap)
    lut_error = None
    if a.lut:
        try:
            preview_lut(a.lut, a.lut_input)
        except develop.CubeError as e:         # the LUT went bad since it was added: the film's own colours
            lut_error, a.lut = e.json(), None
    served = {"small": small, "cancel": cancel} if small or cancel else {}
    if a.large:
        served["large"] = True
    if a.date:
        served["date"] = a.date
    for p in files:
        if cancel is not None and cancel.cancelled:
            return
        try:
            say({"cr2": p, "ev": a.ev, "preview": str(preview(p, a.film, a.ev, cache, a.lut, a.lut_input, adjust,
                                                              **served)),
                 **({"lut_error": lut_error} if lut_error else {})})
        except darkroom.Cancelled:
            return
        except Exception as e:
            say({"cr2": p, "ev": a.ev, "error": str(e)})


# ------------------------------------------------------------------ the preview server
#
# One process for the window's previews (gui_api.py serve), for as long as the window is open, in place of a new
# Python for each: the frames read small stay in its memory, and the roll in the enlarger is read in the background
# (prefetch) so a frame clicked shows in a moment. It reads JSON lines on stdin and answers JSON lines on stdout,
# which works the same on Linux, Windows and macOS:
#
#   {"cmd": "preview", "id": N, "groups": [{"files": [...], "args": [--film, --ev, --date, the profile's options], "film": K}]}
#       each frame's preview, as gui_api.py preview gives it ({"cr2", "ev", "preview" | "error", "lut_error"?}),
#       with "film": K (the window's name for the group's film); then {"event": "done", "id": N}. A newer request
#       stops it: the frame being developed is cancelled in the core (darkroom.Cancel), a frame being read is read to
#       the end (it is kept), and no more is said of it. But a preview the newer one asks for as well (the same frame
#       and options) is finished: one goes down a list of filters while the next are being made.
#   {"cmd": "prefetch", "files": [...], "focus": PATH, "args": [--film and the profile's options]}
#       the roll's frames read small in the background, the focused one first, then its neighbours outwards, in
#       place of the roll before (its reads under way are cancelled); "files": [] stops it (while developing).
#   {"cmd": "size", "files": [...]}
#       each frame's print size, for the caption under the easel: {"event": "size", "cr2", "frame": [w, h, border]}
#       (frame_size), "frame": null when it cannot be told. Answered on a thread of its own, beside the previews.
#   {"cmd": "quit"}, or stdin closed: the process ends.

PREVIEW_FRAME_BYTES = PREVIEW_W * 864 * 3 * 4   # one frame read small (3:2), as float32: about 13 MB
PREVIEW_CACHE_MAX = 1 * 2**30                  # the frames kept in memory at most (two or three rolls of 36)
PREVIEW_READ_MEMORY = 0.3 * 2**30              # one RAW being read at half size, at its peak (a 26 MB CR2)


def preview_readers(cores=None, memory=None):
    """RAWs the prefetch reads at once: up to 4, leaving two CPUs for the window and the frame asked for, and no
    more than the free memory takes (develop.available_memory: None when it cannot be told)."""
    cores = develop.cpu_count() if cores is None else cores
    n = min(4, int(cores) - 2)
    if memory is not None:
        n = min(n, int((memory - develop.SPARE_MEMORY) // PREVIEW_READ_MEMORY))
    return max(1, n)


def preview_cache_bytes(memory=None):
    """The memory for frames read small: a quarter of what is free beyond the spare (develop.SPARE_MEMORY), at
    least 4 frames and at most PREVIEW_CACHE_MAX; 24 frames where the free memory cannot be told."""
    if memory is None:
        return 24 * PREVIEW_FRAME_BYTES
    return int(min(PREVIEW_CACHE_MAX, max(4 * PREVIEW_FRAME_BYTES, (memory - develop.SPARE_MEMORY) / 4)))


def prefetch_order(files, focus=None):
    """The roll's frames in the order the prefetch reads them: the focused one, then the next and the one before,
    and so on outwards (the next first: one looks through a roll forwards)."""
    files = list(dict.fromkeys(files))
    if focus not in files:
        return files
    i = files.index(focus)
    out = [focus]
    for d in range(1, len(files)):
        out += [files[j] for j in (i + d, i - d) if 0 <= j < len(files)]
    return out


def prefetchable(path, layer=None):
    """A frame the prefetch may read: a file on this computer or on a card, or a camera's copied into the cache;
    not one of a camera read in place (gvfs), which would be fetched over the cable only to be looked at maybe."""
    try:
        if sources.is_camera_path(path, layer) and not sources.cameras_mod.is_cache_path(path):
            return False
        return os.path.isfile(path)
    except OSError:
        return False


class _Read:
    """One RAW being read small, waited for by whoever wants it."""

    def __init__(self, key, path, kelvin, prio):
        self.key, self.path, self.kelvin, self.prio = key, path, kelvin, prio
        self.cancel = darkroom.Cancel()
        self.done = threading.Event()
        self.running = False
        self.waiters = 0                    # previews asked for that wait for it
        self.result = self.error = None


class PreviewReads:
    """The frames read small, kept in memory (at most budget bytes, the least recently used going first), and the
    reads under way: a frame asked for (get) jumps the queue and is read at once on a thread kept for it; the
    prefetch's frames (prefetch) are read in their order, at most `at_once` at a time and while there is room.
    read(path, kelvin, cancel) reads one (read_small)."""

    def __init__(self, at_once=1, budget=None, read=None):
        self.at_once = max(1, int(at_once))
        self.budget = preview_cache_bytes() if budget is None else int(budget)
        self.read = read or read_small
        self.cv = threading.Condition()
        self.kept = OrderedDict()           # key -> (lin, info), the most recently used last
        self.bytes = 0
        self.frame_bytes = PREVIEW_FRAME_BYTES  # what the next frame will take: as much as the last one
        self.reads = {}                     # key -> _Read, queued or under way
        self.wanted = set()                 # the keys the prefetch wants now
        self.running = 0
        self.closed = False
        self.seq = itertools.count()
        self.started = deque(maxlen=256)    # (path, 0 asked for | 1 prefetch) as reads start: for the tests
        # the prefetch's readers and two more, so a frame asked for never waits behind the prefetch
        for _ in range(self.at_once + 2):
            threading.Thread(target=self._work, daemon=True).start()

    @staticmethod
    def key(path, kelvin):
        st = os.stat(path)
        return (os.path.abspath(path), st.st_size, int(st.st_mtime), round(float(kelvin or 0), 3))

    def has(self, path, kelvin=None):
        with self.cv:
            return self.key(path, kelvin) in self.kept

    def get(self, path, kelvin=None, cancel=None):
        """The frame read small (lin, info), read now if it is not kept; raises darkroom.Cancelled at cancel."""
        key = self.key(path, kelvin)
        while True:
            with self.cv:
                if key in self.kept:
                    self.kept.move_to_end(key)
                    return self.kept[key]
                if self.closed:
                    raise darkroom.Cancelled(f"previewing {path}: closed")
                r = self.reads.get(key)
                if r is None or r.cancel.cancelled:        # (one being cancelled is left to end on its own)
                    r = self.reads[key] = _Read(key, path, kelvin, (0, next(self.seq)))
                elif not r.running:
                    r.prio = min(r.prio, (0, next(self.seq)))   # the prefetch's: asked for now
                r.waiters += 1
                self.cv.notify_all()
            try:
                while not r.done.wait(0.05):
                    if cancel is not None and cancel.cancelled:
                        raise darkroom.Cancelled(f"previewing {path}: cancelled")
            finally:
                with self.cv:
                    r.waiters -= 1
                    self._drop_unwanted(r)
            if isinstance(r.error, darkroom.Cancelled) and not self.closed:
                continue                                    # its read was stopped for another roll: read it again
            if r.error is not None:
                raise r.error
            return r.result

    def prefetch(self, items):
        """items: [(path, kelvin)], in the order to read them, in place of the prefetch before: what it wanted and
        nothing waits for leaves the queue, and its reads under way are cancelled (in the core)."""
        with self.cv:
            wanted = []
            for i, (path, kelvin) in enumerate(items):
                try:
                    key = self.key(path, kelvin)
                except OSError:
                    continue
                wanted.append(key)
                if key in self.kept:
                    continue
                r = self.reads.get(key)
                if r is None:
                    self.reads[key] = _Read(key, path, kelvin, (1, i))
                elif not r.running and r.prio[0] == 1:
                    r.prio = (1, i)
            self.wanted = set(wanted)
            for r in list(self.reads.values()):
                self._drop_unwanted(r)
            self.cv.notify_all()

    def _drop_unwanted(self, r):
        # (cv held) a read nobody wants any more: out of the queue, or cancelled under way
        if r.waiters or r.key in self.wanted or r.done.is_set():
            return
        if r.running:
            if r.prio[0] == 1:                  # the prefetch's (a frame asked for and left is read to the end)
                r.cancel.cancel()
        else:
            self.reads.pop(r.key, None)
            r.error = darkroom.Cancelled(f"reading {r.path}: not wanted")
            r.done.set()

    def _room(self):
        # (cv held) a frame more (as big as the last one read), and those being read, can be kept without putting out
        # one the prefetch wants
        if not self.kept and not self.running:
            return True
        if self.bytes + (self.running + 1) * self.frame_bytes <= self.budget:
            return True
        return bool(self.kept) and next(iter(self.kept)) not in self.wanted

    def _next(self):
        # (cv held) the read this thread starts now, or None
        queued = [r for r in self.reads.values() if not r.running and not r.done.is_set()]
        if not queued:
            return None
        r = min(queued, key=lambda x: x.prio)
        if r.prio[0] == 1 and (self.running >= self.at_once or not self._room()):
            return None
        r.running = True
        self.running += 1
        self.started.append((r.path, r.prio[0]))
        return r

    def close(self):
        """The readers end (after the reads under way); what waits for a read still queued is told Cancelled."""
        with self.cv:
            self.closed = True
            for r in list(self.reads.values()):
                if not r.running:
                    self.reads.pop(r.key, None)
                    r.error = darkroom.Cancelled(f"reading {r.path}: closed")
                    r.done.set()
            self.cv.notify_all()

    def _work(self):
        while True:
            with self.cv:
                r = None if self.closed else self._next()
                while r is None:
                    if self.closed:
                        return
                    self.cv.wait()
                    r = self._next()
            res = err = None
            try:
                res = self.read(r.path, r.kelvin, r.cancel)
            except BaseException as e:          # darkroom.Cancelled is a KeyboardInterrupt
                err = e
            with self.cv:
                self.running -= 1
                r.running = False
                if self.reads.get(r.key) is r:
                    del self.reads[r.key]
                if res is not None:
                    self._keep(r.key, res)
                r.result, r.error = res, err
                r.done.set()
                self.cv.notify_all()

    def _keep(self, key, res):
        # (cv held) the least recently used go while there is no room (never the one just read)
        if key in self.kept:
            self.bytes -= self.kept.pop(key)[0].nbytes
        self.kept[key] = res
        self.bytes += res[0].nbytes
        self.frame_bytes = res[0].nbytes
        while self.bytes > self.budget and len(self.kept) > 1:
            _, (lin, _) = self.kept.popitem(last=False)
            self.bytes -= lin.nbytes


_FRAME_SIZES = {}
_FRAME_SIZES_LOCK = threading.Lock()


def frame_size(path):
    """The print a RAW gives, from its tags (darkroom.frame_size: the RAW is not unpacked, and one just read for its
    preview is not opened again): [w, h, border], the frame as it is developed before the film border and the half
    size (an upright frame upright) and the border's width on each side; None when it cannot be told. Remembered by
    the file's path, size and time."""
    try:
        st = os.stat(path)
    except OSError:
        return None
    key = (os.path.abspath(path), st.st_size, int(st.st_mtime))
    with _FRAME_SIZES_LOCK:
        if key in _FRAME_SIZES:
            return _FRAME_SIZES[key]
    try:
        got = darkroom.frame_size(str(path))
    except Exception:
        got = None
    size = list(got) if got else None
    with _FRAME_SIZES_LOCK:
        _FRAME_SIZES[key] = size
    return size


class PreviewServer:
    """gui_api.py serve: the requests from stdin, the answers through say (one JSON object a line)."""

    def __init__(self, cache, say, reads=None):
        self.cache = Path(cache)
        self.say = say
        self.reads = reads or PreviewReads(preview_readers(memory=develop.available_memory()),
                                           preview_cache_bytes(develop.available_memory()))
        self.cv = threading.Condition()
        self.req = None
        self.now = None                     # the preview being made: (file, options), and what stops it
        self.closed = False
        threading.Thread(target=self._work, daemon=True).start()

    def close(self):
        """Stops the request under way and ends the threads (the readers' too)."""
        with self.cv:
            self.closed = True
            if self.req is not None:
                self.req["stop"] = True
                self.req["cancel"].cancel()
            if self.now is not None:
                self.now[1].cancel()
            self.cv.notify_all()
        self.reads.close()

    @staticmethod
    def _parse(args):
        ap = argparse.ArgumentParser(prog="preview", exit_on_error=False)
        add_preview_args(ap)
        try:
            a = ap.parse_args([str(x) for x in args])
            develop.profile_adjust(a, ap)
            return a, ap
        except (argparse.ArgumentError, SystemExit) as e:
            raise ValueError(f"bad options: {e}") from None

    def handle(self, msg):
        cmd = msg.get("cmd")
        if cmd == "preview":
            with self.cv:
                if self.req is not None:
                    self.req["stop"] = True
                # begun for the request before or for an earlier one: it stops at the core's next look
                if self.now is not None and self.now[0] not in self._asked(msg):
                    self.now[1].cancel()
                self.req = {**msg, "cancel": darkroom.Cancel(), "stop": False, "taken": False}
                self.cv.notify_all()
        elif cmd == "prefetch":
            self.prefetch(msg)
        elif cmd == "size":
            files = [str(f) for f in msg.get("files") or []]
            threading.Thread(target=self._sizes, args=(files,), daemon=True).start()

    @staticmethod
    def _asked(msg):
        return {(str(f), tuple(map(str, g.get("args") or []))) for g in msg.get("groups") or [] for f in g.get("files") or []}

    def _sizes(self, files):
        for p in files:
            self.say({"event": "size", "cr2": p, "frame": frame_size(p)})

    def prefetch(self, msg):
        files = [str(f) for f in msg.get("files") or []]
        kelvin = None
        if files:
            try:
                a, ap = self._parse(msg.get("args") or [])
                kelvin = preview_kelvin(a.film, develop.profile_adjust(a, ap))
            except (ValueError, KeyError):
                files = []
        layer = sources.cameras_mod.camera_layer() if files else None
        order = [p for p in prefetch_order(files, msg.get("focus")) if prefetchable(p, layer)]
        self.reads.prefetch([(p, kelvin) for p in order])

    def _work(self):
        while True:
            with self.cv:
                while self.req is None or self.req["taken"]:
                    if self.closed:
                        return
                    self.cv.wait()
                req = self.req
                req["taken"] = True
            cancel = req["cancel"]
            for g in req.get("groups") or []:
                if req["stop"]:
                    break
                files, film = [str(f) for f in g.get("files") or []], g.get("film")
                say = (lambda o, film=film: self.say({**o, **({"film": film} if film is not None else {})}))
                try:
                    a, ap = self._parse(g.get("args") or [])
                except ValueError as e:
                    for p in files:
                        say({"cr2": p, "ev": g.get("ev", 0), "error": str(e)})
                    continue
                for p in files:
                    with self.cv:
                        if req["stop"]:
                            break
                        self.now = (p, tuple(map(str, g.get("args") or []))), cancel
                    preview_lines([p], argparse.Namespace(**vars(a)), ap, self.cache, say, self.reads.get, cancel)
                    with self.cv:
                        self.now = None
            self.say({"event": "done", "id": req.get("id"), **({"cancelled": True} if req["stop"] else {})})


def serve(cache, stdin=None, stdout=None):
    """gui_api.py serve: previews until stdin ends or says quit."""
    stdin = stdin or sys.stdin
    stdout = stdout or sys.stdout
    lock = threading.Lock()

    def say(obj):
        with lock:
            stdout.write(json.dumps(obj) + "\n")
            stdout.flush()

    reads = PreviewReads(preview_readers(memory=develop.available_memory()),
                         preview_cache_bytes(develop.available_memory()))
    darkroom.set_raw_threads(reads.at_once + 2)
    server = PreviewServer(cache, say, reads)
    for line in stdin:
        line = line.strip()
        if not line:
            continue
        try:
            msg = json.loads(line)
        except ValueError:
            continue
        if msg.get("cmd") == "quit":
            break
        server.handle(msg)
    server.close()
    return server


# ------------------------------------------------------------------ developing: the speed and own LUTs

def preview_lut(lut, lut_input):
    """The core's LUT for a preview with this .cube (darkroom.load_lut, through develop.core_lut), in place of
    the film's colour table, and what tells its previews apart from the film's own in the cache (the file's
    name, size and time). (None, "") without one; raises develop.CubeError for one that cannot be used."""
    if not lut:
        return None, ""
    try:
        st = os.stat(lut)
    except OSError as e:
        raise develop.CubeError("open", None, str(e)) from None
    tag = hashlib.sha1(f"{os.path.abspath(lut)}|{st.st_size}|{int(st.st_mtime)}|{lut_input}".encode()).hexdigest()[:10]
    if tag not in _PREVIEW_LUTS:                # read and checked once for all the frames of a run
        _PREVIEW_LUTS[tag] = develop.core_lut(lut, lut_input)
    return _PREVIEW_LUTS[tag], f"-lut{tag}"


_PREVIEW_LUTS = {}


def lut_check(path, film=None, lut_input=None):
    """{"ok": true, "title", "kind", "size", "domain_min", "domain_max"} when the .cube file can stand in for
    a film's colour table (the core's check, darkroom.lut_check), else {"error": code, "line", "detail"}
    (develop.CubeError's codes; also bad_film, bad_input)."""
    if film is not None:
        _, films = develop.load_films()
        if film not in films:
            return {"error": "bad_film", "line": None, "detail": film}
    if lut_input is not None and lut_input not in develop.LUT_INPUTS:
        return {"error": "bad_input", "line": None, "detail": lut_input}
    try:
        return {"ok": True, **develop.read_cube(path, lut_input)}
    except develop.CubeError as e:
        return e.json()


def profile_check(film, lut=None, lut_input=None, adjust=None):
    """{"ok": true[, the LUT's "title", "kind", "size", ...]} when an own profile can be made on film with these
    options, else {"error": code, "line", "detail"}: bad_film, bad_input, bad_profile (a number out of its range,
    detail says which), or the .cube's own codes (develop.CubeError)."""
    _, films = develop.load_films()
    if film not in films:
        return {"error": "bad_film", "line": None, "detail": film}
    if lut and lut_input not in develop.LUT_INPUTS:
        return {"error": "bad_input", "line": None, "detail": lut_input}
    try:
        darkroom.Profile(darkroom.load_table(darkroom.table_path(films[film])), **(adjust or {}))
    except ValueError as e:
        return {"error": "bad_profile", "line": None, "detail": str(e)}
    if not lut:
        return {"ok": True}
    try:
        return {"ok": True, **develop.read_cube(lut, lut_input)}
    except develop.CubeError as e:
        return e.json()


def self_check():
    """Whether the program has all it develops with: the papers, and each film developed on a small grey picture, which
    opens its table and, for a film with the grain of its layers, grain.json; and through each filter it takes.
    {"films": how many, "error": "" or what went wrong with the first that failed}."""
    import numpy as np
    grey, done = np.full((16, 24, 3), 0.18, np.float32), 0
    try:
        paper_list()
        develop.load_filters()
        for f in develop.load_films()[0]["films"]:
            table = darkroom.load_table(darkroom.table_path(f))
            for t in [table, *(darkroom.Profile(table, filter=x["key"]) for x in darkroom.filters(f))]:
                darkroom.develop("self-check", darkroom.Film.of(f), t, linear_image=(grey, {"clip": 1.0}))
            done += 1
    except Exception as e:
        return {"films": done, "error": str(e) or type(e).__name__}
    return {"films": done, "error": ""}


def keep(card, out, numbers):
    """The RAWs (and logs) of rolls already developed, copied to the computer as develop.py --keep-raw
    copies them while developing."""
    card, out = Path(card), Path(out)
    if not develop.is_card(card):
        print(json.dumps({"event": "done", "error": "no_dcim"}), flush=True)
        return
    rolls = [r for r in develop.read_rolls(card) if r.number in numbers and not r.broken]
    todo = [(r, fr) for r in rolls for fr in r.frames if fr.path.exists()]
    print(json.dumps({"event": "start", "total": len(todo)}), flush=True)
    done = copied = failed = 0
    for r in rolls:
        try:
            develop.keep_logs(card, out, r)
        except OSError as e:
            print(json.dumps({"event": "error", "roll": r.number, "text": str(e)}), flush=True)
    for r, fr in todo:
        dst = develop.kept_raw(out, r, fr.path)
        try:
            had = develop.same_file(fr.path, dst)
            develop.keep_raw(fr.path, dst)
            copied += not had
        except OSError as e:
            failed += 1
            print(json.dumps({"event": "error", "roll": r.number, "text": f"{fr.path.name}: {e}"}), flush=True)
        done += 1
        print(json.dumps({"event": "frame", "roll": r.number, "done": done, "total": len(todo)}), flush=True)
    print(json.dumps({"event": "done", "total": len(todo), "copied": copied, "failed": failed}), flush=True)


def _camera_cfg(card):
    """The camera's own settings file (Magic Lantern's, for the filmos module), or None."""
    d = Path(card) / "ML" / "SETTINGS"
    if not d.is_dir():
        return None
    for p in d.iterdir():
        if p.name.upper() == "FILMOS.CFG" and p.is_file() and not p.is_symlink():
            return p
    return None


def _cfg_values(text):
    return {m.group(1): m.group(2).strip() for m in re.finditer(r"(?m)^\s*([\w.]+)\s*=\s*(.*?)\s*$", text)}


def rewind(card, n, dry):
    """Rewind roll n as the camera's own "Rewind roll" does (filmroll.c, rewind_roll): the camera keeps
    the loaded roll in its settings (filmroll.loaded, filmroll.roll) and writes "# rewound WHEN after
    SHOT of EXPOSURES frames" to the roll's log. Both are done here, the settings first: were the log
    line written alone, the roll would look finished (and could be deleted) while the camera went on
    shooting into it."""
    card = Path(card)
    if not (card / "DCIM").is_dir():
        return {"error": "no_dcim"}
    r = {x.number: x for x in develop.read_rolls(card)}.get(n)
    if r is None:
        return {"error": "not_found"}
    if r.rewound:
        return {"error": "already"}
    if r.broken:
        return {"error": "broken"}
    cfg = _camera_cfg(card)
    text = ""
    if cfg:
        with open(cfg, newline="", errors="replace") as f:   # its own line ends (CRLF) kept as they are
            text = f.read()
    v = _cfg_values(text)
    loaded = v.get("filmroll.loaded") == "1" and v.get("filmroll.roll", "").isdigit() and int(v["filmroll.roll"]) == n
    shot = int(v["filmroll.shot"]) if loaded and v.get("filmroll.shot", "").isdigit() else len(r.frames)
    shot = min(shot, r.exposures) if r.exposures else shot
    # the log the camera writes to: the one in its current folder (filmroll.logdir), else the last
    logs = sorted((card / "DCIM").glob(f"*/ROLL_{n:03d}.TXT"))
    logdir = v.get("filmroll.logdir", "")
    log = next((p for p in logs if logdir and p.parent.name.startswith(logdir)), logs[-1])
    dcim = (card / "DCIM").resolve()
    if not _inside(log, dcim):
        return {"error": "not_found"}
    res = {"roll": n, "shot": shot, "exposures": r.exposures, "log": str(log),
           "cfg": str(cfg) if (cfg and loaded) else None, "rewound": False}
    if dry:
        return res
    if cfg and loaded:
        new = re.sub(r"(?m)^(\s*filmroll\.loaded\s*=\s*)1(\s*)$", r"\g<1>0\g<2>", text, count=1)
        tmp = cfg.with_name(cfg.name + ".tmp")
        try:
            with open(tmp, "w", newline="") as f:
                f.write(new)
                f.flush()
                os.fsync(f.fileno())
            os.replace(tmp, cfg)
        except OSError as e:
            try:
                tmp.unlink()
            except OSError:
                pass
            return {**res, "error": "cfg_failed", "detail": str(e)}
    when = time.strftime("%Y-%m-%d %H:%M:%S")
    try:
        with open(log, "a", newline="") as f:
            f.write(f"\n# rewound {when} after {shot} of {r.exposures} frames\n")
            f.flush()
            os.fsync(f.fileno())
    except OSError as e:
        return {**res, "error": "log_failed", "detail": str(e)}
    res["rewound"] = True
    return res


def _set_cfg(text, key, value):
    """text with `key = value`, the line changed in place (its line end kept), or added at the end."""
    pat = re.compile(rf"(?m)^(\s*{re.escape(key)}\s*=\s*)[^\r\n]*")
    if pat.search(text):
        return pat.sub(lambda m: m.group(1) + str(value), text, count=1)
    nl = "\r\n" if "\r\n" in text else "\n"
    return text + ("" if not text or text.endswith(("\n", "\r")) else nl) + f"{key} = {value}{nl}"


def _write_synced(p, text):
    tmp = p.with_name(p.name + ".tmp")
    try:
        with open(tmp, "w", newline="") as f:
            f.write(text)
            f.flush()
            os.fsync(f.fileno())
        os.replace(tmp, p)
    except OSError:
        try:
            tmp.unlink()
        except OSError:
            pass
        raise


def reopen(card, n, out, dry):
    """Put the last roll back in the camera to shoot the rest of it: the opposite of rewind.

    A roll ends early two ways: it was rewound (in the camera or here), or the camera counted frames
    that are not there. The camera logs every file number it sees go by while a roll is loaded
    (filmroll.c, poll_frames), so shots it didn't take for the roll (a test with the roll still in)
    fill the log with frames of no file, and can finish the roll. Here the roll's log keeps its frames
    up to the last one that exists (on the card, or kept on the computer); the frames after it and the
    "# rewound" line go, and a "# reopened" line says so. The camera's settings then load the roll
    again with that many frames shot, and filmroll.lastfile = -1: at its next start the camera only
    takes its file counter from the card then, so nothing shot meanwhile is counted into the roll.
    Only the camera's current roll (filmroll.roll) can be reopened, the last one on the card."""
    card = Path(card)
    if not (card / "DCIM").is_dir():
        return {"error": "no_dcim"}
    rolls = develop.read_rolls(card)
    r = {x.number: x for x in rolls}.get(n)
    if r is None:
        return {"error": "not_found"}
    if r.broken:
        return {"error": "broken"}
    if n != max(x.number for x in rolls):
        return {"error": "not_last"}
    cfg = _camera_cfg(card)
    if not cfg:
        return {"error": "no_cfg"}
    with open(cfg, newline="", errors="replace") as f:      # its own line ends (CRLF) kept as they are
        text = f.read()
    v = _cfg_values(text)
    if not (v.get("filmroll.roll", "").isdigit() and int(v["filmroll.roll"]) == n):
        return {"error": "not_last"}
    loaded = v.get("filmroll.loaded") == "1"
    shot_now = int(v["filmroll.shot"]) if loaded and v.get("filmroll.shot", "").isdigit() else len(r.frames)

    def real(fr):
        return (fr.path.exists() or fr.path.with_suffix(".JPG").exists()
                or (out is not None and develop.kept_raw(Path(out), r, fr.path).exists()))
    keep = max((fr.no for fr in r.frames if real(fr)), default=0)
    gone = [fr for fr in r.frames if fr.no > keep]
    if not r.rewound and loaded and shot_now < r.exposures and not gone:
        return {"error": "open"}
    if r.exposures and keep >= r.exposures:
        return {"error": "full"}
    logs = sorted((card / "DCIM").glob(f"*/ROLL_{n:03d}.TXT"))
    dcim = (card / "DCIM").resolve()
    if not logs or not all(_inside(p, dcim) for p in logs) or not _inside(cfg, card.resolve()):
        return {"error": "not_found"}
    res = {"roll": n, "film": r.film, "exposures": r.exposures, "shot_now": min(shot_now, r.exposures or shot_now),
           "shot": keep, "removed": [fr.path.name for fr in gone], "was_rewound": r.rewound,
           "log": str(logs[-1]), "cfg": str(cfg), "reopened": False}
    if dry:
        return res
    # the log(s) first: should the camera's settings then fail, the roll shows as in the camera (and can't be
    # deleted from here) while the camera still thinks it ended, which is the safe way round
    when = time.strftime("%Y-%m-%d %H:%M:%S")
    try:
        for i, log in enumerate(logs):
            with open(log, newline="", errors="replace") as f:
                lines = f.read().splitlines(keepends=True)
            kept = []
            for ln in lines:
                s = ln.strip()
                tok = s.split()
                if s.startswith("#") and "rewound" in s:
                    continue
                if len(tok) >= 4 and tok[0].isdigit() and int(tok[0]) > keep:
                    continue
                kept.append(ln)
            body = "".join(kept)
            if i == len(logs) - 1:
                nl = "\r\n" if "\r\n" in body else "\n"
                body = body.rstrip("\r\n") + nl + f"{nl}# reopened {when} at {keep} of {r.exposures} frames{nl}"
            _write_synced(log, body)
    except OSError as e:
        return {**res, "error": "log_failed", "detail": str(e)}
    new = text
    for k, val in (("filmroll.loaded", 1), ("filmroll.shot", keep), ("filmroll.lastfile", -1)):
        new = _set_cfg(new, k, val)
    try:
        _write_synced(cfg, new)
    except OSError as e:
        return {**res, "error": "cfg_failed", "detail": str(e)}
    res["reopened"] = True
    return res


# ------------------------------------------------------------------ sources (sources.py)
#
# The cards of every system, the photos folder on the computer, a camera on a USB cable (only read), the photos
# no roll log names (other brands) and the rolls loaded by hand for them.

import sources  # noqa: E402

SOURCE_COMMANDS = ("sources", "scan-computer", "scan-camera", "camera-diag", "load-roll", "unload-roll")


def _with_exif(rolls, cache):
    frames = [fr for r in rolls for fr in r["frames"] if fr["state"] == "ok" and "shutter" not in fr]
    ex = shots_exif([fr["cr2"] for fr in frames], cache)
    for fr in frames:
        fr["shutter"], fr["iso"] = ex.get(fr["cr2"], ["", None])
    return rolls


def scan_source(card, out, cache=None, rolls=None):
    """scan(), for the cards of any system (sources.find_cards), and with what a card has beyond its roll logs:
    unrolled, the RAW photos no roll names, and the rolls loaded by hand for them (manual: true; rolls: where the
    app keeps those)."""
    found = sources.find_cards()
    if not card and len(found) == 1:
        card = found[0]
    res = scan(card, out, cache)
    res["cards"] = [str(c) for c in found]
    res["unrolled"] = []
    if not res.get("card") or res.get("source") != "card":
        return res
    manual = sources.manual_rolls(rolls, res["card"]) if rolls else []
    res["unrolled"] = sources.unrolled(res["card"], manual)
    if manual:
        films = {f["key"] for f in res["films"]}
        store = sources._store(rolls, res["card"])
        res["rolls"] += _with_exif([sources.roll_entry(r, store, out, True, films, manual=True) for r in manual], cache)
    return res


def scan_computer(out, cache=None):
    """scan() of the photos folder: the rolls with their RAWs kept (as scan(out) reads them), and the rolls with
    prints only (rawless: true, for looking at; their number, day and film from the folder and the prints)."""
    out = Path(out)
    res = scan(out, out, cache)
    res.pop("error", None)
    res.update(source="kept", computer=True, card_name=out.name, unrolled=[],
               cards=[str(c) for c in sources.find_cards()])
    kept = {r["dir"] for r in res["rolls"]}
    res["rolls"] += sources.rawless_rolls(out, res["films"], kept, cache)
    res["rolls"].sort(key=lambda r: (r["number"], r["loaded"]))
    if not res["rolls"]:
        res["error"] = "no_rolls"
    return res


def scan_camera(cam_id, out, cache=None, rolls=None, camera_cache=None, progress=None):
    """scan() of a camera on a USB cable, read like a card; readonly: true (no rewinding, putting back or
    deleting). camera: {id, name, via, stores}; via: how it is read (gvfs in place; gphoto2, ica or wpd through
    a copy in camera_cache, made first, with progress). A camera gvfs has not opened yet is opened first, and its
    id can change then."""
    cam, err, detail = sources.open_camera(cam_id, camera_cache, progress)
    if err or cam is None or not cam.mounted:
        data, film_list = _film_list()
        return {"mfilm_version": data.get("mfilm_version", "?"), "films": film_list, "papers": paper_list(),
                "filters": filter_list(), "out": str(out),
                "free": free_bytes(out), "card": None, "rolls": [], "unrolled": [], "source": "camera",
                "readonly": True, "camera": cam.face() if cam else None, "error": err or "not_open", "detail": detail}
    res = scan_source(cam.root, out, cache, rolls)
    res.update(source="camera", readonly=True, camera=cam.face(), card_name=cam.name)
    return res


def camera_progress(**e):
    """The copying of a camera into the cache, for the window: one JSON line each, event "camera-sync"."""
    print(json.dumps({"event": "camera-sync", **e}), flush=True)


def _source_root(source):
    """A source as the window names it -> its folder, or None. The window names every source by the folder its
    scan read (card in scan's and scanCamera's answer): a card's, a camera's under gvfs, or the copy of a camera
    in the cache (gphoto2, ImageCaptureCore, WPD: never mounted, so its id alone finds no folder). A camera's id
    is still taken for one gvfs has open."""
    if source and Path(source).is_dir():
        return Path(source)
    cam = next((c for c in sources.cameras() if c.id == source and c.mounted), None)
    return cam.root if cam else None


def add_source_commands(sub):
    s = sub.add_parser("sources", help="the cards, the photos folder and the cameras, with their rolls")
    s.add_argument("--out", type=Path, default=develop.DEFAULT_OUT)
    s.add_argument("--rolls", type=Path, help="where the rolls loaded by hand are kept (the app's data)")
    s = sub.add_parser("scan-computer", help="as scan, for the rolls in the photos folder")
    s.add_argument("--out", type=Path, default=develop.DEFAULT_OUT)
    s.add_argument("--cache", type=Path)
    s = sub.add_parser("scan-camera", help="as scan, for a camera on a USB cable (readonly)")
    s.add_argument("--id", required=True)
    s.add_argument("--out", type=Path, default=develop.DEFAULT_OUT)
    s.add_argument("--cache", type=Path)
    s.add_argument("--rolls", type=Path)
    s.add_argument("--camera-cache", type=Path, help="where a camera not read in place is copied (the app's data)")
    sub.add_parser("camera-diag", help="what the computer sees of a camera on USB")
    s = sub.add_parser("load-roll", help="load a roll by hand: a film and up to 36 photos with no roll log")
    s.add_argument("--rolls", type=Path, required=True)
    s.add_argument("--source", required=True, help="the card's folder or the camera's id")
    s.add_argument("--film", required=True)
    s.add_argument("--out", type=Path, default=develop.DEFAULT_OUT)
    s.add_argument("files", nargs="+")
    s = sub.add_parser("unload-roll", help="take a roll loaded by hand away (the photos stay)")
    s.add_argument("--rolls", type=Path, required=True)
    s.add_argument("--source", required=True)
    s.add_argument("--roll", type=int, required=True)


def run_source_command(a):
    if a.cmd == "sources":
        res = sources.sources(a.out, a.rolls)
    elif a.cmd == "scan-computer":
        res = scan_computer(a.out, a.cache)
    elif a.cmd == "scan-camera":
        res = scan_camera(a.id, a.out, a.cache, a.rolls, a.camera_cache,
                          lambda **e: camera_progress(**{"camera": {"id": a.id}, **e}))
    elif a.cmd == "camera-diag":
        res = sources.camera_diag()
    else:
        root = _source_root(a.source)
        if root is None:
            res = {"error": "no_source"}
        elif a.cmd == "load-roll":
            _, films = develop.load_films()
            res = sources.load_roll(a.rolls, root, a.film, a.files, a.out, films)
            if "error" not in res:
                _with_exif([res], None)
        else:
            res = sources.unload_roll(a.rolls, root, a.roll)
    print(json.dumps(res))
    return 0


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    s = sub.add_parser("scan")
    s.add_argument("--card", type=Path)
    s.add_argument("--out", type=Path, default=develop.DEFAULT_OUT)
    s.add_argument("--cache", type=Path, help="where the frames' shutter speeds and ISOs are remembered")
    t = sub.add_parser("thumbs")
    t.add_argument("cache", type=Path)
    t.add_argument("--size", type=int, default=THUMB, help=f"the longer side in pixels (default {THUMB})")
    t.add_argument("cr2", nargs="+")
    d = sub.add_parser("delete")
    d.add_argument("--card", type=Path, required=True)
    d.add_argument("--roll", type=int, action="append", required=True)
    d.add_argument("--out", type=Path, default=develop.DEFAULT_OUT, help="to count frames not developed yet")
    d.add_argument("--dry-run", action="store_true", help="only list what would go")
    v = sub.add_parser("preview")
    v.add_argument("cache", type=Path)
    add_preview_args(v)
    v.add_argument("cr2", nargs="+")
    sv = sub.add_parser("serve")
    sv.add_argument("cache", type=Path)
    sub.add_parser("speed")
    c = sub.add_parser("lut-check")
    c.add_argument("file", type=Path)
    c.add_argument("--film")
    c.add_argument("--input", choices=develop.LUT_INPUTS)
    pc = sub.add_parser("profile-check")
    pc.add_argument("--film", required=True)
    develop.add_profile_args(pc)
    sub.add_parser("self-check")
    k = sub.add_parser("keep")
    k.add_argument("--card", type=Path, required=True)
    k.add_argument("--out", type=Path, default=develop.DEFAULT_OUT)
    k.add_argument("--roll", type=int, action="append", required=True)
    w = sub.add_parser("rewind")
    w.add_argument("--card", type=Path, required=True)
    w.add_argument("--roll", type=int, required=True)
    w.add_argument("--dry-run", action="store_true", help="only say what would be written")
    o = sub.add_parser("reopen")
    o.add_argument("--card", type=Path, required=True)
    o.add_argument("--roll", type=int, required=True)
    o.add_argument("--out", type=Path, default=develop.DEFAULT_OUT, help="frames kept here are not taken as missing")
    o.add_argument("--dry-run", action="store_true", help="only say what would be written")
    s.add_argument("--rolls", type=Path, help="where the rolls loaded by hand are kept (sources.py)")   # scan's
    add_source_commands(sub)
    a = ap.parse_args()
    if a.cmd in SOURCE_COMMANDS:
        return run_source_command(a)
    # a camera on a USB cable is only read
    if a.cmd in ("delete", "rewind", "reopen") and sources.is_camera_path(a.card):
        print(json.dumps({"error": "readonly", "rolls": [], "deleted": False}))
        return 0
    if a.cmd == "profile-check":
        adjust = {k: getattr(a, k) for _, k, _ in develop.PROFILE_NUMBERS if getattr(a, k) is not None}
        adjust.update({k: True for k in ("no_grain", "film_wb") if getattr(a, k)})
        print(json.dumps(profile_check(a.film, a.lut, a.lut_input, adjust)))
        return 0
    if a.cmd == "preview":
        preview_lines(a.cr2, a, ap, a.cache, lambda o: print(json.dumps(o), flush=True))
        return 0
    if a.cmd == "serve":
        # the window's paths can be any language's: read and written as UTF-8 on every system
        for st in (sys.stdin, sys.stdout):
            try:
                st.reconfigure(encoding="utf-8")
            except (AttributeError, ValueError):
                pass
        serve(a.cache)
        sys.stdout.flush()
        os._exit(0)   # the core's LibRaw threads may be reading still: they end with the process
    if a.cmd == "speed":
        print(json.dumps(develop.speed_info()))
        return 0
    if a.cmd == "lut-check":
        print(json.dumps(lut_check(a.file, a.film, a.input)))
        return 0
    if a.cmd == "self-check":
        r = self_check()
        print(json.dumps(r))
        return 1 if r["error"] else 0
    if a.cmd == "keep":
        keep(a.card, a.out, a.roll)
        return 0
    if a.cmd == "rewind":
        print(json.dumps(rewind(a.card, a.roll, a.dry_run)))
        return 0
    if a.cmd == "reopen":
        print(json.dumps(reopen(a.card, a.roll, a.out, a.dry_run)))
        return 0
    if a.cmd == "scan":
        print(json.dumps(scan_source(a.card, a.out, a.cache, a.rolls)))
        return 0
    if a.cmd == "delete":
        print(json.dumps(delete(a.card, a.roll, a.out, a.dry_run)))
        return 0
    for p in a.cr2:
        try:
            print(json.dumps({"cr2": p, "thumb": str(thumb(p, a.cache, a.size))}), flush=True)
        except Exception as e:
            print(json.dumps({"cr2": p, "error": str(e)}), flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
