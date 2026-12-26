# Grain fingerprint from real film scans

This tool gives each film the grain of the real film. It measures the grain in scans of that film and writes
it into `core/data/films.json` as the film's fingerprint (`grain_fp`). Then it checks our render against
the scans factor by factor, tone by tone. A new scan from a photographer goes through the same steps and
makes the fingerprint more precise. How people can send scans: [docs/film-scans](../../../docs/film-scans/README.md).

It matches the film, not the scanner. Every statistic is averaged over directions, and every good scan
of a film counts the same. A new scan therefore moves the fingerprint toward the film and away from any
one scanner.

## The fingerprint

It is kept per film and per tone anchor (32, 96, 160, 224). Windows in between are weighted by a tent in
tone. It holds:

- **bands:** the grain's amplitude in 16 narrow band-pass bands (difference of gaussians, sigma 0.3–10
  measuring px);
- **quantiles:** the distribution of the grain's values, 15 quantiles of the residual over its sd;
- **colour** (colour films only): how much of the grain the three colours share, each colour's share,
  and the blur of the value map, each per tone;
- **grain_tone_gain:** the strength at each anchor, joined by straight lines and flat beyond the ends.
- **grain_tone_curve** (in place of grain_tone_gain): `[[tone, strength], ...]` of the print, for a film measured from its
  black to its white. It is 0 at both ends: in the black no crystal is developed, and the paper's white hides the rest.

The core (`grain_fp` in `core/src/darkroom.cpp`) builds the grain from one noise. It takes the same
bands, weights them at each pixel's tone and maps the values to the quantiles. A film without
`grain_fp` keeps its committed parametric grain, unchanged byte for byte.

## The 21 factors

`measure.py` measures a tile on these factors (its docstring defines each one):

- strength, size, coarse, soft;
- kurt (clumps) and skew (bright against dark specks);
- mottle (12–100 px);
- specks (isolated pixels) and edge (edge sharpness);
- cover, peak_hi, peak_lo, area_hi, area_lo (the clumps' coverage, the tails and areas beyond 1 sd);
- spread (over scales) and hetero (local contrast);
- sshape (the distance between the shapes of the two spectra) and period (the apparent size);
- for colour films: cstrength, csize and ccorr (colour follows the clumps).

Each factor has a tolerance. A tolerance is never tighter than half of how far the film's own scans are
from each other (`_grain/floors.json`). **D** is the weighted deviation of all the factors, in %. The
weights:

- the distribution group sums to 1;
- soft and coarse 0.75;
- sshape 1;
- period 1.

A film's score is the median D over its dark, mid and light tones, each the median over its windows from
good scans.

## The steps

| | |
|---|---|
| `registry.json` | Every scan (source, credit, licence or `null` when none was given, scanner, quality verdict) and every sample window cut from it (scan, exact x/y, size, tone, exposure, used or not and why). Small, kept in Git. |
| `from_folder.py` | The whole way for one film from a folder of scans: `look` (are they enough?), `try` (calibrate and compare, films.json untouched), `accept` (write it, after the owner has seen the comparison). |
| `assess.py` | Before anything is registered: are these files enough for a profile? First, is it film grain at all: a file that is too small, smeared in one direction, full of single-pixel noise or of JPEG blocks is left out. Then every sample is compared with the group, one by one, and what does not match it is left out, not averaged. Then the film's curve from the others, and the verdict per tone band. `zoom.png` shows every file in every tone, enlarged, and `samples.png` every sample with the left out ones in red, for the eye. It writes only into its own output folder. |
| `places.py` | The measuring behind it: the grain at hundreds of even places of every frame. The tone is counted from the scan's own black to its own white, and the noise the scanner has in the black is taken off, because it is not grain. `film_curve` holds every file against its own mid tones and takes medians, of a photographer's files and then of the photographers, so that no scan sets anything alone. `outliers` finds what does not match that curve; no samples are taken there. |
| `check.py` | The proof before anybody is asked to look. Our own RAW photos are developed with the profile's grain, and the prints and every scan go through one instrument: strength, skew and the darkest and lightest specks in 16 steps from black to white, and the strength and size in the mid tones. A scan is only measured, never developed or cleaned: noise removal is for RAW files. Then every real scan goes through the same check against the others, and our prints pass only when they are outside the scans no more often and no further than those are outside each other, and never in strength or size. `from_folder.py try` stops when they do not, and `accept` refuses to write. |
| `sample.py` | Clean windows by free coordinates. A square slides over the whole scan (25 px steps, then refined at 1 px). The cleanest same-tone windows are kept, up to 3 per tone band. A band with too few of them is searched again with 200 px windows. Cleanliness: edges, defects in a corner, clouds, slopes, banding, dust, clipping. |
| `quality.py` | Is a scan trusted as a reference? It checks for downscaled copies, JPEG blocks, sharpening halos, smoothed grain and noise reduction (much weaker than the film's other scans but not softer). |
| `measure.py` | The 21 factors, their tolerances and D. |
| `ours.py` | Our side. It develops the test frame (`filmcheck/frames/DCIM/WALL/_MG_9004.CR2`) as the film at the window's exposure and cuts a tile at the same scale. The crop is developed with the scaling of the whole frame (the `frame` option of `darkroom.develop`). |
| `fingerprint.py` | 1. Estimates the fingerprint from the good scans. 2. Calibrates it: per-band multipliers per anchor, the strength per tone (a least-squares fit on the log ratio, Huber-weighted), the overall level and the colour. The shape itself is never fitted. 3. Renders tiles and measures the factors for every window. 4. With `--write`: recomputes the floors and writes `grain`, `grain_tone_gain` and `grain_fp` into `core/data/films.json`, but only if the film's median D is not worse than with the committed profile. |
| `review.py` | The review pages. Each sheet shows the committed profile, the SCAN and the fingerprint, with the scan in the middle. Our columns are named by the Enlarger versions that have that grain, the scan by its photographer. Writes a page per film, an index (the farthest film first) and one long page with every sheet. |
| `needs.py` | Ranks the films by how much they need new scans and writes `docs/film-scans/status.md`. |
| `add_scan.py` | All of it for one new scan. |

## Data outside the repository

The scans, tiles and caches are large and are other people's pictures, so they stay out of Git:

- `MF_GRAIN_REFS`: the scans. The default is `desktop/filmcheck/refs`, one folder per film. New scans go
  to `refs/_scans/<film>/`.
- `MF_GRAIN_RUN`: tiles, results and pages. The default is `desktop/filmcheck/runs/grain`, which is ignored by
  Git and is made if it is missing. It holds:
  - `_grain/fp/<film>.json`: the fingerprint;
  - `_grain/fp/<film>.cal.json`: the calibrated settings;
  - `_grain/<film>_fp_vs_left.json`: the factors per window;
  - `_grain/floors.json`: how far the film's own scans are from each other;
  - `_grain/fp_decisions.json`: the write decisions;
  - `_grain/fp_run.log`;
  - `fp/` and `fp-<film>/`: the pages.
- `MF_GRAIN_CACHE`: the decoded test frame. The default is `~/.cache/mfilm-scratch/grain`.

## A new scan

```sh
cd desktop/filmcheck/grain
python3 add_scan.py portra400 ~/Downloads/frame12.tif --format 35mm \
    --source https://github.com/a-katsarov/enlarger/issues/123 --author "Name" --licence none \
    --scanner "Nikon Coolscan 5000, 4000 ppi, no ICE, no sharpening"
python3 review.py portra400
```

It runs these steps and prints each result:

1. finds the windows;
2. gives the quality verdict;
3. calibrates the fingerprint;
4. makes the write decision (`DECIDE … written to films.json` or `kept the committed profile`);
5. updates `status.md`.

`--licence` is required: the licence the author gave, or `none` when none was given. Small crops of a scan from the
web may be shown on the site to compare the grain. A scan that somebody sent us is marked `"contributed": true` in the
registry (by itself when `--source` is an issue of this repository or an email, else with `--contributed`) and is
shown only with the sender's consent. `--no-calibrate` stops after the quality check.

A good scan is one the quality check passed or has not judged yet (`common.good_scans`). The scan's
`usable` flag is the first review's note; the windows' own `use` decides which areas count.

## One film by hand

```sh
python3 fingerprint.py hp5            # the fingerprint only
python3 fingerprint.py hp5 --render   # + calibrate, tiles and factors; films.json untouched
python3 fingerprint.py hp5 --write    # + into films.json if not worse
python3 review.py hp5                                 # the pages, then fp/index.html
```

`--tag` and `--lp` try a variant (`--tag lp8 --lp 0.8`). `--left <tag>` puts another variant to the left
of the scan instead of the committed profile. Variants are never written to `films.json`.

The parallel steps use all cores. `MF_GRAIN_WORKERS` sets another number of processes, for a machine where they do
not all fit in memory: `MF_GRAIN_WORKERS=2 python3 fingerprint.py hp5 --write`.
