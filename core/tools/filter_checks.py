#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
"""What the colour filters should give, for the core's test (cli/mfdev_test.cpp, by tools/test_host.sh): the ratios of
filter_table.ratio(), the reference, from the data as it stands: every film with every filter, in all lights.

    core/tools/filter_checks.py OUT.json
"""
import json
import sys
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
import filter_table  # noqa: E402

# grey, bright and dark; red, green and blue; a sky, a skin, a leaf; the ends of the table; next to nothing; bright
COLOURS = [[.18, .18, .18], [.9, .9, .9], [.002, .002, .002], [.5, .02, .02], [.03, .4, .04], [.02, .05, .3], [.1, .18, .44],
           [.45, .28, .2], [.06, .15, .03], [1, 0, 0], [0, 1, 0], [0, 0, 1], [1, 1, 0], [1, 0, 1], [0, 1, 1], [0, 0, 0],
           [.0004, .0001, .0001], [8, 6, 1]]
KELVIN = [2000, 2850, 3400, 4600, 5503, 6500, 9000]


def main(out):
    about = json.loads((filter_table.DATA / "filters.json").read_text())
    shape = [len(about[k]) for k in ("groups", "lights")] + [about["n"], about["n"], len(about["filters"])]
    tables = np.fromfile(filter_table.DATA / "filters.bin", "<i2").reshape(shape)
    rgb = np.vstack([COLOURS, np.random.default_rng(1).random((30, 3)) ** 2])
    checks = []
    for film in {g: f for f, g in about["films"].items()}.values():      # one film of each group
        for f in about["filters"]:
            for k in KELVIN:
                r = filter_table.ratio(rgb, f["key"], k, film, about, tables)
                checks += [{"film": film, "filter": f["key"], "kelvin": k, "rgb": c, "ratio": v} for c, v in zip(rgb.tolist(), r.tolist())]
    Path(out).write_text(json.dumps(checks))


if __name__ == "__main__":
    main(sys.argv[1])
