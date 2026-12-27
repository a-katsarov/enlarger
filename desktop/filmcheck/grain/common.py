#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
"""Paths, scale and the small helpers every step of the grain tool shares.

Grain is compared at one size on the film: a 35 mm frame's long side is SIDE pixels (11.7 um a pixel),
a medium-format frame proportionally more. Sample windows are TILE x TILE pixels at that scale.

Large data never goes into the repository. Configure with environment variables:
  MF_GRAIN_REFS   the downloaded scans, one folder per film (default desktop/filmcheck/refs)
  MF_GRAIN_RUN    the working folder with the tiles, results and review pages (default desktop/filmcheck/runs/grain,
                  ignored by Git; made if missing)
  MF_GRAIN_CACHE  caches: the decoded test frame, scan maps (default ~/.cache/mfilm-scratch/grain)
  MF_GRAIN_WORKERS  processes for the parallel steps (default every core); fewer when memory is short
"""
import io
import json
import os
import sys
from pathlib import Path

import numpy as np
from PIL import Image

Image.MAX_IMAGE_PIXELS = None              # drum scans of sheet film reach 300 MP

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[2]
sys.path.insert(0, str(REPO / "desktop" / "tools"))
sys.path.insert(0, str(REPO / "core" / "python"))
import filmcheck as fc                     # noqa: E402
import darkroom                            # noqa: E402

REFS = Path(os.environ.get("MF_GRAIN_REFS", REPO / "desktop" / "filmcheck" / "refs"))
RUN = Path(os.environ.get("MF_GRAIN_RUN", REPO / "desktop" / "filmcheck" / "runs" / "grain"))
(RUN / "_grain").mkdir(parents=True, exist_ok=True)
CACHE = Path(os.environ.get("MF_GRAIN_CACHE", Path.home() / ".cache" / "mfilm-scratch" / "grain"))
REGISTRY = Path(os.environ.get("MF_GRAIN_REGISTRY", HERE / "registry.json"))     # another file for a trial
FILMS_JSON = Path(os.environ.get("MF_GRAIN_FILMS", darkroom.DATA / "films.json"))                   # the released one for a trial
STATUS_MD = REPO / "docs" / "film-scans" / "status.md"
WALL = REPO / "desktop" / "filmcheck" / "frames" / "DCIM" / "WALL" / "_MG_9004.CR2"

WORKERS = max(1, int(os.environ.get("MF_GRAIN_WORKERS") or os.cpu_count() or 1))   # processes for the parallel steps
SIDE = 3068                                # long side of a 35 mm frame at the measuring scale
TILE = 300
BANDS = (("dark", 0, 90), ("mid", 90, 170), ("light", 170, 256))
LUMA = np.array([0.2126, 0.7152, 0.0722], np.float32)


def good_scans(f):
    """the scans of one film (a registry entry) that count as references: every scan the quality check
    passed or has not judged yet. "usable" is the first review's note on whether a scan has a flat area
    at all; the windows' own "use" says which areas are taken, so it is not a filter here."""
    return {s["idx"] for s in f["scans"] if not s.get("quality") or s["quality"].get("pass")}


def source_of(s):
    """the source a scan belongs to: one photographer's scans of one format are one source, however many they are"""
    return f"{s['author']}|{s.get('mm') or 36:g}" if s.get("author") else f"#{s['idx']}"


def band_of(tone):
    return next(n for n, lo, hi in BANDS if lo <= tone < hi)


def films():
    return {f["key"]: f for f in json.load(open(FILMS_JSON))["films"]}


def kind(f):
    """0 colour negative, 1 slide, 2 black and white (the core's order)"""
    return 2 if f.get("mono") else 1 if f.get("slide") else 0


KIND_NAME = {0: "neg", 1: "slide", 2: "mono"}


def lum(a):
    return (np.asarray(a, np.float32) @ LUMA).astype(np.float32)


def img(a):
    return Image.fromarray(np.clip(np.asarray(a), 0, 255).round().astype(np.uint8))


def jpeg(a, subsampling=0, quality=95):
    """an 8-bit round trip through JPEG, as the tiles are stored"""
    b = io.BytesIO()
    img(a).save(b, "JPEG", quality=quality, subsampling=subsampling)
    b.seek(0)
    return Image.open(b)


def lum_tile(a, tone=None):
    """the grey tile of a colour crop, its mean moved to `tone` (the page shows scan and ours at one tone)"""
    y = lum(a)
    if tone is not None:
        y = y - y.mean() + tone
    return np.repeat(y[..., None], 3, -1)


# ------------------------------------------------------------------ scans

def scan_path(film, file):
    for p in (REFS / "_staging" / film / file, REFS / "_scans" / film / file, REFS / film / file):
        if p.exists():
            return p
    return None


def load_scan(path, mm):
    """a scan at the measuring scale (its borders cut away), with the box in scan pixels and the scale
    (scan pixels per measuring pixel). The long side of the whole file is the frame's length: what is cut away
    does not stretch the rest. A scan far larger than needed is first box-reduced by a whole factor."""
    im = Image.open(path)
    need = SIDE * mm / 36.0
    side = max(im.size)
    k = int(side // (need * 1.2))
    if k >= 2:
        im = im.reduce(k)
    rgb = _as_rgb(im)
    rgb, box = fc.crop_borders(rgb)
    px = round(max(rgb.shape[:2]) * need * max(k, 1) / side)
    a = fc.to_common(rgb, px) if px < max(rgb.shape[:2]) else rgb.astype(np.float32)
    scale = max(rgb.shape[:2]) / max(a.shape[:2]) * max(k, 1)
    box = [int(b * max(k, 1)) for b in box]
    return a.astype(np.float32), dict(box=box, scale=float(scale), reduced=max(k, 1))


def _as_rgb(im):
    if im.mode in ("I;16", "I;16B", "I;16L", "I"):
        a = np.asarray(im, np.float32)
        a = a / (257.0 if a.max() > 255 else 1.0)
        return np.repeat(a[..., None], 3, 2)
    return np.asarray(im.convert("RGB"), np.float32)


# ------------------------------------------------------------------ our side: the test frame

_lin = None


def wall():
    """the decoded test frame (a plain wall, Canon 70D, ISO 100), cached"""
    global _lin
    if _lin is None:
        CACHE.mkdir(parents=True, exist_ok=True)
        p, q = CACHE / "lin.npy", CACHE / "info.json"
        if not p.exists():
            lin, info = darkroom.linear(str(WALL))
            np.save(p, lin)
            json.dump(info, open(q, "w"))
        _lin = (np.load(p, mmap_mode="r"), json.load(open(q)))
    return _lin
