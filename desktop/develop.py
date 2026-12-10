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

Each roll goes into its own folder, NNN-YYYY-MM-DD (the roll's number on the
card and the day it was loaded), one JPEG a frame named as the camera named
the RAW. A frame already developed is left alone unless --force. The card is
only read. A frame whose RAW was kept (NNN-YYYY-MM-DD/RAW/) is read from the copy.
"""

import argparse
import json
import multiprocessing
import os
import re
import shutil
import sys
import time
from concurrent.futures import ProcessPoolExecutor, as_completed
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
    frames: list = field(default_factory=list)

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
    were kept (--keep-raw): then the rolls are read from those copies."""
    rolls = {}
    for log in roll_logs(card):
        n = int(log.stem[5:8])
        r = rolls.setdefault(n, Roll(n))
        for line in log.read_text(errors="replace").splitlines():
            line = line.strip()
            if not line:
                continue
            if line.startswith("#"):
                if "rewound" in line:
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
    return [rolls[n] for n in sorted(rolls)]


def roll_dir(out, roll):
    day = roll.loaded[:10] if roll.loaded else (roll.frames[0].when[:10] if roll.frames else "0000-00-00")
    return out / f"{roll.number:03d}-{day}"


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


# ------------------------------------------------------------------ one frame (in a worker)

def develop_frame(cr2, jpg, film, quality, demosaic, ev_offset=0.0, half=False, dust=False, border=False,
                  date=None, local=None, keep=False):
    """One frame in the core, RAW to JPEG with the RAW's EXIF, as the mobile app develops it. date: the
    time to stamp in the corner, or None. local: where the frame's RAW is (or is to be) kept on the
    computer. With keep the RAW is copied there first and developed from the copy, so the card is read
    once; a copy already there is read in its place."""
    if local is not None:
        local = Path(local)
        if keep:
            cr2 = keep_raw(Path(cr2), local)
        elif same_file(Path(cr2), local) or (local.exists() and not Path(cr2).exists()):
            cr2 = local
    return darkroom.develop_frame(str(cr2), str(jpg), film, quality=quality, demosaic=demosaic, ev=ev_offset,
                                  half=half, dust=dust, border=border, date=date is not None, when=date)


def threads_per_job(jobs):
    """The core's threads in each of jobs worker processes: the CPUs shared out, at least one."""
    return max(1, (os.cpu_count() or 1) // max(1, jobs))


# ------------------------------------------------------------------ main

def say(text, **event):
    print(text, flush=True)


def say_json(text, **event):
    """For the window: one JSON object a line; text is what the terminal would show."""
    print(json.dumps({"event": "info", **event, "text": text.strip()}), flush=True)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--card", type=Path, help="the card's folder (default: the one in the computer)")
    ap.add_argument("--out", type=Path, default=DEFAULT_OUT, help=f"where the roll folders go (default: {DEFAULT_OUT})")
    ap.add_argument("--roll", type=int, action="append", help="only this roll (can be given more than once)")
    ap.add_argument("--film", help="develop as this film stock instead of the one the roll was shot on")
    ap.add_argument("--force", action="store_true", help="develop frames again that are already developed")
    ap.add_argument("--jobs", type=int, default=3, help="frames at a time (each takes about 1.5 GB of memory; default 3)")
    ap.add_argument("--quality", type=int, default=95, help="JPEG quality (default 95)")
    ap.add_argument("--demosaic", default="AHD", choices=["AHD", "DHT", "AAHD", "VNG", "PPG", "LINEAR"],
                    help="LibRaw's demosaicing (default AHD)")
    ap.add_argument("--list", action="store_true", help="list the rolls and films, develop nothing")
    ap.add_argument("--only", action="append", metavar="NAME",
                    help="only this frame, named as its RAW without .CR2, e.g. IMG_8893 (can be given more than once)")
    ap.add_argument("--ev", type=float, default=0.0, help="brighter or darker than the scanner judges, in stops")
    ap.add_argument("--frame-ev", action="append", default=[], metavar="NAME=EV",
                    help="this frame's own correction in stops, added to --ev, e.g. IMG_8893=0.3 "
                         "(can be given more than once)")
    ap.add_argument("--half", action="store_true", help="half size each way (2592 x 1728), as the camera's Large")
    ap.add_argument("--dust", action="store_true", help="dust and hairs on the film (off by default)")
    ap.add_argument("--border", action="store_true", help="the film's black edge round the frame, as a scan of the strip")
    ap.add_argument("--date", action="store_true", help="the date in the corner, as the camera stamps it")
    ap.add_argument("--keep-raw", action="store_true",
                    help="keep a copy of each RAW and the roll's log in the roll's folder (NNN-YYYY-MM-DD/RAW/)")
    ap.add_argument("--json", action="store_true", help="say what happens as JSON lines, for the window (gui/)")
    a = ap.parse_args()
    if a.json:
        global say
        say = say_json

    # a frame's own correction, by its stem; _MG_ (Adobe RGB) and IMG_ name the same frame
    frame_ev = {}
    for x in a.frame_ev:
        name, _, v = x.partition("=")
        try:
            if not name.strip():
                raise ValueError
            frame_ev[name.strip().replace("_MG_", "IMG_")] = float(v)
        except ValueError:
            ap.error(f"--frame-ev {x}: give NAME=EV, e.g. IMG_8893=0.3")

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
    rolls = read_rolls(card)
    if a.roll:
        rolls = [r for r in rolls if r.number in a.roll]
    if not rolls:
        sys.exit(f"{card}: no M-Film rolls (DCIM/*/ROLL_nnn.TXT)")
    if a.film and a.film not in films:
        sys.exit(f"no film stock {a.film}; ./develop.sh --list shows them")

    on_card = is_card(card)
    keep = a.keep_raw and on_card               # read from the copies already: nothing to keep
    say(f"{'card' if on_card else 'kept RAWs in'} {card}, M-Film films {data.get('mfilm_version', '?')}, into {a.out}")
    work = []
    for r in rolls:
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
        d.mkdir(parents=True, exist_ok=True)
        todo = 0
        for fr in r.frames:
            local = kept_raw(a.out, r, fr.path) if on_card else None
            if not fr.path.exists() and not (local and local.exists()):
                jpg_only = fr.path.with_suffix(".JPG")
                why = "shot as JPEG, no RAW" if jpg_only.exists() else "the RAW is not on the card"
                say(f"  frame {fr.no}: {why} ({fr.path.name})")
                continue
            if a.only and fr.path.stem not in a.only and fr.path.stem.replace("_MG_", "IMG_") not in a.only:
                continue
            jpg = d / (fr.path.stem + ".jpg")
            if jpg.exists() and not a.force:
                continue
            fe = frame_ev.get(fr.path.stem.replace("_MG_", "IMG_"), 0.0)
            ev = round(a.ev + fe, 4) if fe else a.ev      # the effective correction of this frame
            work.append((r.number, fr.no, fr.path, jpg, film, fr.when, local, ev))
            todo += 1
        if keep and todo:
            keep_logs(card, a.out, r)
    if a.list:
        return 0
    if not work:
        say("nothing to develop", event="start", total=0)
        say("done", event="done", secs=0, failed=0, total=0)
        return 0

    say(f"developing {len(work)} frames, {a.jobs} at a time", event="start", total=len(work), jobs=a.jobs,
        frames=[{"roll": rn, "no": no, "cr2": str(cr2), "jpg": str(jpg), "ev_offset": w[-1]}
                for rn, no, cr2, jpg, *w in work])
    t0 = time.time()
    failed = 0
    # spawn, not fork: LibRaw uses OpenMP, which can hang in a forked process
    with ProcessPoolExecutor(max_workers=a.jobs, mp_context=multiprocessing.get_context("spawn"),
                             initializer=darkroom.set_threads, initargs=(threads_per_job(a.jobs),)) as ex:
        futs = {ex.submit(develop_frame, cr2, jpg, film, a.quality, a.demosaic, ev, a.half,
                          a.dust, a.border, when if a.date else None, local, keep): (rn, no, cr2, jpg, ev)
                for rn, no, cr2, jpg, film, when, local, ev in work}
        for i, fu in enumerate(as_completed(futs), 1):
            rn, no, cr2, jpg, ev = futs[fu]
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
    say(f"done in {time.time() - t0:.0f} s" + (f", {failed} failed" if failed else ""),
        event="done", secs=time.time() - t0, failed=failed, total=len(work))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
