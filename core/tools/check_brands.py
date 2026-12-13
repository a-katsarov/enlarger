# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
"""Other makes' RAWs through the core: each one read, developed as a film (Portra 400 with the
film's own white balance, 5500 K, as other makes are developed) and compared with the camera's own
JPEG inside it. A check that the core reads the make (black and white levels, the
white balance, where the frame clips, the tags, the JPEG inside), not a measure of colour accuracy:
that needs a colour chart shot with each camera.

    MFDEV_LIB=core/build/host/libmfdev.so python core/tools/check_brands.py OUT_DIR RAW...
    python core/tools/check_brands.py --fetch DIR      # the sample RAWs below, checked by SHA-256

The samples are from raw.pixls.us, each dedicated to the public domain (CC0 1.0) by its uploader.

For each RAW it prints what the core found, and the camera JPEG's and the core's colour on the same
pixels (the camera JPEG's mid-tones, L* 25..85): the mean a*, b* in CIELAB of each, and the median
per-pixel distance of a*, b*, with the core's linear picture shown plainly in sRGB at the camera
JPEG's brightness. A large difference means a wrong white balance or colour matrix; a small one is
the camera's own picture style (its tone curve and saturation).
"""
import ctypes
import hashlib
import io
import json
import subprocess
import sys
import urllib.parse
from pathlib import Path

import numpy as np

CORE = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(CORE / "python"))

# name, raw.pixls.us file id, SHA-256 (all CC0 1.0)
SAMPLES = [
    ("canon-650d.CR2", 862, "Canon - EOS 650D - RAW (3:2).CR2",
     "8a0038f8bc0506bf2543dda0b05422e359b6e11e802e789e345ba2339b2f37e1"),
    ("canon-m50.CR3", 4656, "Canon - EOS M50 - 3:2.CR3",
     "27a88fdae82516ba136e12c2cc9b934f25dbaaac24d64ab4e5517f8524463594"),
    ("sony-a7m3-14bit.ARW", 2414, "Sony - ILCE-7M3 - 14bit 14bit compressed (3:2).ARW",
     "250784580ea527442c09004417bb0eead484f2bf3ee8f9121a776ac65bb50d0f"),
    ("sony-a6400-12bit.ARW", 3406, "Sony - ILCE-6400 - 12bit 12bit compressed (3:2).ARW",
     "8a37c80fc47c6026efa2e55279220e79460e2f470b1aa48b440f8f2d47873aa6"),
    ("nikon-z6-14bit.NEF", 3581, "Nikon - Z 6 - 14bit 14bit compressed (3:2).NEF",
     "8ca94584578b35a422744c1a610174ce37df0691588edfdecaec3111b3fbbb02"),
    ("nikon-d7500-12bit.NEF", 1532, "Nikon - D7500 - 12bit 12bit compressed (Lossless) (3:2).NEF",
     "1f4e58a961d3d317fa39a7e1c8948b825651e968c8cd06e49e4239f612faccad"),
    ("olympus-em1m2.ORF", 1998, "Olympus - E-M1MarkII - 16bit (4:3).ORF",
     "4bc52d99e4fbf2f09335a3301a4634bc261a98441edb824434ec069f7026cd71"),
    ("panasonic-g9.RW2", 2348, "Panasonic - DC-G9 - 4:3.RW2",
     "16282357ce0143ff7d36737f82074662db7aa0790ecd309196f406baf0f586a7"),
    ("pentax-k70.PEF", 1141, "Pentax - K-70 - 14bit (3:2).PEF",
     "1d64c6aa71680642ba8f00b6f6105df3e66a4534e631f422fbf3316273c4408c"),
    ("pentax-kp.DNG", 1824, "Pentax - KP - 14bit (3:2).DNG",
     "16b09cb3032003989877659ae03cbb6985e3d7e84f1402863ccae8af10033c1c"),
    ("leica-m10.dng", 1603, "Leica - M10 - 16bit 16bit uncompressed (3:2).dng",
     "26be5e06dfb53a2938dab3ca8f06024533a9c0dd0c652938f39eb48bc325f95e"),
    ("leica-dlux7.RWL", 4204, "Leica - D-Lux 7 - 4:3.RWL",
     "4f6db6492da83f7f2a5012591e370557249d1ed44d4c948784016605b799327c"),
    ("leica-monochrom246.DNG", 1087, "Leica - M Monochrom (Typ 246) - 12bit (3:2).DNG",
     "3fb74d1fc402daaa48a9c3f1d6279d7e85fb58dfdaf816f036927d49ab228977"),
]


def sha256(p):
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for b in iter(lambda: f.read(1 << 20), b""):
            h.update(b)
    return h.hexdigest()


def fetch(d):
    d = Path(d)
    d.mkdir(parents=True, exist_ok=True)
    for name, fid, nice, sha in SAMPLES:
        p = d / name
        if not (p.exists() and sha256(p) == sha):
            url = f"https://raw.pixls.us/getfile.php/{fid}/nice/" + urllib.parse.quote(nice)
            subprocess.run(["curl", "-sSL", "--fail", "-o", str(p), url], check=True)
        ok = sha256(p) == sha
        print(f"{name}: {'ok' if ok else 'CHECKSUM MISMATCH'}")
        if not ok:
            return 1
    return 0


def srgb(x):
    x = np.clip(x, 0, 1)
    return np.where(x <= 0.0031308, 12.92 * x, 1.055 * np.power(x, 1 / 2.4) - 0.055)


def lab(rgb8):
    """CIELAB (D65) of sRGB 0..255."""
    c = rgb8.astype(np.float64) / 255
    lin = np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)
    m = np.array([[0.4124, 0.3576, 0.1805], [0.2126, 0.7152, 0.0722], [0.0193, 0.1192, 0.9505]])
    xyz = lin @ m.T / np.array([0.95047, 1.0, 1.08883])
    f = np.where(xyz > (6 / 29) ** 3, np.cbrt(xyz), xyz / (3 * (6 / 29) ** 2) + 4 / 29)
    return np.stack([116 * f[..., 1] - 16, 500 * (f[..., 0] - f[..., 1]), 200 * (f[..., 1] - f[..., 2])], -1)


def embedded(lib, path):
    job = lib.mfdev_job_new()
    try:
        orient = lib.mfdev_embedded_jpeg(job, str(path).encode())
        n = lib.mfdev_job_result_size(job)
        if orient < 0 or n <= 0:
            return None, orient
        data = ctypes.string_at(lib.mfdev_job_result(job), n)
        return data, orient
    finally:
        lib.mfdev_job_free(job)


def upright(im, orient):
    from PIL import Image
    return {3: lambda i: i.transpose(Image.Transpose.ROTATE_180), 6: lambda i: i.transpose(Image.Transpose.ROTATE_270),
            8: lambda i: i.transpose(Image.Transpose.ROTATE_90)}.get(orient, lambda i: i)(im)


def main(out, raws):
    import darkroom
    from PIL import Image
    lib = darkroom._lib
    lib.mfdev_embedded_jpeg.restype, lib.mfdev_embedded_jpeg.argtypes = ctypes.c_int32, [ctypes.c_void_p, ctypes.c_char_p]
    lib.mfdev_job_result.restype, lib.mfdev_job_result.argtypes = ctypes.c_void_p, [ctypes.c_void_p]
    lib.mfdev_job_result_size.restype, lib.mfdev_job_result_size.argtypes = ctypes.c_int64, [ctypes.c_void_p]
    out = Path(out)
    out.mkdir(parents=True, exist_ok=True)
    films = {f["key"]: f for f in json.loads((darkroom.DATA / "films.json").read_text())["films"]}
    rows = []
    for raw in raws:
        raw = Path(raw)
        r = {"file": raw.name}
        try:
            lin, info = darkroom.linear(str(raw), "LINEAR")
            r.update(w=lin.shape[1], h=lin.shape[0], black=info["black"], white=info["white"], clip=round(info["clip"], 4),
                     has_wb=info["has_wb"], wb=[round(x / info["wb"][1], 4) for x in info["wb"]] if info["wb"][1] else None)
            # the film's white balance (Portra 400, 5500 K) in place of the camera's: the multipliers,
            # and how far the frame's mid-tones move (a*, b*) from the camera's balance
            lin_f, info_f = darkroom.linear(str(raw), "LINEAR", kelvin=films["portra400"]["kelvin"])
            r["wb_film"] = [round(x / info_f["wb"][1], 4) for x in info_f["wb"]] if info_f["has_wb"] else None
            data, orient = embedded(lib, raw)
            r["jpeg"] = f"{Image.open(io.BytesIO(data)).size}" if data else None
            jpg = out / (raw.stem + ".jpg")
            base = darkroom.load_table(darkroom.table_path(films["portra400"]))
            fr = darkroom.develop_frame(str(raw), str(jpg), films["portra400"], quality=90, demosaic="AHD", half=True,
                                        lut=darkroom.Profile(base, film_wb=True))
            r["scanner_ev"] = round(fr["ev"], 2)
            with Image.open(jpg) as im:
                ex = im.getexif()
                r["exif"] = {"make": ex.get(0x010F), "model": ex.get(0x0110), "date": ex.get(0x0132)}
            if data:
                # the same pixels of both (both turned upright, at the frame's own shape), the
                # core's light shown plainly at the camera JPEG's mid-tone brightness
                h, w = lin.shape[:2]
                sw, sh = 150, max(1, round(150 * h / w))
                camim = upright(Image.open(io.BytesIO(data)).convert("RGB"), orient)
                r["aspect_ok"] = abs(camim.size[0] / camim.size[1] - w / h) < 0.02
                cam = np.asarray(camim.resize((sw, sh), Image.Resampling.BOX))
                small = darkroom.shrink(lin, sw, sh)
                Lcam = lab(cam)[..., 0]
                mask = (Lcam > 25) & (Lcam < 85)
                k, best = 1.0, None
                for e in np.linspace(-5, 5, 101):
                    Lm = lab(np.round(srgb(small * 2 ** e) * 255).astype(np.uint8))[..., 0][mask].mean()
                    if np.isfinite(Lm) and (best is None or abs(Lm - Lcam[mask].mean()) < best):
                        best, k = abs(Lm - Lcam[mask].mean()), 2 ** e
                ours = np.round(srgb(small * k) * 255).astype(np.uint8)
                lc, lo = lab(cam)[mask], lab(ours)[mask]
                ca, cb = lc[:, 1].mean(), lc[:, 2].mean()
                oa, ob = lo[:, 1].mean(), lo[:, 2].mean()
                r["camera_ab"] = [round(float(ca), 1), round(float(cb), 1)]
                r["core_ab"] = [round(float(oa), 1), round(float(ob), 1)]
                r["delta_ab"] = round(float(np.hypot(ca - oa, cb - ob)), 1)
                # per pixel: the median distance of the two pictures' a*, b*
                r["pixel_dab"] = round(float(np.median(np.hypot(lc[:, 1] - lo[:, 1], lc[:, 2] - lo[:, 2]))), 1)
                film_small = darkroom.shrink(lin_f, sw, sh)
                lf = lab(np.round(srgb(film_small * k) * 255).astype(np.uint8))[mask]
                r["film_wb_shift_ab"] = [round(float(lf[:, 1].mean() - oa), 1), round(float(lf[:, 2].mean() - ob), 1)]
            r["ok"] = True
        except Exception as e:  # noqa: BLE001 - a report of every file
            r["ok"] = False
            r["error"] = str(e)
        rows.append(r)
        print(json.dumps(r, ensure_ascii=False), flush=True)
    return 0 if all(r["ok"] for r in rows) else 1


if __name__ == "__main__":
    if len(sys.argv) >= 3 and sys.argv[1] == "--fetch":
        sys.exit(fetch(sys.argv[2]))
    if len(sys.argv) < 3:
        print(__doc__)
        sys.exit(2)
    sys.exit(main(sys.argv[1], sys.argv[2:]))
