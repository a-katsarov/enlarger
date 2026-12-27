#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
"""The page on which the owner looks through a film's scans: python3 scans_page.py FILM  (from_folder.py look runs it)

runs/profiles/FILM/scans.html: how close the released grain is to the scans, tone by tone; every scan that counts, with its
grain beside ours at the same tone; every scan that was left out, with the reason. The owner can object to any of them; the
notes stay in the browser and are copied with one button. The page is in Bulgarian, it is only for the owner."""
import html
import json
import re
import subprocess
import sys
from pathlib import Path

import numpy as np
from PIL import Image

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import places as PL                                                        # noqa: E402
from check import colours                                                  # noqa: E402
from common import films, img                                              # noqa: E402
from fingerprint import ZONES, curve, group, total                                # noqa: E402

Image.MAX_IMAGE_PIXELS = None
WHY = (("too small", "твърде малък файл"), ("JPEG took", "JPEG е изял зърното"), ("JPEG blocks", "JPEG квадратчета"), ("smeared", "размазан в една посока"), ("single-pixel", "шум на отделни точки, не зърно (изострен)"),
       ("almost no even place that", "няма равно място с ясен тон"), ("almost no even", "няма равни места"), ("the scanner's own noise", "шумът на скенера скрива филма"), ("a black and white", "черно-бяла снимка на цветен филм"))
BG = lambda w: next((b for a, b in WHY if w.startswith(a)), w)
NAMES = ("почти черно", "тъмно", "средно, по-тъмно", "средно, по-светло", "светло", "почти бяло")
CSS = """body{font:15px/1.45 system-ui,sans-serif;background:#1b1b1b;color:#e8e8e8;margin:0;padding:20px 26px;max-width:1500px}h1{font-size:22px;margin:0 0 4px}h2{font-size:18px;margin:34px 0 8px}
.m{color:#a8a8a8}a{color:#8fc1ff}table{border-collapse:collapse;margin:10px 0}td,th{padding:6px 14px;border-bottom:1px solid #3a3a3a;text-align:right}td:first-child,th:first-child{text-align:left}th{color:#a8a8a8;font-weight:600}
.g{display:grid;grid-template-columns:repeat(auto-fill,minmax(440px,1fr));gap:16px}.s{grid-template-columns:repeat(auto-fill,minmax(250px,1fr))}.c{background:#242424;border-radius:8px;overflow:hidden}.c.x{outline:2px solid #ffb070}
.c>img{width:100%;height:230px;object-fit:contain;background:#111;display:block}.i{padding:10px 12px}.t{display:flex;gap:8px;margin-top:8px}.t figure{margin:0;width:200px}.t img{width:200px;height:200px;image-rendering:pixelated;display:block}
figcaption{font-size:12.5px;color:#a8a8a8;padding-top:3px}label{display:block;margin-top:8px;cursor:pointer}.bar{position:sticky;top:0;background:#1b1b1b;padding:10px 0;z-index:2}button{font:inherit;padding:7px 14px;border-radius:6px;border:1px solid #555;background:#2c2c2c;color:inherit;cursor:pointer}.w{color:#ffb070}"""


def release():
    r = subprocess.run(["git", "-C", str(HERE), "describe", "--tags", "--abbrev=0"], capture_output=True, text=True).stdout.strip()
    return "Enlarger " + (r[1:] if r.startswith("v") else r or "сега")


def tones(white):
    """one tone per zone, inside what our print reaches"""
    return [min((lo + hi) / 2, white - 5) for lo, hi in ZONES]


def ours(film, out, white):
    """our released grain in every tone zone: its strength and size by the scans' own instrument, and a piece of it"""
    from ours import develop, ev_for
    d, R = films()[film], []
    for i, t in enumerate(tones(white)):
        a = np.asarray(develop(d, ev_for(d, t)), np.float32)
        b = np.exp(np.median(PL.measure(np.pad(a, ((60, 60), (60, 60), (0, 0)), mode="reflect"))["L"], 0))
        img(a[50:117, 50:117] - a.reshape(-1, 3).mean(0) + 118).save(out / f"ours_{i}.png")
        R.append((total(b), group(b)[0] / group(b)[1]))
    return R


def page(film, W):
    A, out = W / "assess", W / "scans"
    out.mkdir(exist_ok=True)
    F, R, S = (json.load(open(p)) for p in (A / "files.json", A / "result.json", W / "sources.json"))
    folder, now, name = Path((W / "folder.txt").read_text().strip()) if (W / "folder.txt").exists() else None, release(), films()[film]["name"]
    at = {p.name: p for p in folder.rglob("*")} if folder else {}
    O, esc = ours(film, out, R["print"][1]), html.escape

    def thumb(f):
        t = out / f"{f['id'].strip('#')}.jpg"
        if not t.exists() and f["file"] in at:
            im = Image.open(at[f["file"]])
            im.draft("RGB", (700, 700))
            im.convert("RGB").resize([max(1, round(v * 600 / max(im.size))) for v in im.size], Image.LANCZOS).save(t, quality=85)
        return f"scans/{t.name}" if t.exists() else ""

    def piece(f, w):
        p = A / "tiles" / f"{w['name']}_col.png"
        p = p if p.exists() else A / "tiles" / f"{w['name']}.png"
        t = out / f"{w['name']}.png"
        if p.exists() and not t.exists():
            a = np.asarray(Image.open(p).convert("RGB"), np.float32)
            img(a[66:133, 66:133] - a[66:133, 66:133].reshape(-1, 3).mean(0) + 118).save(t)
        return f"scans/{t.name}" if t.exists() else ""

    def card(f, good):
        s, k = next((v for q, v in S.items() if q in f["file"]), {}), f["id"].strip("#")
        W_ = [w for w in f["windows"] if not w.get("odd")] if good else f["windows"]
        W_ = sorted({w["zone"]: w for w in sorted(W_, key=lambda w: -w.get("uneven", 0))}.values(), key=lambda w: w["zone"])
        T = ""
        for w in W_[:3] if good else W_[len(W_) // 2:][:1]:
            if piece(f, w):
                T += f"<div class=t><figure><img src='{piece(f, w)}'><figcaption>Скан: {NAMES[w['zone']]}</figcaption></figure><figure><img src='scans/ours_{w['zone']}.png'><figcaption>{esc(now)}, същият тон</figcaption></figure></div>"
        meta = " · ".join(x for x in (f"{f['mm']:g} mm" if f.get("mm") else "", f"{f['ppm']:.0f} точки на mm" if f.get("ppm") else "", s.get("scanner") or "") if x)
        link = f"<a href='{esc(s['page'])}' target=_blank>{esc(f['author'][:34])}</a>" if s.get("page") else esc(f["author"][:34])
        n = f"{sum(not w.get('odd') for w in f['windows'])} места за измерване" if good else f"<span class=w>{esc(BG(f['why']))}</span>"
        im = thumb(f)
        return (f"<div class=c id='c{k}'>" + (f"<img loading=lazy src='{im}'>" if im else "") + f"<div class=i><b>{link}</b><div class=m>{esc(meta)}</div><div>{n}</div>{T}"
                f"<label><input type=checkbox data-k='{k}' data-t='{esc(f['author'][:34])} {k}: {'не ми изглежда добре' if good else 'според мен става'}'> {'Не ми изглежда добре' if good else 'Според мен става'}</label></div></div>")

    good, bad = [f for f in F if not f["why"]], [f for f in F if f["why"]]
    good.sort(key=lambda f: -sum(not w.get("odd") for w in f["windows"]))
    bad.sort(key=lambda f: (BG(f["why"]), f["author"].lower()))
    row = lambda t, v: f"<tr><td>{t}</td>" + "".join(f"<td>{x}</td>" for x in v) + "</tr>"
    L = [total(curve(np.array(R["F"]), t, np.array(R["at"]))) for t in tones(R["print"][1])]
    num = lambda v: f"{v:.2f}".replace(".", ",")
    V, C = R["verdict"], colours(film, films()[film], W)
    seen = [float(np.median(list(v.values()))) if v else None for _, _, v in C]
    tint = "" if not C else (row("Скановете, цвят на зърното", (num(v) if v else "няма" for v in seen)) + row(now + ", цвят на зърното", (num(o) for _, o, _ in C))
                             + row("Разлика", (f"{(o / v - 1) * 100:+.0f} %" if v else "" for (_, o, _), v in zip(C, seen))) + row("Автори за цвета", (len(v) for _, _, v in C)))
    enough = "; ".join(f"{b}: {V[k]['areas']} места от {len(V[k]['sources'])} {'автор' if len(V[k]['sources']) == 1 else 'автора'}{'' if V[k]['ok'] else ' <span class=w>(не стигат)</span>'}" for k, b in (("dark", "тъмни"), ("mid", "средни"), ("light", "светли")))
    who = ", ".join(f"{esc(k)} ×{num(v)}" for k, v in sorted(R["voters"].items(), key=lambda q: q[1]))
    doc = f"""<!DOCTYPE html><html lang=bg><meta charset=utf-8><title>{esc(name)}: сканове</title><style>{CSS}</style><h1>{esc(name)}: сканове и сегашното зърно</h1>
<div class=m>{len(F)} файла, {len(good)} минаха проверките, {len(bad)} отпаднаха. {enough}.</div>
<div class=bar><button id=copy>Копирай бележките ми</button> <span id=n class=m></span></div>
<h2>Колко близо е сегашното зърно</h2><table><tr><th></th>{"".join(f"<th>{n}</th>" for n in NAMES)}</tr>{row("Скановете, сила", map(num, L))}{row(now + ", сила", (num(o[0]) for o in O))}
{row("Разлика", (f"{(o[0] / l - 1) * 100:+.0f} %" for o, l in zip(O, L)))}{row("Скановете, едрина", (num(R["size"][str(i)]) for i in range(len(ZONES))))}{row(now + ", едрина", (num(o[1]) for o in O))}{tint}</table>
<div class=m>{"Цвят на зърното: колко силен е цветният шум спрямо шума по яркост; 0 е сиво зърно. " if C else ""}Едрина: по-малко число значи по-едро зърно. Скановете се различават и помежду си. Сила в средните тонове спрямо средата: {who}.</div>
<h2>Минаха проверките ({len(good)})</h2><p class=m>Вляво е зърното в скана, вдясно нашето при същия тон, уголемени 3 пъти, без изравняване на контраста.</p><div class=g>{"".join(card(f, True) for f in good)}</div>
<h2>Отпаднаха ({len(bad)})</h2><p class=m>Ако някой според Вас става, отбележете го и ще го прегледам пак.</p><div class='g s'>{"".join(card(f, False) for f in bad)}</div>
<script>const K='{film}-scans',S=new Set(JSON.parse(localStorage.getItem(K)||'[]')),B=[...document.querySelectorAll('[data-k]')],up=()=>{{document.getElementById('n').textContent=S.size?'Бележки: '+S.size:'';localStorage.setItem(K,JSON.stringify([...S]))}};
B.forEach(b=>{{const c=document.getElementById('c'+b.dataset.k);b.checked=S.has(b.dataset.k);c.classList.toggle('x',b.checked);b.onchange=()=>{{b.checked?S.add(b.dataset.k):S.delete(b.dataset.k);c.classList.toggle('x',b.checked);up()}}}});up();
document.getElementById('copy').onclick=async()=>{{const t='{esc(name)}\\n'+B.filter(b=>b.checked).map(b=>b.dataset.t).join('\\n');try{{await navigator.clipboard.writeText(t);document.getElementById('n').textContent='Копирани: '+S.size}}catch(e){{prompt('Копирайте:',t)}}}}</script></html>"""
    (W / "scans.html").write_text(re.sub(r">\n<", "><", doc))
    return W / "scans.html"


if __name__ == "__main__":
    print(page(sys.argv[1], HERE.parent / "runs" / "profiles" / sys.argv[1]))
