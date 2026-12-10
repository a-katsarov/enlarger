# Comparing the films with real photographs

This folder keeps the data from measuring the profiles (`core/data/films.json`) against real film scans. The goal
is that a new analysis does not have to collect and measure the references from scratch.

The tool is [`tools/filmcheck.py`](../tools/filmcheck.py).

## What is here

| | |
|---|---|
| `refs/` | The real photographs, one folder per film (159 photographs, 57 films). `refs/SOURCES.md` says where each one is from, who the author is, the licence and notes (substitutes, expired rolls, scanning). |
| `metrics/refs.json` | The measured values of the references: grain by tone, correlation, colour/luma noise, sharpness, tone and colour, halation. A new analysis uses them as they are and measures only the new references. |
| `frames/` | The test frames (CR2), so that the comparison is always on the same pictures. `DCIM/100CANON/`: the first 8 from the card (indoors, ISO 800–3200). `DCIM/DAY/`: 12 daylight frames without flash, close to the downloaded samples (1 from a 650D, the same sensor as the camera, and 11 from a 70D, ISO 100–200), for tone and colour; described in `frames.json`, with the contact sheet `contact_day.jpg`. Frames from the M-Film camera itself will be added here later. They are laid out like a card: `--card filmcheck/frames`. |
| `history.csv` | All analyses and variants in one table: one row per film, variant and main measure (grain, coarseness `rho1`, colour noise, sharpness, white and black point), ours against the real ones, and whether we are within their spread. Added to with `add_history.py`. |
| `compare_crops.py` | Crops of the real scan / now / a variant of the same frame. |
| `runs/2026-12-05-pyrvi/` | The first analysis. Inside: `report.html` (a report with pictures), `results.csv/json` (all the numbers per film), `proposals.csv` and `calibrate.json` (proposed `grain` / `grain_size` / `soft` with confidence), `metrics/ours.json` (our developed frames, measured), `validate/`, `halation/`, comparison crops. |

The decoded RAW files and the developed test frames (about 4 GB) are not kept. They are made again from `frames/` in
a few minutes.

**In git** (`.gitignore`) there are only the numbers and the sources. Not included: the test frames in `frames/`
(except `frames.json`), the downloaded scans in `refs/`, and the results of the analyses in `runs/` (they grow with
every analysis, and the decisions made from them are in `core/data/films.json` and in the commit messages). The scans
are other people's photographs, and the crops are taken from them and from our own frames. The scans can be
downloaded again from `refs/SOURCES.md` and the `_meta.json` in each folder. The frames are kept separately.

## A new analysis

The working folder must be outside `~/Photos/M-Film`, because it is big. Copy the measured references into it so
they are not measured again:

```sh
W=/tmp/filmcheck-work
mkdir -p $W/metrics && cp filmcheck/metrics/refs.json $W/metrics/
.venv/bin/python tools/filmcheck.py all --out $W --refs filmcheck/refs \
    --card filmcheck/frames
```

- **More frames of your own:** copy them into `frames/DCIM/100CANON/` and list them with `--frames` (names without
  `.CR2`; without it the main 8 are used). The most useful are daylight frames, frames at low ISO and even bright
  areas. For now all 8 are indoors at ISO 800–3200.
- **More references:** put them in `refs/<film>/` and add a row to `refs/SOURCES.md`. Only 35 mm scans with at least
  1500 px on the long side are used for grain and sharpness.
- **Only one film, or trial values:** `--films hp5 trix400` and `--variant hp5:grain=0.05,grain_size=0.4`.

After the analysis:
1. copy `$W/metrics/refs.json` back here (now with the new references);
2. put the report and the numbers in a new folder `runs/<date>-<name>/`, with `settings.json` (the exact values of
   the variants);
3. `.venv/bin/python filmcheck/add_history.py filmcheck/runs/<date>-<name> <variant>`.
