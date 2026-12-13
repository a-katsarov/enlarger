# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
"""cameras.py: every system's layer, on fake gvfs folders, a fake sysfs, a fake gphoto2 and a fake helper (the
ImageCaptureCore and WPD helpers speak the same JSON lines). No camera, no Mac and no Windows are needed."""

import json
import os
import sys
import time
from pathlib import Path

import pytest

import cameras
import gui_api
import sources
from fakes import FILMS, mfilm_card, sony_card, touch


# ------------------------------------------------------------------ fakes

def fake_sysfs(root, devices):
    """devices: [(bus, dev, maker, product, interface class)]"""
    for i, (bus, dev, maker, product, cls) in enumerate(devices):
        d = root / f"2-{i + 1}"
        d.mkdir(parents=True)
        for k, v in (("busnum", bus), ("devnum", dev), ("idVendor", "04a9"), ("idProduct", "3250"),
                     ("manufacturer", maker), ("product", product)):
            (d / k).write_text(f"{v}\n")
        itf = root / f"2-{i + 1}:1.0"
        itf.mkdir()
        (itf / "bInterfaceClass").write_text(f"{cls}\n")


GPHOTO2 = r'''
import json, os, shutil, sys
from pathlib import Path
a = sys.argv[1:]
cam = Path(os.environ.get("FAKE_CAM", "/nonexistent"))
if os.environ.get("FAKE_LOG"):
    open(os.environ["FAKE_LOG"], "a").write(json.dumps(a) + "\n")
opt = lambda n: a[a.index(n) + 1] if n in a else None
if "--version" in a:
    print("gphoto2 2.5.28\n\nCopyright (c) 2000-2021 Marcus Meissner and others"); sys.exit(0)
if "--auto-detect" in a:
    print("Model                          Port"); print("-" * 58)
    if os.environ.get("FAKE_MODEL"):
        print(f"{os.environ['FAKE_MODEL']:<31}{os.environ['FAKE_PORT']}")
    sys.exit(0)
if os.environ.get("FAKE_BUSY"):
    print("*** Error (-53: 'Could not claim the USB device') ***"); sys.exit(1)
def files_in(f):
    d = cam / f.lstrip("/")
    return sorted(p for p in d.iterdir() if p.is_file())
if "--list-files" in a:
    # as the real one: "#N" counts on across the folders (print_file_action's static counter)
    n = 0
    for f in ["/"] + ["/" + d.relative_to(cam).as_posix() for d in sorted(p for p in cam.rglob("*") if p.is_dir())]:
        fs = files_in(f)
        if not fs:
            print(f"There is no file in folder '{f}'."); continue
        print(f"There {'is' if len(fs) == 1 else 'are'} {len(fs)} file{'s' if len(fs) > 1 else ''} in folder '{f}':")
        for p in fs:
            n += 1
            kb = max(1, (p.stat().st_size + 1023) // 1024)
            print(f"#{n:<5} {p.name:<26} rd {kb:>5} KB image/x-canon-cr2 {int(p.stat().st_mtime)}")
    sys.exit(0)
if "--get-file" in a:
    # as the real one with --folder F --no-recurse: N is the N-th file in F alone (get_path_for_id)
    f, pat, fs, idx = opt("--folder"), opt("--filename"), files_in(opt("--folder")), []
    for part in opt("--get-file").split(","):
        lo, _, hi = part.partition("-"); idx += range(int(lo), int(hi or lo) + 1)
    if "--no-recurse" not in a or any(not 1 <= i <= len(fs) for i in idx):
        print("*** Error (-2: 'Bad parameters') ***"); sys.exit(1)
    fail = int(os.environ.get("FAKE_FAIL_AFTER") or 0)
    for k, i in enumerate(idx, 1):
        p = fs[i - 1]; stem, ext = os.path.splitext(p.name)
        dst = pat.replace("%f", stem).replace("%C", ext[1:])
        print(f"Saving file as {dst}", flush=True)
        if fail and k > fail:
            open(dst, "wb").write(p.read_bytes()[:3]); print("*** Error: the camera went away ***"); sys.exit(1)
        shutil.copyfile(p, dst)
    sys.exit(0)
sys.exit(2)
'''

HELPER = r'''
import json, os, shutil, sys
from pathlib import Path
a = sys.argv[1:]
cam = Path(os.environ.get("FAKE_CAM", "/nonexistent"))
if os.environ.get("FAKE_LOG"):
    open(os.environ["FAKE_LOG"], "a").write(json.dumps(a) + "\n")
opt = lambda n: a[a.index(n) + 1] if n in a else None
say = lambda o: print(json.dumps(o), flush=True)
if os.environ.get("FAKE_ERROR"):
    say({"error": os.environ["FAKE_ERROR"], "text": "fake"}); sys.exit(1)
files = sorted(p for p in cam.rglob("*") if p.is_file() and "DCIM" in p.relative_to(cam).parts) if cam.is_dir() else []
path = lambda p: "/" + p.relative_to(cam).as_posix()
if a[0] == "list":
    say({"cameras": [{"id": os.environ["FAKE_ID"], "name": os.environ["FAKE_NAME"]}] if os.environ.get("FAKE_ID") else []})
elif a[0] == "files":
    if opt("--id") != os.environ.get("FAKE_ID"):
        say({"error": "no_device", "text": "gone"}); sys.exit(1)
    say({"files": [{"path": path(p), "size": p.stat().st_size, "mtime": int(p.stat().st_mtime)} for p in files]})
elif a[0] == "get":
    by = {path(p): p for p in files}
    for i, ln in enumerate(x.strip() for x in sys.stdin if x.strip()):
        if ln not in by:
            say({"failed": ln, "text": "not on the camera"}); continue
        dst = Path(opt("--dest")) / f"{i}-{by[ln].name}"
        shutil.copyfile(by[ln], dst)
        say({"saved": ln, "file": str(dst)})
    say({"done": True})
'''


def script(d, name, body):
    d.mkdir(parents=True, exist_ok=True)
    p = d / name
    p.write_text(f"#!{sys.executable}\n{body}")
    p.chmod(0o755)
    return p


@pytest.fixture
def gphoto2(tmp_path, monkeypatch):
    """A fake gphoto2 first in PATH, its camera in tmp_path/cam (a card's layout under store_00020001)."""
    b = tmp_path / "bin"
    script(b, "gphoto2", GPHOTO2)
    monkeypatch.setenv("PATH", f"{b}{os.pathsep}{os.environ['PATH']}")
    cam = tmp_path / "cam"
    monkeypatch.setenv("FAKE_CAM", str(cam))
    monkeypatch.setenv("FAKE_LOG", str(tmp_path / "gphoto2.log"))
    monkeypatch.setenv("FAKE_MODEL", "Canon EOS 650D")
    monkeypatch.setenv("FAKE_PORT", "usb:003,004")
    mfilm_card(cam / "store_00020001")
    return cam


@pytest.fixture
def no_tools(tmp_path, monkeypatch):
    """No gphoto2 and no gio in PATH."""
    empty = tmp_path / "empty-bin"
    empty.mkdir()
    monkeypatch.setenv("PATH", str(empty))


def helper(tmp_path, monkeypatch, name="Canon EOS R6", dev="usb#vid_04a9&pid_32f5#123"):
    """The fake helper and its camera: a WPD-like storage with a space in its name."""
    exe = script(tmp_path / "helper", "enlarger-camera", HELPER)
    cam = tmp_path / "hcam"
    monkeypatch.setenv("FAKE_CAM", str(cam))
    monkeypatch.setenv("FAKE_ID", dev)
    monkeypatch.setenv("FAKE_NAME", name)
    monkeypatch.setenv("FAKE_LOG", str(tmp_path / "helper.log"))
    mfilm_card(cam / "SD Card")
    sony_card(cam / "SD Card", n=2)
    return exe, cam


def calls(tmp_path, name):
    p = tmp_path / name
    return [json.loads(x) for x in p.read_text().splitlines()] if p.exists() else []


# ------------------------------------------------------------------ the cache

def test_local_path():
    assert cameras.local_path(Path("/c"), "/store_00020001/DCIM/100CANON/IMG_0001.CR2") == \
        Path("/c/store_00020001/DCIM/100CANON/IMG_0001.CR2")
    assert cameras.local_path(Path("/c"), "/Removable storage/DCIM/100CANON/IMG_0001.CR2") == \
        Path("/c/Removable_storage/DCIM/100CANON/IMG_0001.CR2")
    assert cameras.local_path(Path("/c"), "/DCIM/100MSDCF/DSC0001.ARW") == Path("/c/store/DCIM/100MSDCF/DSC0001.ARW")
    assert cameras.local_path(Path("/c"), "/a:b/x/DCIM/1 2/F.NEF") == Path("/c/a_b_x/DCIM/1_2/F.NEF")
    assert cameras.local_path(Path("/c"), "/s/DCIM/../_MG_0002.CR2") == Path("/c/s/DCIM/_MG_0002.CR2")
    assert cameras.safe("..") == "_" and cameras.safe("_MG_0002.CR2") == "_MG_0002.CR2"


def test_wanted():
    assert cameras.wanted("/s/DCIM/100CANON/IMG_0001.CR2") and cameras.wanted("/s/DCIM/100CANON/ROLL_002.TXT")
    assert not cameras.wanted("/s/DCIM/100CANON/IMG_0001.JPG")
    assert not cameras.wanted("/s/MISC/ROLL_002.TXT") and not cameras.wanted("/s/DCIM/100CANON/NOTES.TXT")


def test_prune_and_mark(tmp_path):
    old, new = tmp_path / "gphoto2-Old", tmp_path / "gphoto2-New"
    for d in (old, new):
        touch(d / cameras.MARK, b"{}")
        touch(d / "store" / "DCIM" / "100CANON" / "IMG_0001.CR2")
    t = time.time() - 40 * 86400
    os.utime(old / cameras.MARK, (t, t))
    (tmp_path / "not-a-camera").mkdir()
    assert cameras.prune(tmp_path) == [str(old)]
    assert new.exists() and (tmp_path / "not-a-camera").exists()
    assert cameras.is_cache_path(new / "store" / "DCIM" / "100CANON" / "IMG_0001.CR2")
    assert not cameras.is_cache_path(tmp_path / "not-a-camera")


# ------------------------------------------------------------------ gphoto2

def test_gphoto2_detect_and_list(gphoto2):
    g = cameras.Gphoto2Driver()
    assert g.available() and g.detect() == [{"id": "usb:003,004", "name": "Canon EOS 650D"}]
    files, err = g.files("usb:003,004")
    assert err is None
    by = {f["path"]: f for f in files}
    f = by["/store_00020001/DCIM/100CANON/IMG_0001.CR2"]
    assert (f["folder"], f["size"], f["name"]) == ("/store_00020001/DCIM/100CANON", 1024, "IMG_0001.CR2")
    assert isinstance(f["mtime"], int)
    assert "/store_00020001/DCIM/DEC0602/IMG_0001.JPG" in by


def test_sync_through_gphoto2(gphoto2, tmp_path):
    events = []
    g = cameras.Gphoto2Driver()
    root = tmp_path / "cache"
    base, st = cameras.sync(g, "usb:003,004", "Canon EOS 650D", root, lambda **e: events.append(e), "gphoto2:usb:003,004")
    assert base == root / "gphoto2-Canon_EOS_650D" and st == {"copied": 4, "skipped": 0, "removed": 0, "failed": []}
    store = base / "store_00020001"
    assert sorted(p.name for p in (store / "DCIM" / "100CANON").iterdir()) == [
        "IMG_0001.CR2", "IMG_0003.CR2", "ROLL_002.TXT", "_MG_0002.CR2"]
    assert not (store / "DCIM" / "DEC0602").exists()           # the camera's prints are not copied
    assert [e["phase"] for e in events] == ["list"] + ["download"] * 5 + ["done"]
    last = events[-2]
    assert (last["done"], last["total"], last["bytes"], last["total_bytes"]) == (4, 4, 4 * 1024, 4 * 1024)
    assert last["file"] in {"IMG_0001.CR2", "_MG_0002.CR2", "IMG_0003.CR2", "ROLL_002.TXT"}
    # again: the RAWs are there, the log is copied again; a file gone from the camera leaves the cache
    (gphoto2 / "store_00020001" / "DCIM" / "100CANON" / "IMG_0003.CR2").unlink()
    base, st = cameras.sync(g, "usb:003,004", "Canon EOS 650D", root)
    assert st == {"copied": 1, "skipped": 2, "removed": 1, "failed": []}
    assert not (store / "DCIM" / "100CANON" / "IMG_0003.CR2").exists()
    # only reading: no command but listing and getting
    used = {x for c in calls(tmp_path, "gphoto2.log") for x in c if x.startswith("--")}
    assert used <= {"--auto-detect", "--port", "--list-files", "--folder", "--no-recurse", "--force-overwrite",
                    "--filename", "--get-file"}


def test_sync_two_folders_and_two_slots(gphoto2, tmp_path):
    """100CANON and 101CANON on one card, and a second card slot: gphoto2 numbers the files across all the folders
    when it lists them, but takes the numbers within one folder when it gets them."""
    first = gphoto2 / "store_00020001" / "DCIM"
    touch(first / "101CANON" / "IMG_0100.CR2", b"a" * 2048)
    touch(first / "101CANON" / "IMG_0101.CR2", b"b" * 3072)
    touch(gphoto2 / "store_00020002" / "DCIM" / "100CANON" / "IMG_0200.CR2", b"c" * 4096)
    g = cameras.Gphoto2Driver()
    files, err = g.files("usb:003,004")
    by = {f["path"]: f for f in files}
    assert by["/store_00020001/DCIM/101CANON/IMG_0101.CR2"]["index"] == 2
    assert by["/store_00020002/DCIM/100CANON/IMG_0200.CR2"]["index"] == 1
    base, st = cameras.sync(g, "usb:003,004", "Canon", tmp_path / "cache")
    assert st == {"copied": 7, "skipped": 0, "removed": 0, "failed": []}
    for cam_file in ("store_00020001/DCIM/101CANON/IMG_0100.CR2", "store_00020001/DCIM/101CANON/IMG_0101.CR2",
                     "store_00020002/DCIM/100CANON/IMG_0200.CR2", "store_00020001/DCIM/100CANON/IMG_0003.CR2"):
        assert (base / cam_file).read_bytes() == (gphoto2 / cam_file).read_bytes(), cam_file


def test_sync_cut_short(gphoto2, tmp_path, monkeypatch):
    monkeypatch.setenv("FAKE_FAIL_AFTER", "1")
    events = []
    base, st = cameras.sync(cameras.Gphoto2Driver(), "usb:003,004", "Canon", tmp_path / "cache",
                            lambda **e: events.append(e))
    assert base is None and st["error"] == "failed" and "went away" in st["text"]
    assert events[-1]["phase"] == "error"
    store = tmp_path / "cache" / "gphoto2-Canon" / "store_00020001" / "DCIM" / "100CANON"
    whole = [p for p in store.iterdir()] if store.exists() else []
    assert len(whole) == 1 and whole[0].stat().st_size == 64     # the first is whole; the cut one is not kept
    assert not (tmp_path / "cache" / "gphoto2-Canon" / ".incoming").exists()


def test_sync_busy(gphoto2, tmp_path, monkeypatch):
    monkeypatch.setenv("FAKE_BUSY", "1")
    base, st = cameras.sync(cameras.Gphoto2Driver(), "usb:003,004", "Canon", tmp_path / "cache")
    assert base is None and st["error"] == "busy"


# ------------------------------------------------------------------ Linux: gvfs, then gphoto2

def test_gvfs_cameras(tmp_path, no_tools):
    gvfs = tmp_path / "gvfs"
    mount = gvfs / "gphoto2:host=Canon_Inc._Canon_Digital_Camera"
    store = mfilm_card(mount / "store_00020001")
    (gvfs / "ftp:host=example.org").mkdir()
    sysfs = tmp_path / "sys"
    fake_sysfs(sysfs, [(2, 8, "Canon Inc.", "Canon Digital Camera", "06"),      # the one gvfs opened
                       (3, 4, "Nikon Corp.", "D750", "06"),                     # seen, not opened
                       (3, 5, "Logitech", "Webcam", "0e")])                     # not a camera
    layer = cameras.LinuxCameras(gvfs=cameras.GvfsCameras(gvfs=gvfs, sysfs=sysfs))
    cams = layer.list()
    assert [(c.id, c.name, c.mounted, c.via) for c in cams] == [
        ("gvfs:gphoto2:host=Canon_Inc._Canon_Digital_Camera/store_00020001", "Canon Inc. Canon Digital Camera", True, "gvfs"),
        ("usb:003,004", "Nikon Corp. D750", False, "gvfs")]
    assert cams[0].root == store and cams[1].uri == "gphoto2://[usb:003,004]/"
    assert layer.is_camera(store / "DCIM") and not layer.is_camera(gvfs / "ftp:host=example.org" / "x")
    assert not layer.is_camera(tmp_path)
    res = sources.sources(None, tmp_path / "rolls", layer=layer)
    assert res["cameras"] == [
        {"id": cams[0].id, "name": cams[0].name, "rolls": 1, "photos": 1, "mounted": True, "via": "gvfs"},
        {"id": "usb:003,004", "name": "Nikon Corp. D750", "rolls": 0, "photos": 0, "mounted": False, "via": "gvfs"}]
    codes = [x["code"] for x in layer.diag()]
    assert codes.count("usb_camera") == 2 and "gvfs_mount" in codes and "camera_rolls" in codes
    assert "gphoto2_install" in codes


def test_gvfs_old_host_name(tmp_path):
    gvfs = tmp_path / "gvfs"
    mfilm_card(gvfs / "gphoto2:host=%5Busb%3A002%2C008%5D")              # one storage: DCIM at the top
    sysfs = tmp_path / "sys"
    fake_sysfs(sysfs, [(2, 8, "Canon Inc.", "Canon Digital Camera", "06")])
    cams = cameras.GvfsCameras(gvfs=gvfs, sysfs=sysfs).list()
    assert [(c.name, c.mounted) for c in cams] == [("[usb:002,008]", True)]


class FakeGvfs(cameras.GvfsCameras):
    """gio mount: opens the camera as gvfs would (ok), or fails."""
    ok = True

    def mount(self, cam):
        if not self.ok:
            return False, "gio: Could not claim the USB device"
        sony_card(self.gvfs / "gphoto2:host=Nikon_Corp._D750" / "store_00010001")
        return True, ""


def test_linux_open_through_gvfs(tmp_path, no_tools):
    gvfs, sysfs = tmp_path / "gvfs", tmp_path / "sys"
    fake_sysfs(sysfs, [(3, 4, "Nikon Corp.", "D750", "06")])
    gvfs.mkdir()
    layer = cameras.LinuxCameras(gvfs=FakeGvfs(gvfs=gvfs, sysfs=sysfs))
    cam, err, _ = layer.open("usb:003,004", tmp_path / "cache")
    assert err is None and cam.mounted and cam.via == "gvfs"
    assert cam.id == "gvfs:gphoto2:host=Nikon_Corp._D750/store_00010001"
    assert layer.open("usb:009,009", tmp_path / "cache") == (None, "no_camera", "")


def test_linux_gvfs_fails_then_gphoto2(gphoto2, tmp_path):
    gvfs, sysfs = tmp_path / "gvfs", tmp_path / "sys"
    fake_sysfs(sysfs, [(3, 4, "Canon Inc.", "Canon Digital Camera", "06")])
    gvfs.mkdir()
    g = FakeGvfs(gvfs=gvfs, sysfs=sysfs)
    g.ok = False
    layer = cameras.LinuxCameras(gvfs=g)
    (cam,) = layer.list()
    assert (cam.id, cam.name, cam.mounted) == ("usb:003,004", "Canon EOS 650D", False)   # named by libgphoto2
    events = []
    cam, err, _ = layer.open("usb:003,004", tmp_path / "cache", lambda **e: events.append(e))
    assert err is None and cam.via == "gphoto2" and cam.mounted and cam.id == "gphoto2:usb:003,004"
    assert cam.root == tmp_path / "cache" / "gphoto2-Canon_EOS_650D" / "store_00020001"
    assert events[0]["camera"] == {"id": "gphoto2:usb:003,004", "name": "Canon EOS 650D", "via": "gphoto2"}
    assert layer.is_camera(cam.root / "DCIM")                  # the copy is never written to either


def test_linux_gvfs_fails_no_gphoto2(tmp_path, no_tools):
    gvfs, sysfs = tmp_path / "gvfs", tmp_path / "sys"
    fake_sysfs(sysfs, [(3, 4, "Canon Inc.", "Canon Digital Camera", "06")])
    gvfs.mkdir()
    g = FakeGvfs(gvfs=gvfs, sysfs=sysfs)
    g.ok = False
    cam, err, detail = cameras.LinuxCameras(gvfs=g).open("usb:003,004", tmp_path / "cache")
    assert err == "not_open" and "claim" in detail and not cam.mounted


def test_linux_gphoto2_only(gphoto2, tmp_path):
    """A camera gphoto2 finds and the kernel lists with no PTP interface (and gvfs has none open)."""
    layer = cameras.LinuxCameras(gvfs=cameras.GvfsCameras(gvfs=tmp_path / "gvfs", sysfs=tmp_path / "sys"))
    (cam,) = layer.list()
    assert (cam.id, cam.via) == ("gphoto2:usb:003,004", "gphoto2")
    cam, err, _ = layer.open(cam.id, tmp_path / "cache")
    assert err is None and (cam.root / "DCIM" / "100CANON" / "ROLL_002.TXT").exists()


def test_linux_gvfs_open_hides_gphoto2(gphoto2, tmp_path):
    gvfs, sysfs = tmp_path / "gvfs", tmp_path / "sys"
    mfilm_card(gvfs / "gphoto2:host=Canon_Inc._Canon_Digital_Camera" / "store_00020001")
    fake_sysfs(sysfs, [(3, 4, "Canon Inc.", "Canon Digital Camera", "06")])
    cams = cameras.LinuxCameras(gvfs=cameras.GvfsCameras(gvfs=gvfs, sysfs=sysfs)).list()
    assert [c.via for c in cams] == ["gvfs"]


@pytest.mark.parametrize("release,cmd", [
    ('ID=debian\n', "sudo apt install gphoto2"), ('ID=linuxmint\nID_LIKE="ubuntu debian"\n', "sudo apt install gphoto2"),
    ('ID=fedora\n', "sudo dnf install gphoto2"), ('ID=arch\n', "sudo pacman -S gphoto2"),
    ('ID=opensuse-tumbleweed\nID_LIKE="opensuse suse"\n', "sudo zypper install gphoto2"),
    ('ID=gentoo\n', "gphoto2, from your system's packages")])
def test_install_hint(tmp_path, release, cmd):
    (tmp_path / "os-release").write_text(release)
    assert cameras.install_hint_linux(tmp_path / "os-release") == cmd


def test_gio_cameras():
    text = """Drive(0): KINGSTON
  Type: GProxyDrive (GProxyVolumeMonitorUDisks2)
Volume(0): someone@example.org
  Type: GProxyVolume (GProxyVolumeMonitorGoa)
Volume(1): Canon Digital Camera
  Type: GProxyVolume (GProxyVolumeMonitorGPhoto2)
  activation_root=gphoto2://Canon_Inc._Canon_Digital_Camera/
"""
    (b,) = cameras.gio_cameras(text)
    assert b.startswith("Volume(1): Canon Digital Camera") and "example.org" not in b


def test_linux_diag_with_gphoto2(gphoto2, tmp_path):
    layer = cameras.LinuxCameras(gvfs=cameras.GvfsCameras(gvfs=tmp_path / "gvfs", sysfs=tmp_path / "sys"))
    d = {x["code"]: x for x in layer.diag()}
    assert d["gphoto2"]["ok"] is True and "2.5.28" in d["gphoto2"]["text"] and "Canon EOS 650D" in d["gphoto2"]["detail"]
    assert "gphoto2_install" not in d and d["usb_none"]["ok"] is False and "gvfs_missing" in d


# ------------------------------------------------------------------ macOS: ImageCaptureCore (helper), then gphoto2

def test_mac_through_helper(tmp_path, monkeypatch, no_tools):
    exe, cam_dir = helper(tmp_path, monkeypatch, dev="5E1C0D2A-ICA-UUID")
    layer = cameras.MacCameras(helper=cameras.HelperDriver("ica", exe=exe))
    (cam,) = layer.list()
    assert (cam.id, cam.name, cam.via, cam.mounted) == ("ica:5E1C0D2A-ICA-UUID", "Canon EOS R6", "ica", False)
    events = []
    cam, err, _ = layer.open(cam.id, tmp_path / "cache", lambda **e: events.append(e))
    assert err is None and cam.mounted and cam.root.name == "SD_Card"
    d = cam.root / "DCIM"
    assert sorted(p.name for p in (d / "100CANON").iterdir()) == ["IMG_0001.CR2", "IMG_0003.CR2", "ROLL_002.TXT", "_MG_0002.CR2"]
    assert sorted(p.name for p in (d / "100MSDCF").iterdir()) == ["DSC01000.ARW", "DSC01001.ARW"]
    # the camera's times are kept: a roll loaded by hand from the copy keeps the order shot
    src = cam_dir / "SD Card" / "DCIM" / "100MSDCF" / "DSC01000.ARW"
    assert int((d / "100MSDCF" / "DSC01000.ARW").stat().st_mtime) == int(src.stat().st_mtime)
    assert events[-1]["phase"] == "done" and events[-1]["copied"] == 6
    assert layer.is_camera(d) and not layer.is_camera(tmp_path)
    assert {c[0] for c in calls(tmp_path, "helper.log")} == {"list", "files", "get"}
    codes = [x["code"] for x in layer.diag()]
    assert "ica_camera" in codes and "gphoto2_install" in codes and "mac_ptpcamerad" not in codes
    hint = next(x for x in layer.diag() if x["code"] == "gphoto2_install")
    assert hint["detail"] == "brew install gphoto2"


def test_mac_helper_denied(tmp_path, monkeypatch, no_tools):
    exe, _ = helper(tmp_path, monkeypatch)
    monkeypatch.setenv("FAKE_ERROR", "denied")
    layer = cameras.MacCameras(helper=cameras.HelperDriver("ica", exe=exe))
    assert layer.list() == []
    assert "ica_denied" in [x["code"] for x in layer.diag()]


def test_mac_without_helper_uses_gphoto2(gphoto2, tmp_path, monkeypatch):
    monkeypatch.delenv("ENLARGER_CAMERA_HELPER", raising=False)
    monkeypatch.setattr(cameras, "find_helper", lambda: None)
    layer = cameras.MacCameras()
    (cam,) = layer.list()
    assert cam.via == "gphoto2"
    cam, err, _ = layer.open(cam.id, tmp_path / "cache")
    assert err is None and cam.root.name == "store_00020001"
    codes = [x["code"] for x in layer.diag()]
    assert "ica_helper_missing" in codes and "gphoto2" in codes and "mac_ptpcamerad" in codes


# ------------------------------------------------------------------ Windows: WPD (helper)

def test_windows_through_helper(tmp_path, monkeypatch):
    dev = r"\\?\usb#vid_04a9&pid_32f5#123#{6ac27878-a6fa-4155-ba85-f98f491d4f33}"
    exe, _ = helper(tmp_path, monkeypatch, name="Canon EOS R6", dev=dev)
    layer = cameras.WindowsCameras(helper=cameras.HelperDriver("wpd", exe=exe))
    (cam,) = layer.list()
    assert cam.id == "wpd:" + dev and cam.via == "wpd"
    cam, err, _ = layer.open(cam.id, tmp_path / "App Data" / "camera")
    assert err is None and (cam.root / "DCIM" / "100CANON" / "ROLL_002.TXT").exists()
    assert [x["code"] for x in layer.diag()] == ["wpd_camera"]
    assert layer.open("wpd:gone", tmp_path / "c") == (None, "no_camera", "")


def test_windows_no_helper_no_camera(tmp_path, monkeypatch):
    monkeypatch.setattr(cameras, "find_helper", lambda: None)
    layer = cameras.WindowsCameras()
    assert layer.list() == [] and [x["code"] for x in layer.diag()] == ["wpd_helper_missing"]
    exe, _ = helper(tmp_path, monkeypatch)
    monkeypatch.delenv("FAKE_ID")
    assert [x["code"] for x in cameras.WindowsCameras(cameras.HelperDriver("wpd", exe=exe)).diag()] == ["wpd_none"]


def test_find_helper(tmp_path, monkeypatch):
    exe = script(tmp_path, "enlarger-camera", "")
    monkeypatch.setenv("ENLARGER_CAMERA_HELPER", str(exe))
    assert cameras.find_helper() == exe


# ------------------------------------------------------------------ through gui_api: scanCamera, a roll loaded by hand

def test_scan_camera_through_a_copy(gphoto2, tmp_path, monkeypatch):
    layer = cameras.LinuxCameras(gvfs=cameras.GvfsCameras(gvfs=tmp_path / "gvfs", sysfs=tmp_path / "sys"))
    monkeypatch.setattr(cameras, "camera_layer", lambda: layer)
    monkeypatch.setattr(sources, "find_cards", lambda: [])
    events = []
    out, rolls = tmp_path / "Photos", tmp_path / "data" / "rolls"
    res = gui_api.scan_camera("gphoto2:usb:003,004", out, None, rolls, tmp_path / "data" / "camera",
                              lambda **e: events.append(e))
    assert res["readonly"] and res["source"] == "camera" and "error" not in res
    assert res["camera"]["via"] == "gphoto2" and res["camera"]["name"] == "Canon EOS 650D"
    assert res["camera"]["stores"] == [res["card"]]
    assert [r["number"] for r in res["rolls"]] == [2]
    assert [f["name"] for f in res["unrolled"][0]["files"]] == ["IMG_0003.CR2"]
    assert events[0]["phase"] == "list" and events[-1]["phase"] == "done"
    # a roll loaded by hand from the copy: named relative to its log when the path has a space
    r = sources.load_roll(rolls, Path(res["card"]), "portra400", [res["unrolled"][0]["files"][0]["path"]], out, FILMS)
    assert "error" not in r and r["frames"][0]["state"] == "ok"
    # nothing may write there
    assert sources.is_camera_path(res["card"])


def test_load_roll_from_a_copied_camera_command(gphoto2, tmp_path, monkeypatch, capsys):
    """load-roll and unload-roll as the window calls them for a camera read through a copy: named by the folder
    its scan read (the copy in the cache), since its id names no folder (mounted is false)."""
    layer = cameras.LinuxCameras(gvfs=cameras.GvfsCameras(gvfs=tmp_path / "gvfs", sysfs=tmp_path / "sys"))
    monkeypatch.setattr(cameras, "camera_layer", lambda: layer)
    monkeypatch.setattr(sources, "find_cards", lambda: [])
    out, rolls = tmp_path / "Photos", tmp_path / "data" / "rolls"
    res = gui_api.scan_camera("gphoto2:usb:003,004", out, None, rolls, tmp_path / "data" / "camera")
    photo = res["unrolled"][0]["files"][0]["path"]

    def run(*argv):
        monkeypatch.setattr(sys, "argv", ["gui_api.py", *map(str, argv)])
        assert gui_api.main() == 0
        return json.loads(capsys.readouterr().out)

    assert run("load-roll", "--rolls", rolls, "--source", "gphoto2:usb:003,004", "--film", "portra400",
               "--out", out, photo)["error"] == "no_source"
    r = run("load-roll", "--rolls", rolls, "--source", res["card"], "--film", "portra400", "--out", out, photo)
    assert r["manual"] and r["frames"][0]["state"] == "ok"
    again = gui_api.scan_camera("gphoto2:usb:003,004", out, None, rolls, tmp_path / "data" / "camera")
    assert again["card"] == res["card"] and r["number"] in [x["number"] for x in again["rolls"] if x.get("manual")]
    assert run("unload-roll", "--rolls", rolls, "--source", res["card"], "--roll", r["id"])["ok"]
    bad = gui_api.scan_camera("gphoto2:usb:009,009", out, None, rolls, tmp_path / "data" / "camera")
    assert bad["error"] == "no_camera" and bad["readonly"] and bad["camera"] is None


def test_scan_camera_command_events(gphoto2, tmp_path):
    """The command line, as main.js runs it: camera-sync lines, then the answer."""
    import subprocess
    env = {**os.environ}
    r = subprocess.run([sys.executable, str(Path(gui_api.__file__)), "scan-camera", "--id", "gphoto2:usb:003,004",
                        "--out", str(tmp_path / "Photos"), "--rolls", str(tmp_path / "rolls"),
                        "--camera-cache", str(tmp_path / "camera")], capture_output=True, text=True, env=env, timeout=60)
    lines = [json.loads(x) for x in r.stdout.splitlines()]
    sync = [x for x in lines if x.get("event") == "camera-sync"]
    # on this computer gvfs may list cameras of its own; the fake one is only reached through gphoto2
    if not sync:
        pytest.skip("this computer's own camera layer did not list the fake gphoto2 camera")
    assert sync[0]["phase"] == "list" and sync[0]["camera"]["via"] == "gphoto2"
    assert sync[-1]["phase"] == "done" and lines[-1]["readonly"] and lines[-1]["camera"]["via"] == "gphoto2"


def test_ref_with_spaces(tmp_path):
    a = tmp_path / "App Data" / "camera" / "x" / "DCIM" / "1" / "F.CR2"
    log_dir = tmp_path / "App Data" / "rolls" / "k" / "001-2026-12-12" / "RAW"
    assert sources._ref(a, log_dir) == os.path.join("..", "..", "..", "..", "camera", "x", "DCIM", "1", "F.CR2")
    assert sources._ref(Path("/plain/F.CR2"), log_dir) == "/plain/F.CR2"
    assert sources._ref(Path("/has space/F.CR2"), Path("/other space/x")) is None
