#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov
"""The grain alone, in even patches from dark to light: the accepted scans beside our versions, one scale, one contrast.
python3 patches_page.py FILM --version "Сега=films.json" --version "0.4.0=git:v0.4.0" --version "Проба=PATH/trial.json"
runs/profiles/FILM/patches.html. Under each patch its size in micrometres of film and its strength against the photographers'
common curve (spectrum.py). In Bulgarian, only for the owner."""
import argparse
import html
import json
import subprocess
import sys
from pathlib import Path

import numpy as np
from PIL import Image

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import spectrum as SP                                                       # noqa: E402
from common import LUMA, REPO, films, load_scan                             # noqa: E402
from ours import develop, ev_for                                            # noqa: E402

ROWS = ((20, "почти черно"), (30, "тъмно"), (75, "тъмно, към средното"), (107, "средно"), (152, "средно, към светлото"), (179, "светло"), (212, "почти бяло"))
PX = 128                                        # 1.5 mm of film
num = lambda v, n=1: f"{v:.{n}f}".replace(".", ",")


def version(film, what):
    if what == "films.json":
        return films()[film]
    if what.startswith("git:"):
        j = json.loads(subprocess.run(["git", "-C", str(REPO), "show", f"{what[4:]}:core/data/films.json"], capture_output=True, text=True, check=True).stdout)
        return next(x for x in (j if isinstance(j, list) else j["films"]) if x["key"] == film)
    t = json.load(open(what))
    return dict({k: v for k, v in films()[film].items() if not k.startswith("grain")}, **t["settings"], **t.get("film", {}))


def main(film, versions, W):
    out = W / "patches"
    out.mkdir(exist_ok=True)
    F = [f for f in json.load(open(W / "assess" / "files.json")) if not f["why"]]
    black, white = json.load(open(W / "assess" / "result.json"))["print"]
    curve = W / "run" / "_grain" / "fp" / f"{film}.curve.json"
    share = json.loads(curve.read_text()).get("share") if curve.exists() else None
    disk = {p.name: p for p in Path((W / "folder.txt").read_text().strip()).rglob("*") if p.is_file()}
    goal = dict(zip([t for t, _ in ROWS], SP.target(W, [t for t, _ in ROWS], share)))
    authors = {}
    counted = {a for a, q in SP.of_scans(W)[0].items() if set(q) & set(SP.together(SP.of_scans(W)[0])[0])}
    for f in F:
        if f["author"] in counted:
            authors.setdefault(f["author"], []).append(f)

    def save(a, name, t):                       # its own mean colour goes to grey: only the grain is left
        c = [(n - PX) // 2 for n in a.shape[:2]]
        q = a[c[0]:c[0] + PX, c[1]:c[1] + PX]
        Image.fromarray(np.clip(np.floor(q - q.reshape(-1, 3).mean(0) + t + .5), 0, 255).astype(np.uint8)).save(out / f"{name}.png")
        return f"patches/{name}.png"

    def says(P, t, at=None):
        want = goal[t] if at is None else SP.target(W, [at], share)[0]      # a scan's place against the curve at its own tone
        A = np.sqrt(np.maximum(P, 1e-9))
        k = ~np.isnan(A)
        full = np.where(k, A, want * SP.level(A) / SP.level(want))
        return f"{num(SP.size_um(full))} µm · сила ×{num(float(SP.level(A) / SP.level(want)), 2)}"

    rows, keep = [], {}
    for t, name in ROWS:
        cells = []
        for a, fs in authors.items():
            W_ = [(abs(w["tone"] - t), f, w) for f in fs for w in f["windows"] if w.get("odd") in (None, "", "no real black or white in the picture", "no even mid tone in the picture") and not (t < 25 and w.get("unknown"))]      # without a real black in the picture nobody knows how near the black it is
            far = 6 if t < 40 else 10 if t > 200 else 14
            if not W_ or min(W_, key=lambda q: q[0])[0] > far:
                continue
            _, f, w = min(W_, key=lambda q: q[0])
            if f["file"] not in keep:
                keep[f["file"]] = (*load_scan(disk[f["file"]], float(f["mm"])), Image.open(disk[f["file"]]).convert("RGB"))
            a_, info, im = keep[f["file"]]
            lo, hi = (f.get("black") if f.get("black") is not None else 0.0), (f.get("white") if f.get("white") is not None else 250.0)
            z, k = (white - black) / (hi - lo), info["scale"]
            x, y, n = info["box"][2] + w["x"] * k, info["box"][0] + w["y"] * k, w["size"] * k
            P = SP.power(np.asarray(im.crop([round(v) for v in (x, y, x + n, y + n)]), np.float32) @ LUMA * z, SP.PPM * k)
            cells.append(("s", f"Скан: {a}", save(a_[w["y"]:w["y"] + w["size"], w["x"]:w["x"] + w["size"]] * z, f"{w['name']}", t), says(P, t, w["tone"])))
        for v, (label, d) in enumerate(versions):
            bare = dict({q: r for q, r in d.items() if not q.startswith("grain")}, grain=0.0)
            ev = ev_for(bare, t)
            P = [SP.power(*(lambda b, p: (b @ LUMA, p))(*develop(q, ev, native=True))) for q in (d, bare)]
            cells.append((f"v{min(v, 1)}", label, save(develop(d, ev), f"ours{v}_{t}", t), says(np.maximum(P[0] - P[1], 1e-9), t)))
        rows.append(f"<h2>{name} <small>тон {t}</small></h2><div class=r>" + "".join(f"<figure class={c}><img src='{p}?{(out / Path(p).name).stat().st_mtime_ns}'><figcaption><b>{html.escape(n)}</b><br>{s}</figcaption></figure>" for c, n, p, s in sorted(cells, key=lambda q: (q[0] == "s", q[0]))) + "</div>")
        print(t, [(n, s) for _, n, _, s in cells], flush=True)
    title = films()[film]["name"]
    (W / "patches.html").write_text(f"""<!DOCTYPE html><html lang=bg><meta charset=utf-8><title>{title}: пачове</title><style>:root{{color-scheme:dark}}body{{font:15px/1.4 system-ui,sans-serif;background:#1b1b1b;color:#e8e8e8;margin:0;padding:16px 22px}}
h1{{font-size:20px;margin:0 0 4px}}h2{{font-size:16px;margin:20px 0 8px}}small,.m{{color:#a8a8a8;font-weight:400}}a{{color:#8fc1ff}}.r{{display:flex;gap:10px;overflow-x:auto;padding-bottom:8px}}figure{{margin:0;flex:none}}img{{width:{PX * 2}px;height:{PX * 2}px;image-rendering:pixelated;display:block}}
body.x3 img{{width:{PX * 3}px;height:{PX * 3}px}}figcaption{{font-size:13px;color:#a8a8a8;padding-top:4px}}figcaption b{{color:#8fc1ff}}.v0 b{{color:#8fe08f}}.v1 b{{color:#ffb070}}.v0 img{{outline:2px solid #8fe08f}}button{{font:inherit;padding:4px 11px;border-radius:6px;border:1px solid #555;background:#2c2c2c;color:inherit;cursor:pointer}}</style>
<h1>{title}: зърното по тонове</h1><p class=m>Всеки пач е 1,5 mm от филма, в един мащаб и с еднакъв контраст, а цветът на самата снимка е махнат. Сила ×1,00 е общата крива на скановете, едрината ѝ е {num(SP.size_um(goal[107]))} µm. Отделните сканове се различават помежду си. <a href=pair.html>Снимките със зум</a> <button onclick="document.body.classList.toggle('x3')">По-едро</button></p>{''.join(rows)}</html>""")
    print(W / "patches.html")


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("film")
    ap.add_argument("--version", action="append", required=True, help="LABEL=films.json, git:TAG or a trial.json; the first is the one in question")
    a = ap.parse_args()
    main(a.film, [(n, version(a.film, p)) for n, p in (v.split("=", 1) for v in a.version)], HERE.parent / "runs" / "profiles" / a.film)
