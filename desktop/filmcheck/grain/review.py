#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
"""The review pages of the fingerprint: for each film the sheets <left> | SCAN | FP (the scan in the middle,
every tile labelled, luminance and, for colour films, colour), its page, the index of all films (the
farthest from the scans first) and one long page with every sheet (all.html).

Reads <run>/_grain/<film>_fp_vs_left.json (written by fingerprint.py --render) and the tiles in
<run>/<film>/. Writes <run>/fp-<film>/ (sheets and index.html) and <run>/fp/ (index.html, all.html).
The run folder is common.RUN (MF_GRAIN_RUN).

python3 review.py [film ...]          (no films: every film that has results)
"""
import html
import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

sys.path.insert(0, str(Path(__file__).resolve().parent))
from common import RUN   # noqa: E402

G = RUN / "_grain"
def font(name, size):
    """a font by its file name, wherever the system keeps it (Pillow looks in the system's font
    folders); Pillow's own font if it is not there"""
    try:
        return ImageFont.truetype(name, size)
    except OSError:
        try:
            return ImageFont.load_default(size)
        except TypeError:                     # Pillow before 10.1: one size only
            return ImageFont.load_default()


FONT = font("DejaVuSans-Bold.ttf", 17)
FS = font("DejaVuSans.ttf", 14)
LEFT_EN = {"v5": "OURS · V5 clumps only", "cur": "OURS · current profile"}
LEFT_BG = {"v5": "V5 (бучки)", "cur": "сегашният профил"}
esc = html.escape
band = lambda t: "тъмно" if t < 90 else "средно" if t <= 170 else "светло"
CSS = """body{font:15px/1.45 "DejaVu Sans",system-ui,sans-serif;margin:0;background:#1e1e1e;color:#ddd}.wrap{padding:16px 22px}
h1{font-size:22px}h2{font-size:18px;margin-top:28px}h3{font-size:16px;margin:0 0 4px}section{margin:18px 0 26px}
img{display:block;max-width:none}.n{margin:2px 0 8px;color:#bbb}b{color:#ffb070}.intro{max-width:1100px;color:#ccc}
table{border-collapse:collapse;margin:4px 0 10px}td,th{padding:4px 10px;border-bottom:1px solid #333;text-align:right}
td.l,th.l{text-align:left}a{color:#8ab4ff}section.film{border-top:2px solid #444;padding-top:18px;margin-top:34px}
nav{columns:4;column-gap:24px;font-size:14px;margin:10px 0 20px}nav a{display:block}"""


def okc(c):
    return sum(1 for q in c["f"].values() if q["ok"]), sum(1 for q in c["f"].values() if q["ok"] is not None)


def rows_of(k):
    return json.load(open(G / f"{k}_fp_vs_left.json"))


def sheets(k):
    """one sheet per window: left | SCAN | FP, colour below for colour films"""
    rows = rows_of(k)
    colour = (RUN / k / f"{rows[0]['name']}_fp_col444.png").exists()
    d = RUN / f"fp-{k}"
    d.mkdir(exist_ok=True)
    W = 300
    for r in rows:
        nm = r["name"]
        nrow = 2 if colour else 1
        im = Image.new("RGB", (3 * (W + 10) + 10, nrow * (W + 50) + 40), (30, 30, 30))
        dr = ImageDraw.Draw(im)
        dr.text((10, 8), f"{k} · {nm} · tone {r['tone']:.0f} · scan #{r['scan']}{'' if r['ref'] else ' (excluded scan)'}",
                font=FONT, fill=(255, 220, 120))
        for row, kd in enumerate(("lum", "col")[:nrow]):
            y = 40 + row * (W + 50)
            for j, side in enumerate(("left", "scan", "fp")):
                x = 10 + j * (W + 10)
                if side == "scan":
                    p = RUN / k / (f"{nm}_scan_lum.jpg" if kd == "lum" else f"{nm}_scan_col444.png")
                    if not p.exists():
                        p = RUN / k / f"{nm}_scan_col.jpg"
                    lab, col, sub = "SCAN (reference)", (120, 170, 255), ""
                else:
                    t = r["left_tag"] if side == "left" else "fp"
                    p = RUN / k / (f"{nm}_{t}_lum.jpg" if kd == "lum" else f"{nm}_{t}_col444.png")
                    lab = LEFT_EN.get(r["left_tag"], r["left_tag"]) if side == "left" else "OURS · FP fingerprint"
                    a, n = okc(r[side])
                    col, sub = (255, 170, 90), f"D {r[side]['D']:.0f} % · {a}/{n} ok · spectrum {r[side]['f']['sshape']['dev']:.2f}"
                if p.exists():
                    t_ = Image.open(p).convert("RGB")
                    t_ = t_.crop((0, 0, min(W, t_.width), min(W, t_.height)))
                    o = (W - t_.width) // 2                      # a smaller window sits centred, at 1:1
                    im.paste(t_, (x + o, y + o))
                    if t_.width < W and kd == "lum":
                        dr.text((x + 4, y + 4), f"{t_.width} px window", font=FS, fill=(200, 200, 200))
                dr.text((x, y + W + 4), lab, font=FS, fill=col)
                if sub and kd == "lum":
                    dr.text((x, y + W + 22), sub, font=FS, fill=(200, 200, 200))
        im.save(d / f"{k}_left_scan_fp_{nm}.png")
    return len(rows)


def blocks(k, prefix=""):
    rows = rows_of(k)
    left = LEFT_BG.get(rows[0]["left_tag"], rows[0]["left_tag"])

    def one(r):
        a, b = okc(r["left"]), okc(r["fp"])
        return (f"<section><h3>Тон {r['tone']:.0f} · {esc(r['name'])} · скан #{r['scan']}</h3>"
                f"<p class=n>{esc(left)}: D {r['left']['D']:.0f} %, в прага {a[0]}/{a[1]}, форма на спектъра "
                f"{r['left']['f']['sshape']['dev']:.2f} &nbsp;·&nbsp; <b>FP: D {r['fp']['D']:.0f} %, в прага {b[0]}/{b[1]}, "
                f"форма на спектъра {r['fp']['f']['sshape']['dev']:.2f}</b></p>"
                f"<img src='{prefix}{k}_left_scan_fp_{r['name']}.png' loading=lazy alt='{esc(left)} | СКАН | FP, {esc(r['name'])}'></section>")

    good = sorted([r for r in rows if r["ref"]], key=lambda r: r["tone"])
    bad = sorted([r for r in rows if not r["ref"]], key=lambda r: r["tone"])
    return left, (f"<h2>Годни сканове, по тон</h2>{''.join(one(r) for r in good)}"
                  + (f"<h2>Изключени сканове (само за сведение)</h2><p class=intro>Тези сканове не минаха проверката на "
                     f"качеството и не участват в нищо.</p>{''.join(one(r) for r in bad)}" if bad else ""))


def film_page(k):
    left, body = blocks(k)
    page = (f"<!DOCTYPE html><html lang=bg><head><meta charset=utf-8><title>{esc(k)}: отпечатък на зърното</title><style>{CSS}</style>"
            f"</head><body><div class=wrap><p><a href='../fp/'>← всички филми</a></p><h1>{esc(k)}: отпечатък на зърното срещу скана</h1>"
            f"<p class=intro>Всеки ред: <b>НАШЕТО · {esc(left)}</b> | <span style='color:#8ab4ff'>СКАН (еталон)</span> | <b>НАШЕТО · FP</b> "
            f"(отпечатък: спектърът по ленти и разпределението на стойностите, измерени от годните сканове), 1:1, 11,7 µm на пиксел. "
            f"D е отклонението по 21 фактора, „в прага“ е колко от тях съвпадат.</p>{body}</div></body></html>")
    (RUN / f"fp-{k}" / "index.html").write_text(page)


def summary(k):
    rows = [r for r in rows_of(k) if r["ref"]]
    cells = []
    for b in ("тъмно", "средно", "светло"):
        X = [r for r in rows if band(r["tone"]) == b]
        if not X:
            cells.append("<td>—</td><td>—</td>")
            continue
        m = lambda s: (np.median([r[s]["D"] for r in X]), np.median([okc(r[s])[0] for r in X]), np.median([okc(r[s])[1] for r in X]))
        a, f = m("left"), m("fp")
        cells.append(f"<td>{a[0]:.0f} % → <b>{f[0]:.0f} %</b></td><td>{a[1]:.0f} → <b>{f[1]:.0f}</b>/{f[2]:.0f}</td>")
    return float(np.median([r["fp"]["D"] for r in rows])) if rows else 0.0, rows[0]["left_tag"] if rows else "", "".join(cells)


HEAD = ("<tr><th class=l>Филм</th><th class=l>преди</th><th>тъмно D</th><th>в прага</th><th>средно D</th><th>в прага</th>"
        "<th>светло D</th><th>в прага</th></tr>")


def index_and_all():
    films = []
    for p in G.glob("*_fp_vs_left.json"):
        k = p.name[:-len("_fp_vs_left.json")]
        if any(r["ref"] for r in rows_of(k)):
            films.append((k, *summary(k)))
    films.sort(key=lambda x: -x[1])                                     # the farthest from the scans first
    line = lambda k, lt, cells, href: (f"<tr><td class=l><a href='{href}'>{esc(k)}</a></td><td class=l>{esc(LEFT_BG.get(lt, ''))}</td>"
                                       f"{cells}</tr>")
    (RUN / "fp").mkdir(exist_ok=True)
    (RUN / "fp" / "index.html").write_text(
        f"<!DOCTYPE html><html lang=bg><head><meta charset=utf-8><title>Отпечатък на зърното</title><style>{CSS}</style></head>"
        f"<body><div class=wrap><h1>Отпечатък на зърното: филмите</h1><p class=intro>Преди → с отпечатъка (FP), медиана по "
        f"прозорците от годни сканове. Най-отдалечените от скановете са най-горе. <a href='all.html'>Всички листове на една страница</a>.</p>"
        f"<table>{HEAD}{''.join(line(k, lt, c, f'../fp-{k}/') for k, _, lt, c in films)}</table></div></body></html>")
    nav, out = [], []
    for i, (k, _, lt, c) in enumerate(films, 1):
        _, body = blocks(k, prefix=f"../fp-{k}/")
        nav.append(f"<a href='#{k}'>{i}. {esc(k)}</a>")
        out.append(f"<section class=film id='{k}'><h2>{i}. {esc(k)} <a href='#top' style='font-size:13px'>↑ горе</a></h2>"
                   f"<table>{HEAD}{line(k, lt, c, f'../fp-{k}/')}</table>{body.replace('<h2>', '<h3>').replace('</h2>', '</h3>')}</section>")
    (RUN / "fp" / "all.html").write_text(
        f"<!DOCTYPE html><html lang=bg><head><meta charset=utf-8><title>Зърното: всички филми, отпечатък</title><style>{CSS}</style></head>"
        f"<body><div class=wrap id=top><h1>Всички филми: сегашният профил | СКАН | отпечатък (FP)</h1>"
        f"<p class=intro>Във всеки лист сканът е в средата, горе е яркостта, долу е цветът. D е отклонението от скана: по-малко "
        f"значи по-близо. Филмите са подредени от най-далечния до най-близкия, а пробите от тъмно към светло. Изключените сканове "
        f"са в края на всеки филм.</p><nav>{''.join(nav)}</nav>{''.join(out)}</div></body></html>")
    return len(films)


if __name__ == "__main__":
    ks = sys.argv[1:] or sorted(p.name[:-len("_fp_vs_left.json")] for p in G.glob("*_fp_vs_left.json"))
    for k in ks:
        n = sheets(k)
        film_page(k)
        print(f"REVIEW {k}: {n} sheets")
    print(f"REVIEW index and all.html: {index_and_all()} films")
