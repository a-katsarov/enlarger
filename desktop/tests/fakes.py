# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
"""Fake cards, photos folders and prints for the tests: no real RAW is read."""

import io
import os
import time

from PIL import Image

import develop

_, FILMS = develop.load_films()
FILM_LIST = list(FILMS.values())


class NoCameras:
    def list(self):
        return []


def touch(p, data=b"\0" * 64, mtime=None):
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_bytes(data)
    if mtime is not None:
        os.utime(p, (mtime, mtime))
    return p


def log(folder, n, film, frames, rewound=True, loaded="2026-12-06 18:02:52"):
    """An M-Film roll log as the camera writes it; frames: [(no, file name)]."""
    lines = ["# ML film mode roll log (filmroll module)", f"roll = {n:03d}", f"film = {film}",
             f"exposures = {len(frames)}", f"loaded = {loaded}", ""]
    lines += [f"{no}  {name}  2026-12-06 18:0{no % 10}:00  f/5" for no, name in frames]
    if rewound:
        lines.append(f"\n# rewound 2026-12-06 19:00:00 after {len(frames)} of {len(frames)} frames")
    p = folder / f"ROLL_{n:03d}.TXT"
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text("\n".join(lines) + "\n")
    return p


def mfilm_card(root):
    """A Canon card with M-Film: roll 2 (two frames, one of them saved as _MG_ in Adobe RGB), a shot taken with
    no roll loaded, a camera print and its folder."""
    d = root / "DCIM" / "100CANON"
    touch(d / "IMG_0001.CR2")
    touch(d / "_MG_0002.CR2")
    touch(d / "IMG_0003.CR2")                       # in no roll
    log(d, 2, "portra800", [(1, "IMG_0001.CR2"), (2, "IMG_0002.CR2")])
    touch(root / "DCIM" / "DEC0602" / "IMG_0001.JPG")
    return root


def sony_card(root, n=3, start=1000):
    """Another brand: RAWs (one with its JPEG beside it) and no roll log."""
    d = root / "DCIM" / "100MSDCF"
    t = time.time() - 3600
    files = []
    for i in range(n):
        files.append(touch(d / f"DSC0{start + i}.ARW", mtime=t + 60 * (n - i)))   # shot in the reverse order of names
    touch(d / f"DSC0{start}.JPG")
    touch(d / "DSC09999.JPG")                       # a JPEG alone: nothing to develop
    return root, files


def print_jpeg(p, desc="KODAK Portra 800", when="2026:12:06 18:03:58", shutter=0.1, iso=800, fnum=5.0):
    ex = Image.Exif()
    if desc is not None:
        ex[0x010E] = desc
    sub = ex.get_ifd(0x8769)
    if when:
        sub[0x9003] = when
    sub[0x829A] = shutter
    sub[0x8827] = iso
    sub[0x829D] = fnum
    b = io.BytesIO()
    Image.new("RGB", (16, 12), (120, 80, 40)).save(b, "JPEG", exif=ex)
    return touch(p, b.getvalue())


