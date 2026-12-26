#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
# Based on M-Film by HNGSeries (https://github.com/HNGSeries/mfilm-canon-film-simulation),
# GNU GPL; changed for full-resolution RAWs.
"""Adds to data/films.json what the camera's film table does not carry:

  soft   the film's optical softness (a gaussian's sigma in pixels of the
         5184 wide RAW), from M-Film's films.py / filmluts.py
  edge   the developer's edge effect, by process (the core's edge_for, through
         core/python/darkroom.py: build the core first, core/tools/build_host.sh)
  grain* every grain key of the film in the previous films.json (if given): the grain is
         calibrated against scans of the real film (desktop/filmcheck/grain), not taken from
         the camera, so a rebuild keeps it

    core/tools/film_extras.py <M-Film source tree> core/data/films.json [previous films.json]

update_from_mfilm.sh runs it after filmdump. M-Film's files are only read.
"""

import json
import os
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent.parent
# measured: with M-Film's softness these prints lost detail that the film does not (Kodak's curve for a film of the same
# kind stays at 100 % to about 25 lines a mm)
SHARP = {"hp5"}


def main():
    if len(sys.argv) not in (3, 4):
        sys.exit(__doc__)
    tree, path = Path(sys.argv[1]), Path(sys.argv[2])
    prev = {}
    if len(sys.argv) == 4 and Path(sys.argv[3]).exists():
        prev = {f["key"]: f for f in json.loads(Path(sys.argv[3]).read_text())["films"]}
    sys.dont_write_bytecode = True                      # nothing written into M-Film's tree
    sys.path.insert(0, str(tree / "ml-dev/films"))
    sys.path.insert(0, str(HERE / "python"))
    from films import FILMS                             # M-Film's films.py (with filmluts.py)
    from darkroom import edge_for
    data = json.loads(path.read_text())
    missing = []
    for f in data["films"]:
        src = FILMS.get(f["key"])
        if src is None or "soft" not in src:
            missing.append(f["key"])
        f["soft"] = 0.0 if f["key"] in SHARP else float(src.get("soft", 0.7)) if src else 0.7
        f["edge"] = edge_for(f.get("process", ""), f.get("mono", 0))
        for k, v in prev.get(f["key"], {}).items():
            if k.startswith("grain"):
                f[k] = v
    # each film's keys in the order of the films.json before (new keys after them), so a rebuild of the
    # same M-Film version writes the same file
    for i, f in enumerate(data["films"]):
        if f["key"] in prev:
            order = [k for k in prev[f["key"]] if k in f] + [k for k in f if k not in prev[f["key"]]]
            data["films"][i] = {k: f[k] for k in order}
    tmp = path.with_suffix(".part")
    # one film a line, as filmdump writes them
    lines = ",\n".join("    " + json.dumps(f, ensure_ascii=False) for f in data["films"])
    head = {k: v for k, v in data.items() if k != "films"}
    text = "{\n" + "".join(f"  {json.dumps(k)}: {json.dumps(v)},\n" for k, v in head.items())
    tmp.write_text(text + '  "films": [\n' + lines + "\n  ]\n}\n")
    os.replace(tmp, path)
    kept = sum(f["key"] in prev for f in data["films"])
    print(f"{path}: soft and edge for {len(data['films'])} films, the grain of {kept} kept"
          + (f"; no soft in films.py for {', '.join(missing)} (0.7)" if missing else ""))


if __name__ == "__main__":
    main()
