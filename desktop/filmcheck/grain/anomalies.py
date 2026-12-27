#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov
"""Which of the downloaded files are not like the others. Every file is held against all the other files of the same film, and
against nothing else: no older measurement, no profile, no scan chosen beforehand. Most files agree; the few that do not are anomalies.

Each file is measured in its own pixels, piece by piece of 1.13 mm of film: how much varies at every size (cycles per mm) that the file
can carry, and how much of it is colour. In every tone the quietest fifth of the pieces is the grain, since a scene can only add to it.
A small file speaks only of the sizes it has; it is not refused for what it lacks.

In every tone a file has four numbers: the strength of the grain, of its colour, its coarse and its fine part. Each but the colour is held against the
other photographers (one vote each, the median and the MAD). Far is 2.5 robust deviations in the middle of its tones (Leys et al.,
J. Exp. Soc. Psychol. 49(4), 2013, doi:10.1016/j.jesp.2013.03.013). What the picture itself shows - a frame no film has, a border or a
caption, a fifth of it cut to black, an author who writes of pushing or of minutes of exposure - does not decide alone: such a file is
allowed 1.5 deviations, in every tone.

python3 anomalies.py FILM           runs/profiles/FILM/anomalies.json and anomalies.html, to be looked at first
python3 anomalies.py FILM --move    also puts them into the folder Anomalies beside the others; --back returns them"""
import argparse
import html
import json
import re
import sys
from multiprocessing import Pool
from pathlib import Path

import numpy as np
from PIL import Image

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
from common import LUMA, films, kind                                    # noqa: E402
from places import author                                               # noqa: E402

Image.MAX_IMAGE_PIXELS = None
RUNS = HERE.parent / "runs"
OUT = "Anomalies"
SIZES = np.array([6, 9, 13, 18, 24, 31, 39, 48.0])                      # cycles per mm of film
TONES = (20, 45, 75, 105, 135, 165, 195, 235)
PIECE = 1.1265                                                          # mm of film
FAR, NEAR, VOTES = 2.5, 1.5, 8                                          # deviations: alone, and with a sign in the picture; photographers needed
CUT = 0.20
SHAPES = {36: (1.5,), 56: (1.0, 1.345), 65: (2.7,), 70: (1.235,), 84: (1.5,), 127: (1.27,)}      # long side / short side by the frame's mm
OFF = 0.035
SAYS = re.compile(r"\bpush(ed)?\b|\bexpired\b|cross.?process|double exposure|redscale|long exposure|\b(\d+|one|two|three|four|five|six|eight|ten)[ -]?min(ute)?s?\b", re.I)
WHAT = dict(grey="зърното", colour="цветният шум", coarse="едрата част на зърното", fine="дребната част на зърното")


def edges(im):
    """[share of the side that is an even strip, how much of the side's length one straight line runs along, where], for the four sides"""
    im = im.copy()
    im.thumbnail((1200, 1200), Image.BOX)
    a, R = np.asarray(im, float), []
    for b in (a, a[::-1], a.swapaxes(0, 1), a.swapaxes(0, 1)[::-1]):
        N, m, n, best = len(b), b.shape[1], 0, (0.0, 0.0)
        q = b[:, int(m * .05):int(m * .95)]
        for i in range(int(N * .35)):
            r = q[i]
            if (np.abs(r - np.median(r, 0)).max(1) < 10).mean() > .93 and (np.median(r) < 20 or np.median(r) > 240):
                n = i + 1
            elif i > n + 2:
                break
        y = np.log(q @ LUMA + 6)
        for i in range(2, int(N * .16)):
            d = y[i + 2] - y[i - 1]
            v = float((d * np.sign(np.median(d)) > .06).mean())
            if v > best[0]:
                best = (v, i / N)
        R.append((n / N, *best))
    return R


def pieces(im, mm):
    """the grain of a picture in every tone it has: what varies at every size, how the colours go together, and where one such piece is"""
    ppm = max(im.size) / mm
    im = im.convert("RGB")
    z = 1.0
    if ppm > 190:                               # more pixels than any size here needs
        z = 190 / ppm
        im = im.resize((round(im.size[0] * z), round(im.size[1] * z)), Image.BOX if z < .5 else Image.LANCZOS)
        ppm *= z
    a = np.asarray(im, np.float32)
    m = int(.02 * max(a.shape[:2]))
    a = a[m:a.shape[0] - m, m:a.shape[1] - m]
    n = int(round(PIECE * ppm / 2)) * 2
    f = np.hypot(*np.meshgrid(np.fft.fftfreq(n), np.fft.rfftfreq(n), indexing="ij")) * ppm
    w = np.outer(np.hanning(n), np.hanning(n)).astype(np.float32)
    two = np.full(f.shape, 2.0)                 # the half of the spectrum that rfft leaves out
    two[:, 0] = two[:, -1] = 1
    band, mid, R = [(f >= x) & (f < y) if y <= .47 * ppm else None for x, y in zip(SIZES, SIZES[1:])], (f >= 8) & (f < 18), []
    for y in range(0, a.shape[0] - n + 1, n):
        for x in range(0, a.shape[1] - n + 1, n):
            t = a[y:y + n, x:x + n]
            if ((t < 1.5) | (t > 253.5)).any(-1).mean() > .02:
                continue
            mu = t.mean((0, 1))
            F = np.fft.rfft2((t - mu) * w[..., None], axes=(0, 1))
            Y = np.abs(F @ LUMA) ** 2 * two / (w ** 2).sum() / ppm ** 2
            G = F[mid]
            C = (G[:, :, None] * G[:, None, :].conj() * two[mid][:, None, None]).sum(0).real
            s = np.sqrt(np.maximum(np.diag(C), 1e-9))
            R.append([float(mu @ LUMA), *(float(Y[v].sum() / two[v].sum()) if v is not None else np.nan for v in band),
                      C[0, 1] / s[0] / s[1], C[0, 2] / s[0] / s[2], C[1, 2] / s[1] / s[2], s[0] / s[1], s[2] / s[1], (x + m) / z, (y + m) / z, n / z])
    R, nb, out, at = np.array(R), len(SIZES) - 1, {}, None
    for i, (lo, hi) in enumerate(zip(TONES, TONES[1:])):
        r = R[(R[:, 0] >= lo) & (R[:, 0] < hi)] if len(R) else R
        if len(r) < 10:
            continue
        r = r[np.argsort(np.log(r[:, 2:5]).mean(1))[:max(4, len(r) // 5)]]
        out[str(i)] = dict(n=len(r), amp=(.5 * np.log(np.median(r[:, 1:1 + nb], 0))).tolist(), col=np.median(r[:, 1 + nb:6 + nb], 0).tolist())
        if at is None or abs(i - 3) < abs(at[0] - 3):
            at = (i, [round(v) for v in r[len(r) // 2, 6 + nb:]])
    return dict(tones=out, at=at and at[1])


def look(job):
    path, mm, had = job
    im = Image.open(path)
    r = dict(had, size=list(im.size))
    if "edges" not in r:
        small = Image.open(path)
        small.draft("RGB", (1400, 1400))
        small = small.convert("RGB")
        r["edges"] = edges(small)
        small.thumbnail((900, 900), Image.BOX)
        r["cut"] = float(max((np.asarray(small).reshape(-1, 3) < 2).mean(0)))
    if not r.get("tones") or not r.get("at"):
        r.update(pieces(im, mm))
    return Path(path).name, r


def numbers(v):
    """the four numbers of one tone (logs)"""
    a, (rg, rb, gb, r, b) = np.array(v["amp"], float), v["col"]
    C = np.array([[1, rg, rb], [rg, 1, gb], [rb, gb, 1]]) * np.outer((r, 1, b), (r, 1, b))
    g = np.exp(a[1:3].mean()) / np.sqrt(max(LUMA @ C @ LUMA, 1e-6))
    q = lambda w: np.log(g * np.sqrt(max(np.dot(w, C @ np.array(w)), 1e-6)) + .05)
    fine = a[4:6][~np.isnan(a[4:6])]
    return dict(grey=float(np.nanmean(a[1:4])), colour=float(q((1, -1, 0)) + q((0, -1, 1))) / 2, coarse=float(a[0] - np.nanmean(a[2:4])), fine=float(fine.mean() - a[1:3].mean()) if len(fine) else np.nan)


def signs(mm, r, said):
    """what the picture itself shows"""
    a, lines, S = max(r["size"]) / min(r["size"]), [e[2] for e in r["edges"] if e[1] > .8], SHAPES.get(round(mm), (1.5,))
    out = []
    if min(abs(a / s - 1) for s in S) > OFF:
        out.append(f"нестандартен кадър ({a:.2f} вместо {' или '.join(f'{s:.2f}' for s in S)})")
    if sum(e[0] > .008 for e in r["edges"]) >= 3 or (len(lines) >= 3 and np.ptp(sorted(lines)[:3]) < .03 and min(lines) > .008):
        out.append("рамка или добавени елементи")
    if r["cut"] > CUT:
        out.append(f"{r['cut'] * 100:.0f} % от кадъра е отрязан до черно")
    if said:
        out.append(f"авторът пише „{said}“")
    return out


def judge(film, profile, workers=3):
    folder, src = Path((profile / "folder.txt").read_text().strip()), json.load(open(profile / "sources.json"))
    disk = {p.name: p for p in folder.rglob("*") if p.suffix.lower() in (".jpg", ".jpeg", ".tif", ".tiff", ".png")}
    who = {n: next((v for k, v in src.items() if k in n), {}) for n in disk}
    memo = profile / "assess" / "pieces.json"
    M = json.loads(memo.read_text()) if memo.exists() else {}
    todo = sorted(((str(p), float(who[n].get("mm") or 36), M.get(n, {})) for n, p in disk.items() if "edges" not in M.get(n, {}) or not M[n].get("at")), key=lambda j: -Path(j[0]).stat().st_size)
    if todo:
        with Pool(workers, maxtasksperchild=8) as pool:
            for n, r in pool.imap_unordered(look, todo, chunksize=1):
                M[n] = r
        memo.write_text(json.dumps(M))
    text = {}
    for p in sorted(RUNS.glob("*/data/photos.json")):
        text.update({i: f"{d.get('title', '')} {d.get('desc', '')}" for i, d in json.load(open(p)).items()})
    name = {n: author(who[n].get("author") or n) for n in disk}
    X = {n: {int(t): numbers(v) for t, v in M[n]["tones"].items()} for n in disk}
    if kind(films()[film]) == 2:
        X = {n: {t: dict(v, colour=np.nan) for t, v in q.items()} for n, q in X.items()}
    Z = {n: {w: {} for w in WHAT} for n in disk}
    for w in WHAT:
        for t in range(len(TONES) - 1):
            A = {}
            for n in disk:
                if t in X[n] and X[n][t][w] == X[n][t][w]:
                    A.setdefault(name[n], []).append(X[n][t][w])
            for n in disk:
                o = np.array([np.median(v) for a, v in A.items() if a != name[n]])
                if t in X[n] and X[n][t][w] == X[n][t][w] and len(o) >= VOTES:
                    c = np.median(o)
                    Z[n][w][t] = ((X[n][t][w] - c) / max(1.4826 * np.median(np.abs(o - c)), .05), X[n][t][w] - c)
    V = {}
    for n in disk:
        i = n.split("_")[0]
        m = SAYS.search(" ".join(who[n].get("notes", [])) + " " + text.get(i, ""))
        S = signs(float(who[n].get("mm") or 36), M[n], m.group(0) if m else "")
        # the colour is written down but has no vote: half of the scans have had their colour noise smoothed, so there is no majority to be far from
        z = {w: list(q.values()) for w, q in Z[n].items() if q and w != "colour"}
        mid = max(((abs(np.median([a for a, _ in q])), w, float(np.median([b for _, b in q]))) for w, q in z.items()), default=(0, "", 0))
        top = max(((abs(a), w, float(b)) for w, q in z.items() if w == "grey" for a, b in q), default=(0, "", 0))
        v = V[n] = dict(file=n, id=i, author=name[n], group="with the others", why="", signs=S, far=round(float(mid[0]), 2), ppm=max(M[n]["size"]) / float(who[n].get("mm") or 36), at=M[n]["at"], z={w: {str(t): [round(float(a), 2), round(float(b), 3)] for t, (a, b) in q.items()} for w, q in Z[n].items()})
        hit = mid if mid[0] > FAR else max(top, mid) if S and max(top, mid)[0] > NEAR else None
        if not z:
            v.update(group="unknown", why="няма равни места за сравнение")
        elif hit:
            v.update(group="anomaly", why=f"{WHAT[hit[1]]} е ×{np.exp(hit[2]):.2f} спрямо другите" + (f"; {', '.join(S)}" if S else ""))
    return V, disk, folder


NAMES = {"anomaly": "Аномалии: далеч от останалите", "unknown": "Не могат да се сравнят", "with the others": "Заедно с останалите"}


def page(film, profile, V, disk):
    d = profile / "anomalies"
    d.mkdir(exist_ok=True)
    B = []
    for g, title in NAMES.items():
        W = sorted((-v["far"] if g == "anomaly" else 0, v["author"].lower(), n) for n, v in V.items() if v["group"] == g)
        if not W:
            continue
        B.append(f"<h2>{title} <small>{len(W)} от {len(V)}</small></h2><div class=g>")
        for _, _, n in W:
            v = V[n]
            t, z = d / f"{v['id']}.jpg", d / f"{v['id']}_z.jpg"
            if not t.exists():
                im = Image.open(disk[n])
                im.draft("RGB", (1000, 1000))
                im = im.convert("RGB")
                im.thumbnail((420, 300))
                im.save(t, quality=85)
            if v["at"] and not z.exists():
                x, y, k = v["at"]
                k0 = min(round(0.6 * v["ppm"]), k)
                x, y = x + (k - k0) // 2, y + (k - k0) // 2
                Image.open(disk[n]).convert("RGB").crop((x, y, x + k0, y + k0)).resize((300, 300), Image.LANCZOS).save(z, quality=92)
            note = v["why"] or ("само предупреждение: " + ", ".join(v["signs"]) if v["signs"] else "")
            B.append(f"<figure><div><img src='anomalies/{v['id']}.jpg'>" + (f"<img class=z src='anomalies/{v['id']}_z.jpg'>" if z.exists() else "") + f"</div><figcaption><b>{html.escape(v['author'])}</b> <i>{v['id']}</i><br>{html.escape(note)}</figcaption></figure>")
        B.append("</div>")
    (profile / "anomalies.html").write_text(f"""<!DOCTYPE html><html lang=bg><meta charset=utf-8><title>Пробите за {html.escape(films()[film]['name'])}</title><style>
body{{background:#1b1b1b;color:#ddd;font:15px/1.45 system-ui;margin:24px}}h1{{font-size:22px;margin:0 0 4px}}h2{{font-size:18px;margin:30px 0 10px}}small{{color:#999;font-weight:400}}p{{color:#aaa;max-width:900px;margin:4px 0}}
.g{{display:flex;flex-wrap:wrap;gap:14px}}figure{{margin:0;background:#262626;border-radius:6px;padding:8px;width:420px}}figure div{{display:flex;gap:6px;height:200px}}img{{max-width:210px;max-height:200px;object-fit:contain}}img.z{{width:200px;height:200px}}
figcaption{{font-size:13px;margin-top:6px}}i{{color:#777;font-style:normal}}</style><h1>Пробите за {html.escape(films()[film]['name'])}</h1><p>Всеки файл е сравнен с всички останали, без друг еталон. Вляво е целият кадър, вдясно 0,6 mm от филма в еднакъв мащаб.</p>{''.join(B)}</html>""")


def move(V, disk, folder, log):
    """every file that is out goes into the folder Anomalies beside the pictures, with the reasons in reasons.txt; the profile's
    moved.json says where each one was"""
    moved, n = json.loads(log.read_text()) if log.exists() else {}, 0
    for v in V.values():
        p = disk[v["file"]]
        if v["group"] == "anomaly" and p.parent.name != OUT:
            to = p.parent / OUT / p.name
            to.parent.mkdir(exist_ok=True)
            if to.exists():
                raise SystemExit(f"already there: {to}")
            moved[p.name] = str(p.relative_to(folder))
            log.write_text(json.dumps(moved, indent=1, ensure_ascii=False))
            p.rename(to)
            n += 1
    why = V
    for d in folder.rglob(OUT):
        L = sorted((why[p.name]["group"], why[p.name]["author"].lower(), p.name) for p in d.iterdir() if p.name in why)
        (d / "reasons.txt").write_text("".join(f"{f}\t{why[f]['author']}\t{why[f]['why']}\n" for _, _, f in L))
    return n


def back(folder, log):
    """every moved file where it was"""
    moved = json.loads(log.read_text())
    for p in [q for d in folder.rglob(OUT) for q in d.iterdir() if q.name in moved]:
        to = folder / moved[p.name]
        if to.exists():
            raise SystemExit(f"already there: {to}")
        p.rename(to)


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("film")
    ap.add_argument("--move", action="store_true")
    ap.add_argument("--back", action="store_true")
    a = ap.parse_args()
    W = RUNS / "profiles" / a.film
    if a.back:
        back(Path((W / "folder.txt").read_text().strip()), W / "moved.json")
        sys.exit()
    V, disk, folder = judge(a.film, W)
    (W / "anomalies.json").write_text(json.dumps(V, indent=1, ensure_ascii=False))
    page(a.film, W, V, disk)
    for g in NAMES:
        L = sorted((v["author"].lower(), n) for n, v in V.items() if v["group"] == g)
        print(f"\n{g}: {len(L)} of {len(V)} files, {len({x[0] for x in L})} photographers")
        for _, n in L if g != "with the others" else [x for x in L if V[x[1]]["signs"]]:
            print(f"  {V[n]['author'][:24]:24s} {V[n]['id']:>12s} {V[n]['why'] or 'only a warning: ' + ', '.join(V[n]['signs'])}")
    if a.move:
        print("moved:", move(V, disk, folder, W / "moved.json"))
