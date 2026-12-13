#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
"""A camera on a USB cable, only read, with one layer for each system behind one face (sources.py, gui_api.py):

    layer.list()                         the cameras: [Camera]
    layer.open(id, cache, progress)      the camera ready to be read as a card: (Camera with root, error, detail)
    layer.is_camera(path)                the path is a camera's (or its copy in the cache): never written to
    layer.diag()                         "What does the computer see?": [{code, ok, text, detail}]

How each system reads it:

    Linux    1. gvfs (gvfs-backends): the desktop opens the camera as a folder (/run/user/UID/gvfs/gphoto2:...),
                read in place like a card; one it has not opened is opened with `gio mount`.
             2. gphoto2 (the command, if installed): when gvfs cannot open it, the roll logs and the RAWs are
                copied into the cache.
    macOS    1. ImageCaptureCore, through Enlarger's small helper (tools/camera/enlarger-camera.swift, built with
                the macOS package): files copied into the cache.
             2. gphoto2 (Homebrew), when there is no helper: the same, through the command.
    Windows  Windows Portable Devices (WPD), through Enlarger's small helper (tools/camera/enlarger-camera.cpp,
             built with the Windows package): files copied into the cache.

The helpers speak JSON lines (tools/camera/README.md):

    enlarger-camera list                         {"cameras": [{"id", "name"}]}
    enlarger-camera files --id ID                {"files": [{"path": "/STORE/DCIM/100CANON/IMG_0001.CR2", "size", "mtime"}]}
    enlarger-camera get --id ID --dest DIR       paths on stdin, one a line; {"saved": PATH, "file": LOCAL} or
                                                 {"failed": PATH, "text"} for each, then {"done": true}
    any of them, failing                         {"error": CODE, "text"}  (CODE: no_device, denied, busy, failed)

Only the roll logs (ROLL_nnn.TXT) and the RAW files in DCIM are copied. A file already in the cache with the
camera's size is not copied again; the logs always are (the camera writes to them). What is no longer on the
camera leaves the cache, and the cache of a camera not opened for KEEP_DAYS days goes as a whole. Nothing is ever
deleted or written on the camera: the helpers open it for reading only.
"""

import json
import os
import re
import shutil
import subprocess
import sys
import time
from dataclasses import dataclass, field
from pathlib import Path, PurePosixPath
from urllib.parse import unquote

HERE = Path(getattr(sys, "_MEIPASS", None) or Path(__file__).resolve().parent)

# the RAW files of the cameras the darkroom is meant to read (Canon, Sony, Nikon, Olympus/OM System, Lumix,
# Fujifilm, Pentax, Leica, Hasselblad, Samsung, Sigma, DNG)
RAW_EXT = {".cr2", ".cr3", ".crw", ".nef", ".nrw", ".arw", ".srf", ".sr2", ".orf", ".ors", ".rw2", ".raf",
           ".dng", ".pef", ".rwl", ".3fr", ".fff", ".iiq", ".erf", ".srw", ".x3f", ".kdc", ".mrw", ".raw"}
ROLL_LOG = re.compile(r"ROLL_\d{3}\.TXT", re.I)
MARK = ".enlarger-camera"            # in each camera's folder in the cache: what it is a copy of, and when used
KEEP_DAYS = 30


@dataclass
class Camera:
    id: str                 # "gvfs:<mount>/<store>", "usb:BBB,DDD" (Linux, not opened yet), "gphoto2:<port>",
                            # "ica:<uuid>" (macOS), "wpd:<device id>" (Windows)
    name: str
    root: Path | None       # the folder with DCIM, read as a card; None until opened
    mounted: bool           # root is there to be read
    via: str                # "gvfs", "gphoto2", "ica", "wpd"
    uri: str = ""           # Linux: what `gio mount` opens it with
    stores: list = field(default_factory=list)      # every folder with DCIM (two card slots: two)

    def face(self):
        return {"id": self.id, "name": self.name, "via": self.via, "stores": [str(s) for s in self.stores]}


def diag_line(code, ok, text, detail=""):
    """One line of "What does the computer see?": code for the window's own words (i18n), ok true / false /
    None (only information), text in English, detail what a command said or what to type."""
    return {"code": code, "ok": ok, "text": text, "detail": detail}


def _run(cmd, timeout=10, stdin=None):
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8", errors="replace",
                           timeout=timeout, input=stdin)
        return r.returncode, (r.stdout + r.stderr).strip()
    except FileNotFoundError:
        return None, ""
    except (OSError, subprocess.TimeoutExpired) as e:
        return -1, str(e)


# ------------------------------------------------------------------ the cache: copies of what a camera holds

def wanted(path):
    """A file worth copying: a roll log or a RAW, in DCIM."""
    p = PurePosixPath(path)
    if not any(x.upper() == "DCIM" for x in p.parts[:-1]):
        return False
    return p.suffix.lower() in RAW_EXT or bool(ROLL_LOG.fullmatch(p.name))


def safe(part):
    """A part of a path as it may be in the cache on any system: no spaces, colons or the like, and no leading
    dot ("..", hidden). A leading underscore stays: Canon names a frame in Adobe RGB _MG_nnnn."""
    return re.sub(r"[^A-Za-z0-9._-]+", "_", part).lstrip(".") or "_"


def local_path(base, cam_path):
    """Where a camera's file goes in its cache folder: base/<store>/DCIM/...; store is what is above DCIM
    (gphoto2: store_00020001; WPD: the storage's name; none: "store")."""
    parts = [x for x in PurePosixPath(cam_path).parts if x not in ("/", "", ".", "..")]
    i = next(k for k, x in enumerate(parts) if x.upper() == "DCIM")
    store = "_".join(safe(x) for x in parts[:i]) or "store"
    return Path(base, store, "DCIM", *[safe(x) for x in parts[i + 1:]])


def stores_in(base):
    base = Path(base)
    try:
        return sorted(s for s in base.iterdir() if (s / "DCIM").is_dir())
    except OSError:
        return []


def is_cache_path(p):
    """p is inside a camera's folder in the cache (it has MARK)."""
    p = Path(p).absolute()
    for d in (p, *p.parents):
        if (d / MARK).is_file():
            return True
    return False


def prune(cache_root, keep=None, days=KEEP_DAYS):
    """The cache of each camera not opened for days goes."""
    now = time.time()
    try:
        dirs = list(Path(cache_root).iterdir())
    except OSError:
        return []
    gone = []
    for d in dirs:
        m = d / MARK
        if keep is not None and d.resolve() == Path(keep).resolve():
            continue
        try:
            if m.is_file() and now - m.stat().st_mtime > days * 86400:
                shutil.rmtree(d)
                gone.append(str(d))
        except OSError:
            continue
    return gone


def sync(driver, dev, name, cache_root, progress=None, cam_id=""):
    """Copy a camera's roll logs and RAWs into the cache (cache_root/<via>-<name>/), as a card is laid out.
    progress gets {phase: list | download | done | error, ...}. Returns (folder, {copied, skipped, removed,
    failed}) or (None, {error, text})."""
    say = progress or (lambda **_: None)
    base = Path(cache_root) / safe(f"{driver.via}-{name}")[:80]
    base.mkdir(parents=True, exist_ok=True)
    (base / MARK).write_text(json.dumps({"via": driver.via, "id": cam_id, "name": name,
                                         "used": time.strftime("%Y-%m-%d %H:%M:%S")}))
    prune(cache_root, keep=base)
    say(phase="list")
    files, err = driver.files(dev)
    if err:
        say(phase="error", error=err.get("error", "failed"), text=err.get("text", ""))
        return None, err
    files = [f for f in files if wanted(f["path"])]
    todo, keep = [], set()
    for f in files:
        dst = local_path(base, f["path"])
        f["local"] = dst
        keep.add(os.path.normcase(str(dst)))
        if ROLL_LOG.fullmatch(dst.name) or not dst.exists():
            todo.append(f)
            continue
        size, have = f.get("size"), dst.stat().st_size
        if size is None or (have != size if driver.exact_size else abs(have - size) > 1024):
            todo.append(f)
    # what the camera no longer has leaves the cache
    removed = 0
    for p in list(base.rglob("*")):
        if p.is_file() and p.name != MARK and os.path.normcase(str(p)) not in keep and ".incoming" not in p.parts:
            p.unlink()
            removed += 1
    incoming = base / ".incoming"
    shutil.rmtree(incoming, ignore_errors=True)
    incoming.mkdir()
    total, total_bytes = len(todo), sum(f.get("size") or 0 for f in todo)
    st = {"done": 0, "bytes": 0}

    def saved(f, tmp):
        dst = f["local"]
        dst.parent.mkdir(parents=True, exist_ok=True)
        os.replace(tmp, dst)
        if f.get("mtime"):
            try:
                os.utime(dst, (f["mtime"], f["mtime"]))
            except (OSError, TypeError, ValueError):
                pass
        st["done"] += 1
        st["bytes"] += f.get("size") or 0
        say(phase="download", done=st["done"], total=total, bytes=st["bytes"], total_bytes=total_bytes,
            file=dst.name)

    if todo:
        say(phase="download", done=0, total=total, bytes=0, total_bytes=total_bytes, file="")
        failed, err = driver.get(dev, todo, incoming, saved)
    else:
        failed, err = [], None
    shutil.rmtree(incoming, ignore_errors=True)
    stats = {"copied": st["done"], "skipped": len(files) - len(todo), "removed": removed, "failed": failed}
    if err:
        say(phase="error", error=err.get("error", "failed"), text=err.get("text", ""), **stats)
        return None, {**err, **stats}
    say(phase="done", total=total, **stats)
    return base, stats


# ------------------------------------------------------------------ gphoto2, the command (Linux; macOS from Homebrew)

class Gphoto2Driver:
    """libgphoto2 through its command line: --auto-detect, --list-files, and --get-file a folder at a time.
    Only read: nothing here asks it to delete or upload."""
    via = "gphoto2"
    exact_size = False          # it lists sizes in KB

    def exe(self):
        return shutil.which("gphoto2")

    def available(self):
        return bool(self.exe())

    def detect(self):
        code, text = _run([self.exe() or "gphoto2", "--auto-detect"])
        if not code == 0:
            return []
        cams, body = [], False
        for ln in text.splitlines():
            if ln.startswith("---"):
                body = True
                continue
            m = re.match(r"(.*\S)\s+(usb:\S*|ptpip:\S*|serial:\S*|disk:\S*)\s*$", ln) if body else None
            if m:
                cams.append({"id": m.group(2), "name": m.group(1).strip()})
        return cams

    def files(self, port):
        code, text = _run([self.exe() or "gphoto2", "--port", port, "--list-files"], timeout=120)
        if code is None:
            return [], {"error": "no_gphoto2", "text": "gphoto2 is not installed"}
        if code != 0:
            busy = re.search(r"claim|busy|ptpcamera", text, re.I)
            return [], {"error": "busy" if busy else "failed", "text": text[-2000:]}
        # "#N" counts on across all the folders (a static counter in gphoto2's print_file_action), while
        # --folder F --no-recurse --get-file N takes N within F (get_path_for_id): index is the file's place in
        # its own folder, in the order gphoto2 lists them
        out, folder, n = [], None, 0
        for ln in text.splitlines():
            m = re.match(r"There (?:is|are) (?:no|\d+) files? in folder '(.*)'", ln)
            if m:
                folder, n = m.group(1), 0
                continue
            m = re.match(r"#(\d+)\s+(\S+)\s+(?:[a-z]{1,2}\s+)?(\d+)\s*KB\b(.*)$", ln)
            if m and folder is not None:
                n += 1
                tail = m.group(4).split()
                mtime = int(tail[-1]) if tail and tail[-1].isdigit() and len(tail[-1]) >= 9 else None
                out.append({"path": f"{folder.rstrip('/')}/{m.group(2)}", "size": int(m.group(3)) * 1024,
                            "mtime": mtime, "folder": folder, "index": n, "name": m.group(2)})
        return out, None

    def get(self, port, items, incoming, saved):
        """One run for each folder (--folder F --no-recurse --get-file 1,3-5, numbered within F): gphoto2 says "Saving file as X"
        before it writes X, so a file is whole when the next one starts or the run ends well."""
        failed = []
        by_folder = {}
        for f in items:
            by_folder.setdefault(f["folder"], []).append(f)
        for k, (folder, fs) in enumerate(by_folder.items()):
            d = incoming / str(k)
            d.mkdir(parents=True, exist_ok=True)
            names = {f["name"]: f for f in fs}
            cmd = [self.exe() or "gphoto2", "--port", port, "--folder", folder, "--no-recurse", "--force-overwrite",
                   "--filename", str(d / "%f.%C"), "--get-file", ",".join(str(f["index"]) for f in fs)]
            try:
                proc = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
                                        encoding="utf-8", errors="replace")
            except OSError as e:
                return failed, {"error": "no_gphoto2", "text": str(e)}
            pending, tail = None, []
            for ln in proc.stdout:
                tail = (tail + [ln.rstrip()])[-20:]
                m = re.match(r"Saving file as (.+?)\s*$", ln)
                if not m:
                    continue
                if pending:
                    saved(*pending)
                p = Path(m.group(1))
                f = names.get(p.name)
                pending = (f, p) if f else None
            code = proc.wait()
            if code != 0:
                busy = any(re.search(r"claim|busy", x, re.I) for x in tail)
                return failed + [f["path"] for f in fs if not f["local"].exists()], \
                    {"error": "busy" if busy else "failed", "text": "\n".join(tail)}
            if pending:
                saved(*pending)
            failed += [f["path"] for f in fs if not f["local"].exists()]
        return failed, None


# ------------------------------------------------------------------ Enlarger's helper (macOS: ImageCaptureCore, Windows: WPD)

def find_helper():
    """The helper: $ENLARGER_CAMERA_HELPER (main.js sets it to resources/camera/ in the package), else
    tools/camera/build/ when run from the source."""
    exe = "enlarger-camera.exe" if sys.platform == "win32" else "enlarger-camera"
    env = os.environ.get("ENLARGER_CAMERA_HELPER")
    cands = [Path(env)] if env else []
    cands += [HERE / "tools" / "camera" / "build" / exe, HERE.parent / "camera" / exe]
    return next((p for p in cands if p.is_file()), None)


class HelperDriver:
    exact_size = True

    def __init__(self, via, exe=None):
        self.via = via
        self._exe = exe

    def exe(self):
        return self._exe or find_helper()

    def available(self):
        return bool(self.exe())

    def _ask(self, *args, timeout=60):
        exe = self.exe()
        if not exe:
            return None, {"error": "no_helper", "text": "Enlarger's camera helper is not in this build"}
        code, text = _run([str(exe), *args], timeout=timeout)
        if code is None:
            return None, {"error": "no_helper", "text": str(exe)}
        last = None
        for ln in text.splitlines():
            try:
                last = json.loads(ln)
            except ValueError:
                continue
        if not isinstance(last, dict):
            return None, {"error": "failed", "text": text[-2000:]}
        if "error" in last:
            return None, last
        return last, None

    def query(self):
        """(the cameras the helper sees, its error or None)"""
        res, err = self._ask("list", timeout=30)
        return ([] if err else [c for c in res.get("cameras", []) if c.get("id")]), err

    def detect(self):
        return self.query()[0]

    def files(self, dev):
        res, err = self._ask("files", "--id", dev, timeout=300)
        if err:
            return [], err
        return [f for f in res.get("files", []) if f.get("path")], None

    def get(self, dev, items, incoming, saved):
        exe = self.exe()
        if not exe:
            return [f["path"] for f in items], {"error": "no_helper", "text": ""}
        by_path = {f["path"]: f for f in items}
        failed, err = [], None
        try:
            proc = subprocess.Popen([str(exe), "get", "--id", dev, "--dest", str(incoming)], stdin=subprocess.PIPE,
                                    stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, encoding="utf-8",
                                    errors="replace")
        except OSError as e:
            return list(by_path), {"error": "no_helper", "text": str(e)}
        proc.stdin.write("".join(p + "\n" for p in by_path))
        proc.stdin.close()
        tail = []
        for ln in proc.stdout:
            try:
                o = json.loads(ln)
            except ValueError:
                tail = (tail + [ln.rstrip()])[-20:]
                continue
            if not isinstance(o, dict):
                continue
            if "saved" in o and o["saved"] in by_path and o.get("file"):
                local = Path(o["file"])
                if local.is_file() and local.resolve().is_relative_to(Path(incoming).resolve()):
                    saved(by_path[o["saved"]], local)
                else:
                    failed.append(o["saved"])
            elif "failed" in o:
                failed.append(o["failed"])
            elif "error" in o:
                err = o
        code = proc.wait()
        if code != 0 and err is None:
            err = {"error": "failed", "text": "\n".join(tail)}
        return failed, err


# ------------------------------------------------------------------ a layer that copies into the cache

class CopyLayer:
    """A camera read by copying its files into the cache (gphoto2, the helper)."""

    def __init__(self, driver):
        self.driver = driver

    def list(self):
        if not self.driver.available():
            return []
        return [Camera(f"{self.driver.via}:{c['id']}", c.get("name") or c["id"], None, False, self.driver.via)
                for c in self.driver.detect()]

    def open(self, cam, cache_root, progress=None):
        if not cache_root:
            return cam, "no_cache", ""
        dev = cam.id.split(":", 1)[1]
        say = (lambda **e: progress(camera={"id": cam.id, "name": cam.name, "via": cam.via}, **e)) if progress else None
        base, st = sync(self.driver, dev, cam.name, cache_root, say, cam.id)
        if base is None:
            return cam, st.get("error", "failed"), st.get("text", "")
        stores = stores_in(base)
        if not stores:
            return cam, "no_dcim", ""
        best = max(stores, key=lambda s: (any(s.glob("DCIM/*/ROLL_*.TXT")), -stores.index(s)))
        return Camera(cam.id, cam.name, best, True, cam.via, stores=stores), None, ""


def _ids(cams):
    return {c.id for c in cams}


# ------------------------------------------------------------------ Linux: gvfs, then gphoto2

def install_hint_linux(os_release=Path("/etc/os-release")):
    """The command that installs gphoto2 on this distribution (only said, never run)."""
    ids = ""
    try:
        for ln in os_release.read_text().splitlines():
            if ln.startswith(("ID=", "ID_LIKE=")):
                ids += " " + ln.split("=", 1)[1].strip('"').lower()
    except OSError:
        pass
    for keys, cmd in ((("debian", "ubuntu"), "sudo apt install gphoto2"), (("fedora", "rhel"), "sudo dnf install gphoto2"),
                      (("arch",), "sudo pacman -S gphoto2"), (("suse",), "sudo zypper install gphoto2")):
        if any(k in ids.split() for k in keys):
            return cmd
    return "gphoto2, from your system's packages"


class GvfsCameras:
    """Linux: a camera on a USB cable speaks PTP; gvfs (gvfs-backends, through libgphoto2) opens it as a folder,
    /run/user/UID/gvfs/gphoto2:host=.../store_NNNNNNNN/DCIM, which is read in place as a card."""

    def __init__(self, gvfs=None, sysfs=Path("/sys/bus/usb/devices")):
        run = os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}"
        self.gvfs = Path(gvfs) if gvfs else Path(run) / "gvfs"
        self.sysfs = Path(sysfs)
        self.open_ports = set()         # the USB ports of the cameras gvfs has opened (after list())

    def _mounts(self):
        try:
            return sorted(p for p in self.gvfs.iterdir() if p.name.startswith("gphoto2:"))
        except OSError:
            return []

    @staticmethod
    def _host(mount):
        """gphoto2:host=Canon_Inc._Canon_EOS_650D -> "Canon Inc. Canon EOS 650D"; older gvfs:
        gphoto2:host=%5Busb%3A002%2C008%5D -> "[usb:002,008]"."""
        m = re.search(r"host=([^,]*)", mount.name)
        host = unquote(m.group(1)) if m else mount.name
        return host.replace("_", " ").strip()

    def _stores(self, mount):
        if (mount / "DCIM").is_dir():
            return [mount]
        return stores_in(mount)

    def ptp_devices(self):
        """The USB devices with a still-image (PTP) interface, as the kernel lists them: no tool needed."""
        devs = {}
        try:
            entries = list(self.sysfs.iterdir())
        except OSError:
            return []
        for itf in entries:
            if ":" not in itf.name:
                continue
            try:
                if (itf / "bInterfaceClass").read_text().strip() != "06":
                    continue
            except OSError:
                continue
            dev = self.sysfs / itf.name.split(":")[0]
            rd = lambda n: (dev / n).read_text().strip() if (dev / n).exists() else ""
            try:
                bus, num = int(rd("busnum") or 0), int(rd("devnum") or 0)
            except ValueError:
                continue
            devs[(bus, num)] = {"bus": bus, "dev": num, "vendor": rd("idVendor"), "product_id": rd("idProduct"),
                                "maker": rd("manufacturer"), "product": rd("product")}
        return [devs[k] for k in sorted(devs)]

    def list(self):
        cams, names = [], []
        self.open_ports = set()
        for m in self._mounts():
            host = self._host(m)
            stores = self._stores(m)
            names.append((host, m.name))
            for i, s in enumerate(stores):
                label = host if len(stores) == 1 else f"{host} · {i + 1}"
                rel = m.name if s == m else f"{m.name}/{s.name}"
                cams.append(Camera(f"gvfs:{rel}", label, s, True, "gvfs", stores=stores))
        # seen by the system, not opened by gvfs (or opened with no card in it)
        for d in self.ptp_devices():
            name = " ".join(x for x in (d["maker"], d["product"]) if x) or f"USB {d['vendor']}:{d['product_id']}"
            port = f"usb:{d['bus']:03d},{d['dev']:03d}"
            if any(port in unquote(mn) or (name and host.startswith(name)) for host, mn in names):
                self.open_ports.add(port)
                continue
            cams.append(Camera(port, name, None, False, "gvfs", uri=f"gphoto2://[{port}]/"))
        return cams

    def mount(self, cam):
        """Open a camera gvfs has not opened: `gio mount gphoto2://[usb:BBB,DDD]/`."""
        code, text = _run(["gio", "mount", cam.uri], timeout=20)
        if code is None:
            return False, "gio is not installed"
        return code == 0, text

    def is_camera(self, p):
        """p is in a camera gvfs opened (gphoto2, or mtp for a phone)."""
        try:
            rel = Path(p).absolute().relative_to(self.gvfs)
        except ValueError:
            return False
        return bool(rel.parts) and rel.parts[0].startswith(("gphoto2:", "mtp:"))

    def diag(self):
        lines = []
        devs = self.ptp_devices()
        for d in devs:
            lines.append(diag_line("usb_camera", True,
                                   f"USB camera (PTP): {d['maker']} {d['product']} ({d['vendor']}:{d['product_id']}, "
                                   f"bus {d['bus']:03d} device {d['dev']:03d})".replace("  ", " ")))
        if not devs:
            lines.append(diag_line("usb_none", False, "No camera on USB: no device with a still-image (PTP) interface. "
                                   "Is the camera switched on, the cable a data cable, and the camera not in a "
                                   "mass-storage or charging-only mode?"))
        if not self.gvfs.is_dir():
            lines.append(diag_line("gvfs_missing", False, f"gvfs has no folder here ({self.gvfs}): the desktop does not "
                                   "open cameras by itself (gvfs-backends and gvfs-fuse).", str(self.gvfs)))
        mounts = self._mounts()
        for m in mounts:
            stores = self._stores(m)
            lines.append(diag_line("gvfs_mount", bool(stores),
                                   f"Opened by gvfs: {self._host(m)} ({m})" + ("" if stores else ": no card with DCIM in it"),
                                   "\n".join(str(s) for s in stores)))
            for s in stores:
                n = len({p.name.upper() for p in s.glob("DCIM/*/ROLL_[0-9][0-9][0-9].TXT")})
                lines.append(diag_line("camera_rolls", n > 0, f"{s}: {n} M-Film roll logs"
                                       + ("" if n else " (the camera may not show text files over PTP)")))
        if devs and not mounts:
            lines.append(diag_line("gvfs_not_open", False, "The camera is seen but gvfs has not opened it: Enlarger "
                                   "opens it when chosen (gio mount), else copies it through gphoto2."))
        code, text = _run(["gio", "mount", "-li"])
        if code is not None:
            cams = gio_cameras(text)
            lines.append(diag_line("gio", bool(cams), f"The desktop (gio) knows {len(cams)} camera volumes",
                                   "\n\n".join(cams)))
        return lines


def gio_cameras(text):
    """The blocks of `gio mount -li` about cameras (gphoto2, mtp); the other volumes (disks, accounts) are not
    shown."""
    blocks, cur = [], []
    for ln in text.splitlines():
        if re.match(r"\s*(Drive|Volume|Mount)\(\d+\):", ln) and cur:
            blocks.append(cur)
            cur = []
        cur.append(ln)
    if cur:
        blocks.append(cur)
    return ["\n".join(b) for b in blocks if any(re.search(r"gphoto2|mtp:", x) for x in b)]


def gphoto2_diag(gp, hint, extra=()):
    """The lines about gphoto2 the command: installed or how to install it, and what it finds."""
    if not gp.available():
        return [diag_line("gphoto2_install", None, "gphoto2 is not installed. Enlarger does not need it, but uses it "
                          "when the system cannot open the camera itself. To install it:", hint)]
    code, ver = _run([gp.exe(), "--version"])
    code2, text = _run([gp.exe(), "--auto-detect"])
    first = ver.splitlines()[0] if ver else "gphoto2"
    found = gp.detect() if code2 == 0 else []
    lines = [diag_line("gphoto2", code2 == 0 and bool(found),
                       f"{first}: {len(found)} cameras found (gphoto2 --auto-detect)", text)]
    return lines + list(extra)


class LinuxCameras:
    """gvfs first (read in place), gphoto2 second (copied into the cache)."""

    def __init__(self, gvfs=None, gphoto2=None):
        self.gvfs = gvfs or GvfsCameras()
        self.gp = CopyLayer(gphoto2 or Gphoto2Driver())

    def list(self):
        cams = self.gvfs.list()
        gp = self.gp.list()
        by_port = {c.id: c for c in cams if c.id.startswith("usb:")}
        for g in gp:
            port = g.id.split(":", 1)[1]
            if port in self.gvfs.open_ports:
                continue                              # gvfs has it open: read there
            if port in by_port:
                by_port[port].name = g.name           # libgphoto2 knows the model better than the USB descriptor
                continue
            if any(c.mounted for c in cams):
                continue                              # likely the one gvfs opened, under another name
            cams.append(g)
        return cams

    def open(self, cam_id, cache_root, progress=None):
        cams = self.list()
        cam = next((c for c in cams if c.id == cam_id), None)
        if cam is None:
            return None, "no_camera", ""
        if cam.mounted:
            return cam, None, ""
        if cam.via == "gphoto2":
            return self.gp.open(cam, cache_root, progress)
        ok, text = self.gvfs.mount(cam)
        if ok:
            after = [c for c in self.gvfs.list() if c.mounted and c.id not in _ids(cams)]
            port = cam.id.replace("usb:", "")
            new = next((c for c in after if port in unquote(c.id)), after[0] if after else None)
            if new is not None:
                return new, None, ""
        if self.gp.driver.available():
            return self.gp.open(Camera("gphoto2:" + cam.id, cam.name, None, False, "gphoto2"), cache_root, progress)
        return cam, "not_open", text

    def is_camera(self, p):
        return self.gvfs.is_camera(p) or is_cache_path(p)

    def diag(self):
        return self.gvfs.diag() + gphoto2_diag(self.gp.driver, install_hint_linux())


# ------------------------------------------------------------------ macOS: ImageCaptureCore, then gphoto2 (Homebrew)

class MacCameras:
    """macOS takes a camera on USB for itself (ptpcamerad, Image Capture): Enlarger's helper reads it through
    ImageCaptureCore and copies its files into the cache. gphoto2 from Homebrew is the second way, only when the
    build has no helper (ptpcamerad usually holds the camera, so gphoto2 cannot claim it)."""

    def __init__(self, helper=None, gphoto2=None):
        self.ica = CopyLayer(helper or HelperDriver("ica"))
        self.gp = CopyLayer(gphoto2 or Gphoto2Driver())

    def list(self):
        cams = self.ica.list()
        if not self.ica.driver.available():
            cams += self.gp.list()
        return cams

    def open(self, cam_id, cache_root, progress=None):
        cam = next((c for c in self.list() if c.id == cam_id), None)
        if cam is None:
            return None, "no_camera", ""
        return (self.ica if cam.via == "ica" else self.gp).open(cam, cache_root, progress)

    def is_camera(self, p):
        return is_cache_path(p)

    def diag(self):
        lines = []
        drv = self.ica.driver
        if not drv.available():
            lines.append(diag_line("ica_helper_missing", False, "Enlarger's camera helper (ImageCaptureCore) is not in "
                                   "this build: cameras can be read only through gphoto2."))
        else:
            cams, err = drv.query()
            if err and err.get("error") == "denied":
                lines.append(diag_line("ica_denied", False, "macOS does not let Enlarger read cameras: allow it in "
                                       "System Settings › Privacy & Security (Files and Folders, Removable Volumes).",
                                       err.get("text", "")))
            elif err:
                lines.append(diag_line("ica_failed", False, "The camera helper failed", err.get("text", "")))
            for c in cams:
                lines.append(diag_line("ica_camera", True, f"Camera (ImageCaptureCore): {c.get('name', c['id'])}"))
            if not err and not cams:
                lines.append(diag_line("ica_none", False, "No camera: is it switched on, connected with a data "
                                       "cable, and does it show in the Image Capture app?"))
        lines += gphoto2_diag(self.gp.driver, "brew install gphoto2",
                              [diag_line("mac_ptpcamerad", None, "If gphoto2 cannot claim the camera, macOS holds it "
                                         "(ptpcamerad): quit Image Capture and Photos, or run:", "killall ptpcamerad")])
        return lines


# ------------------------------------------------------------------ Windows: WPD

class WindowsCameras:
    """Windows shows a camera on USB as a portable device (WPD, in File Explorer under This PC), never as a
    drive: Enlarger's helper reads it through the WPD API, opened for reading only, and copies its files into
    the cache."""

    def __init__(self, helper=None):
        self.wpd = CopyLayer(helper or HelperDriver("wpd"))

    def list(self):
        return self.wpd.list()

    def open(self, cam_id, cache_root, progress=None):
        cam = next((c for c in self.list() if c.id == cam_id), None)
        if cam is None:
            return None, "no_camera", ""
        return self.wpd.open(cam, cache_root, progress)

    def is_camera(self, p):
        return is_cache_path(p)

    def diag(self):
        drv = self.wpd.driver
        if not drv.available():
            return [diag_line("wpd_helper_missing", False, "Enlarger's camera helper (WPD) is not in this build.")]
        cams, err = drv.query()
        if err:
            return [diag_line("wpd_failed", False, "The camera helper failed", err.get("text", ""))]
        lines = [diag_line("wpd_camera", True, f"Portable device (WPD): {c.get('name', c['id'])}") for c in cams]
        if not cams:
            lines.append(diag_line("wpd_none", False, "No camera: is it switched on, connected with a data cable, set "
                                   "to PTP (\"PC connection\"), and does it show in File Explorer under This PC?"))
        return lines


def camera_layer():
    if sys.platform == "win32":
        return WindowsCameras()
    if sys.platform == "darwin":
        return MacCameras()
    return LinuxCameras()
