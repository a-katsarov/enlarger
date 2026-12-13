# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
# Based on M-Film by HNGSeries (https://github.com/HNGSeries/mfilm-canon-film-simulation),
# GNU GPL; changed for full-resolution RAWs.
"""The darkroom for Python: the shared C++ core (core/, libmfdev) through ctypes.

The mobile app develops with the same library through dart:ffi, so a frame developed on the
computer and on the phone comes out of the same code. This module only hands pictures and
settings across; every step of the developing (core/src/darkroom.cpp) is in C++.

develop.py, gui_api.py and tools/filmcheck.py call it like this:

    lin, info = darkroom.linear(path, "AHD")               # the RAW, scene-linear, h x w x 3 float32
    rgb, info = darkroom.develop(path, Film.of(d), load_table(p), linear_image=(lin, info))

The constants filmcheck tries other values of (GRAIN_SHARED, GRAIN_SCALES, GRAIN_RGB, CHROMA_SIGMA,
SENSOR_QUIET) are module attributes: develop() sends their current values to the core with each
frame. Their defaults are core/src/params.h's.

Where the library is: $MFDEV_LIB, else next to the frozen backend (tools/build_appimage.sh), else
core/build/host/libmfdev.so (core/tools/build_host.sh). The data (films.json, tables/): DATA.
"""
import ctypes
import json
import os
import sys
from pathlib import Path

import numpy as np

_FROZEN = getattr(sys, "_MEIPASS", None)
CORE = Path(__file__).resolve().parent.parent
# films.json and the film tables: in the frozen backend's folder, else core/data
DATA = Path(_FROZEN) / "data" if _FROZEN else CORE / "data"

# the darkroom's constants that tools/filmcheck.py varies (core/src/params.h has the defaults)
GRAIN_SHARED = 0.97
GRAIN_POST = 0.3
GRAIN_SCALES = ((0.25, 0.9), (0.45, 0.35))
GRAIN_RGB = (1.0, 1.0, 1.3)
CHROMA_SIGMA = 6.0
SENSOR_QUIET = 2.0
KNOBS = ("GRAIN_POST", "GRAIN_SHARED", "GRAIN_SCALES", "GRAIN_RGB", "CHROMA_SIGMA", "SENSOR_QUIET")


def _lib_path():
    env = os.environ.get("MFDEV_LIB")
    if env:
        return Path(env)
    if _FROZEN:
        return Path(_FROZEN) / "libmfdev.so"
    return CORE / "build/host/libmfdev.so"


def _load():
    p = _lib_path()
    if not p.exists():
        raise ImportError(f"the darkroom's core is not built: {p} is missing (core/tools/build_host.sh)")
    lib = ctypes.CDLL(str(p))
    c_float_p = ctypes.POINTER(ctypes.c_float)
    i32, i32p, ch = ctypes.c_int32, ctypes.POINTER(ctypes.c_int32), ctypes.c_char_p
    sig = {
        "mfdev_version": (ch, []),
        "mfdev_set_threads": (None, [i32]),
        "mfdev_job_new": (ctypes.c_void_p, []),
        "mfdev_job_free": (None, [ctypes.c_void_p]),
        "mfdev_job_error": (ch, [ctypes.c_void_p]),
        "mfdev_job_info": (ch, [ctypes.c_void_p]),
        "mfdev_job_pixels": (ctypes.c_void_p, [ctypes.c_void_p, i32p, i32p, i32p]),
        "mfdev_develop": (i32, [ctypes.c_void_p, ch, ch, ch]),
        "mfdev_linear": (i32, [ctypes.c_void_p, ch, ch]),
        "mfdev_develop_linear": (i32, [ctypes.c_void_p, ch, c_float_p, i32, i32, ch, ch, ch, ch]),
        "mfdev_shrink": (i32, [c_float_p, i32, i32, c_float_p, i32, i32]),
        "mfdev_print_size": (None, [i32, i32, i32p, i32p]),
        "mfdev_scanner_ev": (ctypes.c_double, [c_float_p, i32, i32, ch]),
        "mfdev_gauss_here": (i32, [c_float_p, i32, i32, ctypes.c_double, c_float_p]),
        "mfdev_edge_for": (ctypes.c_double, [ch, i32]),
    }
    for name, (res, args) in sig.items():
        f = getattr(lib, name)
        f.restype, f.argtypes = res, args
    return lib


_lib = _load()


def version():
    return _lib.mfdev_version().decode()


def set_threads(n):
    """Threads for the pixel work in this process (0 = the CPU count, at most 8)."""
    _lib.mfdev_set_threads(int(n))


def _b(s):
    return str(s).encode()


def _fptr(a):
    return a.ctypes.data_as(ctypes.POINTER(ctypes.c_float))


def _f32(a, ndim):
    a = np.ascontiguousarray(a, np.float32)
    if a.ndim != ndim or (ndim == 3 and a.shape[2] != 3):
        raise ValueError(f"expected a {'h x w x 3' if ndim == 3 else 'h x w'} float32 picture, got {a.shape}")
    return a


class _Job:
    def __enter__(self):
        self.p = _lib.mfdev_job_new()
        return self

    def __exit__(self, *exc):
        _lib.mfdev_job_free(self.p)

    def check(self, r, what):
        if r == -2:
            raise KeyboardInterrupt(f"{what}: cancelled")
        if r != 0:
            raise RuntimeError(f"{what}: {_lib.mfdev_job_error(self.p).decode()}")

    def info(self):
        return json.loads(_lib.mfdev_job_info(self.p).decode() or "{}")

    def pixels(self):
        w, h, b = ctypes.c_int32(), ctypes.c_int32(), ctypes.c_int32()
        p = _lib.mfdev_job_pixels(self.p, ctypes.byref(w), ctypes.byref(h), ctypes.byref(b))
        if not p:
            raise RuntimeError("the core gave no picture")
        n = h.value * w.value * 3
        ct = ctypes.c_float if b.value == 4 else ctypes.c_uint8
        buf = (ct * n).from_address(p)
        return np.frombuffer(buf, np.float32 if b.value == 4 else np.uint8).reshape(h.value, w.value, 3).copy()


# ------------------------------------------------------------------ films and tables

class Film:
    """A film stock: one entry of films.json, as the core reads it (Film::of)."""

    DEFAULTS = {"grain_size": 1.0, "soft": 0.7, "process": "", "grain_shared": None, "hal_tint": [1, 1, 1],
                "hal_thr": 1.0, "halation": 0.0, "grain": 0.0, "ev": 0.0, "slide": 0, "mono": 0}

    def __init__(self, d):
        self.d = dict(d)

    @classmethod
    def of(cls, d):
        return cls(d)

    def __getattr__(self, k):
        d = self.__dict__.get("d", {})
        if k in d:
            return d[k]
        if k == "edge":
            return edge_for(d.get("process", ""), d.get("mono", 0))
        if k in Film.DEFAULTS:
            return Film.DEFAULTS[k]
        raise AttributeError(k)

    @property
    def title(self):
        return f"{self.brand} {self.name}"

    def json(self):
        return json.dumps(self.d)


class Table:
    """A film's colour table (data/tables/LOOKnn.LUT): the core reads it from its path."""

    def __init__(self, path):
        self.path = str(path)


def load_table(path):
    return Table(path)


def table_path(film):
    """The colour table of a films.json entry (a dict or a Film)."""
    d = film.d if isinstance(film, Film) else film
    return DATA / "tables" / f"LOOK{d['index']:02d}.LUT"


def edge_for(process, mono):
    return _lib.mfdev_edge_for(_b(process or ""), int(mono))


# ------------------------------------------------------------------ the pieces

def _demosaic(d):
    return getattr(d, "name", None) or str(d)        # "AHD", or rawpy's DemosaicAlgorithm.AHD


def linear(path, demosaic="AHD"):
    """The frame as scene-linear sRGB, 1.0 = the camera's white level, cut at this frame's clip
    (h x w x 3 float32); and what was read ({"clip", "wb", "has_wb", "black", "white"})."""
    with _Job() as j:
        j.check(_lib.mfdev_linear(j.p, _b(path), _b(_demosaic(demosaic))), f"reading {path}")
        info = j.info()
        info["wb"] = tuple(info["wb"])
        return j.pixels(), info


def shrink(img, w, h):
    """img (h x w x 3 float32) to w x h, as Pillow's BOX filter."""
    img = _f32(img, 3)
    out = np.empty((int(h), int(w), 3), np.float32)
    if _lib.mfdev_shrink(_fptr(img), img.shape[1], img.shape[0], _fptr(out), int(w), int(h)) != 0:
        raise RuntimeError("shrink failed")
    return out


def print_size(w, h):
    pw, ph = ctypes.c_int32(), ctypes.c_int32()
    _lib.mfdev_print_size(int(w), int(h), ctypes.byref(pw), ctypes.byref(ph))
    return pw.value, ph.value


def scanner_ev(small, film):
    small = _f32(small, 3)
    return _lib.mfdev_scanner_ev(_fptr(small), small.shape[1], small.shape[0], _b(film.json()))


def _gauss_here(a, sigma):
    """A gaussian blur of one h x w float32 plane, as the darkroom blurs."""
    a = _f32(a, 2)
    out = np.empty_like(a)
    if _lib.mfdev_gauss_here(_fptr(a), a.shape[1], a.shape[0], float(sigma), _fptr(out)) != 0:
        raise RuntimeError("gauss failed")
    return out


def knobs():
    """The current values of the constants filmcheck varies, as the core takes them."""
    g = globals()                  # filmcheck sets them on the module (setattr), so read them here
    k = {n: g[n] for n in KNOBS}
    k["GRAIN_SCALES"] = [list(x) for x in k["GRAIN_SCALES"]]
    k["GRAIN_RGB"] = list(k["GRAIN_RGB"])
    return k


# ------------------------------------------------------------------ the whole frame

def develop(path, film, lut, demosaic="AHD", seed=None, rows=256, ev_offset=0.0, dust=False, border=False,
            when=None, linear_image=None, frame_name=None, frame=None):
    """The print: H x W x 3 uint8, and what was found on the way. ev_offset makes it brighter or
    darker than the scanner judged, in stops. dust, border and when (the date to stamp,
    "YYYY-MM-DD ...") are the extras. linear_image, if given, is the frame already read, (lin, info)
    as linear() returns them, so a frame can be developed as many films without reading the RAW
    each time. path still names the frame: its grain comes from it (or from seed, or frame_name:
    the RAW's own name when path is a copy). rows is kept for the old signature (the core works in
    bands of its own)."""
    del rows
    if linear_image is None:
        lin, info = linear(path, demosaic)
    else:
        lin, info = linear_image
    lin = _f32(lin, 3)
    info = dict(info)
    opts = {"ev": float(ev_offset), "dust": bool(dust), "border": bool(border), "when": when or "",
            "knobs": knobs()}
    if seed is not None:
        opts["seed"] = int(seed)
    if frame_name:
        opts["frame_name"] = str(frame_name)
    if frame:                      # measuring a crop: (frame_w, frame_h, crop_x, crop_y) of its whole frame
        opts.update(frame_w=int(frame[0]), frame_h=int(frame[1]), crop_x=int(frame[2]), crop_y=int(frame[3]))
    info_json = json.dumps({k: (list(v) if isinstance(v, tuple) else v) for k, v in info.items()})
    with _Job() as j:
        r = _lib.mfdev_develop_linear(j.p, _b(path), _fptr(lin), lin.shape[1], lin.shape[0], _b(info_json),
                                      _b(film.json()), _b(lut.path), _b(json.dumps(opts)))
        j.check(r, f"developing {path}")
        info["ev"] = j.info()["ev"]
        return j.pixels(), info


def develop_frame(raw, out_jpg, film, quality=95, demosaic="AHD", ev=0.0, half=False, dust=False, border=False,
                  date=False, when=None, frame_name=None, film_note=None):
    """develop.py's whole frame in the core: the RAW to a JPEG with its EXIF at out_jpg, as the
    mobile app writes it. film: a films.json entry (dict or Film). Returns what was found
    ({"w", "h", "secs", "clip", "ev", ...})."""
    d = film.d if isinstance(film, Film) else film
    opts = {"film": d.get("key", ""), "film_def": d, "data_dir": str(DATA), "quality": int(quality),
            "demosaic": _demosaic(demosaic), "ev": float(ev), "half": bool(half), "dust": bool(dust),
            "border": bool(border), "date": bool(date), "when": when or ""}
    if frame_name:
        opts["frame_name"] = str(frame_name)
    if film_note:
        opts["film_note"] = str(film_note)
    with _Job() as j:
        j.check(_lib.mfdev_develop(j.p, _b(raw), _b(out_jpg), _b(json.dumps(opts))), f"developing {raw}")
        return j.info()
