# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
"""Add a run's results to history.csv: one row per film, variant and main metric, ours against the references.

    python filmcheck/add_history.py filmcheck/runs/2026-12-05-pyrvi [variant]

The run's results.csv is the one tools/filmcheck.py report writes. A run already in history.csv
(same run, variant) is replaced, not added twice."""
import csv
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
HISTORY = HERE / "history.csv"
METRICS = ["grain_mid", "grain_shadow", "grain_high", "rho1", "chroma_ratio", "esf", "black", "white"]
COLS = ["run", "variant", "film", "metric", "ours", "ref", "ref_sd", "ref_n", "diff", "in_spread", "confidence"]


def num(s):
    try:
        return float(s)
    except (TypeError, ValueError):
        return None


def main():
    run = Path(sys.argv[1]).resolve()
    variant = sys.argv[2] if len(sys.argv) > 2 else "V0"
    rows = []
    with open(run / "results.csv", newline="") as f:
        for r in csv.DictReader(f):
            if r["metric"] not in METRICS:
                continue
            o, m, sd = num(r["ours_mean"]), num(r["ref_mean"]), num(r["ref_sd"])
            inside = "" if o is None or m is None else int(abs(o - m) <= max(sd or 0, abs(m) * 0.1))
            rows.append({"run": run.name, "variant": variant, "film": r["film"], "metric": r["metric"],
                         "ours": r["ours_mean"], "ref": r["ref_mean"], "ref_sd": r["ref_sd"], "ref_n": r["ref_n"],
                         "diff": r["diff"], "in_spread": inside, "confidence": r["confidence"]})
    old = []
    if HISTORY.exists():
        with open(HISTORY, newline="") as f:
            old = [r for r in csv.DictReader(f) if (r["run"], r["variant"]) != (run.name, variant)]
    with open(HISTORY, "w", newline="") as f:
        w = csv.DictWriter(f, COLS)
        w.writeheader()
        w.writerows(old + rows)
    print(f"{len(rows)} rows of {run.name} / {variant} in {HISTORY}")


if __name__ == "__main__":
    main()
