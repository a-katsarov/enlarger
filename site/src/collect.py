#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Step 1 of the site, run only when the grain measurements change: gathers the numbers and the sample
pictures into .stage/, beside public/. Nothing that is there already is touched: build.py puts the new data and pictures
in their places, together with the pages made from them.

It needs the measuring runs, which are not in Git (desktop/filmcheck/grain/README.md). There may be several,
the oldest first; a film is read from the newest one that has a result for it, and that result must be complete:

    MF_SITE_RUNS=<run folder>:<newer run folder> python3 site/src/collect.py && python3 site/src/build.py

Which samples count is decided by registry.json alone: the windows in use, of the scans that passed the quality check.
A film without any has no usable scan, whatever else is on record about it. The short notes about some films' scans come
from _check/site_notes.json of the newest run that has it. src/other_film.json names the scans that are of another film
than the one they stand for ({film: {scan: its name}}), so that no page calls them a scan of the film itself.

Only the measured windows are shown, never a larger part of a scan. They must be flat patches in which the photograph
cannot be recognised, so somebody looks at each one: src/looked_at.txt has the hash of every scan tile that was looked
at, and a tile that is not there stops this script. After looking at the files it lists, add them with --looked. One
that can be recognised goes into SUBJECT, and its scan is left out. A scan under a free licence
(FREE) is shown with its author, source and licence. Any other is shown without a name, as "real film scan".

A scan that somebody sent us is shown only if src/contributors.json says that they agreed. Every scan counts as sent to us
unless its source is on one of the sites in PUBLIC and the registry does not say "contributed". One entry per person and
film:

    {"film": "<key>", "scans": [<idx in registry.json>], "name": "...", "link": "https://...",
     "consent": {"name": true, "crops": true, "full_frames": false}}

What is not true there is not done: no "crops", no picture; no "name", no name. Write the name here only if they agreed
to it: this file is public too. "full_frames" is read by nothing yet.

Where the scans of a film were brought to one sharpness before they were compared (fingerprint.py, even_out: a lab's machine
sharpens, another scanner blurs), the tiles are shown as they were compared and data.json says so ("even"). The look is asked for
all the same tile, as it was scanned.

Pictures carry no metadata: a PNG is written from its pixels alone, and a tile that is already a JPEG is copied as it
is (compressing grain twice would change it) once it is sure to hold nothing but the picture.
"""
import hashlib
import json
import os
import re
import shutil
import sys
from functools import lru_cache
from pathlib import Path
from statistics import median
from urllib.parse import unquote, urlsplit

import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter

SRC = Path(__file__).resolve().parent
REPO = SRC.parents[1]
STAGE = SRC.parent / ".stage"
TILES = STAGE / "tiles"
RUNS = [Path(p) for p in reversed(os.environ["MF_SITE_RUNS"].split(os.pathsep))]       # the newest first
os.environ["MF_GRAIN_RUN"] = str(RUNS[0])                                             # common.py knows one run only
sys.path.insert(0, str(REPO / "desktop" / "filmcheck" / "grain"))
from common import REGISTRY, band_of, good_scans                                       # noqa: E402

REG = json.load(open(REGISTRY))["films"]
LIB = json.load(open(REPO / "core" / "data" / "films.json"))["films"]
OTHER = json.load(open(SRC / "other_film.json"))
GIVEN = json.load(open(SRC / "contributors.json"))
BANDS = ("dark", "mid", "light")
PUBLIC = {"flickr.com", "commons.wikimedia.org", "unsplash.com", "archive.org"}


def licence_url(name):
    """the page of a free licence, or None: a licence that is not here does not let us show the scan. GFDL is not here: it
    asks for its whole text beside every copy"""
    if name == "CC0":
        return "https://creativecommons.org/publicdomain/zero/1.0/"
    if name == "Public domain":
        return "https://creativecommons.org/publicdomain/mark/1.0/"
    m = re.fullmatch(r"CC (BY|BY-SA) (2\.0|2\.5|3\.0|4\.0)(?: ([a-z]{2}))?", name or "")
    return f"https://creativecommons.org/licenses/{m[1].lower()}/{m[2]}/" + (f"{m[3]}/" if m[3] else "") if m else None


SUBJECT = set()     # (film, window) where the scan shows something that can be recognised: none so far


def windows_of(k):
    """the names of the windows that count for this film"""
    f = REG.get(k, {"scans": [], "windows": []})
    good = good_scans(f)
    return {w["name"] for w in f["windows"] if w["use"] and w["scan"] in good and w.get("tone") is not None}


def scan_file(folder, window):
    return next((p for p in (folder / f"{window}_scan_{x}" for x in ("col444.png", "col.jpg", "lum.jpg")) if p.exists()), None)


def evened(k, window):
    """was this scan brought to the sharpness of the film's other scans before it was compared, by more than can be overlooked?
    None, or (how strong its grain was, how strong it was compared)"""
    p, q = run_of(k) / k / f"{window}_scan_lum.jpg", run_of(k) / k / f"{window}_even_lum.png"
    if not p.exists() or not q.exists():
        return None
    a, b = (float(np.std(x - gaussian_filter(x, 2.0))) for x in (np.asarray(Image.open(f).convert("L"), float) for f in (p, q)))
    return (a, b) if max(a, b) > 1.25 * min(a, b) else None


@lru_cache(None)
def run_of(k):
    """the newest run with a result for this film. fingerprint.py copies the results of the other films along, so a result
    that is the same as in an older run, and has no pictures, is not one of its own. A result of its own must be complete"""
    want, tag = windows_of(k), "fp" if any(f["key"] == k and "grain_fp" in f for f in LIB) else "cur"
    result = lambda r: r / "_grain" / f"{k}_fp_vs_left.json"
    for i, r in enumerate(RUNS):
        old = next((o for o in RUNS[i + 1:] if result(o).exists()), None)
        if not (r / k).exists() and (not result(r).exists() or old and result(r).read_bytes() == result(old).read_bytes()):
            continue
        have = {x["name"] for x in json.load(open(result(r)))} if result(r).exists() else set()
        bad = sorted(w for w in want if w not in have or not scan_file(r / k, w)
                     or not any((r / k / f"{w}_{tag}_{x}").exists() for x in ("col444.png", "lum.jpg")))
        if bad:
            sys.exit(f"{k}: the result in {r.name} is not complete: {', '.join(bad)}")
        return r
    sys.exit(f"{k}: no run has a result for it")


def rows_of(k):
    want = windows_of(k)
    return [r for r in json.load(open(run_of(k) / "_grain" / f"{k}_fp_vs_left.json")) if r["name"] in want] if want else []


def look():
    """every scan tile that would be shown must have been looked at"""
    p = SRC / "looked_at.txt"
    seen = set(p.read_text().split()) if p.exists() else set()
    files = {hashlib.sha1(f.read_bytes()).hexdigest()[:16]: f for k in REG for w in windows_of(k) for f in [scan_file(run_of(k) / k, w)]}
    fresh = {h: f for h, f in files.items() if h not in seen}
    if fresh and "--looked" not in sys.argv:
        sys.exit("\n".join(["Look at these scans, then run again with --looked:"] + [str(f) for f in fresh.values()]))
    p.write_text("\n".join(sorted(seen | set(files))) + "\n")


def notes():
    """one plain sentence for a film, about its scans; public text, so no names, links or addresses"""
    p = next((p for p in (r / "_check" / "site_notes.json" for r in RUNS) if p.exists()), None)
    if not p:
        sys.exit("no run has _check/site_notes.json, the notes about the films' scans")
    out = json.load(open(p))
    who = {s["author"].lower() for f in REG.values() for s in f["scans"] if len(s.get("author") or "") > 3}
    for k, t in out.items():
        assert isinstance(t, str) and not re.search(r"https?:|www\.|@|/home/|\.jpe?g|\.tif", t) and not any(a in t.lower() for a in who), (k, t)
    return out


def tile(film, window, tag, colour, name):
    """copies one sample; returns its path under img/, or None when there is no such tile"""
    names = [f"{window}_{tag}_col444.png", f"{window}_{tag}_col.jpg"] if colour else [f"{window}_{tag}_lum.jpg", f"{window}_{tag}_lum.png"]
    src = next((p for p in (run_of(film) / film / n for n in names) if p.exists()), None)
    if src is None:
        return None
    im = Image.open(src)
    (TILES / name).parent.mkdir(parents=True, exist_ok=True)
    if src.suffix == ".jpg" and max(im.size) <= 300:
        raw = src.read_bytes()
        assert not {"exif", "icc_profile", "comment", "photoshop", "xmp"} & set(im.info), src
        (TILES / f"{name}.jpg").write_bytes(raw)
        return f"img/tiles/{name}.jpg"
    side = min(300, *im.size)                  # a few windows are smaller than 300 px
    clean = Image.fromarray(np.asarray(im.convert("RGB" if colour else "L").crop((0, 0, side, side))))
    clean.save(TILES / f"{name}.webp", lossless=True, method=6)
    return f"img/tiles/{name}.webp"


def scans_at(k, idx):
    """the registry entries of one scan: a few have two, the later one with less in it"""
    return [s for s in REG[k]["scans"] if s["idx"] == idx]


def published(s):
    """found on one of the sites where people publish their photos. Anything else (an issue of this repository, an address,
    an empty source, a site we do not know, or "contributed" in the registry) was sent to us"""
    def host(x):
        u = urlsplit(x if "://" in x else "https://" + x)
        return (u.hostname or "").removeprefix("www.") if u.scheme in ("http", "https") and "@" not in u.netloc else ""
    return not s.get("contributed") and bool(s.get("source")) and all(host(x) in PUBLIC for x in (s["source"], s.get("page")) if x)


def entries(k, idx):
    return [x for x in GIVEN if x["film"] == k and idx in x["scans"]]


def hidden(k, idx, window):
    """why this scan may not be shown, or None. Whatever is not clear is not shown"""
    S, E = scans_at(k, idx), entries(k, idx)
    if (k, window) in SUBJECT:
        return "subject"
    if E or not all(published(s) for s in S):
        return None if E and all(x.get("consent", {}).get("crops") is True for x in E) else "consent"
    if any("wikimedia.org" in str(s["source"]) + str(s["page"]) for s in S) and (
            not any(s["licence"] for s in S) or not any((s["author"] or "?") != "?" for s in S)):
        return "unknown"                       # everything there has an author and a licence: ours is only not on record
    return None


def credit(k, idx):
    """who is named beside a scan that is shown; None for a published one without a free licence"""
    S, E = scans_at(k, idx), entries(k, idx)
    if E:
        named = E[0].get("consent", {}).get("name") is True
        return {"contributor": E[0]["name"] if named else None, "link": E[0].get("link") if named else None}
    s = next((s for s in S if s["licence"]), None)
    if not s:
        return None
    page = s["page"] or s["source"]
    title = unquote(page.split("File:")[1]).replace("_", " ") if "/wiki/File:" in page else f"a photograph on {urlsplit(page).hostname}"
    return {"author": s["author"], "licence": s["licence"], "licence_url": licence_url(s["licence"]), "page": page, "title": title}


def check(status, said):
    """all that can be wrong, before anything is written"""
    bad = [f"{f['key']}: a measured grain without a usable scan" for f in LIB if "grain_fp" in f and not windows_of(f["key"])]
    for f in LIB:
        k = f["key"]
        rows = rows_of(k)
        for idx in {r["scan"] for r in rows}:
            for s in scans_at(k, idx):
                if s["licence"] and not entries(k, idx) and published(s):
                    if not licence_url(s["licence"]):
                        bad.append(f"{k}, scan {idx}: the licence {s['licence']!r} is not one that lets us show it")
                    elif not s["author"] or not str(s["page"] or s["source"]).startswith("https://"):
                        bad.append(f"{k}, scan {idx}: {s['licence']} needs an author and a page")
        if rows:
            st = status.get(title(f))
            got = {b: sum(band_of(r["tone"]) == b for r in rows) for b in BANDS}
            if not st or got != {b: st["areas"][b]["areas"] for b in BANDS}:
                bad.append(f"{k}: docs/film-scans/status.md does not agree with the measurements ({got}); run needs.py")
    for k, o in OTHER.items():
        if k not in said and rows_of(k):
            bad.append(f"{k}: in other_film.json, but without a note")
        bad += [f"{k}: other_film.json names scan {i}, which is not in the registry" for i in o if not scans_at(k, int(i))]
    for x in GIVEN:
        if x["film"] not in REG or not all(scans_at(x["film"], i) for i in x["scans"]) or not isinstance(x.get("consent"), dict):
            bad.append(f"contributors.json: no such film or scan, or no consent: {x['film']} {x['scans']}")
    if bad:
        sys.exit("\n".join(bad))


def title(f):
    return f"{ {'CINESTILL': 'CineStill'}.get(f['brand'], f['brand'].capitalize())} {f['name']}"


def typical(rows, side):
    """per tone band, the window whose distance is nearest to the band's median: a typical one, not the best"""
    out = []
    for b in BANDS:
        X = [r for r in rows if band_of(r["tone"]) == b]
        if X:
            m = median(r[side]["D"] for r in X)
            out.append(min(X, key=lambda r: (abs(r[side]["D"] - m), r["name"])))
    return out


def factors(r, side):
    """scan, app: the value in the scan and in the grain the app uses; ok: within tolerance"""
    return {f: {"scan": round(n["scan"], 3), "app": round(n["ours"], 3), "ok": n["ok"]}
            for f, n in r[side]["f"].items() if n["ok"] is not None}


def status_table():
    """docs/film-scans/status.md: the priority and the areas per tone, by the film's name"""
    out = {}
    for line in open(REPO / "docs" / "film-scans" / "status.md"):
        c = [x.strip() for x in line.strip().strip("|").split("|")]
        if len(c) == 11 and c[0].isdigit():
            areas = {}
            for b, v in zip(BANDS, c[6:9]):
                n, s = re.search(r"(\d+) \((\d+)\)", v).groups()
                areas[b] = {"areas": int(n), "scans": int(s), "covered": "✅" in v}
            out[c[1]] = {"rank": int(c[0]), "need": c[2].split(" ", 1)[1], "areas": areas, "good_scans": int(c[9])}
    return out


def examples(films):
    """for each property two of our own renders, one with little of it and one with a lot, as alike as possible
    otherwise: about the same tone and, except for strength itself, about the same strength. Only mid and light
    windows with enough grain to be seen on a screen."""
    R = [(k, r) for k, f in films.items() if f["written"] and f["measured"] for r in rows_of(k)
         if 100 <= r["tone"] <= 215 and (run_of(k) / k / f"{r['name']}_fp_lum.jpg").exists()
         and min(Image.open(run_of(k) / k / f"{r['name']}_fp_lum.jpg").size) >= 300]
    out = {}
    for f in {x for _, r in R for x in r["fp"]["f"]} - {"sshape"}:
        colour = f in ("cstrength", "csize", "ccorr")
        X = [(k, r, r["fp"]["f"][f]["ours"]) for k, r in R if r["fp"]["f"].get(f, {}).get("ok") is not None
             and (not colour or (run_of(k) / k / f"{r['name']}_fp_col444.png").exists())]
        best = None
        for i, (ka, ra, va) in enumerate(X):
            for kb, rb, vb in X[i + 1:]:
                if ka == kb or abs(ra["tone"] - rb["tone"]) > 20:
                    continue
                sa, sb = (z["fp"]["f"]["strength"]["ours"] for z in (ra, rb))
                if f != "strength" and (max(sa, sb) / min(sa, sb) > 1.3 or min(sa, sb) < 6):
                    continue
                if best is None or abs(va - vb) > best[0]:
                    best = (abs(va - vb), sorted([(va, ka, ra), (vb, kb, rb)], key=lambda x: x[0]))
        out[f] = [{"film": k, "tone": round(r["tone"]), "value": round(v, 3), "colour": colour,
                   "img": tile(k, r["name"], "fp", colour, f"p-{f}-{side}")}
                  for side, (v, k, r) in zip(("low", "high"), best[1])]
    return out


def main():
    status, said = status_table(), notes()
    check(status, said)
    look()
    shutil.rmtree(STAGE, ignore_errors=True)
    TILES.mkdir(parents=True)
    films = {}
    for f in LIB:
        k = f["key"]
        d = windows_of(k)
        e = {"key": k, "brand": f["brand"], "name": f["name"], "title": title(f), "process": f["process"], "iso": f["iso"],
             "kelvin": f["kelvin"], "slide": bool(f.get("slide")), "mono": bool(f.get("mono")),
             "measured": bool(d), "written": "grain_fp" in f, "note": said.get(k)}
        if d:
            side, tag = ("fp", "fp") if e["written"] else ("left", "cur")       # the grain the app uses
            e["status"] = status[title(f)]
            allrows = json.load(open(run_of(k) / "_grain" / f"{k}_fp_vs_left.json"))
            rows = sorted(rows_of(k), key=lambda r: (r["tone"], r["name"]))
            assert all(r["left_tag"] == "cur" for r in rows) or e["written"], k
            e["left_out"] = len(allrows) - len(rows)            # windows of scans that failed the quality check
            order = {s: i for i, s in enumerate(dict.fromkeys(r["scan"] for r in rows), 1)}
            usual = {r["name"] for r in typical(rows, side)}
            e["samples"], e["credits"] = [], {}
            for n, r in enumerate(rows, 1):
                no, hide = order[r["scan"]], hidden(k, r["scan"], r["name"])
                if not hide and credit(k, r["scan"]):
                    e["credits"][no] = credit(k, r["scan"])
                even = evened(k, r["name"])
                x = {"n": n, "tone": round(r["tone"]), "band": band_of(r["tone"]), "typical": r["name"] in usual, "scan_no": no,
                     "other": OTHER.get(k, {}).get(str(r["scan"])), "hide": hide, "even": None if not even else "sharp" if even[0] > even[1] else "soft", "f": factors(r, side), "d": round(r[side]["D"], 1),
                     "app": tile(k, r["name"], tag, not e["mono"], f"{k}/{n}-enlarger"),
                     "scan": None if hide else tile(k, r["name"], "even" if even else "scan", not e["mono"], f"{k}/{n}-scan")}
                assert x["app"] and (x["scan"] or hide), (k, n)
                x["px"] = min(Image.open(STAGE / i.removeprefix("img/")).width for i in (x["app"], x["scan"]) if i)
                e["samples"].append(x)
        films[k] = e
    # one film through the tones: the one measured in all three bands whose strength changes the most
    three = {k: typical(rows_of(k), "fp") for k, f in films.items() if f["written"] and f["measured"]
             and len({x["band"] for x in f["samples"]}) == 3}
    change = lambda R: max(x["fp"]["f"]["strength"]["ours"] for x in R) / min(x["fp"]["f"]["strength"]["ours"] for x in R)
    tk = max(three, key=lambda k: change(three[k]))
    tones = {"film": tk, "tiles": [{"tone": round(r["tone"]), "band": band_of(r["tone"]),
                                    "img": tile(tk, r["name"], "fp", False, f"tone-{band_of(r['tone'])}")} for r in three[tk]]}
    W = [f for f in films.values() if f["written"]]
    data = {"films": films, "examples": examples(films),
            "tones": tones,
            "totals": {"films": len(films), "measured": sum(f["measured"] for f in films.values()), "written": len(W),
                       "scans": sum(len(x["scans"]) for x in REG.values()),
                       "areas": sum(bool(w.get("use")) for x in REG.values() for w in x["windows"])}}
    (STAGE / "data.json").write_text(json.dumps(data, ensure_ascii=False, indent=1))       # last: it says that all is there
    print(data["totals"], "tones:", tk, tones)
    for f, x in data["examples"].items():
        print(f, [(y["film"], y["tone"], y["value"], y["img"]) for y in x])
    x = [p for p in TILES.rglob("*") if p.is_file()]
    print(len(x), "tiles", sum(p.stat().st_size for p in x) // 1024, "KB")


if __name__ == "__main__":
    main()
