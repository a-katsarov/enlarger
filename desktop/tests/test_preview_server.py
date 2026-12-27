# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
"""The exposure preview: gui_api.py serve (PreviewServer, PreviewReads), the prefetch's order, and the picture the
desktop and the phone preview. The reads are made up here (no RAW is read) except in the last tests, which read a
small DNG written here through the core."""

import io
import json
import os
import re
import shutil
import struct
import subprocess
import sys
import threading
import time
from pathlib import Path

import numpy as np
import pytest

import develop
import gui_api
from gui_api import darkroom


def within(fn, secs=30.0):
    """fn() on a thread of its own, failed if it is not back in secs: no test can hang on the preview's threads."""
    out = {}

    def run():
        try:
            out["value"] = fn()
        except BaseException as e:      # darkroom.Cancelled is a KeyboardInterrupt
            out["error"] = e

    t = threading.Thread(target=run, daemon=True)
    t.start()
    t.join(secs)
    assert not t.is_alive(), f"still waiting after {secs} s"
    if "error" in out:
        raise out["error"]
    return out.get("value")


@pytest.fixture(autouse=True)
def closed_after():
    """The readers and servers a test makes are closed after it, so their threads end."""
    made = []
    real_reads, real_server = gui_api.PreviewReads, gui_api.PreviewServer

    class Reads(real_reads):
        def __init__(self, *a, **k):
            super().__init__(*a, **k)
            made.append(self)

    class Server(real_server):
        def __init__(self, *a, **k):
            super().__init__(*a, **k)
            made.append(self)

    gui_api.PreviewReads, gui_api.PreviewServer = Reads, Server
    try:
        yield
    finally:
        gui_api.PreviewReads, gui_api.PreviewServer = real_reads, real_server
        for m in made:
            m.close()


def wait_for(cond, secs=10.0):
    end = time.monotonic() + secs
    while time.monotonic() < end:
        if cond():
            return True
        time.sleep(0.01)
    return False


class FakeReads:
    """read(path, kelvin, cancel) for PreviewReads: a small grey picture after `secs` (per file name, else the
    default), stopping at cancel as the core does; remembers what it read and what was cancelled."""

    def __init__(self, secs=0.0, slow=None, shape=(64, 96, 3)):
        self.secs, self.slow, self.shape = secs, dict(slow or {}), shape
        self.lock = threading.Lock()
        self.read, self.cancelled = [], []

    def __call__(self, path, kelvin=None, cancel=None):
        end = time.monotonic() + self.slow.get(Path(path).name, self.secs)
        while time.monotonic() < end:
            if cancel is not None and cancel.cancelled:
                with self.lock:
                    self.cancelled.append(Path(path).name)
                raise darkroom.Cancelled(f"reading {path}: cancelled")
            time.sleep(0.005)
        with self.lock:
            self.read.append(Path(path).name)
        lin = np.full(self.shape, 0.18, np.float32)
        return lin, {"clip": 1.0, "wb": (2.0, 1.0, 1.5), "has_wb": True, "black": 0.0, "white": 16383.0}


def frames(tmp_path, n, prefix="IMG_"):
    out = []
    for i in range(1, n + 1):
        p = tmp_path / f"{prefix}{i:04d}.CR2"
        p.write_bytes(b"not a raw " * (i + 1))
        out.append(str(p))
    return out


# ------------------------------------------------------------------ the prefetch's order and what it reads

def test_prefetch_order_from_the_focus_outwards():
    roll = [f"F{i}" for i in range(1, 8)]
    assert gui_api.prefetch_order(roll, "F4") == ["F4", "F5", "F3", "F6", "F2", "F7", "F1"]
    assert gui_api.prefetch_order(roll, "F1") == roll
    assert gui_api.prefetch_order(roll, "F7") == ["F7", "F6", "F5", "F4", "F3", "F2", "F1"]
    assert gui_api.prefetch_order(roll, None) == roll                  # nothing on the easel: the roll's order
    assert gui_api.prefetch_order(roll, "elsewhere") == roll
    assert gui_api.prefetch_order(["A", "B", "A"], "B") == ["B", "A"]  # each frame once


def test_prefetch_reads_in_order_and_a_frame_asked_for_jumps_the_queue(tmp_path):
    files = frames(tmp_path, 8)
    fake = FakeReads(secs=0.15)
    reads = gui_api.PreviewReads(at_once=1, budget=10**9, read=fake)
    order = gui_api.prefetch_order(files, files[3])
    reads.prefetch([(p, None) for p in order])
    assert wait_for(lambda: len(reads.started) >= 2)
    lin, info = within(lambda: reads.get(files[7]))                    # the page asks for the last frame
    assert lin.shape == (64, 96, 3) and info["clip"] == 1.0
    started = list(reads.started)
    # the frame asked for started at once, as the only one asked for, well before the prefetch reached it
    asked = [p for p, prio in started if prio == 0]
    assert asked == [files[7]]
    assert started.index((files[7], 0)) <= 3
    assert wait_for(lambda: len(fake.read) == 8)
    # the prefetch went on in its order (the frame asked for not read twice)
    pre = [Path(p).name for p, prio in reads.started if prio == 1]
    assert pre == [Path(p).name for p in order if p != files[7]]
    assert sorted(fake.read) == sorted(Path(p).name for p in files)
    assert all(reads.has(p) for p in files)
    # kept: asked for again, nothing is read
    within(lambda: reads.get(files[0]))
    assert len(fake.read) == 8


def test_a_roll_change_drops_the_old_queue_and_cancels_its_reads(tmp_path):
    old, new = frames(tmp_path, 6, "OLD_"), frames(tmp_path, 3, "NEW_")
    fake = FakeReads(secs=0.3)
    reads = gui_api.PreviewReads(at_once=2, budget=10**9, read=fake)
    reads.prefetch([(p, None) for p in old])
    assert wait_for(lambda: reads.running == 2)
    reads.prefetch([(p, None) for p in new])
    assert wait_for(lambda: all(reads.has(p) for p in new))
    time.sleep(0.4)
    # the two under way were cancelled in the core (darkroom.Cancel), the rest of the old roll never read
    assert sorted(fake.cancelled) == ["OLD_0001.CR2", "OLD_0002.CR2"]
    assert not any(n.startswith("OLD_") for n in fake.read)
    assert reads.running == 0 and not reads.reads
    # files: [] stops it
    reads.prefetch([])
    assert reads.wanted == set()


def test_at_once_and_the_memory_bound(tmp_path):
    files = frames(tmp_path, 6)
    fake = FakeReads(secs=0.1, shape=(10, 10, 3))
    peak = []
    real = fake.__call__

    def counting(path, kelvin=None, cancel=None):
        peak.append(reads.running)
        return real(path, kelvin, cancel)

    # room for 3 frames: the prefetch stops when it would put out one it wants
    reads = gui_api.PreviewReads(at_once=2, budget=3 * 10 * 10 * 3 * 4, read=counting)
    reads.prefetch([(p, None) for p in files])
    assert wait_for(lambda: len(fake.read) >= 3)
    time.sleep(0.4)
    assert max(peak) <= 2
    # the first read, its size unknown, is reckoned at a whole preview's: one at a time until then
    assert sorted(fake.read) == sorted(Path(p).name for p in files[:3])
    # a frame asked for is read anyway, and the least recently used goes for it
    within(lambda: reads.get(files[5]))
    assert reads.has(files[5]) and len(reads.kept) == 3 and not reads.has(files[0])


def test_a_frame_left_half_read_is_read_to_the_end(tmp_path):
    a, b = frames(tmp_path, 2)
    fake = FakeReads(slow={"IMG_0001.CR2": 0.4})
    reads = gui_api.PreviewReads(at_once=1, budget=10**9, read=fake)
    cancel = darkroom.Cancel()
    got = {}

    def ask():
        try:
            reads.get(a, None, cancel)
        except darkroom.Cancelled as e:
            got["cancelled"] = e

    t = threading.Thread(target=ask, daemon=True)
    t.start()
    assert wait_for(lambda: reads.running == 1)
    cancel.cancel()                                  # a newer request: the page stops waiting for it
    t.join(2)
    assert isinstance(got.get("cancelled"), darkroom.Cancelled)
    within(lambda: reads.get(b))                                     # the newer request's frame is not held up
    assert wait_for(lambda: reads.has(a))            # and the first one is kept, not thrown away
    assert fake.cancelled == []


def test_readers_and_memory_from_the_computer():
    gib = 2**30
    assert gui_api.preview_readers(cores=16, memory=32 * gib) == 4
    assert gui_api.preview_readers(cores=4, memory=32 * gib) == 2
    assert gui_api.preview_readers(cores=2, memory=32 * gib) == 1
    assert gui_api.preview_readers(cores=16, memory=develop.SPARE_MEMORY + 0.7 * gib) == 2
    assert gui_api.preview_readers(cores=16, memory=None) == 4
    assert gui_api.preview_cache_bytes(None) == 24 * gui_api.PREVIEW_FRAME_BYTES
    assert gui_api.preview_cache_bytes(64 * gib) == gui_api.PREVIEW_CACHE_MAX
    assert gui_api.preview_cache_bytes(develop.SPARE_MEMORY) == 4 * gui_api.PREVIEW_FRAME_BYTES
    assert gui_api.preview_cache_bytes(develop.SPARE_MEMORY + 2 * gib) == gib // 2


class Layer:
    """A camera layer whose camera is read in place under `inside`."""

    def __init__(self, inside):
        self.inside = Path(inside)

    def is_camera(self, p):
        return Path(p).is_relative_to(self.inside)


def test_only_frames_on_this_computer_are_prefetched(tmp_path):
    from cameras import MARK
    gvfs = tmp_path / "gvfs" / "gphoto2:host=Canon"
    (gvfs / "DCIM").mkdir(parents=True)
    in_camera = gvfs / "DCIM" / "IMG_0001.CR2"
    in_camera.write_bytes(b"x")
    cache = tmp_path / "cache" / "gphoto2-Canon"
    (cache / "store" / "DCIM").mkdir(parents=True)
    (cache / MARK).write_text("{}")
    copied = cache / "store" / "DCIM" / "IMG_0002.CR2"
    copied.write_bytes(b"x")
    local = tmp_path / "IMG_0003.CR2"
    local.write_bytes(b"x")

    class Both(Layer):
        def is_camera(self, p):
            return super().is_camera(p) or Path(p).is_relative_to(tmp_path / "cache")

    layer = Both(tmp_path / "gvfs")
    assert not gui_api.prefetchable(str(in_camera), layer)     # read over the cable: only when asked for
    assert gui_api.prefetchable(str(copied), layer)            # copied into the cache already
    assert gui_api.prefetchable(str(local), layer)
    assert not gui_api.prefetchable(str(tmp_path / "gone.CR2"), layer)


# ------------------------------------------------------------------ the protocol

class Lines:
    """say() for PreviewServer: the objects it said."""

    def __init__(self):
        self.got, self.lock = [], threading.Lock()

    def __call__(self, o):
        with self.lock:
            self.got.append(json.loads(json.dumps(o)))

    def done(self, id_):
        with self.lock:
            return next((o for o in self.got if o.get("event") == "done" and o.get("id") == id_), None)

    def of(self, name):
        with self.lock:
            return [o for o in self.got if Path(o.get("cr2", "")).name == name]


def test_serve_answers_each_frame_then_done(tmp_path):
    a, b = frames(tmp_path, 2)
    fake = FakeReads()
    say = Lines()
    server = gui_api.PreviewServer(tmp_path / "pv", say, gui_api.PreviewReads(1, 10**9, fake))
    server.handle({"cmd": "preview", "id": 1, "groups": [
        {"files": [a], "args": ["--film", "portra400", "--ev", "0.5"], "film": "portra400", "ev": 0.5},
        {"files": [b], "args": ["--film", "portra400", "--grain-size", "2"], "film": "custom:x@1", "ev": 0},
        {"files": [b], "args": ["--film", "portra400", "--grain-size", "99"], "film": "custom:bad", "ev": 0}]})
    assert wait_for(lambda: say.done(1), 60)
    ea, eb = say.of("IMG_0001.CR2"), say.of("IMG_0002.CR2")
    assert ea[0]["ev"] == 0.5 and ea[0]["film"] == "portra400" and Path(ea[0]["preview"]).is_file()
    assert eb[0]["film"] == "custom:x@1" and "-p" in Path(eb[0]["preview"]).name
    assert eb[1]["film"] == "custom:bad" and "bad options" in eb[1]["error"]
    assert "cancelled" not in say.done(1)
    # the same again: made once (pv-*.jpg) and the frames read once
    server.handle({"cmd": "preview", "id": 2, "groups": [
        {"files": [a], "args": ["--film", "portra400", "--ev", "0.5"], "film": "portra400", "ev": 0.5}]})
    assert wait_for(lambda: say.done(2), 30)
    assert say.of("IMG_0001.CR2")[-1]["preview"] == ea[0]["preview"]
    assert sorted(fake.read) == ["IMG_0001.CR2", "IMG_0002.CR2"]


def test_a_lut_gone_bad_previews_in_the_films_own_colours(tmp_path):
    a, = frames(tmp_path, 1)
    bad = tmp_path / "gone.cube"
    bad.write_text("LUT_3D_SIZE 2\n0 0 0\n")                  # 1 entry of 8
    say = Lines()
    server = gui_api.PreviewServer(tmp_path / "pv", say, gui_api.PreviewReads(1, 10**9, FakeReads()))
    server.handle({"cmd": "preview", "id": 1, "groups": [
        {"files": [a], "args": ["--film", "portra400", "--lut", str(bad), "--lut-input", "srgb"], "film": "custom:l"}]})
    assert wait_for(lambda: say.done(1), 30)
    e = say.of("IMG_0001.CR2")[0]
    assert Path(e["preview"]).is_file() and e["lut_error"]["error"] == "data_count" and "-lut" not in e["preview"]


def test_a_newer_request_stops_the_one_before(tmp_path):
    a, b = frames(tmp_path, 2)
    fake = FakeReads(slow={"IMG_0001.CR2": 0.6})
    say = Lines()
    server = gui_api.PreviewServer(tmp_path / "pv", say, gui_api.PreviewReads(1, 10**9, fake))
    g = lambda f: {"files": [f], "args": ["--film", "portra400"], "film": "portra400", "ev": 0}  # noqa: E731
    server.handle({"cmd": "preview", "id": 1, "groups": [g(a), g(b)]})
    assert wait_for(lambda: server.reads.running == 1)
    server.handle({"cmd": "preview", "id": 2, "groups": [g(b)]})
    assert wait_for(lambda: say.done(2), 30)
    assert say.done(1) == {"event": "done", "id": 1, "cancelled": True}
    assert say.of("IMG_0001.CR2") == []                 # nothing more is said of the request before
    assert len(say.of("IMG_0002.CR2")) == 1
    assert wait_for(lambda: server.reads.has(a))        # its frame half read was read to the end and kept


def test_what_the_newer_request_asks_for_too_is_finished(tmp_path, monkeypatch):
    """One goes down a list of filters while the next previews are being made: the one under way is not begun again."""
    a, b = frames(tmp_path, 2)
    made, real = [], gui_api.preview

    def preview(cr2, *args, **kw):
        made.append((Path(cr2).name, kw["cancel"]))
        time.sleep(0.3)
        return real(cr2, *args, **kw)

    def until_cancelled(cr2, *args, cancel, **kw):
        made.append((Path(cr2).name, cancel))
        if wait_for(lambda: cancel.cancelled, 8):
            raise darkroom.Cancelled("stopped")
        return tmp_path / "x.jpg"
    monkeypatch.setattr(gui_api, "preview", preview)
    say = Lines()
    server = gui_api.PreviewServer(tmp_path / "pv", say, gui_api.PreviewReads(1, 10**9, FakeReads()))
    g = lambda f, ev: {"files": [f], "args": ["--film", "hp5", "--ev", ev], "film": f"hp5 {ev}"}  # noqa: E731
    server.handle({"cmd": "preview", "id": 1, "groups": [g(a, "0"), g(b, "0")]})
    assert wait_for(lambda: made)
    server.handle({"cmd": "preview", "id": 2, "groups": [g(a, "1"), g(a, "0")]})
    assert wait_for(lambda: say.done(2), 30)
    assert say.done(1) == {"event": "done", "id": 1, "cancelled": True} and not made[0][1].cancelled
    assert [o["film"] for o in say.of("IMG_0001.CR2")] == ["hp5 0", "hp5 1", "hp5 0"] and say.of("IMG_0002.CR2") == []
    # and what the next one does not ask for is stopped, whichever request it was begun for
    monkeypatch.setattr(gui_api, "preview", until_cancelled)
    made.clear()
    server.handle({"cmd": "preview", "id": 11, "groups": [g(a, "2")]})
    assert wait_for(lambda: made)
    server.handle({"cmd": "preview", "id": 12, "groups": [g(a, "1"), g(a, "2")]})
    assert not made[0][1].cancelled
    server.handle({"cmd": "preview", "id": 13, "groups": []})
    assert wait_for(lambda: say.done(13), 5) and made[0][1].cancelled and len(made) == 1
    monkeypatch.setattr(gui_api, "preview", preview)
    server.handle({"cmd": "preview", "id": 3, "groups": [g(b, "0")]})
    assert wait_for(lambda: made[-1][0] == "IMG_0002.CR2")
    server.handle({"cmd": "preview", "id": 4, "groups": [g(b, "1")]})
    assert wait_for(lambda: say.done(4), 30)
    assert made[-2][1].cancelled and [o["film"] for o in say.of("IMG_0002.CR2")] == ["hp5 1"]


def test_develop_cancelled_through_the_core(tmp_path):
    lin = np.full((64, 96, 3), 0.18, np.float32)
    info = {"clip": 1.0, "wb": (2.0, 1.0, 1.5), "has_wb": True, "black": 0.0, "white": 16383.0}
    _, films = develop.load_films()
    f = films["portra400"]
    c = darkroom.Cancel()
    c.cancel()
    with pytest.raises(darkroom.Cancelled):
        darkroom.develop(str(tmp_path / "x.CR2"), darkroom.Film.of(f), darkroom.load_table(darkroom.table_path(f)),
                         linear_image=(lin, info), cancel=c)
    rgb, _ = darkroom.develop(str(tmp_path / "x.CR2"), darkroom.Film.of(f),
                              darkroom.load_table(darkroom.table_path(f)), linear_image=(lin, info),
                              cancel=darkroom.Cancel())
    assert rgb.shape == (64, 96, 3)


def test_serve_over_its_pipes(tmp_path, monkeypatch):
    a, b = frames(tmp_path, 2)
    fake = FakeReads()
    monkeypatch.setattr(gui_api, "read_small", fake)
    r, w = os.pipe()
    out = io.StringIO()
    lock = threading.Lock()

    class Out:
        def write(self, s):
            with lock:
                out.write(s)

        def flush(self):
            pass

    def lines():
        with lock:
            return [json.loads(x) for x in out.getvalue().splitlines()]

    t = threading.Thread(target=gui_api.serve, args=(tmp_path / "pv", os.fdopen(r, encoding="utf-8"), Out()),
                         daemon=True)
    t.start()
    wf = os.fdopen(w, "w", encoding="utf-8")
    try:
        talk(wf, fake, lines, a, b, t)
    finally:
        wf.close()                                                # stdin ends: serve ends, whatever happened
        t.join(5)


def talk(wf, fake, lines, a, b, t):
    wf.write(json.dumps({"cmd": "prefetch", "files": [a, b], "focus": b, "args": ["--film", "portra400"]}) + "\n")
    wf.write("not json\n\n")
    wf.flush()
    assert wait_for(lambda: len(fake.read) == 2)
    assert fake.read == ["IMG_0002.CR2", "IMG_0001.CR2"]         # the focused frame first
    wf.write(json.dumps({"cmd": "preview", "id": 7, "groups": [
        {"files": [a], "args": ["--film", "portra400"], "film": "portra400", "ev": 0}]}) + "\n")
    wf.flush()
    assert wait_for(lambda: any(o.get("event") == "done" for o in lines()), 30)
    got = lines()
    assert got[0]["cr2"] == a and got[0]["film"] == "portra400" and "preview" in got[0]
    assert got[1] == {"event": "done", "id": 7}
    assert len(fake.read) == 2                                    # it was read by the prefetch already
    wf.write('{"cmd": "quit"}\n')
    wf.flush()
    t.join(5)
    assert not t.is_alive()


def test_a_newer_request_stops_a_large_one(tmp_path, monkeypatch):
    a, b = frames(tmp_path, 2)
    slow = FakeReads(slow={"IMG_0001.CR2": 20})
    asked = []

    def read(path, kelvin=None, cancel=None, long_edge=gui_api.PREVIEW_W):
        asked.append((Path(path).name, long_edge))
        return slow(path, kelvin, cancel)

    monkeypatch.setattr(gui_api, "read_small", read)
    say = Lines()
    server = gui_api.PreviewServer(tmp_path / "pv", say, gui_api.PreviewReads(1, 10**9, FakeReads()))
    server.handle({"cmd": "preview", "id": 1, "groups": [
        {"files": [a], "args": ["--film", "portra400", "--large"], "film": "portra400", "ev": 0}]})
    assert wait_for(lambda: asked)
    assert asked == [("IMG_0001.CR2", gui_api.PREVIEW_LARGE_W)]
    server.handle({"cmd": "preview", "id": 2, "groups": [
        {"files": [b], "args": ["--film", "portra400"], "film": "portra400", "ev": 0}]})
    assert wait_for(lambda: say.done(2), 30)
    assert say.done(1) == {"event": "done", "id": 1, "cancelled": True} and say.of("IMG_0001.CR2") == []
    assert slow.cancelled == ["IMG_0001.CR2"]           # the large read itself was stopped
    assert not server.reads.has(a)


# ------------------------------------------------------------------ the picture: a small DNG through the core

def small_dng(path, w=2640, h=1760, orientation=1):
    """An uncompressed 16-bit RGGB DNG, w x h, with a 4-pixel margin (ActiveArea) and the camera's crop 16 pixels in:
    a grey ramp with a bright square, as a camera of another make writes one."""
    y, x = np.mgrid[0:h, 0:w]
    v = (4000 + 9 * x + 7 * y).astype(np.uint32)
    v[(x > w // 2) & (x < w // 2 + 200) & (y > h // 3) & (y < h // 3 + 200)] = 60000
    pix = np.minimum(v, 65535).astype("<u2").tobytes()
    entries = []

    def e(tag, typ, vals):
        fmt = {1: "B", 2: "s", 3: "H", 4: "I", 5: "II", 10: "ii"}[typ]
        if typ == 2:
            data = vals.encode() + b"\0"
            entries.append((tag, typ, len(data), data))
            return
        data = b"".join(struct.pack("<" + fmt, *(v if isinstance(v, tuple) else (v,))) for v in vals)
        entries.append((tag, typ, len(vals), data))

    e(254, 4, [0]); e(256, 4, [w]); e(257, 4, [h]); e(258, 3, [16]); e(259, 3, [1]); e(262, 3, [32803])
    e(271, 2, "Enlarger"); e(272, 2, "Test"); e(273, 4, [0]); e(274, 3, [orientation]); e(277, 3, [1])
    e(278, 4, [h]); e(279, 4, [len(pix)]); e(284, 3, [1]); e(33421, 3, [2, 2]); e(33422, 1, [0, 1, 1, 2])
    e(50706, 1, [1, 4, 0, 0]); e(50708, 2, "Enlarger Test"); e(50714, 4, [0]); e(50717, 4, [65535])
    e(50719, 4, [12, 12]); e(50720, 4, [w - 32, h - 32])
    e(50721, 10, [(10000, 10000), (0, 10000), (0, 10000), (0, 10000), (10000, 10000), (0, 10000), (0, 10000),
                  (0, 10000), (10000, 10000)])
    e(50728, 5, [(1, 1), (1, 1), (1, 1)]); e(50778, 3, [21]); e(50829, 4, [4, 4, h - 4, w - 4])
    entries.sort()
    end = 8 + 2 + 12 * len(entries) + 4
    extra, where = b"", {}
    for tag, typ, n, data in entries:
        if len(data) > 4:
            where[tag] = end + len(extra)
            extra += data + (b"\0" if len(data) % 2 else b"")
    pix_at = end + len(extra)
    ifd = struct.pack("<H", len(entries))
    for tag, typ, n, data in entries:
        if tag == 273:
            data = struct.pack("<I", pix_at)
        ifd += struct.pack("<HHI", tag, typ, n) + (struct.pack("<I", where[tag]) if len(data) > 4
                                                   else data + b"\0" * (4 - len(data)))
    Path(path).write_bytes(b"II*\0" + struct.pack("<I", 8) + ifd + struct.pack("<I", 0) + extra + pix)
    return str(path)


@pytest.mark.parametrize("orientation, shape", [(1, (859, 1296, 3)), (6, (1296, 859, 3))])
@pytest.mark.parametrize("opts", [{}, {"grain_size": 2.0, "halation": 0.5, "film_wb": True}])
def test_the_desktop_and_the_phone_preview_the_same_picture(tmp_path, opts, orientation, shape):
    # landscape, and turned on its side by the camera: 1296 on the longer side on both
    raw = small_dng(tmp_path / "DSC_0001.DNG", orientation=orientation)
    _, films = develop.load_films()
    film = films["portra400"]
    # the phone: the whole preview in the core (mfdev_preview_opts), at the size its enlarger asks for
    jpg, phone = darkroom.preview_jpeg(raw, {"film": "portra400", "ev": 0.5, "long_edge": 1296, **opts})
    assert jpg[:2] == b"\xff\xd8"
    # the desktop: the picture read small in the core, developed as gui_api.preview develops it
    table = darkroom.load_table(darkroom.table_path(film))
    if opts:
        table = darkroom.Profile(table, **opts)
    kelvin = table.kelvin(film) if isinstance(table, darkroom.Profile) else None
    lin, info = gui_api.read_small(raw, kelvin)
    assert lin.shape == shape                           # 2608 x 1728 read as 1304 x 864, shrunk
    desk, _ = darkroom.develop(raw, darkroom.Film.of(film), table, ev_offset=0.5, linear_image=(lin, info))
    assert desk.shape == phone.shape and np.array_equal(desk, phone)


def test_the_preview_reads_half_the_raw(tmp_path):
    raw = small_dng(tmp_path / "DSC_0002.DNG")
    small, info = darkroom.preview_linear(raw)
    full, info_full = darkroom.linear(raw, "LINEAR")
    assert full.shape == (1728, 2608, 3)                             # the camera's crop
    assert info == info_full
    whole = darkroom.shrink(full, 1296, round(full.shape[0] * 1296 / full.shape[1]))
    assert small.shape == whole.shape
    assert float(np.abs(small - whole).mean()) < 0.005
    # turned on its side by the camera: upright, the camera's size turned, 1296 on the longer side
    side = small_dng(tmp_path / "DSC_0003.DNG", orientation=6)
    full, _ = darkroom.linear(side, "LINEAR")
    small, _ = darkroom.preview_linear(side)
    assert full.shape == (2608, 1728, 3) and small.shape == (1296, 859, 3)
    whole = darkroom.shrink(full, 859, 1296)
    assert float(np.abs(small - whole).mean()) < 0.005


@pytest.mark.parametrize("orientation, size", [(1, (2560, 1696)), (6, (1696, 2560))])
def test_a_large_preview_beside_the_small_one(tmp_path, orientation, size):
    from PIL import Image
    raw = small_dng(tmp_path / "DSC_0004.DNG", orientation=orientation)
    say = Lines()
    server = gui_api.PreviewServer(tmp_path / "pv", say, gui_api.PreviewReads(1, 10**9))
    args = ["--film", "portra400", "--ev", "0.5"]
    server.handle({"cmd": "preview", "id": 1, "groups": [
        {"files": [raw], "args": [*args, *more], "film": "portra400", "ev": 0.5} for more in ([], ["--large"], [])]})
    assert wait_for(lambda: say.done(1), 60)
    small, large, again = [o["preview"] for o in say.of("DSC_0004.DNG")]
    assert large != small and again == small            # each kept under a name of its own
    with Image.open(large) as im:
        assert im.size == size                          # 2608 x 1728 shrunk to 2560 on the longer side
    with Image.open(small) as im:
        assert max(im.size) == gui_api.PREVIEW_W
    assert Path(large).name.startswith("pv-")           # main.js takes the old ones away by this name (prunePreviews)
    assert server.reads.bytes <= gui_api.PREVIEW_FRAME_BYTES    # only the small one's read stays in memory


def test_a_preview_through_a_filter_is_kept_apart(tmp_path):
    """Through a filter the picture is another and has a file of its own; without one its name is what it was. The frame
    is read once for them all, and what the core said of its light comes back to it whole."""
    raw, pv = small_dng(tmp_path / "IMG_1.CR2"), tmp_path / "pv"
    reads, given = [], []

    def small(path, kelvin, cancel):
        if not reads:
            reads.append(gui_api.read_small(path, kelvin, cancel))
        given.append(reads[0][1])
        return reads[0]
    made = {k: gui_api.preview(raw, "hp5", 0, pv, adjust={"filter": k} if k else None, small=small) for k in ("", "8", "25")}
    assert len({p.name for p in made.values()}) == 3 and re.fullmatch(r"pv-[0-9a-f]{20}-hp5-\+0\.00\.jpg", made[""].name)
    assert len({p.read_bytes() for p in made.values()}) == 3
    assert {"clip", "wb", "light", "to_light"} <= set(given[0])
    assert gui_api.preview(raw, "hp5", 0, pv, adjust={"filter": "25"}) == made["25"]


@pytest.mark.parametrize("orientation", [1, 6])
def test_the_date_in_the_corner_of_a_preview(tmp_path, orientation):
    from PIL import Image
    raw = small_dng(tmp_path / "DSC_0005.DNG", orientation=orientation)
    say = Lines()
    server = gui_api.PreviewServer(tmp_path / "pv", say, gui_api.PreviewReads(1, 10**9))
    args = ["--film", "gold200", "--no-grain"]
    server.handle({"cmd": "preview", "id": 1, "groups": [
        {"files": [raw], "args": [*args, *more], "film": "gold200", "ev": 0}
        for more in ([], ["--date", "2026-12-06"], ["--date", "2026-12-07"], [], ["--date", "tomorrow"])]})
    assert wait_for(lambda: say.done(1), 60)
    plain, dated, next_day, again, bad = say.of("DSC_0005.DNG")
    names = [o["preview"] for o in (plain, dated, next_day)]
    assert len(set(names)) == 3 and again["preview"] == names[0]        # each kept under a name of its own
    assert "bad options" in bad["error"] and "tomorrow" in bad["error"]
    a, b = (np.asarray(Image.open(p), np.int16) for p in names[:2])
    ys, xs = np.nonzero((b - a)[..., 0] > 40)
    mm = 36 / 1296
    if orientation == 1:                                                 # the film's bottom right corner ...
        near = (a.shape[1] - xs.max()) * mm, (a.shape[0] - ys.max()) * mm
    else:                                                                # ... upright: bottom left, read downwards
        near = (a.shape[0] - ys.max()) * mm, xs.min() * mm
    assert 3.3 < near[0] < 3.7 and 1.9 < near[1] < 2.3
    # the phone's is the same print
    _, phone = darkroom.preview_jpeg(raw, {"film": "gold200", "long_edge": 1296, "no_grain": True, "date": True,
                                           "when": "2026-12-06 10:20:30"})
    _, bare = darkroom.preview_jpeg(raw, {"film": "gold200", "long_edge": 1296, "no_grain": True})
    _, films = develop.load_films()
    film = films["gold200"]
    table = darkroom.Profile(darkroom.load_table(darkroom.table_path(film)), no_grain=True)
    desk, _ = darkroom.develop(raw, darkroom.Film.of(film), table, linear_image=gui_api.read_small(raw), when="2026-12-06")
    assert np.array_equal(desk, phone) and not np.array_equal(bare, phone)


def test_a_print_and_its_preview_read_the_logs_date_alike(tmp_path):
    raw = small_dng(tmp_path / "DSC_0006.DNG")
    _, films = develop.load_films()
    no_grain = darkroom.Profile(darkroom.load_table(darkroom.table_path(films["gold200"])), no_grain=True)

    def frame(day):
        out = tmp_path / "print.jpg"
        darkroom.develop_frame(raw, str(out), films["gold200"], half=True, lut=no_grain, date=bool(day), when=f"{day} 10:20:30")
        return out.read_bytes()

    def small(day):
        ap = gui_api.argparse.ArgumentParser()
        gui_api.add_preview_args(ap)
        a = ap.parse_args(["--film", "gold200", "--no-grain", *(["--date", day] if day else [])])
        say = Lines()
        gui_api.preview_lines([raw], a, ap, tmp_path / "pv", say)
        return Path(say.of("DSC_0006.DNG")[0]["preview"]).read_bytes()

    bare, dated = (frame(""), small("")), (frame("2026-12-06"), small("2026-12-06"))
    assert bare[0] != dated[0] and bare[1] != dated[1]
    for day in ("2026:12:06", "2026/12/06"):
        assert (frame(day), small(day)) == dated, day
    for day in ("2026-13-45", "2026-02-29", "0000-00-00"):          # no day of the calendar: on neither
        assert (frame(day), small(day)) == bare, day


def test_a_preview_kept_by_another_version_is_made_again(tmp_path, monkeypatch):
    raw = small_dng(tmp_path / "DSC_0007.DNG")
    lib = Path(darkroom._lib._name)
    other = tmp_path / ("other" + lib.suffix)
    other.write_bytes(lib.read_bytes() + b"\0")                     # the core of another version, for all its name says

    def shown(core):
        r = subprocess.run([sys.executable, gui_api.__file__, "preview", str(tmp_path / "pv"), "--film", "gold200", "--no-grain", raw],
                           env={**os.environ, "MFDEV_LIB": str(core)}, capture_output=True, text=True, timeout=60)
        return json.loads(r.stdout)["preview"]

    first = shown(lib)
    Path(first).write_bytes(b"kept")
    assert shown(lib) == first and Path(first).read_bytes() == b"kept"   # the same version: made once
    again = shown(other)
    assert again != first and Path(again).read_bytes() != b"kept"

    # and with other data: the table of any film
    def name():
        darkroom.made_by.cache_clear()
        return gui_api.preview(raw, "gold200", 0, tmp_path / "pv").name

    try:
        before = name()
        shutil.copytree(darkroom.DATA, tmp_path / "data")
        monkeypatch.setattr(darkroom, "DATA", tmp_path / "data")
        assert name() == before
        table = darkroom.table_path(develop.load_films()[1]["gold200"])
        table.write_bytes(table.read_bytes()[:-1] + b"\1")
        assert name() != before
    finally:
        darkroom.made_by.cache_clear()


# ------------------------------------------------------------------ the print's size under the easel

def test_serve_tells_each_frames_print_size(tmp_path, monkeypatch):
    a, b = frames(tmp_path, 2)
    asked = []

    def fake(path):
        asked.append(Path(path).name)
        return (5184, 3456, 70) if path == a else None

    monkeypatch.setattr(gui_api.darkroom, "frame_size", fake)
    monkeypatch.setattr(gui_api, "_FRAME_SIZES", {})
    say = Lines()
    server = gui_api.PreviewServer(tmp_path / "pv", say, gui_api.PreviewReads(1, 10**9, FakeReads()))
    server.handle({"cmd": "size", "files": [a, b, str(tmp_path / "gone.CR2")]})
    assert wait_for(lambda: len([o for o in say.got if o.get("event") == "size"]) == 3)
    assert say.of("IMG_0001.CR2") == [{"event": "size", "cr2": a, "frame": [5184, 3456, 70]}]
    assert say.of("IMG_0002.CR2") == [{"event": "size", "cr2": b, "frame": None}]   # not a RAW: no size
    assert say.of("gone.CR2")[0]["frame"] is None
    # asked again: remembered, the core is not asked twice
    server.handle({"cmd": "size", "files": [a, b]})
    assert wait_for(lambda: len([o for o in say.got if o.get("event") == "size"]) == 5)
    assert sorted(asked) == ["IMG_0001.CR2", "IMG_0002.CR2"]


@pytest.mark.parametrize("orientation", [1, 6])
def test_the_print_size_is_the_frame_read_whole(tmp_path, monkeypatch, orientation):
    # through the core: the frame as it is developed (the camera's crop, upright when turned), before it is read
    # and after the preview has read it at half size
    monkeypatch.setattr(gui_api, "_FRAME_SIZES", {})
    raw = small_dng(tmp_path / f"DSC_01{orientation}.DNG", orientation=orientation)
    before = gui_api.frame_size(raw)
    gui_api.read_small(raw)
    monkeypatch.setattr(gui_api, "_FRAME_SIZES", {})
    after = gui_api.frame_size(raw)
    full, _ = darkroom.linear(raw, "LINEAR")
    border = round(70 * full.shape[1] / 5184)
    assert before == after == [full.shape[1], full.shape[0], border]
    assert (full.shape[1] > full.shape[0]) == (orientation == 1)
