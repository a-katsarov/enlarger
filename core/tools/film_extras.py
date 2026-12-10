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

    core/tools/film_extras.py <M-Film source tree> core/data/films.json

update_from_mfilm.sh runs it after filmdump. M-Film's files are only read.
"""

import json
import os
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent.parent


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    tree, path = Path(sys.argv[1]), Path(sys.argv[2])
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
        f["soft"] = float(src.get("soft", 0.7)) if src else 0.7
        f["edge"] = edge_for(f.get("process", ""), f.get("mono", 0))
    tmp = path.with_suffix(".part")
    # one film a line, as filmdump writes them
    lines = ",\n".join("    " + json.dumps(f, ensure_ascii=False) for f in data["films"])
    head = {k: v for k, v in data.items() if k != "films"}
    text = "{\n" + "".join(f"  {json.dumps(k)}: {json.dumps(v)},\n" for k, v in head.items())
    tmp.write_text(text + '  "films": [\n' + lines + "\n  ]\n}\n")
    os.replace(tmp, path)
    print(f"{path}: soft and edge for {len(data['films'])} films"
          + (f"; no soft in films.py for {', '.join(missing)} (0.7)" if missing else ""))


if __name__ == "__main__":
    main()
