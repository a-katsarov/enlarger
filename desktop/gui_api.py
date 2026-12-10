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

    gui_api.py preview CACHE --film KEY [--ev E] FILE...
                                             each frame developed small (PREVIEW_W wide) as the film, with the
                                             exposure correction: what the print will look like; one JSON line
                                             each as it is made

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
import time
import hashlib
import io
import json
import os
import re
import shutil
import struct
import sys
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
    data, films = develop.load_films()
    src = tables_source()
    film_list = [{**f, "table": src.get(f["key"], "")} for f in data["films"]]
    cards = [str(c) for c in develop.find_cards()]
    res = {"mfilm_version": data.get("mfilm_version", "?"), "films": film_list, "cards": cards,
           "out": str(out), "free": free_bytes(out), "card": None, "rolls": []}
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
        frames, size = [], 0
        for fr in r.frames:
            state, jpg = "ok", d / (fr.path.stem + ".jpg")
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
                           "developed": jpg.exists(), "kept": kept})
        res["rolls"].append({"number": r.number, "film": r.film, "known": r.film in films,
                             "exposures": r.exposures, "loaded": r.loaded, "rewound": r.rewound,
                             "broken": r.broken, "note": r.note,
                             "dir": str(d), "bytes": size, "frames": frames,
                             "on_card": here, "src": str(src), "kept_roll": (d / develop.RAW_DIR).is_dir()})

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
        other = {fr.path.stem.upper() for o in rolls.values() if o.number != n for fr in o.frames}
        stems = set()
        for fr in r.frames:
            stem = fr.path.stem
            stems.add(stem.upper())
            kept = develop.same_file(fr.path, develop.kept_raw(out, r, fr.path))
            if add(fr.path, "raw"):
                e["kept"] += kept
                if not kept and not (d / (stem + ".jpg")).exists():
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


PREVIEW_W = 1296          # a quarter of the RAW's width: grain and softness are scaled with it (darkroom.develop)


def preview(cr2, film_key, ev, cache):
    """A small print of cr2 as film_key, ev stops brighter or darker. The RAW read small (the slow part)
    is kept in cache, so another exposure of the same frame takes a moment."""
    import numpy as np
    from PIL import Image

    cache = Path(cache)
    cache.mkdir(parents=True, exist_ok=True)
    st = os.stat(cr2)
    key = hashlib.sha1(f"{os.path.abspath(cr2)}|{st.st_size}|{int(st.st_mtime)}".encode()).hexdigest()[:20]
    data, films = develop.load_films()
    film = films[film_key]
    out = cache / f"pv-{key}-{film_key}-{ev:+.2f}.jpg"
    if out.exists():
        return out
    # kept as float32, as the phone keeps it (mfdev_preview), so both preview the same picture
    lin_file = cache / f"lin32-{key}-{PREVIEW_W}.npz"
    if lin_file.exists():
        z = np.load(lin_file)
        lin = z["lin"]
        info = json.loads(str(z["info"]))
    else:
        full, info = darkroom.linear(str(cr2), "LINEAR")
        h = round(full.shape[0] * PREVIEW_W / full.shape[1])
        lin = darkroom.shrink(full, PREVIEW_W, h)
        del full
        tmp = lin_file.with_suffix(".part.npz")
        np.savez(tmp, lin=lin, info=json.dumps(info))
        os.replace(tmp, lin_file)
    f = darkroom.Film.of(film)
    lut = darkroom.load_table(darkroom.table_path(film))
    rgb, _ = darkroom.develop(str(cr2), f, lut, ev_offset=ev, linear_image=(lin, info))
    tmp = out.with_suffix(".part")
    Image.fromarray(rgb, "RGB").save(tmp, "JPEG", quality=88)
    os.replace(tmp, out)
    return out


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
    v.add_argument("--film", required=True)
    v.add_argument("--ev", type=float, default=0.0)
    v.add_argument("cr2", nargs="+")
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
    a = ap.parse_args()
    if a.cmd == "preview":
        for p in a.cr2:
            try:
                print(json.dumps({"cr2": p, "ev": a.ev, "preview": str(preview(p, a.film, a.ev, a.cache))}), flush=True)
            except Exception as e:
                print(json.dumps({"cr2": p, "ev": a.ev, "error": str(e)}), flush=True)
        return 0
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
        print(json.dumps(scan(a.card, a.out, a.cache)))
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
