#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Step 2 of the site: makes public/ from src/data.json, the words in src/<language>/ and the files in src/static/.

    python3 site/src/build.py
    python3 -m http.server 8790 --bind 127.0.0.1 --directory site/public

If collect.py has left new data and pictures in .stage/, they are used, and take the place of the old ones together with
the new pages. All is made aside first: if anything fails, public/ stays as it was. Nothing in public/ is written by hand;
the grain pictures in public/img/tiles/ are the one thing this script cannot make again: collect.py does.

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
        self.out = NEW if lang == "en" else NEW / lang

    # -------------------------------------------------------------- parts

    def page(self, name, title, desc, body, here=""):
        depth = name.count("/") + (self.lang != "en")
        up, home = "../" * depth, "../" * name.count("/")
        body = re.sub(r'(src|href)="(img|fonts)/', rf'\1="{up}\2/', body)
        body = body.replace('href="credits.html"', f'href="{home}credits.html"')
        s, n = self.s, self.s["nav"]
        links = "".join(f'<a href="{home}{h}"{" aria-current=page" if here == k else ""}>{n[k]}</a>'
                        for k, h in (("grain", "grain.html"), ("films", "films/index.html"), ("help", "help.html")))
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
        t = (self.dir / name).read_text()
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

    def box(self, f, prefix="", under=None, link=True):
        s, k = self.s, f["key"]
        chip = s["bwchip"] if f["process"] == "B&W" else f["process"]
        iso = f"ISO {f['iso']}/{round(10 * math.log10(f['iso']) + 1)}°" + (f" · {f['kelvin']}K" if f["kelvin"] != 5500 else "")
        inner = (f'<span class="flap" style="{look(k)}"><span class="flap-top"><span class="maker">{esc(f["brand"])}</span><span class="chip">{esc(chip)}</span></span>'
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
                f'{table}<p class="src">{self.credit(f, x)}</p></figcaption></figure>')

    def credit(self, f, x):
        c = f["credits"].get(str(x["scan_no"]))
        if x["hide"]:
            return ""
        if not c:
            out = f'Scan of {esc(x.get("other") or "real film")}. <a href="credits.html">About these pictures</a>.'
        elif "author" in c:
            out = (f'A piece of <a href="{esc(c["page"])}">{esc(c["title"])}</a> by {esc(c["author"])}, '
                   f'<a href="{c["licence_url"]}">{c["licence"]}</a>. Cropped and scaled.')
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
        b.append(f'<section class="wrap head film-head"><div class="fh-box">{self.box(f, link=False)}</div><div><p class="kicker"><a href="index.html">All films</a> · {s["tabs"][cat(f)]}</p><h1>{esc(t)}</h1><div class="fstat">{self.badge(bad)}{self.progress(f)}</div><p class="lede">{lede}</p></div></section>')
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
            b.append(f'<section class="wrap"><h2 class="sec">A typical sample{" for each tone" if len(checked(f)) > 1 else ""}</h2>'
                     + "".join(self.compare(f, x) for x in f["samples"] if x["typical"])
                     + unlike + f'<div class="btns"><a class="btn primary" href="{key}-grain.html">{"All " + str(n) + " grain samples" if n > 1 else "The grain in detail"}</a></div></section>')
        b.append(self.around(prev, nxt))
        self.page(f"films/{key}.html", f"{t} grain · Enlarger", f"How close Enlarger's {t} grain is to {against}, and what scans it still needs.", "\n".join(b), "films")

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
        b.append(f'<section class="wrap head"><p class="kicker"><a href="index.html">All films</a> · <a href="{key}.html">{esc(t)}</a></p><h1>{esc(t)}: the grain</h1><div class="fstat">{self.badge(badge_of(f))}{self.progress(f)}</div>'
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
        self.page(f"films/{key}-grain.html", f"{t}: all grain samples · Enlarger", f"Every sample we compared between Enlarger's {t} grain and scans of {self.others(f) or 'the film'}, with how closely each one matches.", "\n".join(b), "films")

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
                  self.fill("index.html", teaser=self.compare(trix, free(trix)), **base))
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
        count = {c: sum(cat(f) == c for f in F) for c in s["tabs"] if c != "all"}
        tabs = "".join(f'<button type="button" data-type="{"" if c == "all" else c}" aria-pressed="{"true" if c == "all" else "false"}">{w} <span class="n">{len(F) if c == "all" else count[c]}</span></button>' for c, w in s["tabs"].items())
        nb = {b: sum(badge_of(f) == b for f in F) for b in BADGES}
        needs = f'<button type="button" data-need="" aria-pressed="true">{s["anyneed"]} <span class="n">{len(F)}</span></button>' + "".join(
            f'<button type="button" data-need="{b}" aria-pressed="false">{self.badge(b)}{s["plus"] if b == "most" else ""} <span class="n">{nb[b] + (nb["none"] if b == "most" else 0)}</span></button>' for b in BADGES)
        legend = "".join(f'<li>{self.badge(b)}<span>{s["badges"][b][1].format(n=many(nb[b], "film"), first=nb["none"], match=pc(WELL_MATCH))}</span></li>' for b in BADGES)
        nt = {k: len(F) if k == "" else sum(len(checked(f)) == int(k) for f in F) for k in s["progress"]}
        opts = lambda d, n=None: "".join(f'<option value="{k}"' + (f' data-l="{w}">{w} ({n[k]})' if n else f">{w}") + "</option>" for k, w in d.items())
        print("badges", nb, "tones", nt)
        self.page("films/index.html", "All films · Enlarger", "The films of Enlarger and how close the grain of each is to scans of the real film.",
                  self.fill("films.html", tabs=tabs, needs=needs, legend=legend, progress=opts(s["progress"], nt), sorts=opts(s["sorts"]), boxes="".join(self.box(f) for f in F), **base) + '<script src="' + "../" * (1 + (self.lang != "en")) + 'films.js"></script>', "films")
        need = sorted(M, key=lambda f: f["status"]["rank"])[:8]
        def missing(f):
            m = [s["band"][b].lower() for b in BANDS if not f["status"]["areas"][b]["areas"]]
            return f'<span class="fbase"><span>needs {join(m)}</span></span>' if m else '<span class="fbase"><span>needs more areas</span></span>'
        self.page("help.html", "Send a scan of film · Enlarger", "What makes a film scan useful for measuring grain, how to send it, and what happens to it.",
                  self.fill("help.html", needed="".join(self.box(f, "films/", missing(f)) for f in need), example=self.compare(sample, free(sample)), noscan_list=join(link(f) for f in noscan), **base), "help")
        self.page("contact.html", "Contact · Enlarger", "How to reach the maker of Enlarger: scans of film, problems and ideas, credits and anything else.",
                  self.fill("contact.html", **base))
        self.page("credits.html", "Picture credits · Enlarger", "The authors and licences of the film scans shown on this site.",
                  self.fill("credits.html", contributors=self.contributors(given, link), credits="".join(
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
