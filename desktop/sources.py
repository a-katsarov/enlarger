#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
"""Where the rolls come from: the cards in the computer, the photos folder, a camera on a USB cable, and the
rolls loaded by hand for cameras that keep no roll log (other brands).

gui_api.py answers the window with these (its sources, scan-computer, scan-camera, camera-diag, load-roll and
unload-roll commands). What depends on the system sits in its own small layer:

    cards      Linux /media/$USER and /run/media/$USER; macOS /Volumes; Windows the drive letters (not the
               system drive). A card is a folder with DCIM.
    cameras    cameras.py: Linux gvfs, then gphoto2; macOS ImageCaptureCore (Enlarger's helper), then gphoto2;
               Windows WPD (Enlarger's helper). Only read; copied into the cache where they cannot be read in place.
    paths      a roll log's fields are split at spaces: a photo is named in it by a path without one (relative
               to the log, else absolute), else through a link beside the log (load_roll).

Nothing here writes to a card or a camera. A roll loaded by hand is an M-Film roll log written into the app's
own data (ROLLS/<source>/NNN-YYYY-MM-DD/RAW/ROLL_NNN.TXT), naming the photos where they are, so develop.py reads
it as it reads RAWs kept on the computer: develop.py --card ROLLS/<source> --roll N.
"""

import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import time
from dataclasses import dataclass
from pathlib import Path
from urllib.parse import unquote

HERE = Path(getattr(sys, "_MEIPASS", None) or Path(__file__).resolve().parent)
sys.path.insert(0, str(HERE))
import develop  # noqa: E402
import cameras as cameras_mod  # noqa: E402

RAW_EXT = cameras_mod.RAW_EXT
JPEG_EXT = {".jpg", ".jpeg"}
ROLL_DIR = develop.ROLL_DIR_NAME          # a roll's folder in the photos folder: NNN-YYYY-MM-DD[-2...] (develop.roll_dir)
MAX_FRAMES = 36                                         # a roll loaded by hand: at most a 36-frame film
NOT_A_FRAME = re.compile(r"contact", re.I)               # a JPEG in a roll folder that is not a frame (a contact sheet)


def _norm(p):
    """A path as a key: absolute, and in the system's case (Windows)."""
    return os.path.normcase(os.path.abspath(str(p)))


def _local_time(t):
    return time.strftime("%Y-%m-%d %H:%M:%S", time.localtime(t))


def free_bytes(p):
    try:
        return shutil.disk_usage(p).free
    except OSError:
        return None


# ------------------------------------------------------------------ cards: one layer for each system

def card_roots():
    """The folders whose subfolders may be cards, on this system."""
    if sys.platform.startswith("linux"):
        user = os.environ.get("USER") or _user()
        return [Path("/media") / user, Path("/run/media") / user]
    if sys.platform == "darwin":
        return [Path("/Volumes")]
    return []


def _user():
    try:
        import getpass
        return getpass.getuser()
    except Exception:
        return ""


def _windows_drives():
    """Windows: every drive letter but the system drive (a built-in card reader can show its card as a fixed
    disk, so the drive type is not asked). Untested: written for when the desktop app comes to Windows."""
    import ctypes
    k32 = ctypes.windll.kernel32
    k32.SetErrorMode(0x0001)          # SEM_FAILCRITICALERRORS: an empty card reader must not open "insert a disk"
    system = (os.environ.get("SystemDrive") or "C:").upper()
    mask = k32.GetLogicalDrives()
    return [Path(f"{chr(65 + i)}:\\") for i in range(26) if mask >> i & 1 and f"{chr(65 + i)}:" != system]


def _windows_label(p):
    import ctypes
    buf = ctypes.create_unicode_buffer(261)
    ok = ctypes.windll.kernel32.GetVolumeInformationW(str(p), buf, 261, None, None, None, None, 0)
    return buf.value if ok else ""


def find_cards():
    """The cards in the computer: folders with DCIM."""
    if sys.platform == "win32":
        candidates = _windows_drives()
    else:
        candidates = []
        for base in card_roots():
            try:
                candidates += sorted(p for p in base.iterdir() if p.is_dir())
            except OSError:
                continue
    out = []
    for p in candidates:
        try:
            # macOS lists the system disk in /Volumes too, as a link to /
            if sys.platform == "darwin" and p.resolve() == Path("/"):
                continue
            if (p / "DCIM").is_dir():
                out.append(p)
        except OSError:
            continue
    return out


def card_name(p):
    p = Path(p)
    if sys.platform == "win32":
        label = ""
        try:
            label = _windows_label(p)
        except Exception:
            pass
        drive = os.path.splitdrive(str(p))[0] or str(p)[:2]          # "E:"
        return f"{label} ({drive})" if label else drive
    return p.name


def roll_numbers(src):
    """The numbers of the rolls whose logs are on a card (or kept in a folder): read from the logs' names."""
    nums = set()
    for log in develop.roll_logs(src):
        try:
            nums.add(int(log.stem[5:8]))
        except ValueError:
            continue
    return nums


# ------------------------------------------------------------------ photos without a roll log

def _logged(rolls):
    """The files the rolls' logs name (both spellings Canon uses: IMG_ and, in Adobe RGB, _MG_)."""
    seen = set()
    for r in rolls:
        for fr in r.frames:
            p = Path(fr.path)
            seen.add(_norm(p))
            stem = p.stem
            alt = "_" + stem[1:] if stem.startswith("IMG_") else ("I" + stem[1:] if stem.startswith("_MG_") else None)
            if alt:
                seen.add(_norm(p.with_name(alt + p.suffix)))
    return seen


def unrolled(card, manual=()):
    """The RAW photos on a card that no roll's log names and no roll loaded by hand holds, folder by folder of
    DCIM: [{dir, files: [{path, name, bytes, mtime, jpg}]}]. jpg: the camera's JPEG beside the RAW (RAW+JPEG)."""
    card = Path(card)
    dcim = card / "DCIM"
    if not dcim.is_dir():
        return []
    taken = _logged(develop.read_rolls(card)) | _logged(manual)
    groups = []
    try:
        folders = sorted(d for d in dcim.iterdir() if d.is_dir())
    except OSError:
        return []
    for d in folders:
        try:
            names = sorted(os.listdir(d))
        except OSError:
            continue
        upper = {n.upper(): n for n in names}
        files = []
        for n in names:
            stem, ext = os.path.splitext(n)
            if ext.lower() not in RAW_EXT:
                continue
            p = d / n
            if _norm(p) in taken:
                continue
            try:
                st = p.stat()
            except OSError:
                continue
            jpg = next((upper[stem.upper() + e] for e in (".JPG", ".JPEG") if stem.upper() + e in upper), None)
            files.append({"path": str(p), "name": n, "bytes": st.st_size, "mtime": _local_time(st.st_mtime),
                          "jpg": str(d / jpg) if jpg else None})
        if files:
            groups.append({"dir": str(d), "files": files})
    return groups


def unrolled_count(card, manual=()):
    return sum(len(g["files"]) for g in unrolled(card, manual))


# ------------------------------------------------------------------ rolls loaded by hand (other brands)

def _store(rolls_dir, source):
    """The app's own folder for the rolls loaded by hand from one source (a card or a camera)."""
    key = hashlib.sha1(_norm(source).encode()).hexdigest()[:16]
    return Path(rolls_dir) / key


def manual_rolls(rolls_dir, source):
    """The rolls loaded by hand from source, read as develop.py reads them."""
    if not rolls_dir:
        return []
    st = _store(rolls_dir, source)
    return develop.read_rolls(st) if st.is_dir() else []


def manual_numbers(rolls_dir):
    nums = set()
    if rolls_dir and Path(rolls_dir).is_dir():
        for log in Path(rolls_dir).glob(f"*/*/{develop.RAW_DIR}/ROLL_[0-9][0-9][0-9]*.TXT"):
            nums.add(int(log.stem[5:8]))
    return nums


def shown_print(d, versions, film, name):
    """(path, developed): the print of a frame the window shows while no other film is chosen for the roll: the
    newest as the roll's own film, else the last one as any film; with none, where it would go."""
    p = develop.frame_print(versions, film, name, any_film=True)
    return (p, True) if p else (Path(d) / develop.print_dir_name(Path(d).name, film, 1) / f"{name}.jpg", False)


def prints_json(versions):
    """The versions of a roll's prints for the window, the oldest first (gui/print_dirs.js)."""
    return [{"dir": str(v.path), "tag": v.tag, "k": v.k, "names": sorted(v.names)} for v in versions]


def roll_entry(r, src, out, here, films=(), manual=False):
    """A roll as scan() gives it to the window (gui_api.scan's add, for the rolls this file makes)."""
    d = develop.roll_dir(Path(out), r)
    versions = develop.print_dirs(d, develop.load_films()[0]["films"], r.film)
    frames, size = [], 0
    for fr in r.frames:
        p = Path(fr.path)
        exists = p.exists()
        if exists:
            size += p.stat().st_size
        jpg, developed = shown_print(d, versions, r.film, p.stem)
        frames.append({"no": fr.no, "name": p.stem, "cr2": str(p.resolve() if exists else p), "card": str(p),
                       "when": fr.when, "fstop": fr.fstop, "state": "ok" if exists else "missing", "jpg": str(jpg),
                       "developed": developed, "kept": False})
    e = {"number": r.number, "film": r.film, "known": r.film in films,
         "exposures": r.exposures, "loaded": r.loaded, "rewound": True, "broken": False, "note": "",
         "dir": str(d), "bytes": size, "frames": frames, "on_card": here, "src": str(src), "kept_roll": False,
         "prints": prints_json(versions)}
    if manual:
        e.update(manual=True, id=r.number, developed_all=bool(frames) and all(f["developed"] for f in frames))
    return e


def load_roll(rolls_dir, source, film, files, out, films):
    """Load a roll by hand: film (a key of films.json) and up to 36 RAW photos from source, in the order they
    were shot. Written as a roll log into the app's data; nothing on the source changes. Returns the roll."""
    source = Path(source)
    if film not in films:
        return {"error": "unknown_film"}
    if not files:
        return {"error": "no_files"}
    if len(files) > MAX_FRAMES:
        return {"error": "too_many", "max": MAX_FRAMES}
    try:
        root = source.resolve(strict=True)
    except OSError:
        return {"error": "no_source"}
    taken = _logged(develop.read_rolls(source)) | _logged(manual_rolls(rolls_dir, source))
    picked, stems = [], set()
    for f in files:
        p = Path(f)
        try:
            rp = p.resolve(strict=True)
        except OSError:
            return {"error": "not_found", "file": str(f)}
        if not rp.is_file() or not rp.is_relative_to(root) or p.suffix.lower() not in RAW_EXT:
            return {"error": "bad_file", "file": str(f)}
        if _norm(p) in taken or _norm(rp) in taken:
            return {"error": "in_a_roll", "file": str(f)}
        if p.stem.upper() in stems:                     # two prints of one name in one roll folder
            return {"error": "same_name", "file": str(f)}
        stems.add(p.stem.upper())
        picked.append((rp.stat().st_mtime, p.name, p))
    picked.sort()
    # its number: past every roll folder in the photos folder and every roll loaded by hand, so its prints get a
    # folder of their own
    used = manual_numbers(rolls_dir) | roll_numbers(source)
    if out and Path(out).is_dir():
        used |= {int(m.group(1)) for d in Path(out).iterdir() if (m := ROLL_DIR.fullmatch(d.name))}
    n = max(used, default=0) + 1
    if n > 999:
        return {"error": "no_number"}
    loaded = time.strftime("%Y-%m-%d %H:%M:%S")
    st = _store(rolls_dir, source)
    raw = st / f"{n:03d}-{loaded[:10]}" / develop.RAW_DIR
    raw.mkdir(parents=True, exist_ok=True)
    (st / "source.json").write_text(json.dumps({"source": str(source)}))
    lines = [f"{develop.BY_HAND} (the camera keeps no roll log)", f"roll = {n:03d}",
             f"film = {film}", f"exposures = {len(picked)}", f"loaded = {loaded}", ""]
    for i, (mtime, name, p) in enumerate(picked, 1):
        ref = _ref(p, raw)
        if ref is None:
            # the log's fields are split at spaces: a path with one is named through a link beside the log
            # (Windows: only with Developer Mode or as administrator)
            link = raw / name
            try:
                if link.is_symlink() or link.exists():
                    link.unlink()
                link.symlink_to(p.absolute())
            except OSError:
                shutil.rmtree(raw.parent, ignore_errors=True)
                return {"error": "path_space", "file": str(p)}
            ref = name
        lines.append(f"{i}  {ref}  {_local_time(mtime)}")
    # whole as it is loaded: no camera goes on shooting into it
    lines += ["", f"# rewound {loaded} after {len(picked)} of {len(picked)} frames"]
    log = raw / f"ROLL_{n:03d}.TXT"
    tmp = log.with_name(log.name + ".part")
    tmp.write_text("\n".join(lines) + "\n")
    os.replace(tmp, log)
    r = next(x for x in develop.read_rolls(st) if x.number == n)
    return roll_entry(r, st, out, True, films, manual=True)


def _ref(p, log_dir):
    """How a roll log in log_dir names the photo p: by its absolute path when that has no space, else relative
    to the log when that has none (Windows: the camera's cache and the log are both in the app's data, under a
    user name with a space), else None."""
    a = os.path.abspath(p)
    try:
        rel = os.path.relpath(a, os.path.abspath(log_dir))
    except ValueError:                            # Windows: another drive
        rel = None
    return next((r for r in (a, rel) if r and not any(c.isspace() for c in r)), None)


def unload_roll(rolls_dir, source, number):
    """Take a roll loaded by hand away: its log in the app's data. The photos and any prints stay."""
    st = _store(rolls_dir, source)
    gone = False
    for d in sorted(st.glob(f"{int(number):03d}-*")) if st.is_dir() else []:
        if ROLL_DIR.fullmatch(d.name) and d.is_dir() and not d.is_symlink() and d.resolve().parent == st.resolve():
            shutil.rmtree(d)
            gone = True
    if not gone:
        return {"error": "not_found"}
    if st.is_dir() and not any(p.is_dir() for p in st.iterdir()):
        shutil.rmtree(st, ignore_errors=True)
    return {"ok": True, "id": int(number)}


# ------------------------------------------------------------------ the photos folder on the computer

def jpeg_info(path):
    """What a print's EXIF says: the film (develop.py writes its title as the description), when it was shot,
    the shutter speed, the ISO and the aperture."""
    from PIL import Image
    with Image.open(path) as im:
        ex = im.getexif()
        sub = ex.get_ifd(0x8769)
    desc = str(ex.get(0x010E) or "").strip("\x00 ").strip()
    when = str(sub.get(0x9003) or ex.get(0x0132) or "")
    if re.fullmatch(r"\d{4}:\d\d:\d\d \d\d:\d\d:\d\d", when):
        when = when[:10].replace(":", "-") + when[10:]
    shutter, iso, fstop = "", None, ""
    t = sub.get(0x829A)
    if t:
        t = float(t)
        if t > 0:
            shutter = f"1/{round(1 / t)}" if t < 0.29 else f'{round(t, 1):g}"'
    v = sub.get(0x8827)
    if isinstance(v, (tuple, list)):
        v = v[0] if v else None
    iso = int(v) if v else None
    f = sub.get(0x829D)
    if f:
        fstop = f"{float(f):g}"
    return {"desc": desc, "when": when, "shutter": shutter, "iso": iso, "fstop": fstop}


def jpegs_info(paths, cache=None):
    """jpeg_info of each path; with cache, remembered there (jpeg-exif.json) by path, size and time."""
    store, out, changed = {}, {}, False
    f = Path(cache) / "jpeg-exif.json" if cache else None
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
                store[key] = jpeg_info(p)
            except Exception:
                store[key] = {"desc": "", "when": "", "shutter": "", "iso": None, "fstop": ""}
            changed = True
        out[str(p)] = store[key]
    if f and changed:
        f.parent.mkdir(parents=True, exist_ok=True)
        tmp = f.with_suffix(".part")
        tmp.write_text(json.dumps(store))
        os.replace(tmp, f)
    return out


film_by_title = develop.film_by_title


def _prints(d):
    try:
        return sorted(p for p in d.iterdir() if p.suffix.lower() in JPEG_EXT and p.is_file()
                      and not NOT_A_FRAME.search(p.name))
    except OSError:
        return []


def computer_roll_dirs(out):
    """The roll folders in the photos folder (NNN-YYYY-MM-DD) with prints or kept RAWs."""
    out = Path(out)
    if not out.is_dir():
        return []
    dirs = []
    for d in sorted(out.iterdir()):
        if not ROLL_DIR.fullmatch(d.name) or not d.is_dir():
            continue
        if any((d / develop.RAW_DIR).glob("ROLL_[0-9][0-9][0-9]*.TXT")) or _prints(d) or \
                any(_prints(x) for x, _, _ in develop.print_subdirs(d)):
            dirs.append(d)
    return dirs


def rawless_rolls(out, film_list, skip=(), cache=None):
    """The rolls in the photos folder with prints and no kept RAWs (no log): number and day from the folder's
    name, the film from the prints' EXIF description, a frame for each print in the order they were shot.
    They are for looking at only (rawless: true): there is nothing to develop again. Each version of the prints
    (develop.print_dirs) is a roll of its own here, with its folder as dir and its number as k (0: right in the
    roll's folder); beside: the roll has other versions too."""
    skip = {_norm(s) for s in skip}
    known = {f["key"] for f in film_list}
    rolls = []
    for d in computer_roll_dirs(out):
        if _norm(d) in skip or any((d / develop.RAW_DIR).glob("ROLL_[0-9][0-9][0-9]*.TXT")):
            continue
        m = ROLL_DIR.fullmatch(d.name)
        found = [v for v in [(d, "", 0), *develop.print_subdirs(d)] if _prints(v[0])]
        for x, tag, k in found:
            rolls.append({**_rawless(x, m, tag, film_list, known, out, cache), "k": k, "beside": len(found) > 1})
    return rolls


def _rawless(d, m, tag, film_list, known, out, cache):
    """One version of a roll's prints as a roll to look at (rawless_rolls). m: the roll's folder name, matched."""
    prints = _prints(d)
    info = jpegs_info(prints, cache)
    desc = next((x for p in prints if (x := info.get(str(p), {}).get("desc", ""))), "")
    film = film_by_title(desc, film_list) or (tag.split("_")[0] if tag.split("_")[0] in known else "")
    order = sorted(prints, key=lambda p: (info.get(str(p), {}).get("when") or "9", p.name))
    frames, size = [], 0
    for i, p in enumerate(order, 1):
        x = info.get(str(p), {})
        try:
            size += p.stat().st_size
        except OSError:
            pass
        frames.append({"no": i, "name": p.stem, "cr2": str(p), "card": str(p), "when": x.get("when", ""),
                       "fstop": x.get("fstop", ""), "state": "ok", "jpg": str(p), "developed": True,
                       "kept": False, "raw": False, "shutter": x.get("shutter", ""), "iso": x.get("iso")})
    return {"number": int(m.group(1)), "film": film, "film_title": desc, "known": film in known,
            "exposures": len(frames), "loaded": m.group(2), "rewound": True, "broken": False, "note": "",
            "dir": str(d), "bytes": size, "frames": frames, "on_card": False, "src": str(out),
            "kept_roll": False, "rawless": True}


# ------------------------------------------------------------------ cameras on a USB cable (cameras.py)

def cameras(layer=None):
    return (layer or cameras_mod.camera_layer()).list()


def open_camera(cam_id, cache_root, progress=None, layer=None):
    """The camera ready to be read as a card: (Camera, error, detail). Through gvfs it is read in place; through
    gphoto2, ImageCaptureCore or WPD its roll logs and RAWs are copied into cache_root first (progress)."""
    return (layer or cameras_mod.camera_layer()).open(cam_id, cache_root, progress)


def is_camera_path(p, layer=None):
    return (layer or cameras_mod.camera_layer()).is_camera(p)


def camera_diag(layer=None):
    lines = [cameras_mod.diag_line("system", None, f"System: {sys.platform}")]
    return {"lines": lines + (layer or cameras_mod.camera_layer()).diag()}


# ------------------------------------------------------------------ every source at once

def sources(out, rolls_dir=None, layer=None):
    """{cards: [{path, name, rolls, free, photos}], computer: {path, rolls} | None,
    cameras: [{id, name, rolls, photos, mounted, via}]}. rolls: the roll logs and the rolls loaded by hand;
    photos: the RAW photos in no roll (other brands); a camera read through a copy (mounted: false) shows
    its counts only once opened (scanCamera)."""
    res = {"cards": [], "computer": None, "cameras": []}
    for c in find_cards():
        manual = manual_rolls(rolls_dir, c)
        res["cards"].append({"path": str(c), "name": card_name(c), "rolls": len(roll_numbers(c)) + len(manual),
                             "free": free_bytes(c), "photos": unrolled_count(c, manual)})
    n = len(computer_roll_dirs(out)) if out else 0
    if n:
        res["computer"] = {"path": str(out), "rolls": n}
    for cam in cameras(layer):
        e = {"id": cam.id, "name": cam.name, "rolls": 0, "photos": 0, "mounted": cam.mounted, "via": cam.via}
        if cam.root is not None:
            manual = manual_rolls(rolls_dir, cam.root)
            e["rolls"] = len(roll_numbers(cam.root)) + len(manual)
            e["photos"] = unrolled_count(cam.root, manual)
        res["cameras"].append(e)
    return res
