#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
"""Which films need new scans most: writes docs/film-scans/status.md from registry.json and the latest
comparison of the committed profile with the scans (RUN/_grain/<film>_fp_vs_left.json, from fingerprint.py).

A tone band is covered at 3 clean windows from 2 or more different good scans. Points: 1 for each window a
band is short of 3, 2 for each scan it is short of 2, 3 more for a film with only one good scan. Ties go
to the film we match worst (the share of factor checks the committed profile still misses).

python3 needs.py
"""
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from common import BANDS, REGISTRY, RUN, STATUS_MD, band_of, films, good_scans   # noqa: E402

BRAND = {"FUJIFILM": "Fujifilm", "AGFA": "Agfa", "ILFORD": "Ilford", "KODAK": "Kodak", "CINESTILL": "CineStill",
         "ROLLEI": "Rollei", "LOMOGRAPHY": "Lomography"}


def missing_share(k):
    """the share of factor checks the committed profile still misses: the fingerprint's side for a film
    that has grain_fp in films.json, the other side for one that kept its old profile"""
    p = RUN / "_grain" / f"{k}_fp_vs_left.json"
    if not p.exists():
        return None
    side = "fp" if films()[k].get("grain_fp") else "left"
    n = bad = 0
    for r in json.load(open(p)):
        if r["ref"]:
            for v in r[side]["f"].values():
                if v["ok"] is not None:
                    n += 1
                    bad += not v["ok"]
    return bad / n if n else None


def table():
    reg = json.load(open(REGISTRY))
    FL = films()
    rows = []
    for k, f in reg["films"].items():
        good = good_scans(f)
        cnt = {b: [] for b, _, _ in BANDS}
        for w in f["windows"]:
            if w["use"] and w.get("tone") is not None and w["scan"] in good:
                cnt[band_of(w["tone"])].append(w["scan"])
        v = {b: {"windows": len(x), "scans": len(set(x))} for b, x in cnt.items()}
        used = {s for x in cnt.values() for s in x}
        pts = sum(max(0, 3 - v[b]["windows"]) + 2 * max(0, 2 - v[b]["scans"]) for b in v) + (3 if len(used) < 2 else 0)
        ms = missing_share(k)
        rows.append((pts, -1 if ms is None else ms, k, v, len(used), ms))
    rows.sort(key=lambda r: (-r[0], -r[1], r[2]))
    return rows, FL


def main():
    rows, FL = table()
    cell = lambda b: ("✅ " if b["windows"] >= 3 and b["scans"] >= 2 else "") + f"{b['windows']} ({b['scans']})"
    n_most = sum(1 for r in rows if r[0] >= 16)
    n_need = sum(1 for r in rows if 11 <= r[0] < 16)
    lines = []
    for i, (pts, _, k, v, ngood, ms) in enumerate(rows, 1):
        tier = "🔴 most needed" if pts >= 16 else "🟠 needed" if pts >= 11 else "🟡 helpful"
        unchecked = [b for b in ("dark", "mid", "light") if v[b]["windows"] == 0]
        miss = ", ".join(b for b in ("dark", "mid", "light") if not (v[b]["windows"] >= 3 and v[b]["scans"] >= 2)
                         and b not in unchecked) or "—"
        f = FL[k]
        nm = f"{BRAND.get(f['brand'], f['brand'].title())} {f['name']}"
        lines.append(f"| {i} | {nm} | {tier} | {pts} | {'**' + ', '.join(unchecked) + '**' if unchecked else '—'} | {miss} | {cell(v['dark'])} | {cell(v['mid'])} | {cell(v['light'])} "
                     f"| {ngood} | {'—' if ms is None else f'{round(100 * ms)} %'} |")
    md = f"""# Film scans: which films need help most

The films are ranked by how much a new good scan would add. The first ones need help most.

**{n_most}** films are 🔴 most needed, **{n_need}** 🟠 needed and **{len(rows) - n_most - n_need}** 🟡 helpful.
See [README.md](README.md) for what makes a scan useful and how to send it.

## How the ranking works

- **Tone bands.** Each film is measured in three tone bands of the print (0–255): dark below 90, mid 90–170, light
  above 170. A band is covered at **3 clean sample areas from 2 or more different scans** (marked ✅).
- **Points.** A film gets 1 point for each sample area a band is short of 3, and 2 points for each scan a band is short
  of 2. Different scanners and photographers count for more than more areas from the same scan. A film with only one
  good scan in total gets 3 more points.
- **Not checked against a scan yet.** A band with no good sample area at all is listed in its own column: these
  are the tones we ask for first. Until a scan arrives, a film whose grain comes from the scans carries it over
  into those tones from its nearest measured tone.
- **Tiers.** 16 points or more is 🔴 most needed, 11–15 is 🟠 needed, below 11 is 🟡 helpful.
- **Ties.** When the points are equal, the film whose grain we match worst comes first: the last column shows the
  share of measured grain properties that still do not match the scans after tuning.

Each tone cell shows the clean sample areas, with the number of different scans they come from in brackets. Only
scans that passed the quality check count. "Good scans" is how many of them the film has.

| # | Film | Priority | Points | Not checked against a scan yet | Also short of areas | Dark | Mid | Light | Good scans | Not matching yet |
|---|---|---|---|---|---|---|---|---|---|---|
"""
    STATUS_MD.write_text(md + "\n".join(lines) + "\n")
    print(f"NEEDS {len(rows)} films: {n_most} most needed, {n_need} needed -> {STATUS_MD}")


if __name__ == "__main__":
    main()
