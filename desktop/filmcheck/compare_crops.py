# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>

import os
import sys
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

# the analysis's work folder (README: "A new analysis"), where the developed sets are
F = Path(os.environ.get('FILMCHECK_WORK', '/tmp/filmcheck-work'))
# the two developed sets shown beside the real scan: folders under F, and each film's set in them
# (2026-12-06-varianti: ours / V4; 2026-12-06-chroma: V4 / the best chroma variant, set below)
NOW_DIR, NOW_LABEL = 'variants/V4', 'V4'
VARIANT_DIR, VARIANT_LABEL = 'chroma/V5', 'V5'
films = [('superia400', 'superia400@grain=0.099,grain_size=0.15', 'superia400@grain=0.0954,grain_size=0.15', 'Superia 400'),
         ('portra400uc', 'portra400uc@grain=0.0403,grain_size=0.64', 'portra400uc@grain=0.0406,grain_size=0.64', 'Portra 400 UC')]
frame = sys.argv[1]
cx, cy = float(sys.argv[2]), float(sys.argv[3])   # crop centre, fraction of the image
out = sys.argv[4]
C = 380           # 1:1 crop size
W = 560           # whole-frame width
try:
    font = ImageFont.truetype('/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf', 20)
    small = ImageFont.truetype('/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf', 16)
except OSError:
    font = small = ImageFont.load_default()

import json
import numpy as np
from PIL import ImageFilter
REFS = Path(__file__).resolve().parent   # filmcheck/
RJ = json.load(open(REFS / 'metrics/refs.json'))


def flat_box(im):
    g = np.asarray(im.convert('L').filter(ImageFilter.GaussianBlur(4)), dtype=np.float32)
    e = np.abs(np.diff(g, axis=0))[:, :-1] + np.abs(np.diff(g, axis=1))[:-1, :]
    best = None
    for y in range(0, im.height - C, 40):
        for x in range(0, im.width - C, 40):
            mean = g[y:y + C, x:x + C].mean()
            if not 70 < mean < 190:
                continue
            sc = e[y:y + C, x:x + C].mean() + abs(mean - 128) * 0.02
            if best is None or sc < best[0]:
                best = (sc, x, y)
    _, x, y = best or (0, (im.width - C) // 2, (im.height - C) // 2)
    return (x, y, x + C, y + C)


sys.path.insert(0, str(REFS.parent / 'tools'))
import filmcheck as fc


def ref_crop(key, size=C):
    # of every reference good for grain, the window with the most blocks flat by filmcheck's own test
    # (the blocks the grain is measured in) and mid-grey; ties go to the flatter one. When no full-size
    # window is mostly flat, a smaller flat one is shown 1:1 in the middle of the tile (never enlarged,
    # which would change the grain)
    best = None
    k = -(-size // fc.BLOCK)
    for m in (m for m in RJ[key] if m['grain_ok']):
        rgb = fc.to_common(fc.crop_borders(fc.load_ref(REFS / 'refs' / key / m['file']))[0])
        g = fc.grain_blocks(rgb)
        H, W = rgb.shape[0] // fc.BLOCK, rgb.shape[1] // fc.BLOCK
        ok = (g['ok'] & (g['tone'] > 70) & (g['tone'] < 190)).reshape(H, W)
        st = g['struct'].reshape(H, W)
        for y in range(0, H - k + 1):
            for x in range(0, W - k + 1):
                sc = (ok[y:y + k, x:x + k].mean(), -np.median(st[y:y + k, x:x + k]))
                if best is None or sc > best[0]:
                    best = (sc, rgb, x * fc.BLOCK, y * fc.BLOCK, m['file'])
    if best is None:
        return Image.new('RGB', (C, C), (60, 60, 60)), 'no even area'
    (frac, _), rgb, x, y, f = best
    if frac < 0.85 and size > 4 * fc.BLOCK:
        return ref_crop(key, size - 2 * fc.BLOCK)
    im = Image.fromarray(np.clip(rgb + 0.5, 0, 255).astype(np.uint8)).crop((x, y, x + size, y + size))
    if size == C:
        return im, f'{Path(f).stem} · {frac:.0%} even'
    tile = Image.new('RGB', (C, C), (40, 38, 36))
    tile.paste(im, ((C - size) // 2, (C - size) // 2))
    return tile, f'{Path(f).stem} · {size} px 1:1'


rows = []
for key, now, after, name in films:
    a = Image.open(F / NOW_DIR / now / f'{frame}.png').convert('RGB')
    b = Image.open(F / VARIANT_DIR / after / f'{frame}.png').convert('RGB')
    h = round(a.height * W / a.width)
    if cx < 0:
        box = flat_box(a)
    else:
        x0, y0 = int(cx * a.width - C / 2), int(cy * a.height - C / 2)
        box = (x0, y0, x0 + C, y0 + C)
    pad = 12
    rw = W + C * 3 + pad * 5
    rh = max(h, C) + 40
    row = Image.new('RGB', (rw, rh), (24, 22, 20))
    d = ImageDraw.Draw(row)
    whole = a.resize((W, h), Image.LANCZOS)
    dw = ImageDraw.Draw(whole)
    s = W / a.width
    dw.rectangle([box[0] * s, box[1] * s, box[2] * s, box[3] * s], outline=(229, 72, 58), width=2)
    row.paste(whole, (pad, 36))
    rc, rf = ref_crop(key)
    row.paste(rc, (pad * 2 + W, 36))
    row.paste(a.crop(box), (pad * 3 + W + C, 36))
    row.paste(b.crop(box), (pad * 4 + W + C * 2, 36))
    d.text((pad, 8), name, fill=(233, 226, 214), font=font)
    d.text((pad * 2 + W, 12), f'Real scan · {rf}', fill=(233, 200, 120), font=small)
    d.text((pad * 3 + W + C, 12), NOW_LABEL, fill=(185, 175, 162), font=small)
    d.text((pad * 4 + W + C * 2, 12), VARIANT_LABEL, fill=(143, 217, 154), font=small)
    rows.append(row)

img = Image.new('RGB', (rows[0].width, sum(r.height for r in rows)), (24, 22, 20))
y = 0
for r in rows:
    img.paste(r, (0, y)); y += r.height
img.save(out, quality=95)
print(out, img.size)
