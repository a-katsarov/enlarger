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

The exposure preview reads the RAW small (preview_linear, as the phone's mfdev_preview does) and
develops that; a call given cancel=Cancel() can be stopped from another thread (Cancel.cancel()).

The constants filmcheck tries other values of (GRAIN_SHARED, GRAIN_SCALES, GRAIN_RGB, CHROMA_SIGMA,
SENSOR_QUIET) are module attributes: develop() sends their current values to the core with each
frame. Their defaults are core/src/params.h's.

Where the library is: $MFDEV_LIB, else next to the frozen backend (tools/build_appimage.sh), else
core/build/host/libmfdev.so (core/tools/build_host.sh; libmfdev.dylib on macOS, libmfdev.dll or mfdev.dll
on Windows). The data (films.json, tables/): DATA.
"""
import ctypes
import functools
import hashlib
import json
import os
import sys
import threading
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
    where = Path(_FROZEN) if _FROZEN else CORE / "build/host"
    # the system's name for it: CMake's on Linux and macOS, MinGW's (lib...) or MSVC's on Windows
    names = {"win32": ("libmfdev.dll", "mfdev.dll"), "darwin": ("libmfdev.dylib",)}.get(sys.platform, ("libmfdev.so",))
    return next((where / n for n in names if (where / n).exists()), where / names[0])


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
        "mfdev_frame_size": (i32, [ch, i32p, i32p, i32p]),
        "mfdev_scanner_ev": (ctypes.c_double, [c_float_p, i32, i32, ch]),
        "mfdev_gauss_here": (i32, [c_float_p, i32, i32, ctypes.c_double, c_float_p]),
        "mfdev_edge_for": (ctypes.c_double, [ch, i32]),
        "mfdev_lut_inputs": (ch, []),
        "mfdev_lut_check": (i32, [ctypes.c_void_p, ch, ch]),
        "mfdev_linear_kelvin": (i32, [ctypes.c_void_p, ch, ch, ctypes.c_double]),
        "mfdev_profile_limits": (ch, []),
        "mfdev_papers": (i32, [ctypes.c_void_p, ch]),
        "mfdev_filters": (i32, [ctypes.c_void_p, ch]),
        "mfdev_job_cancel": (None, [ctypes.c_void_p]),
        "mfdev_job_result": (ctypes.c_void_p, [ctypes.c_void_p]),
        "mfdev_job_result_size": (ctypes.c_int64, [ctypes.c_void_p]),
        "mfdev_init": (i32, [ch]),
        "mfdev_preview_opts": (i32, [ctypes.c_void_p, ch, ch]),
        "mfdev_preview_linear": (i32, [ctypes.c_void_p, ch, i32, ctypes.c_double]),
        "mfdev_set_raw_threads": (None, [i32]),
    }
    for name, (res, args) in sig.items():
        f = getattr(lib, name)
        f.restype, f.argtypes = res, args
    return lib


_lib = _load()


def version():
    return _lib.mfdev_version().decode()


@functools.lru_cache(maxsize=None)
def made_by():
    """What this process's pictures come out of, as a short hash of the bytes themselves: the core loaded, every file of
    the data (DATA) and the constants above. A core built anew or another table, paper or grain gives another, so
    a picture kept on the disk can be told from one made before the change."""
    h = hashlib.sha1(repr([globals()[k] for k in KNOBS]).encode())
    for p in [Path(_lib._name), *sorted(p for p in DATA.rglob("*") if p.is_file())]:
        h.update(f"|{p.name}|{p.stat().st_size}|".encode() + p.read_bytes())
    return h.hexdigest()[:20]


def set_threads(n):
    """Threads for the pixel work in this process (0 = the CPU count, at most 8)."""
    _lib.mfdev_set_threads(int(n))


def set_raw_threads(n):
    """RAWs this process may read at once (1 at first; never fewer than asked before, at most 16): the
    core reads each on a thread of its own, so calls from that many Python threads run side by side."""
    _lib.mfdev_set_raw_threads(int(n))


def _b(s):
    return str(s).encode()


def _fptr(a):
    return a.ctypes.data_as(ctypes.POINTER(ctypes.c_float))


def _f32(a, ndim):
    a = np.ascontiguousarray(a, np.float32)
    if a.ndim != ndim or (ndim == 3 and a.shape[2] != 3):
        raise ValueError(f"expected a {'h x w x 3' if ndim == 3 else 'h x w'} float32 picture, got {a.shape}")
    return a


class Cancelled(KeyboardInterrupt):
    """The core's work was stopped (Cancel.cancel()). A KeyboardInterrupt, as a cancelled call always was."""


class Cancel:
    """Stops the core's work from another thread: given as cancel= to linear(), preview_linear() and develop(),
    cancel() stops the call under way (at the core's next look, a moment later; a RAW being unpacked is
    finished first) and every later call given it, which raise Cancelled."""

    def __init__(self):
        self._lock = threading.Lock()
        self._jobs = set()
        self.cancelled = False

    def cancel(self):
        with self._lock:
            self.cancelled = True
            for p in self._jobs:
                _lib.mfdev_job_cancel(p)

    def _add(self, p):
        with self._lock:
            self._jobs.add(p)
            if self.cancelled:
                _lib.mfdev_job_cancel(p)

    def _drop(self, p):
        with self._lock:
            self._jobs.discard(p)


class _Job:
    def __init__(self, cancel=None):
        self.cancel = cancel

    def __enter__(self):
        self.p = _lib.mfdev_job_new()
        if self.cancel is not None:
            self.cancel._add(self.p)
        return self

    def __exit__(self, *exc):
        if self.cancel is not None:
            self.cancel._drop(self.p)
        _lib.mfdev_job_free(self.p)

    def check(self, r, what):
        if r == -2:
            raise Cancelled(f"{what}: cancelled")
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


def linear(path, demosaic="AHD", kelvin=None, cancel=None):
    """The frame as scene-linear sRGB, 1.0 = the camera's white level, cut at this frame's clip
    (h x w x 3 float32); and what was read ({"clip", "wb", "has_wb", "black", "white", "orientation", "light", "to_light"};
    the last two are for a colour filter: hand it all on to develop()).
    kelvin: a film's white balance (light of that colour temperature grey) in place of the
    camera's, for other makes' RAWs (Profile.kelvin(film) gives it for a profile)."""
    with _Job(cancel) as j:
        j.check(_lib.mfdev_linear_kelvin(j.p, _b(path), _b(_demosaic(demosaic)), float(kelvin or 0)), f"reading {path}")
        info = j.info()
        info["wb"] = tuple(info["wb"])
        return j.pixels(), info


def preview_linear(path, long_edge=0, kelvin=None, cancel=None):
    """The exposure preview's picture, as linear() gives it but small: the RAW read at half size (each 2 x 2
    block of the sensor one pixel) and shrunk to long_edge on its longer side (0: PREVIEW_W, 1296), as
    the phone's preview reads it (mfdev_preview), so both develop the same picture. Reading and shrinking
    happen in the core; only the small picture comes back."""
    with _Job(cancel) as j:
        j.check(_lib.mfdev_preview_linear(j.p, _b(path), int(long_edge), float(kelvin or 0)), f"reading {path}")
        info = j.info()
        info["wb"] = tuple(info["wb"])
        return j.pixels(), info


def preview_jpeg(path, options, data=None):
    """The phone's preview (mfdev_preview_opts): the JPEG bytes and the print's pixels (h x w x 3 uint8).
    options as the phone gives them ({"film", "ev", "long_edge", "lut", "lut_input", the profile's keys});
    data: where films.json is (default DATA)."""
    _lib.mfdev_init(_b(data or DATA))
    with _Job() as j:
        j.check(_lib.mfdev_preview_opts(j.p, _b(path), _b(json.dumps(options))), f"previewing {path}")
        n = _lib.mfdev_job_result_size(j.p)
        return ctypes.string_at(_lib.mfdev_job_result(j.p), n), j.pixels()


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


def frame_size(path):
    """The print a RAW gives, from its tags (the RAW is not unpacked; one just read for a preview is not opened
    again): (w, h, border), the frame as develop_frame() develops it before border and half (an upright frame
    upright) and the width border=True adds on each side; None when it cannot be told."""
    w, h, b = ctypes.c_int32(), ctypes.c_int32(), ctypes.c_int32()
    if _lib.mfdev_frame_size(_b(path), ctypes.byref(w), ctypes.byref(h), ctypes.byref(b)) != 0:
        return None
    return w.value, h.value, b.value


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
            when=None, linear_image=None, frame_name=None, frame=None, cancel=None):
    """The print: H x W x 3 uint8, and what was found on the way. ev_offset makes it brighter or
    darker than the scanner judged, in stops. dust, border and when (the date for the corner,
    "YYYY-MM-DD ...") are the extras. linear_image, if given, is the frame already read, (lin, info)
    as linear() returns them, so a frame can be developed as many films without reading the RAW
    each time. frame: measuring a crop, (frame_w, frame_h, crop_x, crop_y) of its whole frame. path still names the frame: its grain comes from it (or from seed, or frame_name:
    the RAW's own name when path is a copy). rows is kept for the old signature (the core works in
    bands of its own). cancel: a Cancel that can stop it."""
    del rows
    if linear_image is None:
        lin, info = linear(path, demosaic, lut.kelvin(film) if isinstance(lut, Profile) else None, cancel)
    else:
        lin, info = linear_image
    lin = _f32(lin, 3)
    info = dict(info)
    opts = {"ev": float(ev_offset), "dust": bool(dust), "border": bool(border), "when": when or "",
            "knobs": knobs(), "data_dir": str(DATA), **(lut.options() if hasattr(lut, "options") else {})}
    if seed is not None:
        opts["seed"] = int(seed)
    if frame_name:
        opts["frame_name"] = str(frame_name)
    if frame:                      # measuring a crop: (frame_w, frame_h, crop_x, crop_y) of its whole frame
        opts.update(frame_w=int(frame[0]), frame_h=int(frame[1]), crop_x=int(frame[2]), crop_y=int(frame[3]))
    info_json = json.dumps({k: (list(v) if isinstance(v, tuple) else v) for k, v in info.items()})
    with _Job(cancel) as j:
        r = _lib.mfdev_develop_linear(j.p, _b(path), _fptr(lin), lin.shape[1], lin.shape[0], _b(info_json),
                                      _b(film.json()), _b(lut.path), _b(json.dumps(opts)))
        j.check(r, f"developing {path}")
        info["ev"] = j.info()["ev"]
        return j.pixels(), info


def develop_frame(raw, out_jpg, film, quality=95, demosaic="AHD", ev=0.0, half=False, dust=False, border=False,
                  date=False, when=None, frame_name=None, film_note=None, lut=None):
    """develop.py's whole frame in the core: the RAW to a JPEG with its EXIF at out_jpg, as the
    mobile app writes it. film: a films.json entry (dict or Film). lut: an own LUT (load_lut) in
    place of the film's colour table, or an own profile (Profile) on the film. Returns what was
    found ({"w", "h", "secs", "clip", "ev", ...})."""
    d = film.d if isinstance(film, Film) else film
    opts = {"film": d.get("key", ""), "film_def": d, "data_dir": str(DATA), "quality": int(quality),
            "demosaic": _demosaic(demosaic), "ev": float(ev), "half": bool(half), "dust": bool(dust),
            "border": bool(border), "date": bool(date), "when": when or ""}
    if frame_name:
        opts["frame_name"] = str(frame_name)
    if film_note:
        opts["film_note"] = str(film_note)
    if lut is not None:
        opts.update(lut.options())
    with _Job() as j:
        j.check(_lib.mfdev_develop(j.p, _b(raw), _b(out_jpg), _b(json.dumps(opts))), f"developing {raw}")
        return j.info()


# ------------------------------------------------------------------ own LUTs

# the encodings a .cube's input may be in (core/src/lut.h): logc3 (ARRI LogC3 EI 800, ALEXA Wide
# Gamut 3), slog3 (Sony S-Log3, S-Gamut3.Cine), slog3sg3 (Sony S-Log3, S-Gamut3), cineon, rec709,
# srgb, linear
LUT_INPUTS = tuple(json.loads(_lib.mfdev_lut_inputs().decode()))


class LutError(ValueError):
    """A .cube that cannot be used. code is short and stable, for the app's own texts: open, too_big,
    no_memory, number, size_missing, size_range, both_sizes, domain, data_count, keyword_after_data,
    unknown_keyword, input, other; line is the file's line (0: the whole file)."""

    def __init__(self, message, code, line=0):
        super().__init__(message)
        self.code, self.line = code, line


def lut_check(path, input=None):
    """Reads and checks a .cube (Adobe Cube LUT 1.0, 1D, or 3D of up to 256 points a side), and the
    input encoding if given, without loading its entries. Returns {"title", "kind": "3d" | "1d",
    "size", "domain_min", "domain_max", "bytes"}, bytes the memory developing with it takes;
    raises LutError."""
    with _Job() as j:
        r = _lib.mfdev_lut_check(j.p, _b(path), _b(input or ""))
        info = j.info()
        if r != 0:
            raise LutError(_lib.mfdev_job_error(j.p).decode(), info.get("error", "other"), info.get("line", 0))
        return info


class Lut(Table):
    """An own LUT: a .cube in place of a film's colour table, and the encoding its input expects
    (one of LUT_INPUTS). develop() and develop_frame() take it where they take a film's table; the
    rest of the film (exposure, softness, halation, grain, ...) stays."""

    def __init__(self, path, input, max_size=None):
        super().__init__(path)
        self.input = str(input)
        self.max_size = max_size

    def options(self):
        o = {"lut": self.path, "lut_input": self.input}
        if self.max_size:
            o["lut_max_size"] = int(self.max_size)
        return o


def load_lut(path, input, max_size=None):
    """An own LUT, checked (lut_check): raises LutError if the file or the input cannot be used, or
    (code too_big) if its 3D table has more than max_size points a side (default: 256, the
    specification's most)."""
    if str(input).lower() not in LUT_INPUTS:
        raise LutError(f'unknown LUT input "{input}"', "input")
    info = lut_check(path, input)
    if max_size and info["kind"] == "3d" and info["size"] > int(max_size):
        raise LutError(f"a {info['size']}-point LUT, more than the {int(max_size)} allowed here", "too_big")
    return Lut(path, str(input).lower(), max_size)


# ------------------------------------------------------------------ photographic papers

def papers():
    """The papers of data/papers.json (core/src/paper.h), as they stand in it: {"key", "kind": "bw" | "colour",
    "brand", "name", "reference": True for the paper the film tables are printed on, "curves", ...}."""
    return json.loads((DATA / "papers.json").read_text(encoding="utf-8"))["papers"]


def paper_kind(film):
    """The papers a film can be printed on: "bw", "colour", or "" for a slide (the film is the picture)."""
    d = film.d if isinstance(film, Film) else film
    return "" if d.get("slide") else "bw" if d.get("mono") else "colour"


def paper_tones(film, lut=None):
    """How a finished print on the film's own paper looks on every paper of its kind, colour by colour:
    {KEY: [R, G, B]}, each 256 numbers 0..255. film: a films.json entry (dict or Film); lut: an own LUT
    (load_lut) in place of the film's table."""
    d = film.d if isinstance(film, Film) else film
    opts = {"film_def": d, "data_dir": str(DATA), **(lut.options() if hasattr(lut, "options") else {})}
    with _Job() as j:
        j.check(_lib.mfdev_papers(j.p, _b(json.dumps(opts))), "papers")
        return j.info()["papers"]


# ------------------------------------------------------------------ colour filters

def filters(film):
    """The colour filters a film can be shot through (data/filters.json, core/src/filter.h), in their order: {"key":
    what Profile(filter=...) takes, "name": the English one of the EXIF, "number": the Wratten number ("" for wet
    collodion), "factor"}. Empty for a film that takes none (colour, a slide, one whose sensitivity to colours is not
    there). film: a films.json entry (dict or Film)."""
    d = film.d if isinstance(film, Film) else film
    with _Job() as j:
        j.check(_lib.mfdev_filters(j.p, _b(json.dumps({"film_def": d, "data_dir": str(DATA)}))), "filters")
        return j.info()["filters"]


# ------------------------------------------------------------------ own profiles

# the ranges of the profile's numbers (core/src/profile.h): {"grain_size": [0.25, 4], ...}
PROFILE_LIMITS = json.loads(_lib.mfdev_profile_limits().decode())


class Profile(Table):
    """An own profile on a stock film (films.json is never changed): its base, the film's own table
    (load_table) or an own LUT (load_lut), and the base film's values scaled:
        grain_size, grain_amount, halation, softness   x the base's (PROFILE_LIMITS)
        no_grain=True                                  no grain at all
        film_wb=True                                   the base film's white balance ("kelvin")
        kelvin=K                                       the white balance in K (PROFILE_LIMITS)
        paper=KEY                                      the print on another photographic paper (papers())
        filter=KEY                                     shot through a colour filter (filters(); "" or "none": none)
    develop() and develop_frame() take it where they take a table. Nothing given: the base film
    exactly. develop(..., linear_image=...) cannot change the white balance: read the frame with
    linear(path, demosaic, kelvin=profile.kelvin(film))."""

    NUMBERS = ("grain_size", "grain_amount", "halation", "softness", "kelvin")
    FLAGS = ("no_grain", "film_wb")

    def __init__(self, base, **adjust):
        super().__init__(base.path)
        self.base = base
        for k, v in adjust.items():
            if k in ("paper", "filter"):
                adjust[k] = str(v or "")
                continue
            if k in Profile.FLAGS:
                adjust[k] = bool(v)
                continue
            if k not in Profile.NUMBERS:
                raise ValueError(f"profile: unknown setting {k}")
            lo, hi = PROFILE_LIMITS[k]
            if v is None or not lo <= float(v) <= hi:
                raise ValueError(f"profile: {k} must be a number from {lo:g} to {hi:g}")
            adjust[k] = float(v)
        self.adjust = adjust

    def options(self):
        o = dict(self.base.options()) if hasattr(self.base, "options") else {}
        o.update(self.adjust)
        return o

    def kelvin(self, film):
        """The white balance to read the RAW with (None: the camera's)."""
        if self.adjust.get("kelvin"):
            return self.adjust["kelvin"]
        if self.adjust.get("film_wb"):
            d = film.d if isinstance(film, Film) else film
            return d.get("kelvin") or None
        return None
