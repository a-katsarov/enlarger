#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
"""A film's grain from a folder of scans, the same way for every film, in three steps:

  python3 from_folder.py look   FILM FOLDER    are the scans enough? (assess.py, every tone)
  python3 from_folder.py try    FILM [--strength 0.85]   calibrates the grain on them and builds the comparison page
  python3 from_folder.py accept FILM           writes it: registry.json, films.json, status.md, the scans' own copies

`look` and `try` write only into desktop/filmcheck/runs/profiles/FILM/. `accept` is run only after the owner has seen the
comparison and said yes; it keeps the files as they were in profiles/FILM/before/.

sources.json in that folder says who made each scan, with what and on which film format. `look` fills it from what was
collected from Flickr (runs/*/data/photos.json) and from the picture's proportions; correct it by hand where it
says "guessed", and run `look` again.
"""
import argparse
import html
import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[2]
RUNS = REPO / "desktop" / "filmcheck" / "runs"
ap = argparse.ArgumentParser()
ap.add_argument("step", choices=("look", "try", "accept"))
ap.add_argument("film")
ap.add_argument("folder", type=Path, nargs="?")
ap.add_argument("--strength", type=float, default=1.0, help="try: the grain this much stronger or weaker than the scans say (0.85 = 15 %% weaker)")
a = ap.parse_args()
W = RUNS / "profiles" / a.film
A, R, TRIAL, SRC = W / "assess", W / "run", W / "registry.json", W / "sources.json"
os.environ["MF_GRAIN_RUN"] = str(R)
if a.step == "try":
    os.environ["MF_GRAIN_REGISTRY"] = str(TRIAL)
    (W / "released.json").write_bytes(subprocess.check_output(["git", "-C", str(REPO), "show", "HEAD:core/data/films.json"]))
    os.environ["MF_GRAIN_FILMS"] = str(W / "released.json")      # "now" is what is released, also when a trial was accepted since

import numpy as np                                                                                       # noqa: E402
from PIL import Image                                                                                    # noqa: E402

sys.path.insert(0, str(HERE))
import check as CH                                                                                       # noqa: E402
import assess as AS                                                                                      # noqa: E402
import places as PL                                                                                      # noqa: E402
from common import REFS, STATUS_MD, films, source_of                                                     # noqa: E402

Image.MAX_IMAGE_PIXELS = None
REAL = HERE / "registry.json"
FILMS = REPO / "core" / "data" / "films.json"
FORMAT = {36: "35mm", 56: "6x6", 65: "xpan", 70: "6x7", 84: "6x9", 127: "4x5"}
PER = 3                                          # areas of one source per tone zone


def base():
    """the newest run with the results of all films: what status.md is made from"""
    return max((d for d in RUNS.glob("2*/") if len(list((d / "_grain").glob("*_fp_vs_left.json"))) >= 40), key=lambda d: d.name)


# ------------------------------------------------------------------ look

def sources(folder):
    """who made each file; what is on record stays"""
    src = json.load(open(SRC)) if SRC.exists() else {}
    known = {}
    for p in sorted(RUNS.glob("*/data/photos.json")):
        known.update(json.load(open(p)))
    try:
        sys.path.insert(0, str(next(RUNS.glob("*/tools/rules.py")).parent))
        import rules
    except StopIteration:
        rules = None
    ours = {s["file"]: s for s in json.load(open(REAL))["films"].get(a.film, {"scans": []})["scans"]}
    for p in sorted(q for q in folder.rglob("*") if q.suffix.lower() in AS.EXT and q.parent.name != "Anomalies"):
        i = p.stem.split("_")[0]
        if i in src:
            continue
        if p.name in ours:                       # already in the registry: the same source, not a new one
            s = ours[p.name]
            src[i] = dict(author=s.get("author") or f"#{s['idx']}", mm=s.get("mm") or 36, scanner=s.get("scanner") or "", page=s.get("page") or "", notes=["already registered"], format_from="registry")
            continue
        w, h = Image.open(p).size
        q = max(w, h) / min(w, h)
        shape = 65 if q > 2 else 36 if q > 1.4 else 56 if q > 1.29 else 70 if q > 1.12 else 56
        d, r = known.get(i), None
        if d and rules:
            r = rules.judge(a.film, d)
        said = {"35 mm": 36, "XPan": 65, "6x4,5": 56, "6x6": 56, "6x7": 70, "6x9": 84, "4x5": 127}.get((r or {}).get("fm"))
        roll = (r or {}).get("fm") == "120"
        mm = said or (84 if roll and shape == 36 else shape)
        src[i] = dict(author=(r or {}).get("a") or p.stem, mm=mm, scanner=(r or {}).get("sc") or "", page=(r or {}).get("u") or "",
                      developer=(r or {}).get("dv") or "", notes=(r or {}).get("n") or [], format_from="description" if said else "guessed from the proportions")
    json.dump(src, open(SRC, "w"), indent=1, ensure_ascii=False)
    less = [p.name for p in folder.rglob("*") if p.parent.name != "Anomalies" and re.search(r"_[0-9a-f]{6,}_(\dk|[bchkl])\.jpg$", p.name)]
    if less:
        print("not the original files, Flickr made them smaller (an original ends in _o):", ", ".join(less))
    for i, s in src.items():
        print(f"{i:>12s} {s['author'][:26]:26s} {s['mm']:>3} mm ({s.get('format_from', 'by hand')}) {s.get('scanner', '')} {s.get('developer', '')} {'; '.join(s.get('notes', []))}")
    print()
    return src


# ------------------------------------------------------------------ try

def prepare():
    """the trial's registry, tiles and solved curve from what `look` found"""
    reg = json.load(open(REAL))
    F = reg["films"].setdefault(a.film, {"scans": [], "windows": []})
    res, files, src = json.load(open(A / "result.json")), json.load(open(A / "files.json")), json.load(open(SRC))
    shutil.rmtree(R / a.film, ignore_errors=True)
    (R / a.film).mkdir(parents=True)
    (R / "_grain" / "fp").mkdir(parents=True, exist_ok=True)
    shutil.copy(base() / "_grain" / "floors.json", R / "_grain")
    c, ref, per = {}, [], {}
    keep = {int(f["id"][1:]) for f in files if f["registered"] and not f["why"]}
    F["scans"] = list({s["idx"]: s for s in F["scans"]}.values())
    for s in F["scans"]:                         # on record, but not grain by the same check
        if s["idx"] not in keep and s["file"] not in {f["file"] for f in files if not f["why"]} and (s.get("quality") or {}).get("pass", True):
            s["quality"] = {**(s.get("quality") or {}), "pass": False, "why": [next((f["why"] for f in files if f["id"] == f"#{s['idx']}"), "not film grain by the check of assess.py")]}
    old = {s["file"]: s for s in F["scans"]}
    F["windows"] = [w for w in F["windows"] if w["scan"] in keep or not w["use"]]
    idx = max([s["idx"] for s in F["scans"]], default=-1)
    for f in files:
        k, C = AS.key(f), np.array(res["C"][f["id"]]) if f["id"] in res["C"] else None
        if f["registered"] and "tile" in (f["windows"] or [{}])[0]:      # its tiles are all there is of it
            for w in [w for w in f["windows"] if not w.get("odd", f["why"])]:      # a file left out has no verdict on its areas
                shutil.copy(w["tile"], R / a.film)
                for q in Path(w["tile"]).parent.glob(f"{w['name']}_scan_col*"):
                    shutil.copy(q, R / a.film)
                c[w["name"]] = PL.constant(C, 0, 0).tolist()
                ref += [w["name"]] * (f["id"] in res["ref"])
            continue
        if f["file"] in old:
            i = old[f["file"]]["idx"]
            old[f["file"]]["quality"] = {"pass": not f["why"], "why": [f["why"]] if f["why"] else []}
            F["windows"] = [w for w in F["windows"] if w["scan"] != i]
        else:
            idx += 1
            i, s = idx, next((v for q, v in src.items() if q in f["file"]), {})
            F["scans"].append(dict(idx=i, file=f["file"], format=FORMAT.get(int(f["mm"]), f"{f['mm']:g} mm"), mm=f["mm"], author=f["author"], scanner=s.get("scanner") or "",
                                   source=s.get("page") or "", page=s.get("page") or "", licence=None, contributed=True, usable=not f["why"], notes="; ".join(s.get("notes") or []),
                                   quality={"pass": not f["why"], "why": [f["why"]] if f["why"] else []}))
        if f["why"]:
            continue
        for z in range(len(AS.ZONES)):               # the most even areas of the source in this tone zone
            best = [q[1:] for q in sorted((n, *q) for g in files if AS.key(g) == k and not g["why"] for n, q in enumerate(sorted(
                (w["uneven"], g["id"], w["name"]) for w in g["windows"] if w["zone"] == z and "uneven" in w and not w["odd"])))[:PER]]      # from different frames first
            for w in [w for w in f["windows"] if (w.get("uneven"), f["id"], w["name"]) in best]:
                per[(k, z)] = per.get((k, z), 0) + 1
                n = f"{a.film}_{i}_x{w['x']}_y{w['y']}"
                Image.open(A / "tiles" / f"{w['name']}.png").convert("RGB").save(R / a.film / f"{n}_scan_lum.jpg", quality=95)
                if f.get("colour_ok") and (A / "tiles" / f"{w['name']}_col.png").exists():      # a smoothed or half-size colour says nothing about the colour of the grain
                    shutil.copy(A / "tiles" / f"{w['name']}_col.png", R / a.film / f"{n}_scan_col444.png")
                c[n] = PL.constant(C, w["fx"], w["fy"]).tolist()
                ref += [n] * (f["id"] in res["ref"])
                F["windows"].append(dict(name=n, scan=i, x=w["x"], y=w["y"], size=w["size"], tone=round(w["tone"], 1), use=True, why="even at every place", origin="places"))
    who = CH.photographers(Path((W / "folder.txt").read_text().strip()), src, W / "check")[0]
    b, w = res["print"]
    skew = [(b + x * (w - b), v) for x, v in CH.middle(who, "skew")]
    say, one = CH.scans_say(W), {}
    for n, m in CH.honest(who):
        one.setdefault(n, []).append(m)
    tint = CH.polished(say, len(AS.ZONES)) if say else None
    json.dump(dict(F=res["F"], at=res["at"], print=res["print"], skew=skew, share=CH.middle(one, "strength", 3), colour=tint, c=c, ref=ref), open(R / "_grain" / "fp" / f"{a.film}.curve.json", "w"))
    json.dump(reg, open(TRIAL, "w"), indent=1, ensure_ascii=False)
    print("areas used:", len(c), {f"{k} {AS.ZONES[z][0]}-{AS.ZONES[z][1]}": v for (k, z), v in per.items()})


def native():
    """native.png: 1 mm of film straight from the original files, unscaled and not evened out, next to the trial"""
    from PIL import ImageDraw, ImageFont
    from scipy.ndimage import gaussian_filter as gf
    files = [f for f in json.load(open(A / "files.json")) if not f["why"] and f["ppm"] and any("uneven" in w for w in f["windows"])]
    disk = {p.name: p for p in Path((W / "folder.txt").read_text().strip()).rglob("*") if p.is_file()}
    pick = {}
    for f in sorted(files, key=lambda f: -len({w["zone"] for w in f["windows"]})):       # of every source the file with the most tones
        pick.setdefault(AS.key(f), f)
    pick = [f for f in pick.values() if f["file"] in disk][:4]
    rows = json.load(open(R / "_grain" / f"{a.film}_fp_vs_left.json"))
    px, font = 300, ImageFont.truetype("DejaVuSans.ttf", 15)

    def show(im):
        t = np.asarray(im.convert("L"), np.float64)
        t = t - gf(t, t.shape[0] / 5)
        return Image.fromarray(np.clip(118 + t * 34 / max(t.std(), 0.1), 0, 255).astype(np.uint8)).resize((px, px), Image.BICUBIC)

    s = Image.new("RGB", (110 + (len(pick) + 1) * (px + 10), 30 + len(AS.ZONES) * (px + 10)), (27, 27, 27))
    d = ImageDraw.Draw(s)
    for c, f in enumerate([*pick, None]):
        d.text((110 + c * (px + 10), 6), f"{f['author'][:22]}, {f['ppm']:.0f} px/mm" if f else "Проба", fill=(230, 230, 230), font=font)
        im = Image.open(disk[f["file"]]) if f else None
        for z, (lo, hi) in enumerate(AS.ZONES):
            d.text((8, 30 + z * (px + 10) + px // 2), f"тон {lo}–{hi}", fill=(230, 230, 230), font=font)
            if f:
                w = min((w for w in f["windows"] if w["zone"] == z and not w["odd"]), key=lambda w: w["uneven"], default=None)
                if not w:
                    continue
                k = f["ppm"] / AS.PPM
                x, y, h = (w["x"] + w["size"] / 2) * k, (w["y"] + w["size"] / 2) * k, f["ppm"] / 2
                t = im.crop((round(x - h), round(y - h), round(x + h), round(y + h)))
            else:
                n = next((q["name"] for q in rows if q["ref"] and lo <= q["tone"] < hi), None)
                if not n:
                    continue
                t = Image.open(R / a.film / f"{n}_fp_lum.jpg").crop((50, 50, 135, 135))
            s.paste(show(t), (110 + c * (px + 10), 30 + z * (px + 10)))
    s.save(W / "native.png")


def checked():
    """the profile's own proof: scans printed again with the trial's grain, measured like the scans (check.py)"""
    d = dict({k: v for k, v in films()[a.film].items() if not k.startswith("grain")}, **json.load(open(R / "_grain" / "fp" / f"{a.film}.cal.json"))["settings"])
    return CH.run(a.film, d, Path((W / "folder.txt").read_text().strip()), json.load(open(SRC)), W / "check")


def ends():
    """the grain from black to white, as a share of its strength in the mid tones: the film's, ours now, ours in the trial"""
    import fingerprint as FP
    from common import LUMA
    from ours import develop
    now = films()[a.film]
    new = dict({k: v for k, v in now.items() if not k.startswith("grain")}, **json.load(open(R / "_grain" / "fp" / f"{a.film}.cal.json"))["settings"])
    sv = FP.solved(a.film)
    f = lambda t: FP.total(FP.curve(sv["F"], t, sv["at"]))
    P = []
    for ev in (-9, -4.5, -3, -2, -1, 0, 1, 2, 3, 4, 5.5):
        x, y = (develop(d, ev) @ LUMA for d in (now, new))
        P.append((float(y.mean()), FP.total(FP.bands(x)), FP.total(FP.bands(y))))
    unit = np.mean([q[2] / f(q[0]) for q in P if 80 < q[0] < 200] or [1.0]) * np.mean([f(t) for t in (100, 130, 160)])
    share = [(t, f(t) / np.mean([f(u) for u in (100, 130, 160)]), x / unit, y / unit) for t, x, y in P]
    print("black to white, share of the mid tones' grain (film, now, trial): " + "  ".join(f"{t:.0f}: {q:.2f} {x:.2f} {y:.2f}" for t, q, x, y in share))
    return share


PHOTOS = ("D03_70D_MG_4083", "D06_70D_MG_5827")                                # our own: one at ISO 400 with every tone, one with a soft background


def photo(name):
    """a real photograph developed with the film as it is now and as in the trial: the whole picture, and the most even dark,
    mid and light part of it pixel for pixel"""
    from scipy.ndimage import uniform_filter
    from common import LUMA, darkroom
    raw = next((REPO / "desktop" / "filmcheck" / "frames" / "DCIM").rglob(f"{name}.CR2"))
    now = films()[a.film]
    new = dict({k: v for k, v in now.items() if not k.startswith("grain")}, **json.load(open(R / "_grain" / "fp" / f"{a.film}.cal.json"))["settings"])
    lin, out, n = darkroom.linear(str(raw)), [], 440
    (W / "photos").mkdir(exist_ok=True)
    for side, d in (("now", now), ("new", new)):
        f = darkroom.Film(dict(d))
        im = darkroom.develop(str(raw), f, darkroom.Table(darkroom.table_path(f)), seed=7, linear_image=lin)[0]
        out.append(im if isinstance(im, Image.Image) else Image.fromarray(np.asarray(im)))
        t = out[-1].copy()
        t.thumbnail((1000, 1000), Image.LANCZOS)
        t.save(W / "photos" / f"{name}_{side}.jpg", quality=93)
    Y = np.asarray(out[0].convert("RGB"), np.float32)[::8, ::8] @ LUMA
    m = uniform_filter(Y, n // 8)
    v = uniform_filter(Y * Y, n // 8) - m * m
    e, spots = n // 16 + 2, []
    for what, lo, hi in (("dark", 12, 60), ("mid", 85, 160), ("light", 185, 238)):
        c = np.where((m >= lo) & (m < hi), v, np.inf)[e:-e, e:-e]
        if np.isfinite(c).any():
            y, x = np.unravel_index(np.argmin(c), c.shape)
            y, x = (y + e) * 8 - n // 2, (x + e) * 8 - n // 2
            for side, im in zip(("now", "new"), out):
                im.crop((x, y, x + n, y + n)).save(W / "photos" / f"{name}_{what}_{side}.png")
            spots.append((what, float(m[(y + n // 2) // 8, (x + n // 2) // 8])))
    return name, spots


def photos():
    """the first thing on the page: what the change does to real photographs; and preview.jpg, the same in one picture"""
    import review as RV
    from PIL import ImageDraw, ImageFont
    now, new = RV.names(a.film)
    BG, n = {"dark": "тъмно", "mid": "средно", "light": "светло"}, 440
    done = [photo(q) for q in PHOTOS]
    rows = [(q, w, t) for q, S in done for w, t in S]
    s = Image.new("RGB", (120 + 2 * (n + 10), 34 + len(rows) * (n + 10)), (27, 27, 27))
    d, f = ImageDraw.Draw(s), ImageFont.truetype("DejaVuSans.ttf", 16)
    d.text((120, 8), now, fill=(255, 176, 112), font=f), d.text((130 + n, 8), new, fill=(143, 224, 143), font=f)
    for i, (q, w, t) in enumerate(rows):
        d.text((8, 34 + i * (n + 10) + n // 2), f"{BG[w]}\nтон {t:.0f}", fill=(220, 220, 220), font=f)
        for c, side in enumerate(("now", "new")):
            s.paste(Image.open(W / "photos" / f"{q}_{w}_{side}.png").convert("RGB"), (120 + c * (n + 10), 34 + i * (n + 10)))
    s.save(W / "preview.jpg", quality=95)
    pair = lambda x, y, t: f"<div class=p><figure><img src='photos/{x}'><figcaption style='color:#ffb070'>{html.escape(now)}, {t}</figcaption></figure><figure><img src='photos/{y}'><figcaption style='color:#8fe08f'>{html.escape(new)}, {t}</figcaption></figure></div>"
    return ("<h2>Истински снимки с този филм</h2><p>Отляво както е сега, отдясно с пробата. Първо цялата снимка, под нея части от нея в пълен размер, пиксел по пиксел.</p>"
            + "".join(pair(f"{q}_now.jpg", f"{q}_new.jpg", "цялата снимка") + "".join(pair(f"{q}_{w}_now.png", f"{q}_{w}_new.png", f"{BG[w]}, тон {t:.0f}") for w, t in S) for q, S in done))


def page():
    """the comparison the owner decides by: per tone zone our grain now, the scans, our grain in the trial; all at 1:1"""
    import review as RV
    rows = [r for r in json.load(open(R / "_grain" / f"{a.film}_fp_vs_left.json")) if r["ref"]]
    F = json.load(open(TRIAL))["films"][a.film]
    who = {s["idx"]: s for s in F["scans"]}
    sv = json.load(open(R / "_grain" / "fp" / f"{a.film}.curve.json"))
    ref, soft = set(sv["ref"]), {n: -float(np.mean(c[:6])) for n, c in sv["c"].items()}     # how much its fine grain had to be raised
    doubt = {i for i in range(len(AS.ZONES)) for v in [[r["says"][str(i)] for r in json.load(open(A / "result.json"))["rows"] if str(i) in r["says"]]] if len(v) > 1 and max(v) / min(v) > AS.APART}
    now, new = RV.names(a.film)
    strength = lambda r, side, who_: r[side]["f"]["strength"][who_]
    out, med = [], lambda v: float(np.median(v)) if len(v) else float("nan")
    for z, (lo, hi) in enumerate(AS.ZONES):
        X = [r for r in rows if lo <= r["tone"] < hi]
        if not X:
            out.append(f"<section><h2>Тон {lo}–{hi}</h2><p>Няма скан в тези тонове.</p></section>")
            continue
        X.sort(key=lambda r: (r["name"] not in ref, soft.get(r["name"], 0)))       # of every source its sharpest area
        pick = list({source_of(who[r["scan"]]): r for r in reversed(X)}.values())[::-1][:3]
        m = pick[0]
        cell = lambda p, t, s: f"<figure><div><img src='run/{a.film}/{p}'></div><div class=z><img src='run/{a.film}/{p}'></div><figcaption>{html.escape(t)}<br><small>{s}</small></figcaption></figure>"
        out.append(f"<section><h2>Тон {lo}–{hi} <small>({len(X)} места от {len({source_of(who[r['scan']]) for r in X})} източника; отклонение "
                   f"{med([r['left']['D'] for r in X]):.0f} % → {med([r['fp']['D'] for r in X]):.0f} %)</small></h2>"
                   + ("<p class=u>В тези тонове скановете се разминават по сила, взета е средата.</p>" if z in doubt else "") + "<div class=row><div class=l><div>естествен размер<br>2,3 mm от филма</div><div>същото място<br>3 пъти по-голямо<br>0,8 mm от филма</div></div>"
                   + cell(f"{m['name']}_cur_lum.jpg", now, f"сила {strength(m, 'left', 'ours'):.1f}")
                   + "".join(cell(f"{r['name']}_even_lum.png", RV.scan_name(a.film, r["scan"]), f"сила {strength(r, 'fp', 'scan'):.1f}, тон {r['tone']:.0f}") for r in pick)
                   + cell(f"{m['name']}_fp_lum.jpg", new, f"сила {strength(m, 'fp', 'ours'):.1f}") + "</div></section>")
        print(f"tone {lo}-{hi}: scans {med([strength(r, 'fp', 'scan') for r in X]):5.1f}  now {med([strength(r, 'left', 'ours') for r in X]):5.1f}  trial {med([strength(r, 'fp', 'ours') for r in X]):5.1f}"
              f"  deviation {med([r['left']['D'] for r in X]):4.0f} % -> {med([r['fp']['D'] for r in X]):3.0f} %  ({len(X)} areas)")
    E, real = ends(), photos()
    line = lambda name, i, c="": f"<tr{c}><th>{name}</th>" + "".join(f"<td>{100 * q[i]:.0f}</td>" for q in E) + "</tr>"
    fade = ("<h2>От черно до бяло</h2><p>Колко зърно има във всеки тон, в проценти от средните тонове. Към чисто черното и чисто бялото зърното на всеки филм изчезва.</p><table><tr><th>Тон</th>"
            + "".join(f"<td>{q[0]:.0f}</td>" for q in E) + "</tr>" + line("Филмът", 1) + line(html.escape(now), 2) + line("Пробата", 3, " class=t") + "</table>")
    files = [q for q in json.load(open(A / "files.json")) if not q["why"]]
    n, bad = sum(len(q["windows"]) for q in files), sum(bool(w["odd"]) for q in files for w in q["windows"])
    shutil.copy(A / "samples.png", W / "samples.png")
    fade += (f"<h2>Пробите от скановете, всяка поотделно</h2><p>{n} проби, от тях {bad} не съвпадат с групата (червените) и не участват. Числото след името е тонът. "
             "Тук скановете не са изравнени по рязкост, само контрастът е еднакъв.</p><img src=samples.png style='max-width:100%'>")
    (W / "compare.html").write_text(f"""<!DOCTYPE html><html lang=bg><meta charset=utf-8><title>{html.escape(RV.title(a.film))}: сегашно зърно, сканове и проба</title><style>
body{{font:15px/1.45 system-ui,sans-serif;background:#1b1b1b;color:#e6e6e6;margin:0;padding:18px 24px}}h1{{font-size:21px;margin:0 0 6px}}h2{{font-size:17px;margin:26px 0 8px}}small{{color:#aaa;font-weight:400}}
.row{{display:flex;gap:14px}}figure{{margin:0;width:200px;flex:none}}figure div{{width:200px;height:200px;overflow:hidden}}img{{display:block}}p.u{{color:#ffd37a;margin:0 0 8px}}.z{{margin-top:6px}}.l{{width:125px;flex:none;color:#aaa;font-size:13px}}.l div{{height:200px;margin-bottom:6px;display:flex;align-items:center}}.z img{{transform:scale(3);transform-origin:0 0;image-rendering:auto}}.l+figure figcaption{{color:#ffb070}}figure:last-child figcaption{{color:#8fe08f}}p{{max-width:900px}}.p{{display:flex;gap:14px;margin-bottom:12px}}.p figure{{width:auto;flex:0 1 auto}}.p img{{max-width:100%}}table{{border-collapse:collapse}}td,th{{padding:3px 10px;text-align:right;font-weight:400}}th{{text-align:left;color:#aaa}}.t td,.t th{{color:#8fe08f}}</style>
<h1>{html.escape(RV.title(a.film))}: сега и с новото зърно</h1>{real}<h2 style='font-size:21px;margin-top:44px'>Зърното по тонове, до скановете</h2><p>Отляво е зърното в <b>{html.escape(now)}</b>, в средата са скановете, отдясно е <b>пробата</b>. Двата реда показват едно и също място: горе в естествен размер, долу ъгълът му, уголемен 3 пъти. Сравнявайте само в един ред, отляво надясно.
Скановете са изравнени по рязкост, защото всеки скенер е различен. Участват само файлове с истинско филмово зърно. По-малко отклонение значи по-близо до истинския филм. <a style='color:#8ab4ff' href='run/fp-{a.film}/index.html'>Всички места поотделно</a></p>{''.join(out)}<h2>1 mm от филма направо от оригиналните файлове</h2><p>Без намаляване и без изравняване, само с еднакъв контраст. Тук се вижда истинската едрина на зърното във всеки файл.</p><img src=native.png>{fade}</html>""")
    native()
    print("page", W / "compare.html")


# ------------------------------------------------------------------ accept

def accept():
    import fingerprint as FP
    if not json.loads((W / "check" / "check.json").read_text())["ok"]:
        sys.exit("not written: the last check did not pass")
    B = W / "before"
    B.mkdir(exist_ok=True)
    for p in (REAL, FILMS, STATUS_MD):
        shutil.copy(p, B)
    trial = json.load(open(TRIAL))["films"][a.film]
    ev = {w["name"]: w["ev"] for w in json.load(open(R / "_grain" / "fp" / f"{a.film}.cal.json"))["windows"]}
    for w in trial["windows"]:
        w["ev"] = ev.get(w["name"], w.get("ev"))
    reg = json.load(open(REAL))
    reg["films"][a.film] = trial
    json.dump(reg, open(REAL, "w"), indent=1, ensure_ascii=False)
    files = {p.name: p for p in Path((W / "folder.txt").read_text().strip()).rglob("*") if p.is_file()}
    (REFS / "_scans" / a.film).mkdir(parents=True, exist_ok=True)
    for s in trial["scans"]:
        d = REFS / "_scans" / a.film / s["file"]
        if s["file"] in files and not d.exists():
            shutil.copy2(files[s["file"]], d)
    FP.write(a.film)
    b = base()
    shutil.copytree(R / a.film, b / a.film, dirs_exist_ok=True)
    for p in (R / "_grain").glob(f"{a.film}_*"):
        shutil.copy(p, b / "_grain")
    for p in (R / "_grain" / "fp").glob(f"{a.film}.*"):
        shutil.copy(p, b / "_grain" / "fp")
    subprocess.run([sys.executable, str(HERE / "needs.py")], check=True, env={**os.environ, "MF_GRAIN_RUN": str(b)})
    print("written; the files as they were are in", B)
    subprocess.run(["git", "-C", str(REPO), "status", "--short"])


if __name__ == "__main__":
    if a.film not in films():
        near = [k for k in films() if re.sub(r"\W", "", a.film.lower()) in k or k in re.sub(r"\W", "", a.film.lower())]
        sys.exit(f"unknown film {a.film}; did you mean {near or sorted(films())}?")
    W.mkdir(parents=True, exist_ok=True)
    if a.step == "look":
        if not a.folder or not a.folder.is_dir():
            sys.exit("look needs the folder with the scans")
        (W / "folder.txt").write_text(str(a.folder.resolve()))
        res = AS.assess(a.film, a.folder, A, sources(a.folder))
        import scans_page                    # the owner looks through every film's scans, too
        print("for the owner:", scans_page.page(a.film, W))
        sys.exit(0 if all(v["ok"] for v in res["verdict"].values()) else 3)
    elif a.step == "try":
        prepare()
        for c in (["fingerprint.py", a.film, "--render", "--strength", str(a.strength)], ["review.py", a.film]):
            subprocess.run([sys.executable, str(HERE / c[0]), *c[1:]], check=True)
        page()
        if not checked():
            sys.exit("the trial does not match the scans (see CHECK above): find out why before anybody is asked to look")
    else:
        accept()
