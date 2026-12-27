#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
"""Develop the M-Film rolls on a memory card at the RAW's full resolution.

    ./develop.sh                          the card in the computer, into ~/Photos/M-Film
    ./develop.sh --card /media/$USER/EOS_DIGITAL --out DIR
    ./develop.sh --roll 1 --roll 3        only those rolls
    ./develop.sh --film portra400         every roll as another film stock
    ./develop.sh --list                   what is on the card, nothing developed
    ./develop.sh --only IMG_8893 --frame-ev IMG_8893=0.6   one frame, 0.6 stops brighter
    ./develop.sh --keep-raw               keep a copy of each RAW (and the roll's log) in the roll's RAW folder
    ./develop.sh --card ~/Photos/M-Film   develop again from those copies, without the card
    ./develop.sh --ev 1 --frame-ev IMG_8893=-0.5   the roll a stop brighter, that frame half a stop less (+0.5)
    ./develop.sh --speed fast             frames at a time from the CPUs and the free memory (light, medium, fast)
    ./develop.sh --contact-sheet          and one JPEG with every print of the roll, beside the prints
    ./develop.sh --roll 1 --force         the roll again, into a new folder beside the old prints
    ./develop.sh --roll 1 --replace       the roll again, in place of the old prints
    ./develop.sh --film portra400 --lut my.cube --lut-input logc3   a .cube LUT in place of the film's colours
    ./develop.sh --film portra400 --grain-size 1.5 --halation 0.5   an own profile: the film's grain, halation,
                                          softness and white balance changed (the film itself never is)
    ./develop.sh --filter 25 --paper kodak-ektalure   black-and-white film shot through a red filter, printed on that paper
    ./develop.sh --frame-look IMG_8893=25:kodak-ektalure   that frame alone (can be given more than once)
    ./develop.sh --stdin-control          a line "finish" on stdin: the frames in the tray are finished, no
                                          other is started (the window's "Stop after this frame")

Each roll goes into its own folder, NNN-YYYY-MM-DD (the roll's number on the
card and the day it was loaded), and in it into a folder for the film it is
developed as, NNN-YYYY-MM-DD-portra400: one JPEG a frame named as the camera
named the RAW. Another film, filter or paper gets a folder of its own, and the
same again (--force) a new one, -2 and on, so no print is written over (but by
--replace).
A frame already developed as the film is left alone without --force. The card is
only read. A frame whose RAW was kept (NNN-YYYY-MM-DD/RAW/) is read from the copy.
"""

import argparse
import ctypes
import json
import math
import multiprocessing
import os
import re
import shutil
import sys
import threading
import time
from concurrent.futures import FIRST_COMPLETED, ProcessPoolExecutor, wait
from dataclasses import dataclass, field
from pathlib import Path

# the darkroom is the shared C++ core (../core, libmfdev) through core/python/darkroom.py, as the mobile
# app develops; in the frozen backend (tools/build_appimage.sh) that module, libmfdev.so and the data
# (films.json, tables/) sit next to this file
HERE = Path(getattr(sys, "_MEIPASS", None) or Path(__file__).resolve().parent)
if not getattr(sys, "_MEIPASS", None):
    sys.path.insert(0, str(HERE.parent / "core/python"))
import darkroom  # noqa: E402

DEFAULT_OUT = Path.home() / "Photos/M-Film"


# ------------------------------------------------------------------ the card

@dataclass
class Frame:
    no: int
    path: Path
    when: str
    fstop: str


@dataclass
class Roll:
    number: int
    film: str = ""
    exposures: int = 0
    loaded: str = ""
    rewound: bool = False
    note: str = ""                      # the camera's "# rewound ... after N of M frames"
    by_hand: bool = False               # a roll loaded by hand (another make, sources.load_roll): BY_HAND in its log
    frames: list = field(default_factory=list)
    kept_in: Path | None = None         # read from its RAWs kept on the computer: its folder there (NNN-YYYY-MM-DD)
    out_dir: Path | None = None         # the folder roll_dir chose for it, once chosen for a whole run (claim_dirs)

    @property
    def broken(self):
        """A log with neither the film nor any frame: the camera kept only its last line."""
        return not self.film and not self.frames


def find_cards():
    cards = []
    for base in (Path("/media") / os.environ.get("USER", ""), Path("/run/media") / os.environ.get("USER", "")):
        if base.is_dir():
            cards += [p for p in sorted(base.iterdir()) if (p / "DCIM").is_dir()]
    return cards


RAW_DIR = "RAW"                         # NNN-YYYY-MM-DD/RAW/: the RAWs kept on the computer, with the roll's log
# the first line of the log of a roll loaded by hand (sources.load_roll): photos of a camera that keeps no roll log,
# shot at the camera's own white balance, so they are developed at the film's (--film-wb)
BY_HAND = "# Enlarger: a roll loaded by hand"


def is_card(src):
    return (Path(src) / "DCIM").is_dir()


def roll_logs(src):
    """The roll logs of a card (DCIM/*/ROLL_nnn.TXT), or, of a folder of developed rolls with their RAWs
    kept, NNN-YYYY-MM-DD/RAW/ROLL_nnn*.TXT."""
    src = Path(src)
    if is_card(src):
        return sorted(src.glob("DCIM/*/ROLL_[0-9][0-9][0-9].TXT"))
    return sorted(src.glob(f"*/{RAW_DIR}/ROLL_[0-9][0-9][0-9]*.TXT"))


def read_rolls(card):
    """Every roll whose log is on the card: ROLL_nnn.TXT in DCIM's folders. A
    roll that ran past IMG_9999 has a log in each folder; they are one roll.
    card can also be the folder the rolls were developed into, where their RAWs
    were kept (--keep-raw): then the rolls are read from those copies, each from
    its own folder (kept_in). There the same number can be two rolls: the camera
    counts from 001 again on a new card (001-2025-06-01 and 001-2026-02-10)."""
    rolls = {}
    on_card = is_card(card)
    for log in roll_logs(card):
        n = int(log.stem[5:8])
        kept_in = None if on_card else log.parent.parent
        r = rolls.setdefault((n, str(kept_in or "")), Roll(n, kept_in=kept_in))
        for line in log.read_text(errors="replace").splitlines():
            line = line.strip()
            if not line:
                continue
            if line.startswith("#"):
                if line.startswith(BY_HAND):
                    r.by_hand = True
                elif "rewound" in line:
                    r.rewound = True
                    r.note = line.lstrip("# ").strip()
                continue
            m = re.match(r"(\w+)\s*=\s*(.*)", line)
            if m:
                k, v = m.group(1), m.group(2).strip()
                if k == "film":
                    r.film = v
                elif k == "exposures":
                    r.exposures = int(v)
                elif k == "loaded" and (not r.loaded or v < r.loaded):
                    r.loaded = v
                continue
            tok = line.split()
            if len(tok) >= 4 and tok[0].isdigit():
                fstop = tok[4][2:] if len(tok) >= 5 and tok[4].startswith("f/") else ""
                cr2 = log.parent / tok[1]
                if not cr2.exists():                # Adobe RGB: Canon wrote _MG_nnnn
                    alt = log.parent / ("_" + tok[1][1:])
                    cr2 = alt if alt.exists() else cr2
                r.frames.append(Frame(int(tok[0]), cr2, f"{tok[2]} {tok[3]}", fstop))
    for r in rolls.values():
        r.frames.sort(key=lambda f: f.no)
    return sorted(rolls.values(), key=lambda r: (r.number, r.loaded, str(r.kept_in or "")))


# A roll's folder in the photos folder: NNN-YYYY-MM-DD, its number and the day it was loaded. The camera counts
# from 001 again on a new card, so two rolls can have one number and one day: the second goes to NNN-YYYY-MM-DD-2,
# a third to -3, and so on (the owner's decision of 12.12.2026). Folders already there are never renamed.
ROLL_DIR_NAME = re.compile(r"(\d{3})-(\d{4}-\d{2}-\d{2})(?:-([2-9]|[1-9]\d+))?")
MAX_SUFFIX = 99
SAME_SHOT_SECS = 120            # a print's EXIF time and its frame's in the log: the camera's clock, read twice


def roll_key(roll):
    """What makes a roll itself: its number, when it was loaded, and when its first frame was shot."""
    return roll.number, roll.loaded, roll.frames[0].when if roll.frames else ""


def _secs(when):
    """'2026-02-10 11:00:00' or EXIF's '2026:02:10 11:00:00' -> seconds, or None."""
    m = re.fullmatch(r"(\d{4})[-:](\d{2})[-:](\d{2})[ T](\d{2}):(\d{2}):(\d{2})", str(when or "").strip())
    if not m:
        return None
    try:
        return time.mktime(time.strptime(" ".join(m.groups()), "%Y %m %d %H %M %S"))
    except (ValueError, OverflowError):
        return None


def _print_time(p):
    """When the frame of a print was shot, as its EXIF says (the core copies the RAW's), or None."""
    try:
        from PIL import Image
        with Image.open(p) as im:
            ex = im.getexif()
            return str(ex.get_ifd(0x8769).get(0x9003) or ex.get(0x0132) or "") or None
    except Exception:
        return None


_HOLDS = {}                     # (folder, roll_key, its and its prints' folders' times of change) -> holds()'s answer


def holds(d, roll):
    """Whether folder d is this roll's, by what is in it: True, False (another roll's), or None (nothing in it
    tells: no kept log and no print). The same roll loaded again goes back to its own folder:
      - kept RAWs (develop.py --keep-raw) carry the roll's log: the same number and the same "loaded" is the same
        roll, anything else another one;
      - else its prints: a print named as one of the roll's frames and shot when that frame was (EXIF against the
        log, within SAME_SHOT_SECS) is the roll's; prints that are none of its frames, or its names shot at
        another time (a new card counts IMG_0001 again too), are another roll's."""
    d = Path(d)
    try:
        inside = print_subdirs(d)
        key = (str(d), roll_key(roll), d.stat().st_mtime_ns, tuple(x[0].stat().st_mtime_ns for x in inside))
    except OSError:
        return None
    if key in _HOLDS:
        return _HOLDS[key]
    ans = None
    logs = sorted((d / RAW_DIR).glob("ROLL_[0-9][0-9][0-9]*.TXT"))
    loaded = set()
    for log in logs:
        if int(log.stem[5:8]) != roll.number:
            ans = False                                   # the log of another number
            break
        m = re.search(r"^\s*loaded\s*=\s*(.+?)\s*$", log.read_text(errors="replace"), re.M)
        if m:
            loaded.add(m.group(1))
    if ans is None and loaded and roll.loaded:
        ans = roll.loaded in loaded
    if ans is None:
        prints = {p.stem: p for x in [d, *(x[0] for x in inside)] for p in x.glob("*.jpg")
                  if not is_contact_sheet(p.name)}
        if prints:
            mine = [(fr, prints[fr.path.stem]) for fr in roll.frames if fr.path.stem in prints]
            ans = False
            for fr, p in mine[:3]:
                a, b = _secs(_print_time(p)), _secs(fr.when)
                if a is None or b is None or abs(a - b) <= SAME_SHOT_SECS:
                    ans = True
                    break
    _HOLDS[key] = ans
    return ans


def roll_dir(out, roll, taken=None):
    """The roll's folder in out. A roll read from its RAWs kept in out: the folder they are in. One whose folder
    was chosen for the run (out_dir): that one. Else NNN-YYYY-MM-DD, or -2, -3 ... when that folder holds
    another roll: of the folders of that name, the one that holds this roll (holds), else the first that nothing
    tells about, else the first not there yet. taken: {folder: roll_key} of the other rolls of the same run,
    which hold their folders before any print is in them."""
    if roll.kept_in is not None and same_dir(roll.kept_in.parent, out):
        return roll.kept_in
    if roll.out_dir is not None and same_dir(roll.out_dir.parent, out):
        return roll.out_dir
    day = roll.loaded[:10] if roll.loaded else (roll.frames[0].when[:10] if roll.frames else "0000-00-00")
    base = f"{roll.number:03d}-{day}"
    free = None
    for k in range(1, MAX_SUFFIX + 1):
        d = Path(out) / (base if k == 1 else f"{base}-{k}")
        if taken and str(d) in taken:
            if taken[str(d)] == roll_key(roll):
                return d
            continue
        if not d.exists():
            return free or d
        h = holds(d, roll)
        if h:
            return d
        if h is None and free is None:
            free = d
    return free or Path(out) / base


def claim_dirs(out, rolls):
    """Each roll's folder for one run, chosen once (out_dir), so two rolls of one number and day in the same run
    get two folders even before either has a print."""
    taken = {}
    for r in rolls:
        if r.kept_in is not None and same_dir(r.kept_in.parent, out):
            taken[str(r.kept_in)] = roll_key(r)
    for r in rolls:
        d = roll_dir(out, r, taken)
        r.out_dir = d
        taken[str(d)] = roll_key(r)
    return rolls


def same_dir(a, b):
    try:
        return Path(a).resolve() == Path(b).resolve()
    except OSError:
        return False


# ------------------------------------------------------------------ the prints' folders
#
# A roll's folder holds one folder of prints for each time it was developed, named after the roll and the film, so
# neither another film nor the same film again writes over the prints already there (the owner's decision of
# 26.12.2026):
#
#     001-2026-12-05/RAW/                          the kept RAWs, once for all of them
#     001-2026-12-05/001-2026-12-05-portra400/     the first time
#     001-2026-12-05/001-2026-12-05-portra400-2/   the same film again: a new version
#     001-2026-12-05/001-2026-12-05-hp5/           another film
#     001-2026-12-05/001-2026-12-05-hp5_on_kodak_ektalure/   that film on another paper
#     001-2026-12-05/001-2026-12-05-hp5__f25/       that film through a filter (its Wratten number)
#     001-2026-12-05/001-2026-12-05-hp5__f25_on_kodak_ektalure/   through a filter, on another paper
#
# The whole name again, not the film alone: a phone's gallery shows a folder by its last name only. Prints right in
# the roll's folder are from the versions of Enlarger before this: they are read as the first version of the film
# their EXIF names, and never moved. The window (gui/print_dirs.js) and the phone (mobile/lib/domain/print_dirs.dart)
# have the same rules; tests/print_dirs.json holds the cases all three are tested on.

PRINT_TAG_MAX = 40
NO_FILTER = "none"


def print_tag(film, profile="", lut=None, paper="", filter=""):
    """What a print folder's name says after the roll's: the film's key; for an own profile (or an own LUT without
    one) its name too, in lower case with _ for all but letters and digits: portra400_my_warm. Never a "-", which
    only comes before the version's number. filter: a key of filters.json, by its number: hp5__f25, hp5__collodion;
    the two _ come out of no profile's name. paper: a key of papers.json, for a print on another paper than the
    film's own table is made on: hp5_on_kodak_ektalure."""
    on = "_on_" + paper.replace("-", "_") if paper else ""
    if filter and filter != NO_FILTER:
        on = f"__f{filter}{on}" if filter.isdigit() else f"__{filter}{on}"
    name = profile or (Path(lut).stem if lut else "")
    if not name:
        return film + on
    slug = re.sub(r"[\W_]+", "_", name.lower()).strip("_")[:PRINT_TAG_MAX].strip("_")
    return f"{film}_{slug or 'own'}{on}"


def through_filter(tag):
    """Whether the prints of a tag were shot through a filter: such a print is another picture, so it never counts as
    the frame's print "as any film"."""
    return "__" in tag


def print_dir_name(roll_name, tag, k):
    return f"{roll_name}-{tag}" if k <= 1 else f"{roll_name}-{tag}-{k}"


def parse_print_dir(roll_name, name):
    """(tag, version) of a folder of prints in the roll's folder roll_name, or None when name is not one."""
    if not name.startswith(roll_name + "-"):
        return None
    # not a number alone: 001-2026-12-05-2 is another roll of that number and day
    m = re.fullmatch(r"(?![0-9]+(?:-|\Z))(\w+)(?:-([2-9]|[1-9][0-9]+))?", name[len(roll_name) + 1:])
    return (m.group(1), int(m.group(2) or 1)) if m else None


def print_subdirs(d):
    """[(folder, tag, version)] of the prints' folders in the roll's folder d, the oldest version first."""
    try:
        found = [(p, *t) for p in Path(d).iterdir() if (t := parse_print_dir(Path(d).name, p.name)) and p.is_dir()]
    except OSError:
        return []
    return sorted(found, key=lambda x: (x[2], x[1]))


@dataclass
class PrintDir:
    """One version of a roll's prints: its folder, the film's tag, its number (0: prints right in the roll's folder),
    and the names (without .jpg) of the prints in it."""
    path: Path
    tag: str
    k: int
    names: set


_TITLES = {}                    # (a print, its time of change) -> the film its EXIF names


def _print_title(p):
    """The film's title in a print's EXIF description, or ""."""
    try:
        key = (str(p), p.stat().st_mtime_ns)
        if key not in _TITLES:
            from PIL import Image
            with Image.open(p) as im:
                _TITLES[key] = str(im.getexif().get(0x010E) or "").strip("\x00 ").strip()
        return _TITLES[key]
    except Exception:
        return ""


def film_by_title(desc, film_list):
    """The film a print's description names, or None: "Enlarger, like BRAND Name", with " through a red filter" (or
    " like wet collodion") after it for a filter and " on a paper like BRAND Name" for another paper than the usual
    one. Up to 0.3.7 the description was "BRAND Name" alone."""
    d = " ".join(desc.split()).casefold().removeprefix("enlarger, like ")
    if not d:
        return None
    papers = [f"{p['brand']} {p['name']}".casefold() for p in darkroom.papers()]
    for f in film_list:
        name = f"{f['brand']} {f['name']}".casefold()
        if d == name or d.startswith(tuple(name + x for x in (" through a", " like wet collodion", " on a paper like "))) \
                or d in {f"{name} on {p}" for p in papers}:
            return f["key"]
    return None


def print_dirs(d, film_list, own):
    """The versions of the prints in the roll's folder d, the oldest first (PrintDir). Prints right in d count as
    version 0 of the film their EXIF names: own, the roll's film, when it names none, and "" (some other film) when
    it names one that is not in film_list (a profile of the phone's)."""
    d = Path(d)

    def prints(x):
        try:
            return [p for p in x.glob("*.jpg") if not is_contact_sheet(p.name)]
        except OSError:
            return []

    flat = {}
    for p in prints(d):
        title = _print_title(p)
        flat.setdefault((film_by_title(title, film_list) or "") if title else own, set()).add(p.stem)
    return [PrintDir(d, tag, 0, names) for tag, names in sorted(flat.items())] + \
        [PrintDir(p, tag, k, {x.stem for x in prints(p)}) for p, tag, k in print_subdirs(d)]


def frame_print(versions, tag, name, any_film=False):
    """The newest print of the frame name as the film of tag, or None. any_film: when there is none, the one made
    last as any film: a roll developed only as another film is developed all the same (not one only through a filter:
    through_filter)."""
    mine = [v for v in versions if v.tag == tag and name in v.names]
    if mine:
        return max(mine, key=lambda v: v.k).path / f"{name}.jpg"
    rest = [v.path / f"{name}.jpg" for v in versions if name in v.names and not through_filter(v.tag)] if any_film else []

    def when(p):
        try:
            return p.stat().st_mtime_ns
        except OSError:
            return 0
    return max(rest, key=when) if rest else None


def main_version(versions, tag):
    """The version most of the roll is in (the newest of equal ones): where its frames not developed yet go."""
    return max((v for v in versions if v.tag == tag), key=lambda v: (len(v.names), v.k), default=None)


def plan_prints(d, tag, versions, names, mode="skip", any_film=False):
    """Where the print of each frame of names goes: {name: folder}, without the frames not to be developed.
      skip     a frame already developed as this film is left out (any_film: as any film, but not through a filter);
               the others go to the main version, or to a first one
      new      a new version for all of names when one of them is already developed as this film. The newest
               version is taken when it has none of them, so a stopped run, or corrections made one by one, make
               one version, not many; no print is ever written over
      replace  each frame in place of its newest print
    """
    d = Path(d)
    mine = [v for v in versions if v.tag == tag]
    has = {n: max((v for v in mine if n in v.names), key=lambda v: v.k, default=None) for n in names}
    main = main_version(versions, tag)
    first = main.path if main else d / print_dir_name(d.name, tag, 1)
    if mode == "new" and any(has.values()):
        last = max(mine, key=lambda v: v.k)
        dst = d / print_dir_name(d.name, tag, last.k + 1) if last.names & set(names) else last.path
        return {n: dst for n in names}
    out = {}
    for n in names:
        if has[n] is None:
            if mode == "skip" and any_film and any(n in v.names for v in versions if not through_filter(v.tag)):
                continue
            out[n] = first
        elif mode == "replace":
            out[n] = has[n].path
    return out


def kept_raw(out, roll, cr2):
    """Where the copy of a frame's RAW is kept on the computer."""
    return roll_dir(out, roll) / RAW_DIR / Path(cr2).name


def same_file(a, b):
    try:
        return a.stat().st_size == b.stat().st_size
    except OSError:
        return False


def keep_logs(card, out, roll):
    """The roll's log(s) beside its kept RAWs, so the roll can be read from there without the card. A roll
    that ran past IMG_9999 has a log in each folder: the copies are named ROLL_nnn-FOLDER.TXT then."""
    logs = [p for p in Path(card).glob(f"DCIM/*/ROLL_{roll.number:03d}.TXT")]
    d = roll_dir(out, roll) / RAW_DIR
    d.mkdir(parents=True, exist_ok=True)
    for log in logs:
        name = log.name if len(logs) == 1 else f"{log.stem}-{log.parent.name}.TXT"
        tmp = d / (name + ".part")
        shutil.copyfile(log, tmp)
        os.replace(tmp, d / name)


def keep_raw(cr2, dst):
    """A copy of cr2 at dst, unless one of the same size is there: written beside it, then renamed, so a
    copy cut short is never taken for the RAW."""
    if same_file(cr2, dst):
        return dst
    dst.parent.mkdir(parents=True, exist_ok=True)
    tmp = dst.with_name(dst.name + ".part")
    shutil.copy2(cr2, tmp)
    os.replace(tmp, dst)
    return dst


# ------------------------------------------------------------------ the films

def load_films():
    data = json.loads((darkroom.DATA / "films.json").read_text())
    return data, {f["key"]: f for f in data["films"]}


# ------------------------------------------------------------------ the speed
#
# Three speeds in place of a number of frames at a time: how many frames go at once is worked out from the
# CPUs and the memory free when developing starts. light leaves the computer free for other work, fast takes
# all of it.

SPEEDS = ("light", "medium", "fast")
SPEED_SHARE = {"light": 0.25, "medium": 0.5, "fast": 1.0}     # the share of the CPUs each speed takes
FRAME_MEMORY = 1.5 * 2**30      # one full-size frame in the core at its peak (about 1.5 GB, README)
SPARE_MEMORY = 1.0 * 2**30      # left free for the window and the rest of the computer
UNKNOWN_MEMORY_JOBS = 3         # frames at once at most where the free memory cannot be told (the old default)


def cpu_count():
    """The CPUs this process may use."""
    try:
        return len(os.sched_getaffinity(0))      # Linux: a container or taskset may allow fewer than there are
    except (AttributeError, OSError):
        return os.cpu_count() or 1


def available_memory():
    """The memory free for new work, in bytes, or None where it cannot be told. The one part of the speed
    that differs by system: Linux (MemAvailable, counting the caches that can be given back) is what runs
    now; the Windows and macOS branches are written to the systems' documented interfaces and not yet tried
    on them."""
    try:
        if sys.platform.startswith("linux"):
            for line in Path("/proc/meminfo").read_text().splitlines():
                if line.startswith("MemAvailable:"):
                    return int(line.split()[1]) * 1024
        elif sys.platform == "win32":                       # not yet tried on Windows
            class MemoryStatusEx(ctypes.Structure):
                _fields_ = [("dwLength", ctypes.c_ulong), ("dwMemoryLoad", ctypes.c_ulong),
                            ("ullTotalPhys", ctypes.c_ulonglong), ("ullAvailPhys", ctypes.c_ulonglong),
                            ("ullTotalPageFile", ctypes.c_ulonglong), ("ullAvailPageFile", ctypes.c_ulonglong),
                            ("ullTotalVirtual", ctypes.c_ulonglong), ("ullAvailVirtual", ctypes.c_ulonglong),
                            ("ullAvailExtendedVirtual", ctypes.c_ulonglong)]
            st = MemoryStatusEx()
            st.dwLength = ctypes.sizeof(st)
            if ctypes.windll.kernel32.GlobalMemoryStatusEx(ctypes.byref(st)):
                return int(st.ullAvailPhys)
        elif sys.platform == "darwin":                      # not yet tried on macOS: vm_stat's free pages
            import subprocess
            text = subprocess.run(["vm_stat"], capture_output=True, text=True, timeout=5).stdout
            page = int(re.search(r"page size of (\d+)", text).group(1))
            pages = sum(int(m.group(1)) for m in
                        re.finditer(r"Pages (?:free|inactive|speculative):\s+(\d+)", text))
            return pages * page
        return os.sysconf("SC_AVPHYS_PAGES") * os.sysconf("SC_PAGE_SIZE")
    except (OSError, ValueError, AttributeError, TypeError):
        return None


def speed_plan(speed, cores, memory, frames=None):
    """{"jobs", "threads"}: frames developed at once at this speed and the core's threads in each.
    cores: the CPUs; memory: the bytes free (None: unknown); frames: how many there are to develop."""
    cores = max(1, int(cores or 1))
    budget = max(1, math.floor(cores * SPEED_SHARE[speed]))           # the CPUs this speed takes
    if memory is None:
        by_memory = UNKNOWN_MEMORY_JOBS
    else:
        by_memory = max(1, int((memory - SPARE_MEMORY) // FRAME_MEMORY))
    jobs = 1 if speed == "light" else max(1, min(budget, by_memory))
    if frames:
        jobs = max(1, min(jobs, frames))
    return {"jobs": jobs, "threads": max(1, budget // jobs)}


def speed_info(cores=None, memory=None):
    """Frames at once at each speed, now: {"light", "medium", "fast"} and what they were worked out from."""
    cores = cpu_count() if cores is None else cores
    memory = available_memory() if memory is None else memory
    out = {s: speed_plan(s, cores, memory)["jobs"] for s in SPEEDS}
    out.update(cores=cores, memory=memory, frame_memory=int(FRAME_MEMORY))
    return out


# ------------------------------------------------------------------ own LUTs (.cube) and own profiles
#
# A .cube file (Adobe's Cube LUT 1.0, as DaVinci Resolve writes it: 1D with 2 to 65536 entries, or 3D with 2 to
# 256 a side, as the specification allows) in place of the film's colour table: the grain, the halation and the
# rest stay the film's. The core reads and checks it (darkroom.lut_check, load_lut: core/src/lut.*), so the
# window, develop.py and the phone accept and refuse the same files, with the same codes.
#
# An own profile is a stock film (films.json, never changed) as its base, optionally with a .cube, and the base's
# grain, halation, softness and white balance changed (darkroom.Profile). The window keeps its profiles in its
# settings and gives develop.py (and gui_api.py preview) the one a roll is developed with as options: --film BASE
# --lut FILE --lut-input FORMAT --grain-size X ... --profile-name NAME. A roll loaded by hand (another make) is
# developed at the film's white balance (film_wb), an M-Film roll at the camera's, which was set for the film.

LUT_INPUTS = tuple(darkroom.LUT_INPUTS) if hasattr(darkroom, "LUT_INPUTS") else (
    "logc3", "slog3", "slog3sg3", "cineon", "rec709", "srgb", "linear")
# the profile's numbers: the option, the key darkroom.Profile takes, and what it is
PROFILE_NUMBERS = (("--grain-size", "grain_size", "the grain's size, times the film's"),
                   ("--grain-amount", "grain_amount", "the grain's strength, times the film's"),
                   ("--halation", "halation", "the halation, times the film's"),
                   ("--softness", "softness", "the softness, times the film's"),
                   ("--kelvin", "kelvin", "the white balance in K in place of the camera's (or the film's)"))


class CubeError(ValueError):
    """A .cube file that cannot be used, as the core said (darkroom.LutError). code: open, too_big, number,
    size_missing, size_range, both_sizes, domain, data_count, keyword_after_data, unknown_keyword, input,
    other; line: the file's line it was found on (1-based), or None for the whole file."""

    def __init__(self, code, line=None, detail=""):
        super().__init__(f"{code}" + (f" at line {line}" if line else "") + (f": {detail}" if detail else ""))
        self.code, self.line, self.detail = code, line, detail

    def json(self):
        return {"error": self.code, "line": self.line, "detail": self.detail}


def read_cube(path, lut_input=None):
    """The core's check of a .cube (and of the input it is read as, if given): {"title", "kind": "3d" | "1d",
    "size", "domain_min", "domain_max"}; raises CubeError."""
    try:
        return darkroom.lut_check(str(path), lut_input)
    except darkroom.LutError as e:
        raise CubeError(e.code, e.line or None, str(e)) from None


def core_lut(cube, fmt):
    """The cube, read as fmt (LUT_INPUTS), as the core takes it in place of the film's colour table:
    darkroom.develop_frame(..., lut=) here, darkroom.develop() in gui_api.py's preview. Checked by the core;
    raises CubeError."""
    try:
        return darkroom.load_lut(str(cube), fmt)
    except darkroom.LutError as e:
        raise CubeError(e.code, e.line or None, str(e)) from None


def add_profile_args(ap):
    """The options of an own profile, the same for develop.py and gui_api.py preview."""
    ap.add_argument("--lut", metavar="FILE",
                    help="a .cube LUT (1D or 3D) in place of the film's colour table (the grain, halation and the rest "
                         "stay the film's); takes --lut-input")
    ap.add_argument("--lut-input", choices=LUT_INPUTS, help="what the LUT expects to be given: " + ", ".join(LUT_INPUTS))
    for opt, _, what in PROFILE_NUMBERS:
        ap.add_argument(opt, type=float, metavar="K" if opt == "--kelvin" else "X", help=what)
    ap.add_argument("--no-grain", action="store_true", help="no grain at all")
    ap.add_argument("--film-wb", action="store_true",
                    help="the film's white balance in place of the camera's (a roll loaded by hand always has it)")
    ap.add_argument("--paper", metavar="KEY", help="print on this photographic paper (a key of core/data/papers.json, of "
                    "the film's kind) in place of the usual one; the prints get a folder of their own")
    ap.add_argument("--filter", metavar="KEY", help="shot through this colour filter (its Wratten number, a key of "
                    "core/data/filters.json; none), black-and-white film only; the prints get a folder of their own")
    ap.add_argument("--profile-name", metavar="NAME", help="the own profile's name, for the prints' folder and the contact sheet")


def load_filters():
    """The colour filters for black-and-white film (filters.json): {key: entry}, in its order; darkroom.filters(film)
    says which of them a film takes. "none" is no key: a frame without a filter is developed as it was."""
    return {f["key"]: f for f in json.loads((darkroom.DATA / "filters.json").read_text())["filters"]}


def load_papers():
    """The photographic papers (papers.json): {key: entry}. The one with "reference" is the paper the tables of its
    kind of film are printed on already: developing on it is developing without a paper."""
    return {p["key"]: p for p in darkroom.papers()}


@dataclass(frozen=True)
class Look:
    """What a frame is shot through and printed on: the filter, a key of filters.json, and the paper, a key of
    papers.json; "" for no filter and for the film's usual paper. The film between them is the roll's."""
    filter: str = ""
    paper: str = ""

    @classmethod
    def of(cls, filter=None, paper=None):
        """Of the keys as they are given (none and the usual paper by name too); ValueError for one there is not."""
        filter, paper = filter or "", paper or ""
        if filter == NO_FILTER:
            filter = ""
        if filter and filter not in load_filters():
            raise ValueError(f"no filter {filter}: " + ", ".join([NO_FILTER, *load_filters()]))
        if paper:
            p = load_papers().get(paper)
            if p is None:
                raise ValueError(f"no paper {paper}: " + ", ".join(load_papers()))
            if p.get("reference"):
                paper = ""
        return cls(filter, paper)

    def adjust(self):
        """As darkroom.Profile takes them; nothing for what there is not."""
        return {k: v for k, v in (("filter", self.filter), ("paper", self.paper)) if v}

    def not_for(self, film):
        """Why the film cannot be shot or printed so, or ""."""
        name = f"{film['brand']} {film['name']}"
        if self.filter and self.filter not in {f["key"] for f in darkroom.filters(film)}:
            return f"{name} cannot be shot through a colour filter"
        p = load_papers()[self.paper] if self.paper else None
        return f"{p['brand']} {p['name']} is not a paper for {name}" if p and p["kind"] != darkroom.paper_kind(film) else ""

    def text(self, sep="  ·  "):
        """For the contact sheet's line, after the film's name."""
        out = ""
        if self.filter:
            f = load_filters()[self.filter]
            out += sep + (f"through {article(f['name'])} {f['name']} filter" if self.filter.isdigit() else f"like {f['name']}")
        if self.paper:
            p = load_papers()[self.paper]
            out += f"{sep}on a paper like {p['brand']} {p['name']}"
        return out


def article(word):
    return "an" if word[:1] in "aeiou" else "a"


def frame_looks(given, ap):
    """--frame-look NAME=FILTER:PAPER, each frame's own filter and paper: {its name as IMG_nnnn: Look}. Nothing before
    the colon, or none: no filter; nothing after it: the film's usual paper."""
    out = {}
    for x in given:
        name, _, look = x.rpartition("=")           # a photo's own name can have a "=" too
        filt, colon, paper = look.partition(":")
        if not name.strip() or not colon:
            ap.error(f"--frame-look {x}: give NAME=FILTER:PAPER, e.g. IMG_8893=25:kodak-ektalure")
        try:
            out[name.strip().replace("_MG_", "IMG_")] = Look.of(filt, paper)
        except ValueError as e:
            ap.error(f"--frame-look {x}: {e}")
    return out


def profile_adjust(a, ap=None):
    """The profile's changes to the base film from the options (add_profile_args), as darkroom.Profile takes them, with
    the filter and the paper (Look); checked against the core's ranges (darkroom.PROFILE_LIMITS): a value out of its
    range is ap.error."""
    adj = {key: getattr(a, key) for _, key, _ in PROFILE_NUMBERS if getattr(a, key, None) is not None}
    if getattr(a, "no_grain", False):
        adj["no_grain"] = True
    if getattr(a, "film_wb", False):
        adj["film_wb"] = True
    try:
        adj.update(Look.of(getattr(a, "filter", None), getattr(a, "paper", None)).adjust())
    except ValueError as e:
        (ap.error if ap else sys.exit)(str(e))
    if getattr(a, "lut", None) and not getattr(a, "lut_input", None):
        (ap.error if ap else sys.exit)("--lut needs --lut-input")
    if adj:
        try:
            darkroom.Profile(darkroom.Table(""), **adj)
        except ValueError as e:
            (ap.error if ap else sys.exit)(str(e))
    return adj


def roll_profile(film, lut, adjust, by_hand=False):
    """What a roll's frames are developed with in place of the film's own colour table: None (the film as it is),
    the own LUT (core_lut), or a darkroom.Profile on the LUT or the film's table. A roll loaded by hand takes the
    film's white balance unless the profile gives one."""
    adj = dict(adjust)
    if by_hand:
        adj.setdefault("film_wb", True)
    if not adj:
        return lut
    return darkroom.Profile(lut if lut is not None else darkroom.load_table(darkroom.table_path(film)), **adj)


# ------------------------------------------------------------------ the contact sheet
#
# One JPEG with every print of the roll, small, numbered as the frames, with a line naming the roll, the film
# and the day, beside the prints and named as their folder: NNN-YYYY-MM-DD-portra400-contact.jpg. A roll whose frames
# have filters or papers of their own has its prints in several folders and one sheet for them all, in the roll's
# folder: NNN-YYYY-MM-DD-contact.jpg. Its name keeps it apart from the prints, which are named as the camera named the
# RAWs (is_contact_sheet).

CONTACT_COLS = 6                # a strip of 35 mm film is cut in sixes
CONTACT_CELL = (400, 267)       # each print fits in 3:2, upright ones too
CONTACT_GAP, CONTACT_LABEL, CONTACT_MARGIN, CONTACT_CAPTION = 20, 40, 48, 80


def contact_sheet_path(d):
    d = Path(d)
    return d / f"{d.name}-contact.jpg"


def is_contact_sheet(name):
    n = Path(name).name
    if not n.endswith("-contact.jpg"):
        return False
    n = n[:-len("-contact.jpg")]
    return ROLL_DIR_NAME.fullmatch(n) is not None or any(
        ROLL_DIR_NAME.fullmatch(n[:i]) and parse_print_dir(n[:i], n) for i, c in enumerate(n) if c == "-")


# a font with Cyrillic for the caption (a profile's name can be Bulgarian; Pillow's own font has Latin only): the
# system's, found by Pillow in the fonts folders of Linux, Windows and macOS
CAPTION_FONTS = ("DejaVuSans.ttf", "NotoSans-Regular.ttf", "LiberationSans-Regular.ttf", "segoeui.ttf", "arial.ttf",
                 "Arial.ttf", "Helvetica.ttc")


def _font(size):
    from PIL import ImageFont
    for name in CAPTION_FONTS:
        try:
            return ImageFont.truetype(name, size)
        except OSError:
            continue
    try:
        return ImageFont.load_default(size=size)          # Pillow 10.1 and newer, with FreeType
    except (TypeError, OSError):
        return ImageFont.load_default()


def make_contact_sheet(roll, d, caption, prints=None):
    """The roll's contact sheet from its prints in d (the frames of its log whose JPEG is there), with
    caption at the top. prints: each frame's print by its name, or None, when they are in several folders. Returns
    its path, or None when there is no print."""
    from PIL import Image, ImageDraw
    d = Path(d)
    prints = [(fr.no, prints.get(fr.path.stem) if prints is not None else d / (fr.path.stem + ".jpg")) for fr in roll.frames]
    prints = [(no, p) for no, p in prints if p and p.exists()]
    if not prints:
        return None
    cw, ch = CONTACT_CELL
    rows = math.ceil(len(prints) / CONTACT_COLS)
    w = 2 * CONTACT_MARGIN + CONTACT_COLS * cw + (CONTACT_COLS - 1) * CONTACT_GAP
    h = CONTACT_MARGIN + CONTACT_CAPTION + rows * (ch + CONTACT_LABEL) + (rows - 1) * CONTACT_GAP + CONTACT_MARGIN
    sheet = Image.new("RGB", (w, h), (16, 15, 14))
    draw = ImageDraw.Draw(sheet)
    draw.text((CONTACT_MARGIN, CONTACT_MARGIN), caption, fill=(232, 226, 216), font=_font(34))
    num = _font(24)
    for i, (no, p) in enumerate(prints):
        x = CONTACT_MARGIN + (i % CONTACT_COLS) * (cw + CONTACT_GAP)
        y = CONTACT_MARGIN + CONTACT_CAPTION + (i // CONTACT_COLS) * (ch + CONTACT_LABEL + CONTACT_GAP)
        try:
            with Image.open(p) as im:
                im.draft("RGB", (cw, ch))                  # the JPEG decoder scales down as it reads
                im = im.convert("RGB")
                im.thumbnail((cw, ch), Image.LANCZOS)
            sheet.paste(im, (x + (cw - im.width) // 2, y + (ch - im.height) // 2))
        except OSError:
            draw.rectangle((x, y, x + cw - 1, y + ch - 1), outline=(90, 84, 76))   # a print that cannot be read
        draw.text((x + cw // 2, y + ch + CONTACT_LABEL // 2), f"{no:02d}", fill=(200, 190, 175), font=num,
                  anchor="mm")
    out = contact_sheet_path(d)
    tmp = out.with_name(out.name + ".part")
    sheet.save(tmp, "JPEG", quality=90)
    os.replace(tmp, out)
    return out


# ------------------------------------------------------------------ one frame (in a worker)

def develop_frame(cr2, jpg, film, quality, demosaic, ev_offset=0.0, half=False, dust=False, border=False,
                  date=None, local=None, keep=False, lut=None):
    """One frame in the core, RAW to JPEG with the RAW's EXIF, as the mobile app develops it. date: the
    time to stamp in the corner, or None. local: where the frame's RAW is (or is to be) kept on the
    computer. With keep the RAW is copied there first and developed from the copy, so the card is read
    once; a copy already there is read in its place. lut: roll_profile()'s, an own LUT or profile in place of
    the film's colour table (None: the film as it is)."""
    if local is not None:
        local = Path(local)
        if keep:
            cr2 = keep_raw(Path(cr2), local)
        elif same_file(Path(cr2), local) or (local.exists() and not Path(cr2).exists()):
            cr2 = local
    return darkroom.develop_frame(str(cr2), str(jpg), film, quality=quality, demosaic=demosaic, ev=ev_offset,
                                  half=half, dust=dust, border=border, date=date is not None, when=date,
                                  **({"lut": lut} if lut is not None else {}))


def threads_per_job(jobs):
    """The core's threads in each of jobs worker processes: the CPUs shared out, at least one."""
    return max(1, (os.cpu_count() or 1) // max(1, jobs))


def _hide_worker_consoles():
    """Windows: the workers start with no console window. The window starts develop.py detached, with no
    console, so each worker (a console program) would otherwise open a window of its own: in the way, and one
    closed or clicked into (QuickEdit) ends or freezes its worker and the run with it. CREATE_NO_WINDOW gives
    each worker a console of its own that is never shown, so its standard handles stay valid (a worker made to
    share a hidden console of develop.py's inherits the window's pipes as handles it cannot use, and hangs).
    Only multiprocessing's own CreateProcess is wrapped: subprocess and everything else are left as they are."""
    from multiprocessing import popen_spawn_win32
    winapi = popen_spawn_win32._winapi
    if getattr(winapi, "enlarger_no_window", False):
        return

    class NoWindow:
        enlarger_no_window = True

        def __getattr__(self, name):
            return getattr(winapi, name)

        @staticmethod
        def CreateProcess(app, cmd, proc_attrs, thread_attrs, inherit, flags, *rest):
            return winapi.CreateProcess(app, cmd, proc_attrs, thread_attrs, inherit,
                                        flags | 0x08000000, *rest)     # CREATE_NO_WINDOW

    popen_spawn_win32._winapi = NoWindow()


def make_pool(jobs, threads):
    """The worker processes, each with threads of the core's."""
    if sys.platform == "win32":
        _hide_worker_consoles()
    # spawn, not fork: LibRaw uses OpenMP, which can hang in a forked process
    return ProcessPoolExecutor(max_workers=jobs, mp_context=multiprocessing.get_context("spawn"),
                               initializer=darkroom.set_threads, initargs=(threads,))


# ------------------------------------------------------------------ stopping after the frames in the tray
#
# The window stops in two ways: "Stop after this frame" finishes the frames already in the tray (started in the
# workers) and starts no other, and "Stop now" ends the process group at once (the window does that itself).
# The gentle stop comes as a line "finish" on stdin (--stdin-control): a pipe the window holds, which works the
# same on Linux, Windows and macOS (a signal would not: Windows has no SIGUSR1).

FINISH = threading.Event()      # set: start no other frame
_SAY = threading.Lock()         # the stdin thread speaks too: one line at a time


def request_finish():
    """Finish the frames in the tray and start no other (said once, as the event "finishing")."""
    if not FINISH.is_set():
        FINISH.set()
        say("stopping after the frames in the tray: no other frame is started", event="finishing")


def listen(stream):
    """Commands from the window, one a line, until the stream ends: "finish" (request_finish)."""
    try:
        for line in stream:
            if line.strip().lower() == "finish":
                request_finish()
    except (OSError, ValueError):               # stdin closed or not readable: nothing more will come
        pass


# ------------------------------------------------------------------ main

def say(text, **event):
    with _SAY:
        print(text, flush=True)


def say_json(text, **event):
    """For the window: one JSON object a line; text is what the terminal would show."""
    with _SAY:
        print(json.dumps({"event": "info", **event, "text": text.strip()}), flush=True)


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--card", type=Path, help="the card's folder (default: the one in the computer)")
    ap.add_argument("--out", type=Path, default=DEFAULT_OUT, help=f"where the roll folders go (default: {DEFAULT_OUT})")
    ap.add_argument("--roll", type=int, action="append", help="only this roll (can be given more than once)")
    ap.add_argument("--roll-dir", type=Path, action="append", metavar="DIR",
                    help="only the roll whose prints go into a folder named as DIR (NNN-YYYY-MM-DD): one roll of a "
                         "number that is in the photos folder more than once (can be given more than once)")
    ap.add_argument("--film", help="develop as this film stock instead of the one the roll was shot on")
    ap.add_argument("--force", action="store_true",
                    help="develop frames again that are already developed as this film: into a new folder beside the "
                         "old prints (NNN-YYYY-MM-DD-FILM-2)")
    ap.add_argument("--replace", action="store_true", help="as --force, but in place of the old prints")
    ap.add_argument("--jobs", type=int, default=3, help="frames at a time (each takes about 1.5 GB of memory; default 3)")
    ap.add_argument("--speed", choices=SPEEDS,
                    help="in place of --jobs: frames at a time worked out from the CPUs and the free memory; "
                         "light leaves the computer free for other work, fast takes all of it")
    ap.add_argument("--quality", type=int, default=95, help="JPEG quality (default 95)")
    ap.add_argument("--demosaic", default="AHD", choices=["AHD", "DHT", "AAHD", "VNG", "PPG", "LINEAR"],
                    help="LibRaw's demosaicing (default AHD)")
    ap.add_argument("--list", action="store_true", help="list the rolls and films, develop nothing")
    ap.add_argument("--only", action="append", metavar="NAME",
                    help="only this frame, named as its RAW without .CR2, e.g. IMG_8893 (can be given more than once)")
    ap.add_argument("--ev", type=float, default=0.0,
                    help="brighter or darker than the scanner judges, in stops: the whole roll's correction")
    ap.add_argument("--frame-ev", action="append", default=[], metavar="NAME=EV",
                    help="this frame's own correction in stops, added to --ev, e.g. IMG_8893=0.3 "
                         "(can be given more than once)")
    ap.add_argument("--frame-look", action="append", default=[], metavar="NAME=FILTER:PAPER",
                    help="this frame's own filter and paper in place of --filter and --paper, e.g. "
                         "IMG_8893=25:kodak-ektalure; none or nothing is no filter, nothing after the colon the usual "
                         "paper (can be given more than once)")
    ap.add_argument("--half", action="store_true", help="half size each way (2592 x 1728), as the camera's Large")
    ap.add_argument("--dust", action="store_true", help="dust and hairs on the film (off by default)")
    ap.add_argument("--border", action="store_true", help="the film's black edge round the frame, as a scan of the strip")
    ap.add_argument("--date", action="store_true",
                    help="the day each frame was shot in its corner, as a compact camera's back exposes it on the film: small, "
                         "in white with an orange glow, all white on black and white film")
    ap.add_argument("--keep-raw", action="store_true",
                    help="keep a copy of each RAW and the roll's log in the roll's folder (NNN-YYYY-MM-DD/RAW/)")
    ap.add_argument("--contact-sheet", action="store_true",
                    help="and one JPEG of the roll's prints, numbered, with its film and day, beside the prints "
                         "(NNN-YYYY-MM-DD-FILM-contact.jpg)")
    add_profile_args(ap)
    ap.add_argument("--json", action="store_true", help="say what happens as JSON lines, for the window (gui/)")
    ap.add_argument("--stdin-control", action="store_true",
                    help='read commands from stdin, one a line: "finish" finishes the frames being developed and '
                         'starts no other')
    a = ap.parse_args(argv)
    if a.json:
        global say
        say = say_json
    FINISH.clear()
    if a.stdin_control:
        threading.Thread(target=listen, args=(sys.stdin,), daemon=True).start()

    # a frame's own correction, by its stem; _MG_ (Adobe RGB) and IMG_ name the same frame
    frame_ev = {}
    for x in a.frame_ev:
        name, _, v = x.rpartition("=")
        try:
            if not name.strip():
                raise ValueError
            frame_ev[name.strip().replace("_MG_", "IMG_")] = float(v)
        except ValueError:
            ap.error(f"--frame-ev {x}: give NAME=EV, e.g. IMG_8893=0.3")
    adjust = profile_adjust(a, ap)
    look = Look(adjust.pop("filter", ""), adjust.pop("paper", ""))      # every frame's without one of its own
    looks = frame_looks(a.frame_look, ap)

    data, films = load_films()
    if a.list and not a.card and not find_cards():
        for f in data["films"]:
            say(f"  {f['key']:<16} {f['brand']} {f['name']}")
        return 0

    card = a.card
    if not card:
        cards = find_cards()
        if not cards:
            sys.exit("no memory card found under /media/$USER: put it in, or give --card")
        if len(cards) > 1:
            sys.exit("more than one card: " + ", ".join(map(str, cards)) + "; give --card")
        card = cards[0]
    rolls = claim_dirs(a.out, read_rolls(card))       # each roll's folder, -2 and on for a second of a number and day
    if a.roll:
        rolls = [r for r in rolls if r.number in a.roll]
    if a.roll_dir:
        rolls = [r for r in rolls if roll_dir(a.out, r).name in {d.name for d in a.roll_dir}]
    if not rolls:
        sys.exit(f"{card}: no M-Film rolls (DCIM/*/ROLL_nnn.TXT)")
    if a.film and a.film not in films:
        sys.exit(f"no film stock {a.film}; ./develop.sh --list shows them")

    for name in sorted(looks.keys() - {fr.path.stem.replace("_MG_", "IMG_") for r in rolls for fr in r.frames}):
        say(f"--frame-look {name}: no such frame in these rolls")

    on_card = is_card(card)
    keep = a.keep_raw and on_card               # read from the copies already: nothing to keep
    say(f"{'card' if on_card else 'kept RAWs in'} {card}, M-Film films {data.get('mfilm_version', '?')}, into {a.out}")
    work = []
    sheets = []                                 # (roll, the sheet's folder, its caption, what gives the prints or None)
    roll_film = {}                              # the roll's place in rolls -> (its film, loaded by hand)
    for k, r in enumerate(rolls):
        key = a.film or r.film
        film = films.get(key)
        d = roll_dir(a.out, r)
        if r.broken:
            say(f"roll {r.number:03d}  the log has no film and no frames ({r.note or 'empty'}): nothing to develop")
            continue
        state = "rewound" if r.rewound else "in the camera"
        say(f"roll {r.number:03d}  {key:<14} {len(r.frames):>2}/{r.exposures} frames, loaded {r.loaded}, {state}  -> {d.name}")
        if a.list:
            continue
        if not film:
            say(f"  film stock {key} is not in this darkroom's films: skipped (try --film)")
            continue
        look_of = {fr.path.stem: looks.get(fr.path.stem.replace("_MG_", "IMG_"), look) for fr in r.frames}
        here = set(look_of.values()) or {look}
        by_frame = here != {look}
        why = next((w for x in sorted(here, key=str) if (w := x.not_for(film))), "")
        if why:
            say(f"  {why}: skipped")
            continue
        roll_film[k] = (film, r.by_hand)
        d.mkdir(parents=True, exist_ok=True)
        able = []
        for fr in r.frames:
            local = kept_raw(a.out, r, fr.path) if on_card else None
            if not fr.path.exists() and not (local and local.exists()):
                jpg_only = fr.path.with_suffix(".JPG")
                why = "shot as JPEG, no RAW" if jpg_only.exists() else "the RAW is not on the card"
                say(f"  frame {fr.no}: {why} ({fr.path.name})")
                continue
            if a.only and fr.path.stem not in a.only and fr.path.stem.replace("_MG_", "IMG_") not in a.only:
                continue
            able.append((fr, local))
        # each frame's folder (plan_prints), of its own look; a new version is each look's own. With no --film a roll
        # developed as another film before is developed, but for a frame with a filter or another paper chosen
        had = print_dirs(d, data["films"], r.film)
        tag_of = {x: print_tag(key, a.profile_name, a.lut, x.paper, x.filter) for x in here}
        asked = a.film or (not looks and (a.paper or a.filter))
        any_film = {x: not asked and x == Look() for x in here}
        where = {}
        for x, tag in tag_of.items():
            names = [fr.path.stem for fr, _ in able if look_of[fr.path.stem] == x]
            where.update(plan_prints(d, tag, had, names, "replace" if a.replace else "new" if a.force else "skip",
                                     any_film=any_film[x]))
        for fr, local in able:
            if fr.path.stem not in where:
                continue
            jpg = where[fr.path.stem] / (fr.path.stem + ".jpg")
            jpg.parent.mkdir(parents=True, exist_ok=True)
            fe = frame_ev.get(fr.path.stem.replace("_MG_", "IMG_"), 0.0)
            ev = round(a.ev + fe, 4) if fe else a.ev      # the effective correction: the roll's and the frame's
            work.append((r.number, fr.no, fr.path, jpg, film, fr.when, local, ev, (k, look_of[fr.path.stem])))
        if keep and where:
            keep_logs(card, a.out, r)
        if a.contact_sheet:
            name = f"like {film['brand']} {film['name']}"
            if a.profile_name:
                name = f"{a.profile_name} ({name})"
            elif a.lut:
                name += f"  ·  LUT {Path(a.lut).stem}"
            # what all the frames have, when some have a look of their own
            name += Look(*(next(iter(v)) if len(v) == 1 else "" for v in
                           ({x.filter for x in here}, {x.paper for x in here}))).text()
            caption = f"{d.name[:3]}  ·  {name}  ·  {d.name[4:14]}"      # the day, without a -2
            if by_frame:
                # one for the roll, of each frame's newest print of its own look, once they are made
                def own(d=d, film=r.film, look_of=look_of, tag_of=tag_of, any_film=any_film):
                    now = print_dirs(d, data["films"], film)
                    return {n: frame_print(now, tag_of[x], n, any_film[x]) for n, x in look_of.items()}
                sheets.append((r, d, caption, own))
            else:
                # one for each folder the prints go to; with nothing to develop, the main version's again
                into = sorted(set(where.values())) or [v.path for v in [main_version(had, tag_of[look])] if v]
                sheets += [(r, x, caption, None) for x in into]
    if a.list:
        return 0

    # the LUT, checked through and handed to the core before anything is developed, and what each roll is
    # developed with (roll_profile), once for each look its frames have
    lut = None
    if a.lut and work:
        try:
            lut = core_lut(a.lut, a.lut_input)
        except CubeError as e:
            say(f"LUT {a.lut}: {e}", event="error", code="lut_invalid", file=str(a.lut), **e.json())
            return 2
    profiles = {(k, x): roll_profile(roll_film[k][0], lut, {**adjust, **x.adjust()}, roll_film[k][1])
                for k, x in {w[8] for w in work}}

    def contact_sheets():
        made = []
        for r, d, caption, own in sheets:
            try:
                p = make_contact_sheet(r, d, caption, **({"prints": own()} if own else {}))
            except Exception as e:                  # the prints are there: a sheet that fails is only said
                say(f"roll {r.number:03d} contact sheet: FAILED: {e}", event="contact", roll=r.number, ok=False,
                    error=str(e))
                continue
            if p:
                made.append(str(p))
                say(f"roll {r.number:03d} contact sheet: {p}", event="contact", roll=r.number, ok=True, path=str(p))
        return made

    if not work:
        say("nothing to develop", event="start", total=0)
        made = contact_sheets()
        say("done", event="done", secs=0, failed=0, total=0, **({"contact_sheets": made} if a.contact_sheet else {}))
        return 0

    if a.speed:
        plan = speed_plan(a.speed, cpu_count(), available_memory(), len(work))
        jobs, threads = plan["jobs"], plan["threads"]
    else:
        jobs, threads = a.jobs, threads_per_job(a.jobs)
    say(f"developing {len(work)} frames, {jobs} at a time" + (f" ({a.speed})" if a.speed else ""), event="start",
        total=len(work), jobs=jobs, threads=threads, speed=a.speed,
        frames=[{"roll": rn, "no": no, "cr2": str(cr2), "jpg": str(jpg), "ev_offset": ev,
                 **({"lut": str(a.lut)} if a.lut else {}), **(x.adjust() if looks else {})}
                for rn, no, cr2, jpg, _, _, _, ev, (_, x) in work],
        **({"profile": a.profile_name} if a.profile_name else {}), **look.adjust())
    t0 = time.time()
    failed = i = 0
    queue = list(work)                          # the frames not in the tray yet
    with make_pool(jobs, threads) as ex:
        running = {}

        # a frame goes into the tray only when there is room (jobs at a time), so a gentle stop (FINISH) leaves
        # none queued in the pool on its way to a worker: the ones in the tray are finished, the rest not started
        def feed():
            while queue and len(running) < jobs and not FINISH.is_set():
                rn, no, cr2, jpg, film, when, local, ev, k = queue.pop(0)
                fu = ex.submit(develop_frame, cr2, jpg, film, a.quality, a.demosaic, ev, a.half, a.dust, a.border,
                               when if a.date else None, local, keep, profiles[k])
                running[fu] = (rn, no, cr2, jpg, ev)

        feed()
        while running:
            finished, _ = wait(running, return_when=FIRST_COMPLETED)
            for fu in finished:
                rn, no, cr2, jpg, ev = running.pop(fu)
                i += 1
                try:
                    r = fu.result()
                    note = "" if r["has_wb"] else ", no white balance in the frame: daylight"
                    say(f"  [{i}/{len(work)}] roll {rn:03d} frame {no:>2}: {jpg.name} {r['w']}x{r['h']}, "
                        f"scanner {r['ev']:+.2f} EV{f', correction {ev:+.1f} EV' if ev else ''}, clip {r['clip']:.3f}, {r['secs']:.1f} s{note}",
                        event="frame", i=i, total=len(work), roll=rn, no=no, cr2=str(cr2), jpg=str(jpg), ok=True,
                        w=r["w"], h=r["h"], ev=r["ev"], ev_offset=ev, clip=r["clip"], secs=r["secs"], has_wb=r["has_wb"])
                except Exception as e:
                    failed += 1
                    say(f"  [{i}/{len(work)}] roll {rn:03d} frame {no:>2}: FAILED: {e}",
                        event="frame", i=i, total=len(work), roll=rn, no=no, cr2=str(cr2), jpg=str(jpg), ok=False,
                        ev_offset=ev, error=str(e))
            feed()
    if FINISH.is_set():
        # stopped after the frames in the tray: the rest are not started, and a roll left part-developed has no
        # contact sheet yet (the next run that finishes it makes one with every print)
        say(f"stopped after the frames in the tray in {time.time() - t0:.0f} s: {len(queue)} not started"
            + (f", {failed} failed" if failed else ""),
            event="done", secs=time.time() - t0, failed=failed, total=len(work), stopped="finish",
            not_started=[{"roll": w[0], "no": w[1], "cr2": str(w[2])} for w in queue],
            **({"contact_sheets": contact_sheets() if not queue else []} if a.contact_sheet else {}))
        return 1 if failed else 0
    made = contact_sheets()
    say(f"done in {time.time() - t0:.0f} s" + (f", {failed} failed" if failed else ""),
        event="done", secs=time.time() - t0, failed=failed, total=len(work),
        **({"contact_sheets": made} if a.contact_sheet else {}))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
