#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Step 2 of the site: makes public/ from src/data.json, the words in src/<language>/ and the files in src/static/.

    python3 site/src/build.py
    python3 -m http.server 8790 --bind 127.0.0.1 --directory site/public

If collect.py has left new data and pictures in .stage/, they are used, and take the place of the old ones together with
the new pages. All is made aside first: if anything fails, public/ stays as it was. Nothing in public/ is written by hand;
the grain pictures in public/img/tiles/ are the one thing this script cannot make again: collect.py does.

The charts, the papers and the technical details come from src/science.json, made by science.py from the core's own data.

Needs only Python. English is at the root; another language is a folder beside src/en with the same files
(strings.json and the pages), added to LANGS: its pages go to public/<language>/.
"""
import html
import json
import math
import os
import re
import shutil
import sys
from pathlib import Path

SRC = Path(__file__).resolve().parent
sys.path.insert(0, str(SRC))
sys.dont_write_bytecode = True
import charts                                                                              # noqa: E402
from charts import Plot                                                                    # noqa: E402

PUB = SRC.parent / "public"
LANGS = ["en"]
ADDRESS = "https://a-katsarov.github.io/enlarger/"
REPO = "https://github.com/a-katsarov/enlarger"
EMAIL = "enlarger@katsarov.org"             # the only address on the site, and only here
BANDS = ("dark", "mid", "light")
BADGES = ("most", "needed", "helpful", "well", "none")
WELL_MATCH = 90            # the smallest match of a "well matched" film, in %
MATCH_IS = "is the share of measures in which Enlarger's grain is close enough to the scan, counted over all samples of the film. It is about the grain only, not the colours or the brightness."
SMALL = 300                # a sample is this wide, or smaller

esc = html.escape
STAGE, NEW = SRC.parent / ".stage", SRC.parent / ".new"
FRESH = (STAGE / "data.json").exists()
D = json.load(open((STAGE if FRESH else SRC) / "data.json"))
FILMS = D["films"]
SCI = json.load(open(SRC / "science.json"))
FULL = SCI["full"]                          # the films with a full analysis


# ------------------------------------------------------------------ the app's own icons and film boxes (desktop/gui/app.js)

def ico(p):
    return f'<svg class="ico" viewBox="0 0 24 24" aria-hidden="true">{p}</svg>'


INFO = ico('<circle cx="12" cy="12" r="9.5"/><path d="M12 11v6M12 7.5v.5"/>')
SEARCH = ico('<circle cx="10.5" cy="10.5" r="6.5"/><path d="m15.5 15.5 5 5"/>')
COMPUTER = ('<svg width="36" height="32" viewBox="0 0 36 32" aria-hidden="true"><rect x="1" y="2" width="34" height="23" rx="3.5" fill="#e9e2d6"/>'
            '<rect x="4" y="5" width="28" height="17" rx="1.5" fill="#1a1614"/><rect x="15" y="25" width="6" height="3.5" fill="#e9e2d6"/>'
            '<rect x="10" y="28" width="16" height="3" rx="1.5" fill="#e9e2d6"/><circle cx="18" cy="13.5" r="5.3" fill="#d63a26"/>'
            '<polygon points="18,11.1 20.08,12.3 20.08,14.7 18,15.9 15.92,14.7 15.92,12.3" fill="#1a1614"/></svg>')
PHONE = ('<svg width="36" height="32" viewBox="0 0 36 32" aria-hidden="true"><rect x="9" y="1" width="18" height="30" rx="3.5" fill="#e9e2d6"/>'
         '<rect x="11" y="5" width="14" height="21" rx="1.2" fill="#1a1614"/><rect x="15" y="2.4" width="6" height="1.3" rx=".65" fill="#1a1614"/>'
         '<rect x="15" y="27.6" width="6" height="1.4" rx=".7" fill="#1a1614"/><circle cx="18" cy="15.5" r="5.03" fill="#d63a26"/>'
         '<polygon points="18,13.22 19.97,14.36 19.97,16.64 18,17.78 16.03,16.64 16.03,14.36" fill="#1a1614"/></svg>')

BOX = [tuple(x.split()) for x in """
^portra160 #E9B949 #1A1410 #8A1C2B #FFF4E8
^portra #E9B949 #1A1410 #C8102E #FFF4E8
^ektar #B3262A #FFF4E8 #E9B949 #1A1410
^gold #F2B233 #1A1410 #B3262A #FFF4E8
^(vista|ultra|precisa) #C8202E #F4F1EA #F4F1EA #C8202E
^trix #141414 #F2C230 #F2C230 #141414
^tmax #F2C230 #111111 #111111 #F2C230
^kodachrome #F2B533 #1B1A18 #C3272B #FFF4DC
^(e100|extracolor) #2B4E9B #F2F6FF #E9B949 #14213D
^elitechrome #1E3F7C #F8E9C9 #F2B533 #1B1A18
^(elite100xpro|superia200xpro|xproslide) #E2463A #FFF1E8 #1B1A18 #F4F1EA
^elite #D79B2A #1B1A18 #A8231F #FFF4DC
^bw400cn #24221F #F2B533 #F2B533 #1B1A18
^hie #5E1A1A #F3E3DA #1B1A18 #E9D3C9
^(superia|xtra) #1E7A46 #F4FFF6 #D7263D #FFFFFF
^velvia #123B2A #E9F6EE #7FC69A #0E2A1E
^provia #245AA8 #F4F1EA #F4F1EA #245AA8
^astia #B8507F #F4F1EA #F4F1EA #B8507F
^sensia #D1532A #F4F1EA #F4F1EA #D1532A
^pro400h #E6EEF0 #1C3A3A #3E8E7A #FFFFFF
^pro\\d #E9ECE6 #1E7A46 #1E7A46 #F4F1EA
^reala #2B6BB3 #F4F1EA #F4F1EA #2B6BB3
^acros #2A2927 #E9E5DC #1E7A46 #F4F1EA
^neopan #2A2927 #E9E5DC #8A1F3A #F4F1EA
^cinestill800 #1C1A1A #F5E9DA #E23B2E #FFFFFF
^cinestill400 #1C2626 #E3F0EE #2A8A8A #EEFCFA
^xp2 #E8E3D8 #1B1A18 #C3272B #F4F1EA
^(hp5|hps|fp4|panf|delta) #EEEAE2 #111111 #111111 #EEEAE2
^apx #1B3F8A #F4F1EA #F4F1EA #1B3F8A
^(retro|ortho|ir400) #1B2A3B #E7EDF3 #C62828 #F4F1EA
^redscale #7D1717 #F8E0D8 #E2463A #FFF1E8
""".strip().splitlines()]


def look(k):
    c = next((b[1:] for b in BOX if re.search(b[0], k)), ("#8A8178", "#EFE9E1", "#1B1A18", "#EFE9E1"))
    return "--bx-bg:%s;--bx-ink:%s;--bx-bb:%s;--bx-bi:%s" % c


def cat(f):
    return "cine" if f["key"].startswith("cinestill") else "bw" if f["mono"] else "slide" if f["slide"] else "neg"


def short(f):
    iso, out = str(f["iso"]), []
    for x in f["name"].split(" "):
        if x == iso:
            continue
        out.append(x[:-len(iso)] if x.endswith(iso) and re.search(r"[A-Za-z]$", x[:-len(iso)]) else x)
    return (" ".join(out) or f["name"]).upper()


def match(xs):
    """the share of measures within tolerance over these samples, in %"""
    v = [m["ok"] for x in xs for m in x["f"].values()]
    return 100 * sum(v) / len(v)


def film_match(f):
    return match(f["samples"]) if f["measured"] else None


def scans_of(f):
    return len({x["scan_no"] for x in f["samples"]})


def checked(f):
    """the tones with at least one sample from a good scan"""
    return [b for b in BANDS if f["measured"] and f["status"]["areas"][b]["areas"]]


def only(f):
    """", light tones only": what the match of a film says nothing about must not be missed"""
    t = checked(f)
    return "" if len(t) == 3 else f", {join(t)} tones only"


def grey(t):
    """a tone of 0 to 255 in words"""
    return next(w for top, w in ((30, "almost black"), (60, "very dark grey"), (90, "dark grey"), (125, "darker middle grey"), (150, "middle grey"),
                                 (171, "lighter middle grey"), (205, "light grey"), (235, "very light grey"), (256, "almost white")) if t < top)


def badge_of(f):
    """exactly one per film: the tier of docs/film-scans/status.md; a film of its last tier that is also checked in
    all three tones, two of them with enough scans, and close to its scans is "well"; a film without a usable scan is
    "none", even where the list still ranks it. The filter "most" shows the "none" ones too (films.js, WANTED)"""
    if not f["measured"]:
        return "none"
    tier = {"most needed": "most", "needed": "needed", "helpful": "helpful"}[f["status"]["need"]]
    covered = sum(a["covered"] for a in f["status"]["areas"].values())
    ok = (tier == "helpful" and len(checked(f)) == 3 and covered >= 2 and film_match(f) >= WELL_MATCH)
    return "well" if ok else tier


def many(n, word):
    return f"{n} {word}{'' if n == 1 else 's'}"


def pc(v):
    return f"{math.floor(v + .5)}\u00a0%"


def join(xs):
    xs = list(xs)
    return xs[0] if len(xs) == 1 else ", ".join(xs[:-1]) + " and " + xs[-1]


class Site:
    def __init__(self, lang):
        self.lang, self.dir = lang, SRC / lang
        self.s = json.load(open(self.dir / "strings.json"))
        self.src, self.papers, self.facts = (json.load(open(self.dir / f"{n}.json")) for n in ("sources", "papers", "film_facts"))
        self.out = NEW if lang == "en" else NEW / lang

    # -------------------------------------------------------------- parts

    def page(self, name, title, desc, body, here=""):
        depth = name.count("/") + (self.lang != "en")
        up, home = "../" * depth, "../" * name.count("/")
        body = re.sub(r'(src|href)="(img|fonts)/', rf'\1="{up}\2/', body)
        body = body.replace('href="credits.html"', f'href="{home}credits.html"')
        s, n = self.s, self.s["nav"]
        links = "".join(f'<a href="{home}{h}"{" aria-current=page" if here == k else ""}>{n[k]}</a>'
                        for k, h in (("home", "index.html"), ("films", "films/index.html"), ("papers", "papers.html"), ("grain", "grain.html"), ("science", "science.html"), ("help", "help.html")))
        if 'class="wipe"' in body:
            body += f'\n<script src="{up}papers.js"></script>'
        if 'class="chart' in body:
            body += f'\n<script src="{up}charts.js"></script>'
        f = s["foot"]
        doc = f"""<!DOCTYPE html>
<html lang="{self.lang}">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{esc(title)}</title>
<meta name="description" content="{esc(desc)}">
<meta name="theme-color" content="#0A0505">
<link rel="canonical" href="{ADDRESS}{"" if self.lang == "en" else self.lang + "/"}{"" if name == "index.html" else name}">
<link rel="icon" href="{up}img/enlarger.svg" type="image/svg+xml">
<link rel="stylesheet" href="{up}site.css">
</head>
<body>
<header class="top"><a class="brand" href="{home}index.html"><img class="logo" src="{up}img/enlarger.svg" width="26" height="26" alt=""><span class="word">ENLARGER</span></a>
<nav class="seg wide" aria-label="{n['menu']}">{links}</nav>
<a class="btn small dl" href="{home}index.html#download">{n['download']}</a></header>
<main>
{body}
</main>
<footer><div class="wrap"><p>{f['note']}</p>
<p class="foot-l"><a href="{REPO}">{f['source']}</a><a href="{REPO}/blob/master/LICENSE">{f['licence']}</a><a href="{home}credits.html">{f['credits']}</a><a href="{home}contact.html">{f['contact']}</a><span class="lamp-on"><i></i>{f['lamp']}</span></p></div></footer>
</body>
</html>
"""
        p = self.out / name
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(doc)

    def fill(self, name, **v):
        t = self.says((self.dir / name).read_text())
        out = re.sub(r"\{\{(\w+)\}\}", lambda m: str(v[m[1]]), t)
        return out

    def badge(self, b):
        mark = {"most": "●●●", "needed": "●●", "helpful": "●", "well": "✓", "none": "–"}[b]
        return f'<span class="badge {b}"><i aria-hidden="true">{mark}</i>{self.s["badges"][b][0]}</span>'

    def progress(self, f):
        got = checked(f)
        return '<span class="tones">' + "".join(
            f'<span class="{"yes" if b in got else "no"}"><i aria-hidden="true">{"✓" if b in got else "–"}</i> {self.s["band"][b]}<span class="vh">{" checked" if b in got else " not checked"}, </span></span>'
            for b in BANDS) + "</span>"

    def like(self, big=False):
        """the caption over a film's or a paper's name: what we have is similar to the product, not the product"""
        return f'<span class="like{" big" if big else ""}">{self.s["like"][1 if big else 0]}</span> '

    def box(self, f, prefix="", under=None, link=True):
        s, k = self.s, f["key"]
        chip = s["bwchip"] if f["process"] == "B&W" else f["process"]
        iso = f"ISO {f['iso']}/{round(10 * math.log10(f['iso']) + 1)}°" + (f" · {f['kelvin']}K" if f["kelvin"] != 5500 else "")
        inner = (f'<span class="flap" style="{look(k)}">{self.like()}<span class="flap-top"><span class="maker">{esc(f["brand"])}</span><span class="chip">{esc(chip)}</span></span>'
                 f'<span class="short{" long" if len(short(f)) > 12 else ""}">{esc(short(f))}</span><span class="iso">{f["iso"]}</span><span class="band">{esc(s["kind"][cat(f)])}<span class="bi"> · {iso}</span></span></span>')
        if not link:
            return f'<div class="fbox still" aria-hidden="true">{inner}</div>'
        if under is None:
            far = (f"<b>{pc(film_match(f))}</b> match{only(f)} · {many(scans_of(f), 'scan')}{' of another film' if self.others(f) else ''}") if f["measured"] else '<span class="want">needs a first scan</span>'
            under = f'<span class="fstat">{self.badge(badge_of(f))}{self.progress(f)}</span><span class="fbase"><span>{far}</span></span>'
        words = f"{f['title']} {f['iso']} {f['process']}".lower()
        return (f'<a class="fbox" href="{prefix}{k}.html" data-cat="{cat(f)}" data-w="{esc(words)}" data-help="{badge_of(f)}" data-tones="{len(checked(f))}"'
                f' data-rank="{f["status"]["rank"] if f["measured"] else 0}" data-off="{f"{100 - film_match(f):.4f}" if f["measured"] else ""}" data-name="{esc(f["title"])}">{inner}'
                f'<span class="fname"><b>{esc(f["title"])}</b></span>{under}</a>')

    def wrong(self, x):
        """in plain words, where this sample is off"""
        return [self.s["off"][q][0 if m["app"] > m["scan"] else 1] for g in self.s["groups"] for q in g["f"]
                for m in [x["f"].get(q)] if m and not m["ok"]]

    def compare(self, f, x, all_measures=False):
        """one sample: the film scan and Enlarger's grain, touching, always in this order"""
        s, t, tone = self.s, esc(f["title"]), self.s["band"][x["band"]].lower()
        im = lambda side, what: f'<img loading="lazy" src="{x[side]}" width="{x["px"]}" height="{x["px"]}" alt="{what}, {tone} tone">'
        label = f"Scan of {esc(x['other'])}" if x.get("other") else s["scan"]
        if x.get("even") and x["scan"]:
            label += f", {s['even']['label']}"
        scan = im("scan", label if x.get("other") else f"{t}, {label.lower()}") if x["scan"] else f'<span class="hid">{s["hidden"][x["hide"]]}</span>'
        cells = f'<div class="print ref"><span class="im">{scan}</span><b>{label}</b></div><div class="print"><span class="im">{im("app", f"{t}, Enlarger")}</span><b>Enlarger</b></div>'
        ok, off = sum(m["ok"] for m in x["f"].values()), self.wrong(x)
        table = self.table(x) if all_measures else ""
        size = f' style="--px:{x["px"]}px"' if x["px"] < SMALL else ""
        few = f'<p class="small muted">{s["untaken"]}</p>' if "csize" not in x["f"] and not f["mono"] else ""
        return (f'<figure class="cmp"{size}><div class="easel"><span class="ruler"></span><div class="prints">{cells}</div></div>'
                f'<figcaption><p class="kicker">{s["band"][x["band"]]} tones, {grey(x["tone"])}{" · a smaller patch" if size else ""}</p>'
                f'<p class="fig">{ok} of {len(x["f"])} measures match</p>{few}'
                f'<p>{"<b>Where it is off:</b> " + "; ".join(off) + "." if off else "It is close enough to the scan in every measure."}</p>'
                f'<label class="check-row"><input type="checkbox" class="zoom"><span class="tick"><i></i></span>Look closer, 3×</label>'
                f'{table}<p class="src">{s["even"][x["even"]] + " " if x.get("even") and x["scan"] else ""}{self.credit(f, x)}</p></figcaption></figure>')

    def credit(self, f, x):
        c = f["credits"].get(str(x["scan_no"]))
        if x["hide"]:
            return ""
        if not c:
            out = f'Scan of {esc(x.get("other") or "real film")}. <a href="credits.html">About these pictures</a>.'
        elif "author" in c:
            out = (f'A piece of <a href="{esc(c["page"])}">{esc(c["title"])}</a> by {esc(c["author"])}, '
                   f'<a href="{c["licence_url"]}">{c["licence"]}</a>. Cropped{", scaled and evened out" if x.get("even") else " and scaled"}.')
        else:
            who = f'<a href="{esc(c["link"])}">{esc(c["contributor"])}</a>' if c["link"] else esc(c["contributor"] or "a photographer who prefers not to be named")
            out = f"Scanned and contributed by {who}. Shown with permission."
        return (f'<b>Scan {x["scan_no"]}.</b> ' if scans_of(f) > 1 else "") + out

    # -------------------------------------------------------------- pages

    def around(self, a, b, end=""):
        return (f'<nav class="wrap around" aria-label="Other films"><a class="btn ghost" href="{a["key"]}{end}.html">← {esc(a["title"])}</a>'
                f'<a class="btn ghost" href="index.html">All films</a><a class="btn ghost" href="{b["key"]}{end}.html">{esc(b["title"])} →</a></nav>')

    def note(self, f):
        return f'<p class="about">{esc(f["note"])}</p>' if f["note"] else ""

    def others(self, f):
        """the other films this one is compared with; "" if at least one of its scans is of the film itself"""
        o = list(dict.fromkeys(x.get("other") for x in f["samples"]))
        return "" if None in o else join(o)

    def basis(self, f):
        n, k = scans_of(f), len(checked(f))
        alone = " and ".join(["a single scan"] * (n == 1) + ["a single tone"] * (k == 1))
        return (f'{many(len(f["samples"]), "sample")} from {many(n, "scan")}{f" of {esc(self.others(f))}" if self.others(f) else ""}, in {many(k, "tone")}'
                + (f'. <b class="only">It rests on {alone}</b>, so it says little about the rest of the film' if alone else "") + ".")

    def verdict(self, f):
        """every measure of the film: in how many of its samples it matches and, if it does not, which way it is off"""
        out = []
        for g in self.s["groups"]:
            for q in g["f"]:
                v = [x["f"][q] for x in f["samples"] if q in x["f"]]
                if v:
                    bad = [m for m in v if not m["ok"]]
                    over = sum(1 if m["app"] > m["scan"] else -1 for m in bad) >= 0
                    out.append((q, len(v) - len(bad), len(v), self.s["off"][q][0 if over else 1]))
        return out

    def needs(self, f):
        """what a tone lacks to have enough scans, by the rule of status.md: 3 samples, from 2 scans"""
        out = {}
        for b in BANDS:
            a = f["status"]["areas"][b] if f["measured"] else {"areas": 0, "scans": 0}
            scans, more = max(0, 2 - a["scans"]), max(0, 3 - a["areas"])
            out[b] = (f'needs {many(scans, "scan") if not a["scans"] else "1 more scan"}' if scans else f'needs {more} more sample{"s" * (more != 1)}' if more else "")
        return out

    def film(self, f, prev, nxt):
        s, t, b, key = self.s, f["title"], [], f["key"]
        note, need, bad = self.note(f), self.needs(f), badge_of(f)
        other = self.others(f) if f["measured"] else ""
        against = f"{many(scans_of(f), 'scan') if scans_of(f) > 1 else 'a scan'} of {other}" if other else "scans of the film"
        lede = (f"Its grain, checked against a scan of another film, {esc(other)}: we have none of {esc(t)} itself." if other else
                "Its grain, made from scans of the real film and checked against them." if f["written"] else
                "Its grain is checked against scans of the real film, but not made from them: grain made from these scans came no closer." if f["measured"] else
                "We have no usable scan of this film yet, so its grain has not been checked against the real film.")
        b.append(f'<section class="wrap head film-head"><div class="fh-box">{self.box(f, link=False)}</div><div><p class="kicker"><a href="index.html">All films</a> · {s["tabs"][cat(f)]}</p><h1>{self.like(True)}{esc(t)}</h1><div class="fstat">{self.badge(bad)}{self.progress(f)}</div><p class="lede">{lede}</p><p class="small muted">{self.s["own"].format(brand=esc(self.brand(f)))}</p></div></section>')
        cards = []
        for x in BANDS:
            X = [y for y in f.get("samples", ()) if y["band"] == x]
            tail = f'<p class="small want">{need[x][0].upper() + need[x][1:]}</p>' if need[x] else '<p class="small muted">Enough scans for this tone</p>'
            if X:
                cards.append(f'<div class="panel"><p class="kicker">{s["band"][x]}</p><p class="fig">{pc(match(X))} match</p><p class="small muted">{many(len(X), "sample")} from {many(len({y["scan_no"] for y in X}), "scan")}</p>{tail}</div>')
            else:
                cards.append(f'<div class="panel empty"><p class="kicker">{s["band"][x]}</p><p class="fig">not checked</p><p class="small muted">No usable scan with an even area in this tone.</p>{tail}</div>')
        send = '<a class="btn primary" href="../help.html">Send a scan of this film</a>'
        if f["measured"]:
            off = sorted((v for v in self.verdict(f) if v[1] / v[2] < .5), key=lambda v: v[1] / v[2])
            words = "; ".join(v[3] for v in off)
            b.append(f'<section class="wrap"><div class="panel sum"><div><p class="fig huge">{pc(film_match(f))} match{only(f)}</p><p class="small muted">the share of measures where the grain is close enough to the scan. Grain only, not colour or brightness. <a href="../grain.html#match">What is close enough?</a></p></div>'
                     f'<div><p>{self.basis(f)}</p>{note}<p>{"<b>Off in most samples:</b> " + words + "." if off else "<b>No measure is off in most samples.</b>"}</p></div>{send}</div><div class="cols3">{"".join(cards)}</div></section>')
        else:
            b.append(f'<section class="wrap"><div class="panel sum"><div><p class="fig huge">not measured</p></div><div><p>One good scan, with even areas in dark, mid and light tones, is enough to start. A second one, from another scanner, makes the result one to rely on.</p>{note}</div>{send}</div></section>')
        if f["measured"]:
            n = len(f["samples"])
            shown = {q for x in f["samples"] if x["typical"] for q, y in x["f"].items() if not y["ok"]}
            rest = [v[3] for v in off if v[0] not in shown]
            unlike = f'<p class="muted">{"This sample is" if len(checked(f)) == 1 else "These samples are"} closer than most in one thing. In most samples of this film also: {"; ".join(rest)}.</p>'.replace("one thing", "one thing" if len(rest) == 1 else "some things") if rest else ""
            typical = [x for x in f["samples"] if x["typical"]]
            free = [x for x in f["samples"] if x["scan"]]
            if free and not any(x["scan"] for x in typical):           # the typical ones may not be shown: at least one that may
                b.append(f'<section class="wrap"><h2 class="sec">A sample we may show</h2><p class="muted">The typical samples below are of scans that are not ours to show. This one is.</p>'
                         + self.compare(f, sorted(free, key=lambda x: x["d"])[len(free) // 2]) + "</section>")
            b.append(f'<section class="wrap"><h2 class="sec">A typical sample{" for each tone" if len(checked(f)) > 1 else ""}</h2>'
                     + "".join(self.compare(f, x) for x in f["samples"] if x["typical"])
                     + unlike + f'<div class="btns"><a class="btn primary" href="{key}-grain.html">{"All " + str(n) + " grain samples" if n > 1 else "The grain in detail"}</a></div></section>')
        b.insert(2, self.full(f) if key in FULL else "")
        b.append(self.details(f))
        b.append(self.around(prev, nxt))
        self.page(f"films/{key}.html", f"Similar to {t} · Enlarger", f"Enlarger's own film profile, similar to {t}: how close its grain is to {against}, and what scans it still needs.", "\n".join(b), "films")

    # -------------------------------------------------------------- the science

    def ev(self, what, home=""):
        """the label of a claim: what it rests on, and a link to the source"""
        kind, _, src = what.partition(":")
        name, text = self.src["kinds"][kind]
        t = f'<span class="ev {kind}" title="{esc(text)}">{name}</span>'
        return f'<a class="evl" href="{home}science.html#s-{src}">{t}</a>' if src else t

    def says(self, text, home=""):
        return re.sub(r"\{\{ev_([\w:]+)\}\}", lambda m: self.ev("model:mfilm" if m[1] == "mfilm" else m[1], home), text)

    def origin(self, k):
        return "print" if k in FULL else SCI["films"][k]["table"]

    def range_chart(self):
        rows = [("real", "Kodak Portra 160NC", "colour negative", 23.9), ("real", "Kodak Tri-X 400", "black-and-white negative", 21.7), ("real", "Fuji Reala 100", "colour negative", 18.2),
                ("real", "Fuji Velvia 50", "slide", 11.4), ("calm", "Nikon D3x", "camera", 13.7), ("calm", "Canon EOS 600D", "camera", 11.5), ("calm", "Canon S95", "pocket camera", 11.3), ("print", "A print on paper", "what you see", 6)]
        body = charts.bars([(k, n, w, v, ("about " if k == "print" else "") + f"{v}") for k, n, w, v in rows], 27)
        return charts.figure("How many stops of light each can hold", "One stop more is twice the light. The weakest light still counted is the one where the picture is as strong as its noise.",
                             body, source=self.ev("conf:dxo") + " DxO Labs, 2012, table 1 and section 4.4, all brought to 8 megapixels.")

    def tones_chart(self, k, home=""):
        a = FULL[k]
        t, name = a["tones"], esc(FILMS[k]["title"])
        p = Plot((-6, 5), (0, 255))
        p.mark(-a["below"], "shadows end", "left")
        p.mark(a["above"], "lights end", "right low")
        p.line("real", t["line"], "The makers’ curves, joined")
        p.dots("app", list(zip(t["stops"], t["enlarger"])), "What Enlarger prints")
        sgn = lambda v: f"+{v}" if v > 0 else str(v).replace("-", "−")
        plot = p.html([(v, sgn(v)) for v in range(-6, 6)], [(0, 0), (50, 50), (100, 100), (150, 150), (200, 200), (250, 250)], "stops of light, 0 is mid grey", "tone of the print, 0 to 255",
                      f"The tone of a print of {FILMS[k]['title']} for every stop of light. It is black below about {a['below']} stops under mid grey and white above about {a['above']} stops over it.")
        return charts.figure(f"{name} on paper, stop by stop", f"The print tells apart {a['holds']} stops of light. Below them is the paper’s black, above them its bare white.", plot, p.legend(),
                             charts.table(p, [("real", "Makers’ curves"), ("app", "Enlarger")], [(v, sgn(v), round(m), round(e)) for v, m, e in zip(t["stops"], t["makers"], t["enlarger"])], "Stops"),
                             self.ev("maker:hp5", home) + self.ev("ours", home) + " The line is worked out from the makers’ curves. The dots are read back from the table Enlarger prints with.")

    def law_chart(self, k):
        L = [r for r in FULL[k]["grain"]["law"]]
        p = Plot((0, 100), (0, 130))
        p.band("real", [(100 * r[0], 100 * r[2], 100 * r[3]) for r in L], "From the lowest to the highest photographer")
        p.line("calm", [(x, 4 * x * (100 - x) / 100) for x in range(0, 101, 2)], "Theory only: how steep a paper’s curve is at that tone")
        G = FULL[k]["grain"]
        p.line("app", [(100 * a, 100 * v) for a, v in zip(G["at"], G["strength"]["ours"]) if v is not None], "What Enlarger does")
        p.dots("real", [(100 * r[0], 100 * r[1]) for r in L], "Scans, the middle photographer")
        ours = lambda x: charts.at(list(zip(G["at"], G["strength"]["ours"])), x)
        rows = [(100 * r[0], f"{100 * r[0]:.0f} %", *(f"{100 * v:.0f} %" for v in (r[1], r[2], r[3], ours(r[0]), r[4]))) for r in L]
        plot = p.html([(0, "black"), (25, "25 %"), (50, "50 %"), (75, "75 %"), (100, "white")], [(v, f"{v} %") for v in (0, 25, 50, 75, 100, 125)], "tone of the print, from its black to its white", "strength of the grain, 100 % is mid grey",
                      "The strength of the grain in scans and in Enlarger, from black to white, and the rule of theory. All rise from nothing in the black to the most in the middle greys and fall to nothing in the white; in the lights the scans and Enlarger are above the rule.")
        g = FULL[k]["grain"]
        return charts.figure(f"The grain of {esc(FILMS[k]['title'])} in real scans", f"{g['scans']} scans by {g['photographers']} photographers, from black to white. Enlarger follows the scans, not the theory.", plot, p.legend(),
                             charts.table(p, [("real", "Middle"), ("real", "Lowest"), ("real", "Highest"), ("app", "Enlarger"), ("calm", "Theory")], rows, "Tone"),
                             self.ev("ours") + " The theory is 4x(1 − x), where x is the tone between black and white: the slope of an S-shaped curve, with no number taken from the scans. It is here to show how much of the grain the paper alone explains.")

    def full(self, f):
        """the full analysis of a film: from its maker's curve to the print, and its grain from black to white"""
        a, k, t, up = FULL[f["key"]], f["key"], esc(f["title"]), "../"
        g, ev = a["grain"], lambda w: self.ev(w, "../")
        stops = lambda lo, hi, s=1: [(v, f"+{v}" if v > 0 else str(v).replace("-", "−")) for v in range(lo, hi + 1, s)]
        p = Plot((-6, 7), (0, 2.4))
        p.mark(0, "mid grey")
        p.line("real", a["film"])
        film = charts.figure("The film’s own curve", "More light, more silver, a denser negative. The slope in the middle is the film’s contrast.",
                             p.html(stops(-6, 6, 2), [(v, v) for v in (0, .5, 1, 1.5, 2)], "stops of light on the film", "density of the negative", f"The characteristic curve of {f['title']}: flat at density {a['base']}, then rising in a nearly straight line to {a['top']}."), "",
                             charts.table(p, [("real", "Density")], [(x, f"{x:+.1f}".replace("-", "−"), f"{y:.2f}") for x, y in a["film"]], "Stops"), ev("maker:hp5") + " 35 mm film in ILFOTEC HC 1+31, 6½ minutes at 20 °C.")
        q = Plot((-4, 4), (0, 2.4))
        q.mark(0, "mid grey")
        q.line("real", a["paper"])
        paper = charts.figure("The paper’s curve", "Much steeper, and flat at both ends. That is why a print has a real black and a clean white.",
                              q.html(stops(-4, 4, 2), [(v, v) for v in (0, .5, 1, 1.5, 2)], "stops of light on the paper", "density of the print", f"The characteristic curve of ILFORD Multigrade IV RC with filter 2: white, then a steep rise to its deepest black, density {a['paper_black']}."), "",
                              charts.table(q, [("real", "Density")], [(x, f"{x:+.1f}".replace("-", "−"), f"{y:.2f}") for x, y in a["paper"] if -4 <= x <= 4], "Stops"), ev("maker:mgiv") + " ILFORD Multigrade IV RC, filter 2.")
        at = [100 * v for v in g["at"]]
        per = lambda v: None if v is None else f"{100 * v:.0f} %"
        r = Plot((0, 100), (0, 130))
        S = g["strength"]
        r.band("real", [(x, 100 * l, 100 * h) for x, l, h in zip(at, S["low"], S["high"]) if l is not None], "Real scans, lowest to highest photographer")
        r.line("app", [(x, 100 * o) for x, o in zip(at, S["ours"])], "Enlarger")
        grain = charts.figure("The grain from black to white", "Quiet in the black, strongest in the middle greys, gone in the white.",
                              r.html([(0, "black"), (25, "25 %"), (50, "50 %"), (75, "75 %"), (100, "white")], [(v, f"{v} %") for v in (0, 25, 50, 75, 100, 125)], "tone of the print", "strength, 100 % is mid grey", "The strength of Enlarger’s grain follows the band of the real scans from black to white."), r.legend(),
                              charts.table(r, [("app", "Enlarger"), ("real", "Scans, lowest"), ("real", "Scans, highest")], [(x, f"{x:.0f} %", per(o), per(l), per(h)) for x, o, l, h in zip(at, S["ours"], S["low"], S["high"])], "Tone"),
                              ev("ours") + f" {g['photos']} photos of our own, developed in Enlarger, against {g['scans']} scans.")
        K = g["skew"]
        w = Plot((0, 100), (-1.8, 1.2))
        two = lambda v: None if v is None else f"{v:+.2f}".replace("-", "−")
        w.band("real", [(x, l, h) for x, l, h in zip(at, K["low"], K["high"]) if l is not None], "Real scans, lowest to highest photographer")
        w.line("app", [(x, o) for x, o in zip(at, K["ours"]) if o is not None], "Enlarger")
        specks = charts.figure("Which specks stand out", "Light specks on the dark tones, dark specks on the light ones, as in the scans.",
                               w.html([(0, "black"), (25, "25 %"), (50, "50 %"), (75, "75 %"), (100, "white")], [(-1, "dark"), (0, "even"), (1, "light")], "tone of the print", "which specks stand out more", "In the dark tones the light specks stand out, in the light tones the dark ones, both in Enlarger and in the scans."), w.legend(),
                               charts.table(w, [("app", "Enlarger"), ("real", "Scans, lowest"), ("real", "Scans, highest")], [(x, f"{x:.0f} %", two(o), two(l), two(h)) for x, o, l, h in zip(at, K["ours"], K["low"], K["high"]) if o is not None], "Tone"),
                               ev("ours") + " The skewness of the grain. In the last step to the white the scans disagree the most.")
        share = 100 * g["outside"] / g["compared"]
        return (f'<section class="wrap" id="analysis"><p class="kicker">Full analysis</p><h2 class="sec">From the film’s curve to the print</h2>'
                f'<p class="lede">{t} is the first film with a full analysis. Its tones come from its maker’s own measurements of the film and of a paper. Its grain was measured from black to white, in scans by {g["photographers"]} photographers.</p>'
                f'<div class="stats"><div><b>{a["holds"]} stops</b><span>of light and shade on a print of normal contrast, about as much as real prints show</span></div>'
                f'<div><b>{g["mid"]["ours"]:.1f} and {g["mid"]["scans"]:.1f}</b><span>the strength of the grain in the middle greys, in Enlarger and in the scans, in levels out of 235</span></div>'
                f'<div><b>{g["outside"]} of {g["compared"]}</b><span>comparisons fall outside the scans, or {share:.0f} %. Real scans fall outside each other in {100 * g["between_scans"]:.0f} %</span></div></div>'
                f'<div class="cols2">{film}{paper}</div>{self.tones_chart(k, "../")}<div class="cols2">{grain}{specks}</div>'
                f'<h3 class="grp">What we took, and how</h3><ol class="steps">'
                f'<li><b>The two curves,</b> from ILFORD’s data sheets for the film {ev("maker:hp5")} and for the paper {ev("maker:mgiv")}. They are read by their coordinates in the drawings, not by eye.</li>'
                f'<li><b>The print,</b> by joining them. A mid grey on the film comes out as 18 % of the paper’s white. Every other stop of light follows from the two curves. {ev("follows")}</li>'
                f'<li><b>The grain,</b> from hundreds of even places in each scan. The tone is counted from the scan’s own black to its white, and the scanner’s own noise is taken off. Every photographer has one vote. {ev("ours")}</li>'
                f'<li><b>How strong it is</b> rests on {g["strength_photographers"]} of the {g["photographers"]} photographers. The scans of the other were sharpened by a lab’s machine. They still show how the grain changes with the tone. {ev("ours")}</li>'
                f'<li><b>The check:</b> photos of our own, developed in Enlarger, and all the scans go through the same measuring. {ev("ours")}</li></ol>'
                f'<p class="muted"><a href="../science.html">The science behind each step</a>, and what we still do not know. We show the numbers of all scans, but only the pieces we may show.</p></section>')

    def details(self, f):
        """what is known about the film, and where each thing in Enlarger is from"""
        k, s, x = f["key"], self.s, SCI["films"][f["key"]]
        o, n = s["origin"][self.origin(k)], x["scans"]
        kind = "" if f["slide"] else "bw" if f["mono"] else "colour"
        usual = next((f'{self.brand(p)} {p["name"]}' for p in SCI["papers"] if p["kind"] == kind and p["reference"]), None)
        known = k in FULL or x["table"] == "spektrafilm"
        paper = "None: a slide is the picture itself" if not usual else f'{esc(usual)}{"" if known else ", taken as such: the table does not say"}. <a href="../papers.html#{kind}">Others to choose from</a>'
        who = f', by {"one photographer" if n["people"] == 1 else many(n["people"], "photographer")}' if n["people"] else ""
        more = f', for the samples. {FULL[k]["grain"]["scans"]}, by {FULL[k]["grain"]["photographers"]} photographers, for the full analysis' if k in FULL else ""
        grain = ("Made from scans of the film, from black to white" if k in FULL else "Made from scans of another film, " + esc(self.others(f)) if f["written"] and self.others(f) else "Made from scans of the film, in the tones they have" if f["written"] else
                 "Not made from scans. We only checked it against them" if f["measured"] else "Not made from scans, and not checked against the film yet")
        iso = f"ISO {f['iso']}/{round(10 * math.log10(f['iso']) + 1)}°"
        rows = [("Speed", iso, ""), ("Process", {"B&W": "Black-and-white developer", "C-41": "C-41, colour negative", "E-6": "E-6, slide", "K-14": "K-14, Kodachrome", "X-PRO": "X-Pro: slide film in negative chemistry, or the reverse"}.get(f["process"], esc(f["process"]))
                 + (". The picture is black and white" if f["mono"] and f["process"] != "B&W" else ""), ""), ("Made for", f'{"daylight" if f["kelvin"] >= 5000 else "tungsten light"}, {f["kelvin"]} K', "")]
        rows += [(a, b, self.ev(c, "../")) for a, b, c in self.facts.get(k, [])]
        rows += [("Tones and colours", f"<b>{o[0]}.</b> {o[1]}", self.ev(o[2], "../")), ("Usual paper", paper, ""), ("Grain", grain, self.ev("ours", "../") if f["measured"] else self.ev("model:mfilm", "../")),
                 ("Good scans", f'{"one" if n["n"] == 1 else n["n"]}{who}{more}' if n["n"] else "none yet", ""), ("Softening", f'{x["soft"]} pixels in a frame 5184 pixels wide' if x["soft"] else "none", "" if k in FULL else self.ev("model:mfilm", "../"))]
        lack = ([] if known else ["its maker’s own curve of the film"]) + ["its grain from black to white, in scans by three photographers or more"]
        rows.append(("Full analysis", '<a href="#analysis">Yes, above</a>' if k in FULL else f"Not yet. We still need {join(lack)}", ""))
        body = "".join(f'<tr><th scope="row">{a}</th><td>{b}{". " if c and not b.endswith((".", "</a>")) else " "}{c}</td></tr>' for a, b, c in rows)
        return f'<section class="wrap" id="details"><h2 class="sec">Technical details</h2><div class="tblw"><table class="facts"><tbody>{body}</tbody></table></div><p class="muted"><a href="../science.html">What the labels mean, and the sources</a>.</p></section>'

    def brand(self, p):
        return {"CINESTILL": "CineStill"}.get(p["brand"], p["brand"].capitalize())

    def paper_box(self, p):
        """the app's own package (desktop/gui/app.js, paperBox): one for all papers, in the colours of each"""
        b = p["box"]
        size = min(18.5, 88 / (len(b["line2"]) * .455))
        return (f'<span class="pp-box" style="--b0:{b["ground"]};--b1:{b["ink"]};--ba:{b["band"]};--bi:{b["band_ink"]};--pw:{p["paperWhite"]}" aria-hidden="true"><span class="face">'
                f'{self.like()}<span class="mk">{esc(p["brand"].upper())}</span><span class="chip">{esc(b["mark"])}</span><span class="l1">{esc(b["line1"])}</span><span class="l2" style="font-size:{size:.1f}cqw">{esc(b["line2"])}</span>'
                f'<span class="im"><span class="pp-pic"><img loading="lazy" src="img/papers/{p["key"]}.webp" width="720" height="480" alt=""></span></span><span class="band">{self.s["paper"]["kind_" + p["kind"]]}</span></span><span class="edge"></span></span>')

    def paper_alt(self, p):
        return f'{self.s["photo"][p["kind"]]}, printed by Enlarger on a paper like {esc(self.brand(p) + " " + p["name"])}'

    def wipe(self, left, right):
        """two prints of one photograph over each other, and a slanted cut between them that can be dragged (static/papers.js);
        left and right: (picture, its alt text, the white around it, its name)"""
        lay = lambda q, c: f'<span class="lay {c}" style="--pw:{q[2]}"><img loading="lazy" src="img/papers/{q[0]}.webp" width="960" height="640" alt="{q[1]}"><b>{q[3]}</b></span>'
        return (f'<div class="wipe">{lay(right, "of")}{lay(left, "ref")}<i class="cut" aria-hidden="true"></i><i class="grip" aria-hidden="true">{ico('<path d="m8 7-5 5 5 5M16 7l5 5-5 5"/>')}</i>'
                f'<input type="range" min="-12" max="112" value="50" aria-label="Where the two pictures meet"></div>')

    TONES = ((-6, 5), (0, 255))             # the chart of a paper: stops of light, tone of the picture

    def refs(self, kind):
        """what a paper can be held against: the plain digital picture, or any paper of its kind"""
        def one(name, img, alt, white, v, black):
            c = Plot(*self.TONES)
            pts = list(zip(SCI["stops"], v["tone"]))
            line = " ".join(f"{c.px(a):.2f},{c.py(b):.2f}" for a, b in c.inside(pts))
            return dict(name=name, img=img, alt=alt, white=white, line=line, strip=v["strip"], num=[str(v["contrast"]), f'{v["range"]:.1f} stops', charts.num(f'{v["low"]:+.1f}'), f'{v["high"]:+.1f}', black])
        out = {"digital": one("the digital picture", f"digital-{kind}", f'{self.s["photo"][kind]}, as a plain digital picture', "#ffffff", SCI["digital"][kind], "–")}
        for p in SCI["papers"]:
            if p["kind"] == kind:
                out[p["key"]] = one(f'like {esc(p["name"])}', p["key"], self.paper_alt(p), p["paperWhite"], p["picture"], f'{p["black"]:.2f}')
        return out

    def against(self, kind):
        """the choice of what the papers of a kind are held against, and the numbers behind it for static/papers.js"""
        R = self.refs(kind)
        opts = "".join(f'<option value="{esc(p["key"])}">a paper like {esc(self.brand(p) + " " + p["name"])}</option>' for p in SCI["papers"] if p["kind"] == kind)
        return (f'<div class="against"><label><span>Compare with</span><select autocomplete="off"><option value="digital" selected>the digital picture</option>{opts}</select></label>'
                f'<ul class="keys"><li><i class="line real"></i>this paper</li><li><i class="line calm"></i><span class="ref-name">{R["digital"]["name"]}</span></li></ul></div>'
                f'<script type="application/json">{json.dumps(R, ensure_ascii=False).replace("</", "<\\/")}</script>')

    def paper(self, p, refs):
        w, v, name = self.papers[p["key"]], self.s["paper"], f'{self.brand(p)} {p["name"]}'
        me, ref = refs[p["key"]], refs["digital"]
        c = Plot(*self.TONES, small=True)
        c.line("calm", list(zip(SCI["stops"], SCI["digital"][p["kind"]]["tone"])))
        c.line("real", list(zip(SCI["stops"], p["picture"]["tone"])))
        plot = c.html([(x, charts.num(f"{x:+d}") if x else "0") for x in range(-6, 6)], [(0, "0"), (100, "100"), (200, "200")], "stops of light, 0 is mid grey", "tone of the picture, 0 black to 255 white",
                      f"The tone of a picture on a paper like {name} for every stop of light, and of what it is compared with.")
        strip = lambda q: f'<span class="strip" style="--pw:{q["white"]}">' + "".join(f'<i style="background:{x}"></i>' for x in q["strip"]) + "</span>"
        facts = [("Tone", v[p["tone"]]), ("The white", v[{"warm": "w_warm"}.get(p["white"], p["white"])])] if p["kind"] == "bw" else []
        if p.get("surface"):
            facts.append(("Surface", v[p["surface"]]))
        facts.append(("Its maker says", w["words"]))
        rows = zip(("Contrast", "Range", "shadows end at", "lights end at", "Deepest black"), me["num"], ref["num"])
        nums = "".join(f'<tr><th scope="row">{a}</th><td>{x}</td><td class="ref-n">{y}</td></tr>' for a, x, y in rows)
        return (f'<article class="panel paper" id="{p["key"]}"><div class="pp-top"><div class="pp-side">{self.paper_box(p)}</div><div><h3>{self.like()}{esc(name)}</h3><p>{w["says"]}</p>'
                f'<dl>{"".join(f"<dt>{a}</dt><dd>{b}</dd>" for a, b in facts)}</dl></div></div>'
                f'<p class="same small muted">You are comparing the others with this paper.</p>'
                + self.wipe((ref["img"], ref["alt"], ref["white"], ref["name"]), (p["key"], me["alt"], p["paperWhite"], "this paper"))
                + f'<table class="num vs"><thead><tr><th></th><th>this paper</th><th class="ref-name">{ref["name"]}</th></tr></thead><tbody>{nums}</tbody></table>{plot}'
                f'<div class="strips"><span>this paper</span>{strip(me)}<span class="ref-name">{ref["name"]}</span>{strip(ref)}</div>'
                f'<p class="src">The curve is from <a href="{esc(w["url"])}">{w["doc"]}</a>.</p></article>')

    def table(self, x):
        s, rows = self.s, []
        for g in s["groups"]:
            for q in g["f"]:
                v = x["f"].get(q)
                if v:
                    dec = 2 if max(abs(v["scan"]), abs(v["app"])) >= 1 else 3
                    of = "–" if q == "sshape" else f'{v["scan"]:.{dec}f}'
                    rows.append(f'<tr><th scope="row">{s["factors"][q][0]}{"<small>" + s["spectrum"] + "</small>" if q == "sshape" else ""}</th><td class="mid">{of}</td><td class="{"ok" if v["ok"] else "off"}">{v["app"]:.{dec}f}<i>{"✓" if v["ok"] else "✗"}</i></td></tr>')
        return (f'<details class="meas-all"><summary>All {len(x["f"])} measures</summary><div class="tblw"><table class="num"><thead><tr><th>Measure</th>'
                f'<th class="mid">Scan</th><th>Enlarger</th></tr></thead><tbody>{"".join(rows)}</tbody></table></div></details>')

    def grain(self, f, prev, nxt):
        s, t, key = self.s, f["title"], f["key"]
        note, b, m = self.note(f), [], film_match(f)
        by = {x: [y for y in f["samples"] if y["band"] == x] for x in BANDS}
        jump = "".join(f'<a class="btn ghost small" href="#{x}">{s["band"][x]} · {len(by[x])}</a>' for x in BANDS if by[x])
        b.append(f'<section class="wrap head"><p class="kicker"><a href="index.html">All films</a> · <a href="{key}.html">{esc(t)}</a></p><h1>{self.like(True)}{esc(t)}: the grain</h1><div class="fstat">{self.badge(badge_of(f))}{self.progress(f)}</div>'
                 f'<p class="fig huge">{pc(m)} match{only(f)}</p><p class="lede">{self.basis(f)}</p>{note}'
                 f'<p class="muted">Match {MATCH_IS} <a href="../grain.html">How we measure</a>.</p>'
                 f'<div class="btns">{jump}<a class="btn ghost small" href="#measures">The measures</a></div></section>')
        out = f' {many(f["left_out"], "more sample")} came from scans that failed our quality check, so {"it is" if f["left_out"] == 1 else "they are"} not counted or shown.' if f["left_out"] else ""
        b.append(f'<section class="wrap tight"><p class="muted">These are all the samples behind the figure, the poor ones too. Each is a small, even piece, at most about 3.5 mm wide on the film, seen pixel for pixel.{out}</p></section>')
        for x in BANDS:
            if by[x]:
                b.append(f'<section class="wrap" id="{x}"><h2 class="sec">{s["band"][x]} tones: {pc(match(by[x]))} match</h2>'
                         + "".join(self.compare(f, y, True) for y in by[x]) + "</section>")
        V = self.verdict(f)
        name = lambda q: s["factors"][q][0]
        good = [v for v in V if v[1] == v[2]]
        some = sorted((v for v in V if 0 < v[1] < v[2]), key=lambda v: v[1] / v[2])
        bad = [v for v in V if v[1] == 0]
        li = lambda X: "".join(f'<li><b>{name(q)}</b>: {w}{"" if a == 0 else f" where it is off. Matches in {a} of {n}"}.</li>' for q, a, n, w in X)
        cols = ""
        if bad:
            cols += f'<div class="panel"><h3>Off in every sample</h3><ul class="plain">{li(bad)}</ul></div>'
        if some:
            cols += f'<div class="panel"><h3>Matches in some</h3><ul class="plain">{li(some)}</ul></div>'
        if good:
            cols += f'<div class="panel"><h3>Matches in every sample</h3><p>{", ".join(name(v[0]) for v in good)}.</p></div>'
        b.append(f'<section class="wrap" id="measures"><h2 class="sec">What matches and what does not</h2><p class="muted"><a href="../grain.html#measures">What each measure means</a>.</p><div class="stack">{cols}</div></section>')
        b.append(self.around(prev, nxt, "-grain"))
        self.page(f"films/{key}-grain.html", f"Similar to {t}: all grain samples · Enlarger", f"Every sample we compared between Enlarger's grain and scans of {self.others(f) or t}, with how closely each one matches.", "\n".join(b), "films")

    def measures(self):
        s, out = self.s, []
        for g in s["groups"]:
            out.append(f'<details class="group panel" id="{g["id"]}"><summary><h3 class="grp">{g["title"]}</h3><span class="small muted">{many(len(g["f"]), "measure")}</span></summary><p class="muted">{g["text"]}</p><div class="meas">')
            for q in g["f"]:
                name, text, lo, hi = s["factors"][q]
                v = [x["f"][q]["ok"] for f in FILMS.values() if f["measured"] for x in f["samples"] if q in x["f"]]
                fit = f'<p class="fit">Enlarger is close enough to the scan in <span class="mono">{pc(100 * sum(v) / len(v))}</span> of all samples</p>'
                pics = ""
                if q in D["examples"]:
                    pics = '<p class="kicker ex">What the word means: two films in Enlarger</p><div class="pair">' + "".join(
                        f'<div class="print"><span class="im"><img loading="lazy" src="{e["img"]}" width="300" height="300" alt="Example of {name.lower()}, {w}: {esc(FILMS[e["film"]]["title"])} in Enlarger"></span><b>{w}</b><small>{esc(FILMS[e["film"]]["title"])}<br>{e["value"]:.2f}</small></div>'
                        for e, w in zip(D["examples"][q], (lo, hi))) + "</div>"
                out.append(f'<article class="panel m"><h4>{name}</h4><p>{text}</p>{pics}{fit}</article>')
            out.append("</div></details>")
        return "".join(out)

    def contributors(self, given, link):
        """those who sent us scans and agreed to be named; nothing at all while there is nobody"""
        by = {}
        for x in given:
            if x.get("consent", {}).get("name") is True:
                by.setdefault((x["name"], x.get("link")), []).append(FILMS[x["film"]])
        if not by:
            return ""
        li = "".join(f'<li><b>{f"""<a href="{esc(u)}">{esc(n)}</a>""" if u else esc(n)}</b>: {join(link(f) for f in fs)}</li>' for (n, u), fs in by.items())
        return f'<section class="wrap"><h2 class="sec">Contributors</h2><p class="muted">They scanned their own film and sent it to us. Thank you.</p><ul class="plain">{li}</ul></section>'

    def thanks(self, link):
        """the photographers whose scans were measured: each with the films, and each film with the photograph on its author's page"""
        by, rest = {}, []
        for x in SCI["thanks"]["list"]:
            (by.setdefault(x["name"], []) if x["name"] else rest).append(x)
        def works(X):
            n, out = {}, []
            for x in X:
                n[x["film"]] = n.get(x["film"], 0) + 1
                out.append(f'<a href="{esc(x["page"])}">{esc(FILMS[x["film"]]["title"]) if n[x["film"]] == 1 else n[x["film"]]}</a>')
            return ", ".join(out)
        li = "".join(f"<li><b>{esc(k)}</b> {works(X)}</li>" for k, X in sorted(by.items(), key=lambda v: v[0].lower()))
        more = SCI["thanks"]["more"]
        return li, (f"The names of these authors we could not find: {works(rest)}. " if rest else "") + (f'{"One more scan has" if more == 1 else f"{more} more scans have"} no page we could link to.' if more else "")

    def sheets(self):
        """the makers' data sheets behind the curves: {{sheets}}"""
        rows = [(FILMS[x["film"]]["title"], x["url"], x["by"]) for x in self.src["list"] if x.get("film")] + [(f'{self.brand(p)} {p["name"]}', self.papers[p["key"]]["url"], self.papers[p["key"]]["doc"]) for p in SCI["papers"]]
        return "".join(f'<tr><td data-l="For">{esc(a)}</td><td data-l="Sheet"><a href="{esc(u)}">{esc(b)}</a></td></tr>' for a, u, b in rows)

    def prints(self):
        """for the front page: our two photographs, each as a plain digital picture and as a film on a paper"""
        P, out = {p["key"]: p for p in SCI["papers"]}, ""
        for kind, film, k in (("bw", "hp5", "kodak-ektalure"), ("colour", "portra400", "kodak-endura-premier")):
            p, ref = P[k], self.refs(kind)["digital"]
            out += (f'<figure>{self.wipe((ref["img"], ref["alt"], ref["white"], ref["name"]), (k, self.paper_alt(p), p["paperWhite"], "film and paper"))}'
                    f'<figcaption>Like {esc(FILMS[film]["title"])}, on <a href="papers.html#{k}">a paper like {esc(self.brand(p) + " " + p["name"])}</a>. {self.papers[k]["says"]}</figcaption></figure>')
        return f'<div class="cols2 wipes">{out}</div>'

    def science(self, base, link):
        s, F = self.s, list(FILMS.values())
        by = {o: [f for f in F if self.origin(f["key"]) == o] for o in s["origin"]}
        some = lambda X: join(link(f) for f in X) if len(X) < 12 else f'{len(X)} films. <details class="more"><summary>Which ones</summary>{join(link(f) for f in X)}</details>'
        origins = "".join(f'<tr><td data-l="Films"><div>{some(X)}</div></td><td data-l="From"><div><b>{s["origin"][o][0]}</b><br>{self.ev(s["origin"][o][2])}</div></td><td data-l="Means">{s["origin"][o][1]}</td></tr>' for o, X in by.items())
        kinds = self.src["kinds"]
        sources = "".join(f'<tr id="s-{x["id"]}"><td data-l="Source"><div><a href="{esc(x["url"])}">{esc(x["title"])}</a><small>{x["by"]}</small></div></td><td data-l="Kind"><div><span class="ev {x["kind"]}">{x.get("label") or kinds[x["kind"]][0]}</span></div></td><td data-l="Took">{x["took"]}</td></tr>' for x in self.src["list"])
        k = next(iter(FULL))
        g = FULL[k]["grain"]
        check = f'For {link(FILMS[k])} that is {g["outside"]} of {g["compared"]} comparisons, {100 * g["outside"] / g["compared"]:.0f} %, against {100 * g["between_scans"]:.0f} % for the real scans.'
        v = dict(base, evidence="".join(f"<li>{self.ev(q)}<span>{t}</span></li>" for q, (_, t) in kinds.items()), range_chart=self.range_chart(), tones_chart=self.tones_chart(k), law_chart=self.law_chart(k), origins=origins, sources=sources,
                 check=check, full_list=join(link(FILMS[q]) for q in FULL), full_count={1: "One"}.get(len(FULL), len(FULL)), kept_n=sum(not f["written"] for f in F), look_list=join(link(f) for f in by["look"]))
        self.page("science.html", "The science behind Enlarger", "Where the tones, the colours, the papers and the grain of Enlarger come from: the steps, the measurements, the sources, and what is still not known.",
                  self.fill("science.html", **v), "science")
        P = SCI["papers"]
        refs = {q: self.refs(q) for q in ("bw", "colour")}
        kind = {q: self.against(q) + '<div class="papers">' + "".join(self.paper(p, refs[q]) for p in P if p["kind"] == q) + "</div>" for q in refs}
        checks = "".join(f'<tr><th scope="row"><a href="#{p["key"]}">{esc(self.brand(p) + " " + p["name"])}</a></th><td>{self.papers[p["key"]]["r"] or "–"}</td><td>{p["iso_r"]}</td><td>{p["black"]:.2f}</td><td>{p["picture"]["range"]:.1f} stops</td></tr>' for p in P if p["kind"] == "bw")
        self.page("papers.html", "14 papers similar to real ones · Enlarger", "Enlarger's own profiles of photographic papers, each similar to a real one, with the curve from its maker's data sheet.",
                  self.fill("papers.html", bw=kind["bw"], colour=kind["colour"], n_bw=sum(p["kind"] == "bw" for p in P), n_colour=sum(p["kind"] == "colour" for p in P), checks=checks, **base), "papers")

    def build(self):
        s, T = self.s, D["totals"]
        F = list(FILMS.values())
        W = [f for f in F if f["written"]]
        M = [f for f in F if f["measured"]]
        noscan = [f for f in F if not f["measured"]]
        sure = sorted(M, key=film_match)
        given = json.load(open(SRC / "contributors.json"))
        free = lambda f: next(x for x in f["samples"] if x["typical"] and "author" in f["credits"].get(str(x["scan_no"]), {}))
        link = lambda f, pre="films/": f'<a href="{pre}{f["key"]}.html">{esc(f["title"])}</a>'
        trix = FILMS["trix400"]
        kept = [f for f in M if not f["written"]]
        base = dict(kept=len(kept), kept_list=join(link(f) for f in kept), repo=REPO, mail=f'<a href="mailto:{EMAIL}">{EMAIL}</a>', films=T["films"], written=T["written"], measured=T["measured"], noscan=len(noscan), 
                    one=sum(f["status"]["good_scans"] == 1 for f in M), match_is=MATCH_IS, ico_info=INFO, ico_search=SEARCH,
                    icon_computer=COMPUTER, icon_phone=PHONE)
        self.page("index.html", "Enlarger · develop M-Film rolls from the RAW files",
                  "Enlarger develops rolls shot with M-Film on Canon cameras, at the full size of the RAW files, with grain measured from scans of real film.",
                  self.fill("index.html", teaser=self.compare(trix, free(trix)), prints=self.prints(), **base), "home")
        tones = D["tones"]
        O = [f"{link(f)} ({esc(self.others(f))})" for f in M if self.others(f)]
        tt = '<div class="easel three"><span class="ruler"></span><div class="prints">' + "".join(
            f'<div class="print"><span class="im"><img loading="lazy" src="{x["img"]}" width="300" height="300" alt="{esc(FILMS[tones["film"]]["title"])} in Enlarger, {x["band"]} tone"></span><b>{s["band"][x["band"]]}</b><small>{grey(x["tone"])}</small></div>'
            for x in tones["tiles"]) + "</div></div>"
        sample = FILMS["portra800"]
        self.page("grain.html", "How Enlarger measures film grain", "How the grain of each film is measured from real scans, what is compared, and how close it is.",
                  self.fill("grain.html", sample=self.compare(sample, free(sample)), middle=pc(film_match(sure[len(sure) // 2])), 
                            areas=sum(len(f["samples"]) for f in M), scans=sum(scans_of(f) for f in M),
                            far_list=join(f"{link(f)} ({pc(film_match(f))})" for f in sure[:5]), alltones=sum(len(checked(f)) == 3 for f in M),
                            other_films=self.s["others"].format(join(O)) if O else "", tone_film=esc(FILMS[tones["film"]]["title"]), tones=tt, measures=self.measures(), **base), "grain")
        self.science(base, link)
        count = {c: sum(cat(f) == c for f in F) for c in s["tabs"] if c != "all"}
        tabs = "".join(f'<button type="button" data-type="{"" if c == "all" else c}" aria-pressed="{"true" if c == "all" else "false"}">{w} <span class="n">{len(F) if c == "all" else count[c]}</span></button>' for c, w in s["tabs"].items())
        nb = {b: sum(badge_of(f) == b for f in F) for b in BADGES}
        needs = f'<button type="button" data-need="" aria-pressed="true">{s["anyneed"]} <span class="n">{len(F)}</span></button>' + "".join(
            f'<button type="button" data-need="{b}" aria-pressed="false">{self.badge(b)}{s["plus"] if b == "most" else ""} <span class="n">{nb[b] + (nb["none"] if b == "most" else 0)}</span></button>' for b in BADGES)
        legend = "".join(f'<li>{self.badge(b)}<span>{s["badges"][b][1].format(n=many(nb[b], "film"), first=nb["none"], match=pc(WELL_MATCH))}</span></li>' for b in BADGES)
        nt = {k: len(F) if k == "" else sum(len(checked(f)) == int(k) for f in F) for k in s["progress"]}
        opts = lambda d, n=None: "".join(f'<option value="{k}"' + (f' data-l="{w}">{w} ({n[k]})' if n else f">{w}") + "</option>" for k, w in d.items())
        print("badges", nb, "tones", nt)
        self.page("films/index.html", "All films · Enlarger", "Enlarger's own film profiles, each similar to a real film, and how close the grain of each is to scans of that film.",
                  self.fill("films.html", tabs=tabs, needs=needs, legend=legend, progress=opts(s["progress"], nt), sorts=opts(s["sorts"]), boxes="".join(self.box(f) for f in F), full_list=join(link(FILMS[k], "") for k in FULL), **base) + '<script src="' + "../" * (1 + (self.lang != "en")) + 'films.js"></script>', "films")
        need = sorted(M, key=lambda f: f["status"]["rank"])[:8]
        def missing(f):
            m = [s["band"][b].lower() for b in BANDS if not f["status"]["areas"][b]["areas"]]
            return f'<span class="fbase"><span>needs {join(m)}</span></span>' if m else '<span class="fbase"><span>needs more areas</span></span>'
        self.page("help.html", "Send a scan of film · Enlarger", "What makes a film scan useful for measuring grain, how to send it, and what happens to it.",
                  self.fill("help.html", needed="".join(self.box(f, "films/", missing(f)) for f in need), example=self.compare(sample, free(sample)), noscan_list=join(link(f) for f in noscan), **base), "help")
        self.page("contact.html", "Contact · Enlarger", "How to reach the maker of Enlarger: scans of film, problems and ideas, credits and anything else.",
                  self.fill("contact.html", **base))
        self.page("credits.html", "Thanks and sources · Enlarger", "Whose photographs, data sheets, film looks and code Enlarger rests on, with links to their authors.",
                  self.fill("credits.html", contributors=self.contributors(given, link), thanks=self.thanks(link)[0], thanks_rest=self.thanks(link)[1], sheets=self.sheets(), credits="".join(
                      f'<tr><td data-l="Film">{link(f)}</td><td data-l="Photograph"><a href="{esc(c["page"])}">{esc(c["title"])}</a></td><td data-l="Author">{esc(c["author"])}</td><td data-l="Licence"><a href="{c["licence_url"]}">{c["licence"]}</a></td></tr>'
                      for f in M for c in f["credits"].values() if "author" in c), **base))
        A = sorted(F, key=lambda f: f["title"].lower())
        for f, a, b in zip(A, A[-1:] + A[:-1], A[1:] + A[:1]):
            self.film(f, a, b)
        G = [f for f in A if f["measured"]]
        for f, a, b in zip(G, G[-1:] + G[:-1], G[1:] + G[:1]):
            self.grain(f, a, b)
        fm = sorted((round(film_match(f)), f["key"]) for f in G)
        print(len(G), "grain pages,", sum(len(f["samples"]) for f in G), "samples, left out", sum(f["left_out"] for f in G),
              "| scans shown", sum(bool(x["scan"]) for f in G for x in f["samples"]), "| match", fm[:5], fm[len(fm) // 2], fm[-5:])


shutil.rmtree(NEW, ignore_errors=True)
shutil.copytree(SRC / "static", NEW)
for l in LANGS:
    Site(l).build()
tiles = PUB / "img" / "tiles"
have = STAGE / "tiles" if FRESH else tiles
used = {m for p in NEW.rglob("*.html") for m in re.findall(r'src="(?:\.\./)*img/tiles/([^"]+)"', p.read_text())}
gone = sorted(t for t in used if not (have / t).exists())
if gone:
    sys.exit(f"{len(gone)} grain pictures are missing ({gone[0]}, ...): run collect.py first")
# every page is made: now, and only now, public/ changes. The folder itself stays, somebody may be serving it
files = {p.relative_to(NEW) for p in NEW.rglob("*") if p.is_file()}
(PUB / "img").mkdir(parents=True, exist_ok=True)
if FRESH:
    if tiles.exists():
        os.replace(tiles, STAGE / "old")
    os.replace(STAGE / "tiles", tiles)
    os.replace(STAGE / "data.json", SRC / "data.json")
for p in files:
    (PUB / p).parent.mkdir(parents=True, exist_ok=True)
    os.replace(NEW / p, PUB / p)
for p in [p for p in PUB.rglob("*") if p.is_file()]:
    q = p.relative_to(PUB)
    if q not in files and not (tiles in p.parents and p.relative_to(tiles).as_posix() in used):
        p.unlink()
shutil.rmtree(NEW)
if FRESH:
    shutil.rmtree(STAGE)
print(sum(p.suffix == ".html" for p in files), "pages" + (", new data" if FRESH else ""))
