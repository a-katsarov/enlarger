#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
"""A new scan of a film, from file to updated profile, in one go:

  1. the scan is copied to the scans folder (common.REFS/_scans/<film>/) and entered in registry.json
     with its source, credit and licence;
  2. sample.py: clean windows by free coordinates, up to 3 per tone band;
  3. our old render of each window at its exposure (the baseline, and what the quality check compares
     against);
  4. quality.py: is the scan trusted as a reference? If not, its windows stay in the registry but do
     not count;
  5. fingerprint.py --write: the film's fingerprint is measured again from all its good scans,
     calibrated, and written into core/data/films.json only if it is not worse than the committed profile
     (median D over the film's tones);
  6. needs.py: docs/film-scans/status.md is updated.

python3 add_scan.py <film> <scan file> --format 35mm --source URL --author NAME --licence "CC BY 4.0"|none
    [--scanner "Nikon Coolscan 5000, 4000 ppi, no ICE"] [--notes "..."] [--contributed] [--no-calibrate]
"""
import argparse
import json
import re
import shutil
import subprocess
import sys
from pathlib import Path

from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))
import quality                                                        # noqa: E402
import sample                                                         # noqa: E402
from common import HERE, REFS, REGISTRY, RUN, films, img, lum_tile    # noqa: E402
from ours import develop, ev_for                                      # noqa: E402

ISSUES = "github.com/a-katsarov/enlarger/issues/"
FORMAT_MM = {"35mm": 36.0, "645": 56.0, "6x6": 56.0, "6x7": 70.0, "6x9": 84.0, "4x5": 127.0}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("film")
    ap.add_argument("file")
    ap.add_argument("--format", default="35mm", choices=sorted(FORMAT_MM))
    ap.add_argument("--source", default="")
    ap.add_argument("--author", default="")
    ap.add_argument("--licence", required=True,
                    help='the licence the author gave, e.g. "CC BY 4.0"; "none" when none was given. The scan is '
                         'measured either way. Small crops of a scan from the web may be shown on the site to compare '
                         'the grain; a scan sent to us is shown only with the sender\'s consent')
    ap.add_argument("--contributed", action="store_true",
                    help="the scan was sent to us by its author; set by itself when --source is an issue of this "
                         "repository or an email")
    ap.add_argument("--scanner", default="")
    ap.add_argument("--notes", default="")
    ap.add_argument("--per-band", type=int, default=3)
    ap.add_argument("--no-calibrate", action="store_true")
    a = ap.parse_args()
    contributed = a.contributed or ISSUES in a.source.lower() or bool(re.match(r"(mailto:|email\b|[^\s/:]+@)", a.source.strip(), re.I))
    FL = films()
    if a.film not in FL:
        sys.exit(f"unknown film {a.film}: one of {', '.join(sorted(FL))}")
    src = Path(a.file)
    dst = REFS / "_scans" / a.film / src.name
    dst.parent.mkdir(parents=True, exist_ok=True)
    if not dst.exists():
        shutil.copy2(src, dst)
    reg = json.load(open(REGISTRY))
    F = reg["films"].setdefault(a.film, {"scans": [], "windows": []})
    if any(s["file"] == src.name for s in F["scans"]):
        sys.exit(f"{src.name} is already registered for {a.film}")
    idx = max([s["idx"] for s in F["scans"]], default=-1) + 1
    entry = {"idx": idx, "file": src.name, "format": a.format, "mm": FORMAT_MM[a.format],
             "px": list(Image.open(dst).size), "source": a.source, "page": a.source, "author": a.author,
             "licence": None if a.licence.strip().lower() == "none" else a.licence.strip(), "scanner": a.scanner,
             "usable": True, "notes": a.notes, "quality": None}
    if contributed:
        entry["contributed"] = True            # shown on the site only with the sender's consent
    F["scans"].append(entry)
    json.dump(reg, open(REGISTRY, "w"), indent=1, ensure_ascii=False)
    print(f"ADD {a.film} scan #{idx}: {dst}")

    new = sample.search(a.film, idx, a.per_band)
    base = FL[a.film]
    for w in new:
        w["ev"] = ev_for(base, w["tone"])
        img(lum_tile(develop(base, w["ev"])[:w["size"], :w["size"]], w["tone"])).save(RUN / a.film / f"{w['name']}_before_lum.jpg", quality=95)
    reg = json.load(open(REGISTRY))
    reg["films"][a.film]["windows"] += new
    quality.judge(a.film, reg)
    json.dump(reg, open(REGISTRY, "w"), indent=1, ensure_ascii=False)
    q = next(s for s in reg["films"][a.film]["scans"] if s["idx"] == idx)["quality"]
    print(f"SAMPLE {len(new)} windows: " + ", ".join(f"{w['band']} {w['tone']}" for w in new))
    print(f"QUALITY {'pass' if q['pass'] else 'EXCLUDED: ' + '; '.join(q['why'])}")
    if not a.no_calibrate:
        subprocess.run([sys.executable, str(HERE / "fingerprint.py"), a.film, "--write"], check=True)
    subprocess.run([sys.executable, str(HERE / "needs.py")], check=True)


if __name__ == "__main__":
    main()
