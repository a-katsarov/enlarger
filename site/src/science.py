#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Step 1b of the site, run when the core's data or a film's full analysis changes: gathers what the pages "How it works",
"Papers" and a film's "Technical details" are drawn from into src/science.json, and the small pictures of the papers into
src/static/img/papers/. build.py needs neither numpy nor the core, only that file.

    core/tools/build_host.sh && python3 site/src/science.py
    MF_SITE_PHOTOS=<RAW for black and white>:<RAW for colour> python3 site/src/science.py       the pictures of the papers too

The pictures are two photographs of our own, nobody in them, developed by Enlarger itself on every paper. Without
MF_SITE_PHOTOS those that are there stay.

From this repository: core/data (films.json, papers.json, the tables and where they are from), core/tools/print_curves.json
(the makers' curves) and the registry of scans. A film has a full analysis when print_curves.json has its curve and
desktop/filmcheck/runs/profiles/<film>/check/ has a check that passed. That folder is not in Git, so without it the film keeps what
science.json already says. Only numbers are taken from it, and photographers are counted, never named.
"""
import json
import os
import sys
import warnings
from multiprocessing import get_context
from pathlib import Path
from urllib.parse import urlsplit

import numpy as np
from PIL import Image

SRC = Path(__file__).resolve().parent
REPO = SRC.parents[1]
GRAIN = REPO / "desktop" / "filmcheck" / "grain"
for p in (REPO / "core" / "python", REPO / "core" / "tools", GRAIN):
    sys.path.insert(0, str(p))
import darkroom                                                                            # noqa: E402
import print_table as PT                                                                   # noqa: E402

CORE = REPO / "core" / "data"
OUT = SRC / "science.json"
PICS = SRC / "static" / "img" / "papers"
FILMS = {f["key"]: f for f in json.loads((CORE / "films.json").read_text())["films"]}
CURVES = json.loads((REPO / "core" / "tools" / "print_curves.json").read_text())
GREY = 0.745                                    # the density of 18 % grey, where every paper is aligned
LOG2 = np.log10(2)
warnings.filterwarnings("ignore", "(All-NaN|Mean of empty)", RuntimeWarning)
rnd = lambda v, n=3: [None if x is None or x != x else round(float(x), n) for x in v]


def up(d):
    """a density curve made strictly rising, so that it can be read both ways"""
    return np.maximum.accumulate(np.asarray(d, float)) + np.arange(len(d)) * 1e-7


def middle_grey(film):
    """log exposure of mid grey on the film: 12.5 times above the speed point (ISO 6), 0.1 over base and fog"""
    e, d = np.array(film["curve"]).T
    return float(np.interp(d[0] + 0.1, up(d), e)) + float(np.log10(12.5))


def holds(film, paper):
    """the stops of light below and above mid grey that the print still tells apart, by the rule of the ISO range of a paper:
    from 0.04 over its white to 90 % of its deepest black"""
    fe, fd = np.array(film["curve"]).T
    pe, pd = np.array(paper).T
    pd, mid = up(pd), middle_grey(film)
    lit = float(np.interp(GREY, pd, pe)) + float(np.interp(mid, fe, fd))
    stop = lambda dens: (float(np.interp(lit - np.interp(dens, pd, pe), up(fd), fe)) - mid) / LOG2
    return -stop(0.9 * pd[-1]), stop(0.04)


def iso_range(curve):
    e, d = np.array(curve).T
    return round(100 * float(np.interp(0.9 * up(d)[-1], up(d), e) - np.interp(0.04, up(d), e)))


def table_tones(key):
    """what Enlarger's own table of the film prints at every whole stop around mid grey, read from the table itself"""
    raw = (CORE / "tables" / f"LOOK{FILMS[key]['index']:02d}.LUT").read_bytes()
    G = PT.GRID
    t, n = np.frombuffer(raw[8:], np.uint8).reshape(G, G, G, 3)[..., 1].astype(float), np.arange(G)
    grey, fine = t[n, n, n], np.linspace(0, G - 1, 6401)
    film = CURVES["films"][key]
    stops, tone = PT.print_tones(film, CURVES["papers"][film["paper"]], t.min(), t.max())
    line = np.interp(fine, n, grey)
    at = float(np.interp(np.interp(0, stops, tone), np.maximum.accumulate(line) + np.arange(len(line)) * 1e-7, fine))
    s = np.log2(np.maximum(PT.light(fine), 1e-9) / PT.light(at))
    want = np.arange(-6, 6)
    return dict(stops=want.tolist(), makers=rnd(np.interp(want, stops, tone), 0), enlarger=rnd(np.interp(want, s, line), 0),
                line=[[round(float(a), 2), round(float(b), 1)] for a, b in zip(stops[::25], tone[::25]) if -6.01 <= a <= 5.01], black=float(t.min()), white=float(t.max()))


def grain_check(key):
    """the grain from black to white: Enlarger's own prints and the scans through one instrument (desktop/filmcheck/grain/check.py)"""
    import check as C
    W = REPO / "desktop" / "filmcheck" / "runs" / "profiles" / key
    if not (W / "check" / "check.json").exists():
        return None
    d = json.loads((W / "check" / "check.json").read_text())
    if not d["ok"]:
        sys.exit(f"{key}: its last check did not pass")
    who, _, _ = C.photographers(Path((W / "folder.txt").read_text().strip()), json.loads((W / "sources.json").read_text()), W / "check")
    ours, rows = d["ours"], {(r[0], r[1]): r for r in d["rows"]}
    S = [C.STEPS[i + 1] for i in range(len(C.STEPS) - 1)]
    pick = lambda what, j: rnd([rows[(what, s)][j] if (what, s) in rows else None for s in S])
    law = []
    for i in range(len(S)):                     # the scans alone, against the slope of a print's curve
        v = [np.nanmedian([m["strength"][i] for m in q]) for q in who.values()]
        a = np.nanmean([m["at"][i] for q in who.values() for m in q])
        v = [x for x in v if x == x]
        law.append(rnd([a, np.median(v), min(v), max(v), 4 * a * (1 - a)]) + [len(v)])
    honest = C.honest(who)
    vote = [r for r in d["rows"] if r[0] in ("mid", "size")]
    return dict(photographers=len(who), scans=sum(len(v) for v in who.values()), strength_photographers=len({a for a, _ in honest}),
                photos=len(d["photos"]), compared=len(d["rows"]), outside=sum(not r[-1] for r in d["rows"]), between_scans=round(d["between_scans"], 3),
                mid=dict(ours=round(ours["mid"], 2), scans=round(float(np.median([np.median([m["mid"] for b, m in honest if b == a]) for a in {a for a, _ in honest}])), 2)),
                size=dict(ours=round(ours["size"], 2), scans=round((vote[1][3] + vote[1][4]) / 2, 2)),
                at=rnd(ours["at"]), strength=dict(ours=rnd(ours["strength"]), low=pick("strength", 3), high=pick("strength", 4)),
                skew=dict(ours=[o if l is not None else None for o, l in zip(rnd(ours["skew"]), pick("skew", 3))], low=pick("skew", 3), high=pick("skew", 4)), law=law)


def analysis(key, old):
    f = CURVES["films"][key]
    p = CURVES["papers"][f["paper"]]
    fe, fd = np.array(f["curve"]).T
    mid = middle_grey(f)
    e, d = np.array(p["curve"]).T
    below, above = holds(f, p["curve"])
    x = np.linspace(fe[0], fe[-1], 600)
    y = np.interp(x, fe, fd)
    m = (y > 0.5) & (y < 1.9)
    return dict(film_source=f["source"], paper_source=p["source"], film=[[round((a - mid) / LOG2, 2), b] for a, b in f["curve"]],
                paper=[[round((a - float(np.interp(GREY, up(d), e))) / LOG2, 2), b] for a, b in p["curve"]], base=round(float(fd[0]), 2), top=round(float(fd[-1]), 2),
                slope=round(float(np.polyfit(x[m], y[m], 1)[0]), 2), drawn=round((fe[-1] - (mid - float(np.log10(12.5)))) / LOG2, 1),
                paper_black=round(float(d.max()), 2), below=round(below, 1), above=round(above, 1), holds=round(below + above, 1),
                tones=table_tones(key), grain=grain_check(key) or old.get("grain") or sys.exit(f"{key}: no check"))


def tables():
    """{film: where its table is from}: core/data/tables/TABLES.txt"""
    out = {}
    for line in (CORE / "tables" / "TABLES.txt").read_text().splitlines():
        if line.startswith("LOOK"):
            c = line.split()
            out[c[1]] = c[2]
    return out


def scans(key):
    """how many good scans with a used area, and of how many photographers; a scan whose author is not known counts as one more unknown"""
    from common import REGISTRY, good_scans
    f = json.loads(Path(REGISTRY).read_text())["films"].get(key)
    if not f:
        return dict(n=0, people=0, unknown=0)
    good = good_scans(f)
    used = {w["scan"] for w in f["windows"] if w["use"] and w["scan"] in good and w.get("tone") is not None}
    who = {s["idx"]: (s.get("author") or "").strip() for s in f["scans"] if s["idx"] in used}
    known = {a for a in who.values() if len(a) > 1}
    return dict(n=len(used), people=len(known), unknown=sum(len(a) < 2 for a in who.values()))


LUM = np.array([.2126, .7152, .0722])
MID_FILM = {"bw": "hp5", "colour": "portra400"}  # the film the papers of a kind are shown with
STOPS = np.arange(-6, 5.01, .1)
# ten steps of one stop each, and ten colours as a digital picture has them
PATCHES = [(28, 27, 29), (150, 40, 44), (205, 112, 52), (222, 180, 70), (100, 138, 68), (48, 130, 146), (52, 84, 150), (140, 74, 124), (208, 168, 142), (236, 236, 236)]


def nodes(key):
    """the film's own table, light -> print: 33 x 33 x 33 x RGB"""
    raw = (CORE / "tables" / f"LOOK{FILMS[key]['index']:02d}.LUT").read_bytes()
    return np.frombuffer(raw[8:], np.uint8).reshape(PT.GRID, PT.GRID, PT.GRID, 3).astype(float)


def through(t, light):
    """linear light [n, 3] through a table, between its nodes"""
    x = np.linspace(0, PT.GRID - 1, 20001)
    q = np.clip(np.interp(np.asarray(light, float), PT.light(x), x), 0, PT.GRID - 1.000001)
    i, f, out = q.astype(int), q % 1, 0
    for c in np.ndindex(2, 2, 2):
        w = np.prod(np.where(np.array(c), f, 1 - f), 1)
        r, g, b = (i + np.array(c)).T
        out = out + w[:, None] * t[b, g, r]                       # blue goes slowest in the file
    return out


def grey_light(key):
    """the light that comes out as 18 % of the print's white: the mid grey, where every picture is aligned"""
    t = nodes(key)
    x = np.logspace(-3, 0.5, 4000)
    y = PT.dec(through(t, np.repeat(x[:, None], 3, 1))) @ LUM
    want = .18 * y.max()
    if key in CURVES["films"]:                                     # made from the makers' curves: the grey they were joined at
        film = CURVES["films"][key]
        stops, tone = PT.print_tones(film, CURVES["papers"][film["paper"]], t.min(), t.max())
        want = float(PT.dec(np.interp(0, stops, tone)))
    return float(np.interp(want, np.maximum.accumulate(y) + np.arange(len(y)) * 1e-9, x))


def digital(light):
    """a picture with no film and no paper: the light itself, mid grey at 18 %, cut where the screen's white is"""
    return PT.enc(np.clip(light, 0, 1))


def facts(line, black, white):
    """(levels of 255 for the stop around mid grey; the stops where the picture is 5 % and 95 % of the way from its black to its white)"""
    x = np.arange(-9, 7, .01)
    y = np.maximum.accumulate(line(x)) + np.arange(len(x)) * 1e-9
    ends = [float(np.interp(black + a * (white - black), y, x)) for a in (.05, .95)]
    return dict(contrast=round(float(line(np.array([.5]))[0] - line(np.array([-.5]))[0])), low=round(ends[0], 1), high=round(ends[1], 1), range=round(ends[1], 1) - round(ends[0], 1))


def pictures(kind, tones):
    """{key of a paper, or "digital": its tone at every stop of light, its contrast and range, and its strip}: all of Enlarger's own
    prints, read from the table of the film and the tones of the papers, so what is drawn is what the app gives"""
    key = MID_FILM[kind]
    t, mid = nodes(key), grey_light(key)
    grey = lambda q: np.repeat((mid * 2.0 ** np.asarray(q, float))[:, None], 3, 1)
    lum = lambda rgb: PT.enc(PT.dec(rgb) @ LUM)
    steps = grey(np.arange(-5, 5)) if kind == "bw" else PT.dec(np.array(PATCHES, float)) * mid / .18
    hexed = lambda rgb: ["#" + "".join(f"{int(np.clip(round(float(v)), 0, 255)):02x}" for v in q) for q in rgb]
    line = lambda q: digital(.18 * 2.0 ** np.asarray(q, float))
    out = dict(digital=dict(facts(line, 0, 255), tone=rnd(line(STOPS), 1), strip=hexed(digital(steps / mid * .18))))
    for k, v in tones.items():
        on = lambda rgb, v=v: np.array([np.interp(rgb[:, c], np.arange(256), v[c]) for c in range(3)]).T
        line = lambda q, on=on: lum(on(through(t, grey(q))))
        ends = line(np.array([-12., 7.]))
        out[k] = dict(facts(line, *ends), tone=rnd(line(STOPS), 1), strip=hexed(on(through(t, steps))))
    for v in out.values():
        v["range"] = round(v["range"], 1)
    return out


def small(rgb, name):
    Image.fromarray(np.asarray(rgb)).convert("RGB").resize((960, 640), Image.LANCZOS).save(PICS / f"{name}.webp", quality=84, method=6)


def photo(job):
    """one photograph as one film on several papers, and with no film and no paper -> small pictures"""
    raw, film, keys, plain = job
    f = darkroom.Film(FILMS[film])
    lin = darkroom.linear(raw)
    for k in keys:
        im, info = darkroom.develop(raw, f, darkroom.Profile(darkroom.Table(darkroom.table_path(f)), paper=k), linear_image=(lin[0].copy(), lin[1]), seed=7)
        small(im, k)
    if plain:                                                      # the same exposure as the prints, so that only the film and the paper differ
        light = np.asarray(lin[0], np.float64) * 2.0 ** (info["ev"] + FILMS[film].get("ev", 0)) / grey_light(film) * .18
        if FILMS[film]["mono"]:
            light = np.repeat((light @ LUM)[..., None], 3, -1)
        h, w = light.shape[0] // 4 * 4, light.shape[1] // 4 * 4
        light = np.clip(light[:h, :w], 0, 1).reshape(h // 4, 4, w // 4, 4, 3).mean((1, 3))
        small(np.round(PT.enc(light)).astype(np.uint8), plain)


def thanks(old):
    """the photographs we measured, where their authors published them: [{film, name, page, licence}], and how many more there are.
    Someone who sent us a scan is named by contributors.json alone, and only if they agreed"""
    import check as C
    from common import REGISTRY, good_scans
    names, out, more = json.loads((SRC / "scan_names.json").read_text()), {}, 0

    def add(film, page, author, licence):
        """False: not a public page of a photograph"""
        host, last = (urlsplit(page).hostname or "").removeprefix("www."), page.rstrip("/").split("/")[-1]
        if host not in ("flickr.com", "commons.wikimedia.org", "unsplash.com", "archive.org"):
            return False
        n = names.get(last, {})
        who = n.get("name") or (author if len(author or "") > 1 and author != last and "@" not in author else None)
        out.setdefault((film, page), dict(film=film, name=who, page=page, licence=n.get("licence") or licence))
        return True

    for k, f in json.loads(Path(REGISTRY).read_text())["films"].items():
        good = good_scans(f)
        used = {w["scan"] for w in f["windows"] if w["use"] and w["scan"] in good and w.get("tone") is not None}
        for x in sorted((x for x in f["scans"] if x["idx"] in used), key=lambda x: x["idx"]):
            stream = f"https://www.flickr.com/photos/{x['author']}/" if x.get("source") == "flickr.com" and x.get("author") else ""
            more += not add(k, x.get("page") or stream, x.get("author"), x.get("licence"))
    for k in CURVES["films"]:                                      # and the scans of a full analysis
        W = REPO / "desktop" / "filmcheck" / "runs" / "profiles" / k
        if not (W / "sources.json").exists():
            for x in old:
                if x["film"] == k:
                    out.setdefault((k, x["page"]), x)
            continue
        src = json.loads((W / "sources.json").read_text())
        known = C.photographers(Path((W / "folder.txt").read_text().strip()), src, W / "check")[1]
        for i, x in src.items():
            if any(i in name and not m["loud"] for name, m in known.items()):
                add(k, x.get("page") or "", x.get("author"), None)
    alias = lambda x: x["page"].split("/")[4] if "flickr.com/photos/" in x["page"] else None
    L, called = list(out.values()), {}
    for x in L:
        if x["name"] and alias(x):
            called.setdefault(alias(x), x["name"])
    single = {(x["film"], alias(x)) for x in L if x["page"].count("/") > 5}
    L = [x for x in L if not alias(x) or x["page"].count("/") > 5 or (x["film"], alias(x)) not in single]
    for x in L:                                                    # only the photographer's own page is known, not the photograph's
        x["name"] = x["name"] or called.get(alias(x)) or (alias(x) if alias(x) and "@" not in alias(x) else None)
    return dict(list=L, more=more)


def papers():
    tones = {**darkroom.paper_tones(FILMS["hp5"]), **darkroom.paper_tones(FILMS["portra400"])}
    PICS.mkdir(parents=True, exist_ok=True)
    if os.environ.get("MF_SITE_PHOTOS"):
        raw = dict(zip(("bw", "colour"), os.environ["MF_SITE_PHOTOS"].split(os.pathsep)))
        of = {q: [p["key"] for p in darkroom.papers() if p["kind"] == q] for q in raw}
        with get_context("spawn").Pool(2) as pool:                   # two at a time: a frame takes some 2 GB
            pool.map(photo, [(raw[q], MID_FILM[q], of[q][i::2], f"digital-{q}" if i else "") for q in raw for i in (0, 1)], chunksize=1)
    white = lambda v, t: "#" + "".join(f"{int(np.clip(round(t[c][v]), 0, 255)):02x}" for c in range(3))
    shown = {q: pictures(q, darkroom.paper_tones(FILMS[k])) for q, k in MID_FILM.items()}
    out = []
    for p in darkroom.papers():
        t, bw = tones[p["key"]], p["kind"] == "bw"
        lines = []
        for c in p["curves"]:
            e, d = np.array(c).T
            lines.append((e - np.interp(GREY, up(d), e), d))
        x = np.arange(-4.5, 6.01, .15) * LOG2                      # stops of light on the paper around 18 % grey
        mean = np.mean([np.interp(x, e, d) for e, d in lines], 0)
        e = {k: p[k] for k in ("key", "kind", "brand", "name", "source", "box") if k in p} | {k: p.get(k) for k in ("tone", "white", "surface", "tint", "contrast")}
        e |= dict(reference=bool(p.get("reference")), curve=[[round(float(a / LOG2), 2), round(float(b), 3)] for a, b in zip(x, mean)],
                  black=round(float(np.mean([max(q[1] for q in c) for c in p["curves"]])), 2), iso_r=iso_range(p["curves"][0]) if bw else None,
                  picture=shown[p["kind"]][p["key"]], paperWhite=white(243 if bw else 238, t))
        if not bw:                                                      # how steep the paper is through its middle, the three layers together
            s = [np.polyfit(np.linspace(0, 1, 60), np.interp(np.linspace(np.interp(.5, up(d), a), np.interp(1.5, up(d), a), 60), a, d), 1)[0] / (np.interp(1.5, up(d), a) - np.interp(.5, up(d), a)) for a, d in lines]
            e["slope"] = round(float(np.mean(s)), 2)
        out.append(e)
    return dict(papers=out, digital={q: v["digital"] for q, v in shown.items()}, stops=rnd(STOPS, 1))


def main():
    old = json.loads(OUT.read_text()) if OUT.exists() else {"full": {}}
    kind = tables()
    d = dict(full={k: analysis(k, old["full"].get(k, {})) for k in CURVES["films"]}, **papers(),
             thanks=thanks(old.get("thanks", {}).get("list", [])), films={k: dict(table=kind[k], scans=scans(k), soft=f.get("soft", 0.7), edge=f.get("edge"), halation=f.get("halation")) for k, f in FILMS.items()})
    OUT.write_text(json.dumps(d, ensure_ascii=False, indent=1) + "\n")
    for k, a in d["full"].items():
        g = a["grain"]
        print(k, {x: a[x] for x in ("base", "slope", "top", "drawn", "paper_black", "below", "above", "holds")}, {x: g[x] for x in g if not isinstance(g[x], list) and x not in ("strength", "skew")})
        print("  tones", list(zip(a["tones"]["stops"], a["tones"]["makers"], a["tones"]["enlarger"])))
    for p in d["papers"]:
        print(f"{p['brand']:9s}{p['name']:26s} black {p['black']}  R {p['iso_r']}  slope {p.get('slope')}  {({x: v for x, v in p['picture'].items() if x not in ('tone', 'strip')})}")


if __name__ == "__main__":
    main()
