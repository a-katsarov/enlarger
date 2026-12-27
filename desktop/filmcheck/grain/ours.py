#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
"""Our side of a comparison: the test frame developed as one film, as a tile at the measuring scale.

The centre CROP x CROP of the test frame is developed with the whole frame's scale (the core's frame
option), so grain size, softening and vignette are as in a full frame, at a fraction of the time. The
result goes through a JPEG q95 round trip (as the app saves) and is resampled to the measuring scale;
the centre TILE x TILE is the tile.

Parameters: `film` is the film's dict (films.json entry plus per-film overrides such as
grain_tone_gain); `knobs` are module knobs of the core (per kind, e.g. GRAIN_TONE_COARSE), unset ones
are neutral, so with no overrides this is the committed core byte for byte.
"""
import numpy as np
from PIL import Image

from common import TILE, SIDE, WALL, darkroom, fc, jpeg, lum, wall

CROP = 600
NEUTRAL = {n: getattr(darkroom, n) for n in darkroom.KNOBS}


def develop(film, ev, knobs=None, size=TILE, native=False):
    """native: as the app saves it, not brought to the measuring scale; with its pixels per mm of film"""
    lin, info = wall()
    H, W = lin.shape[:2]
    y0, x0 = (H - CROP) // 2, (W - CROP) // 2
    for n, v in NEUTRAL.items():
        setattr(darkroom, n, v)
    for n, v in (knobs or {}).items():
        setattr(darkroom, n, v)
    f = darkroom.Film(dict(film))
    rgb, _ = darkroom.develop(str(WALL), f, darkroom.Table(darkroom.table_path(f)), ev_offset=ev,
                              linear_image=(np.ascontiguousarray(lin[y0:y0 + CROP, x0:x0 + CROP]), info),
                              frame=(W, H, x0, y0))
    a = np.asarray(jpeg(rgb, subsampling=2).convert("RGB"), np.float32)
    if native:
        return a[60:-60, 60:-60], max(H, W) / 36.0
    a = fc.to_common(a, round(CROP * SIDE / max(H, W)))
    h, w = a.shape[:2]
    return a[h // 2 - size // 2:h // 2 - size // 2 + size, w // 2 - size // 2:w // 2 - size // 2 + size]


def tone(a):
    return float(lum(a).mean())


def ev_for(film, target, knobs=None, ev0=0.0):
    """the exposure that gives the tile the scan window's mean tone (within 1 level), by the secant method"""
    ea, ta = ev0, tone(develop(film, ev0, knobs))
    if abs(ta - target) < 1.0:
        return ea
    eb = ea + (1.0 if target > ta else -1.0)
    for _ in range(10):
        tb = tone(develop(film, eb, knobs))
        if abs(tb - target) < 1.0:
            break
        en = float(np.clip(eb + (target - tb) * (eb - ea) / ((tb - ta) or 1e-6), -8, 8))
        if en == eb:
            break
        ea, ta, eb = eb, tb, en
    return eb


def as_scan(a, scan_tile_path=None):
    """ours encoded like the scan's colour tile, so the comparison sees the same chroma resolution:
    a PNG or 4:4:4 JPEG scan tile -> ours as it is; a 4:2:0 JPEG -> ours through 4:2:0 too"""
    if scan_tile_path is not None:
        im = Image.open(scan_tile_path)
        if im.format == "JPEG":
            from PIL import JpegImagePlugin
            if JpegImagePlugin.get_sampling(im) != 0:
                return np.asarray(jpeg(a, subsampling=2).convert("RGB"), np.float32)
    return a
