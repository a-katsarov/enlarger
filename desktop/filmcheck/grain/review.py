#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
"""The review pages of the fingerprint: for each film the sheets <left> | SCAN | FP (the scan in the middle,
every tile labelled, luminance and, for colour films, colour), its page, the index of all films (the
farthest from the scans first) and one long page with every sheet (all.html).

Reads <run>/_grain/<film>_fp_vs_left.json (written by fingerprint.py --render) and the tiles in
<run>/<film>/. Writes <run>/fp-<film>/ (sheets and index.html) and <run>/fp/ (index.html, all.html).
The run folder is common.RUN (MF_GRAIN_RUN).

Our two columns are called by the Enlarger versions that have that grain (the release tags in Git are compared with
it), and "проба" when no release has it yet; the scan by its photographer.

python3 review.py [film ...]          (no films: every film that has results)
"""
import html
import json
import subprocess
import sys
from functools import lru_cache
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

sys.path.insert(0, str(Path(__file__).resolve().parent))
from common import REGISTRY, REPO, RUN, SIDE, films   # noqa: E402
from fingerprint import written   # noqa: E402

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
GRAIN = ("grain", "grain_tone_gain", "grain_fp")
esc = html.escape
band = lambda t: "тъмно" if t < 90 else "средно" if t <= 170 else "светло"
CSS = """body{font:15px/1.45 "DejaVu Sans",system-ui,sans-serif;margin:0;background:#1e1e1e;color:#ddd}.wrap{padding:16px 22px}
h1{font-size:22px}h2{font-size:18px;margin-top:28px}h3{font-size:16px;margin:0 0 4px}section{margin:18px 0 26px}
img{display:block;max-width:none}.n{margin:2px 0 8px;color:#bbb}b{color:#ffb070}.intro{max-width:1100px;color:#ccc}
table{border-collapse:collapse;margin:4px 0 10px}td,th{padding:4px 10px;border-bottom:1px solid #333;text-align:right}
td.l,th.l{text-align:left}a{color:#8ab4ff}section.film{border-top:2px solid #444;padding-top:18px;margin-top:34px}
nav{columns:4;column-gap:24px;font-size:14px;margin:10px 0 20px}nav a{display:block}"""


@lru_cache(None)
def releases():
    """[(version, {film: its grain})] of every release tag that has the films' file, the oldest first"""
    git = lambda *a: subprocess.run(["git", "-C", str(REPO), *a], capture_output=True, text=True).stdout
    out = []
    for t in git("tag", "--list", "v*", "--sort=v:refname").split():
        try:
            out.append((t[1:], {f["key"]: {x: f.get(x) for x in GRAIN} for f in json.loads(git("show", f"{t}:core/data/films.json"))["films"]}))
        except json.JSONDecodeError:                # an older tag, with the file elsewhere
            pass
    return out


def version(k, grain, else_):
    """"Enlarger 0.3.7", or "Enlarger 0.3.5–0.3.6" when several releases in a row have this grain"""
    v = [n for n, f in releases() if grain is not None and f.get(k) == grain]
    return else_ if not v else f"Enlarger {v[0]}" + (f"–{v[-1]}" if len(v) > 1 else "")


@lru_cache(None)
def names(k):
    """the headings of our two columns"""
    p, q = G / "fp" / f"{k}.left.json", G / "fp" / f"{k}.cal.json"
    tag = rows_of(k)[0]["left_tag"]
    left = version(k, json.load(open(p)) if p.exists() else None, "Enlarger преди пробата") if tag == "cur" else f"проба {tag}"
    return left, version(k, written(json.load(open(q))["settings"]) if q.exists() else None, "Проба, още не е издадена")


@lru_cache(None)
def scan_name(k, i):
    """the photographer, or the scan's number when only an account's id is on record"""
    a = next((s.get("author") or "" for s in json.load(open(REGISTRY))["films"][k]["scans"] if s["idx"] == i), "")
    return f"Скан: {a}" if len(a) > 1 and "@" not in a else f"Скан № {i}"


@lru_cache(None)
def title(k):
    return next((f"{f['brand'].capitalize()} {f['name']}" for f in films().values() if f["key"] == k), k)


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
        dr.text((10, 8), f"{title(k)} · тон {r['tone']:.0f}{'' if r['ref'] else ' (изключен скан)'}",
                font=FONT, fill=(255, 220, 120))
        for row, kd in enumerate(("lum", "col")[:nrow]):
            y = 40 + row * (W + 50)
            for j, side in enumerate(("left", "scan", "fp")):
                x = 10 + j * (W + 10)
                if side == "scan":
                    p = RUN / k / (f"{nm}_scan_lum.jpg" if kd == "lum" else f"{nm}_scan_col444.png")
                    if not p.exists():
                        p = RUN / k / f"{nm}_scan_col.jpg"
                    lab, col, sub = scan_name(k, r["scan"]), (120, 170, 255), "истински филм"
                else:
                    t = r["left_tag"] if side == "left" else "fp"
                    p = RUN / k / (f"{nm}_{t}_lum.jpg" if kd == "lum" else f"{nm}_{t}_col444.png")
                    lab = names(k)[side == "fp"]
                    a, n = okc(r[side])
                    col, sub = (255, 170, 90), f"отклонение {r[side]['D']:.0f} % · съвпадат {a} от {n}"
                if p.exists():
                    t_ = Image.open(p).convert("RGB")
                    t_ = t_.crop((0, 0, min(W, t_.width), min(W, t_.height)))
                    o = (W - t_.width) // 2                      # a smaller window sits centred, at 1:1
                    im.paste(t_, (x + o, y + o))
                    if t_.width < W and kd == "lum":
                        dr.text((x + 4, y + 4), f"{t_.width * 36 / SIDE:.1f} mm от филма".replace(".", ","), font=FS, fill=(200, 200, 200))
                dr.text((x, y + W + 4), lab, font=FS, fill=col)
                if sub and kd == "lum":
                    dr.text((x, y + W + 22), sub, font=FS, fill=(200, 200, 200))
        im.save(d / f"{k}_left_scan_fp_{nm}.png")
    return len(rows)


def blocks(k, prefix=""):
    rows = rows_of(k)
    left, right = names(k)

    def one(r):
        a, b = okc(r["left"]), okc(r["fp"])
        return (f"<section><h3 title='{esc(r['name'])}'>Тон {r['tone']:.0f} · {esc(scan_name(k, r['scan']))}</h3>"
                f"<p class=n>{esc(left)}: отклонение {r['left']['D']:.0f} %, съвпадат {a[0]} от {a[1]} &nbsp;·&nbsp; "
                f"<b>{esc(right)}: отклонение {r['fp']['D']:.0f} %, съвпадат {b[0]} от {b[1]}</b></p>"
                f"<img src='{prefix}{k}_left_scan_fp_{r['name']}.png' loading=lazy alt='{esc(left)} | {esc(scan_name(k, r['scan']))} | {esc(right)}'></section>")

    good = sorted([r for r in rows if r["ref"]], key=lambda r: r["tone"])
    bad = sorted([r for r in rows if not r["ref"]], key=lambda r: r["tone"])
    return left, (f"<h2>Годни сканове, по тон</h2>{''.join(one(r) for r in good)}"
                  + (f"<h2>Изключени сканове (само за сведение)</h2><p class=intro>Тези сканове не минаха проверката на "
                     f"качеството и не участват в нищо.</p>{''.join(one(r) for r in bad)}" if bad else ""))


def film_page(k):
    left, body = blocks(k)
    right = names(k)[1]
    page = (f"<!DOCTYPE html><html lang=bg><head><meta charset=utf-8><title>{esc(title(k))}: зърното срещу скана</title><style>{CSS}</style>"
            f"</head><body><div class=wrap><p><a href='../fp/'>← всички филми</a></p><h1>{esc(title(k))}: зърното срещу скана</h1>"
            f"<p class=intro>Отляво надясно: <b>{esc(left)}</b> | <span style='color:#8ab4ff'>скан на истински филм</span> | "
            f"<b>{esc(right)}</b>. Горе е яркостта, долу е цветът. Всичко е в един мащаб: 85 px на mm от филма, така че 300 px са "
            f"3,5 mm. Отклонението е по 21 мерки: по-малко значи по-близо до скана.</p>{body}</div></body></html>")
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


HEAD = ("<tr><th class=l>Филм</th><th class=l>версии</th><th>тъмно, отклонение</th><th>съвпадат</th><th>средно, отклонение</th><th>съвпадат</th>"
        "<th>светло, отклонение</th><th>съвпадат</th></tr>")


def index_and_all():
    films = []
    for p in G.glob("*_fp_vs_left.json"):
        k = p.name[:-len("_fp_vs_left.json")]
        if any(r["ref"] for r in rows_of(k)):
            films.append((k, *summary(k)))
    films.sort(key=lambda x: -x[1])                                     # the farthest from the scans first
    line = lambda k, lt, cells, href: (f"<tr><td class=l><a href='{href}'>{esc(k)}</a></td><td class=l>{esc(' → '.join(names(k)))}</td>"
                                       f"{cells}</tr>")
    (RUN / "fp").mkdir(exist_ok=True)
    (RUN / "fp" / "index.html").write_text(
        f"<!DOCTYPE html><html lang=bg><head><meta charset=utf-8><title>Отпечатък на зърното</title><style>{CSS}</style></head>"
        f"<body><div class=wrap><h1>Отпечатък на зърното: филмите</h1><p class=intro>Предишното зърно → новото, медиана по "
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
        f"<body><div class=wrap id=top><h1>Всички филми: предишното зърно | скан | новото</h1>"
        f"<p class=intro>Във всеки лист сканът е в средата, горе е яркостта, долу е цветът. Отклонението е от скана: по-малко "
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
