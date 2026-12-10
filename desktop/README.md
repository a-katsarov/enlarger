# Enlarger: M-Film at full resolution

Develops M-Film rolls straight from the SD card, the way the camera develops them, but at the **full resolution of
the RAW files** (5184 × 3456 on an 18 MP Canon). The camera reaches 2592 × 1728 at most.

## Usage

```bash
./develop.sh                    # the card in the computer → ~/Photos/M-Film/NNN-YYYY-MM-DD/
./develop.sh --list             # what is on the card, without developing
./develop.sh --roll 3           # only roll 3
./develop.sh --film hp5 --force # the roll again, as another film
./develop.sh --dust --border --date  # with dust and hairs, the film border and the date stamp
./develop.sh --keep-raw         # and a copy of the RAW files in the roll's folder (RAW/)
./develop.sh --card ~/Photos/M-Film --roll 3 --force  # again, from the copies, without the card
./develop.sh --help             # all the options
```

- Each roll goes to its own folder: **the roll number from the card and the date it was loaded**, for example
  `001-2026-12-05`. The frames carry the names of the RAW files (`IMG_8893.jpg`).
- The film is read from `DCIM/*/ROLL_nnn.TXT`, the log the camera writes for every roll.
- A frame that is already developed is not made again (except with `--force`), so the script can be run again after
  new rolls.
- The command line only reads the card; nothing is written to it. The window can rewind a roll in the camera and
  delete rewound or damaged rolls, but only when asked to and after a confirmation (see below).
- EXIF: the camera, the lens, the exposure, the date and the GPS are taken from the RAW file, and the film is
  written to the description.
- 3 frames at a time, about 12 s per frame and about 1.5 GB of memory for each. `--jobs` changes this.

## The window: Enlarger

```bash
./gui.sh                        # opens the window; the card is found by itself
./gui.sh --card /path/to/card   # or this card or a folder with DCIM directly
```

Enlarger is the graphical interface of the same developing (Electron, in `gui/`). It shows the rolls on the card
with the film boxes, and the frames as prints in a tray. A roll is developed with the film it was shot on. You can
choose the frames, the exposure of each frame (a lighter or a darker print), the size and the quality, and then
develop in a darkroom with a safelight. Underneath it runs the same `develop.py --json`, so the pictures are the
same as from the command line.

**Settings** (the cogwheel at the top right). *Keep a copy on the computer*: when developing, every RAW file and the
roll log are copied into the roll's folder, in `RAW/` (about 25 MB per frame), and the frame is developed from the
copy, so the card is read once. Afterwards the roll can be opened and developed again without the card (*Rolls on
the computer*), and when deleting from the card you can see which RAW files have a copy. Only what is developed is
copied. At the top in the middle you can see whether the card is in the computer (a green dot) or the copies on the
computer are being viewed. The list also shows the rolls that are only on the computer (the switch *On the card / On
the computer / All*), and the labels next to each roll's number say where it is: *Card*, *Developed* (with how many
of the frames, if not all) and *RAW copy* (with how many of the frames, if not all). The arrow next to the trash can
copies the RAW files of an already developed roll, without developing it again. *Delete from the computer…* (with
the right button, or the trash can of a roll that is only on the computer) moves to the system's trash only the RAW
copies or the whole folder of the roll; nothing on the card is changed.

**Rewinding.** A roll that is still in the camera (the Realistic mode of M-Film) is rewound with the button "In the
camera · rewind" (or with the right button), without the camera. It writes the same thing that "Rewind roll" in the
camera writes: a line `# rewound … after N of M frames` in `ROLL_nnn.TXT` and `filmroll.loaded = 0` in
`ML/SETTINGS/FILMOS.CFG`, where the camera keeps the loaded roll. Nothing else in this file is changed. After that
the camera waits for a new film, and the roll can be deleted.

**Putting back in the camera to finish the roll.** The last roll on the card that was rewound before its end, or was
completed by frames without pictures, is put back in the camera with the right button ("Put back in the camera to
finish…"). Frames without pictures appear when something that is not meant for the roll (a test, for example) is
shot with the roll inside: the camera counts every new file while the roll is loaded. From the log, the frames after
the last one that exists on the card or on the computer are removed, and so is the `# rewound` line; a line
`# reopened … at N of M frames` is added. In `FILMOS.CFG`, `filmroll.loaded = 1`, `filmroll.shot = N` and
`filmroll.lastfile = -1` are written: the next time it is switched on, the camera only picks up its file number,
without counting anything shot in the meantime. The card is put back in the camera while it is switched off.

**Deleting from the card.** Every rewound roll (and a damaged one whose log is left without a header) has a small
trash can. It deletes from the card the roll log (`ROLL_nnn.TXT`), its RAW files, the JPEG files next to them (with
RAW+JPEG) and the prints the camera made itself in the day's folder in `DCIM` (`Dec1205 Portra400`, `NOV1105` …),
together with its `ROLLnnn.TXT`. Before that it shows what and how much will be deleted, and if there are
undeveloped frames it asks for an explicit confirmation. A roll that is still in the camera cannot be deleted: the
camera keeps writing to its log, and it has to be rewound first. The numbering of the rolls does not change,
because the camera keeps it in its settings and not in the files. While developing is in progress, nothing is
deleted. Outside `DCIM` nothing on the card is touched, except `FILMOS.CFG` when rewinding and when putting back in
the camera.

It is not part of M-Film and was not made by its authors: it is a modified version that reads its rolls.
The first time, `./gui.sh` downloads Electron with `npm` (about 100 MB, only into `gui/node_modules`). Node.js and
npm are needed. For a name and an icon in the taskbar and in the list of applications: `tools/install_desktop.sh`
(for the AppImage: `tools/install_desktop.sh path/to/Enlarger-0.2.0-x86_64.AppImage`; removed with `--remove`). For
the user only, without sudo.

## How it develops

The developing is in the shared C++ core (`../core`, the library `libmfdev`), the same one the mobile app develops
with. `develop.py`, the window and `tools/filmcheck.py` call it through `core/python/darkroom.py`, so a frame
developed on the computer and on the phone comes out of the same code. The film data (`core/data/`) is shared too.

The steps are those of the camera (`ml-dev/DEVELOPING.md` and `fos_dev.c` in M-Film) with one difference: the camera
merges every 2 × 2 block of the sensor into one pixel, but here **LibRaw does the demosaicing** and the picture
keeps every pixel. At this size the film shows things that the camera's small prints cannot, so there are a few
steps on top (3a–3c), and the grain and the halation are made for the full size. All sizes are given for a RAW of
5184 pixels and are scaled with the width of the picture, so `--half` looks the same at the size of the print.

1. **From RAW to linear sRGB with LibRaw:** the black and white levels, **the white balance of the frame itself**
   (the one that was set when the roll was loaded), clipping where this frame "burns out" (`white_clip`, ported
   from the camera), and the camera matrix.
2. **The scanner's exposure:** the key of the frame is brought to 0.11, as in the camera. For slide film it is
   fixed.
3. **The film and the lens at full size** (in linear light):
   - a) **the sensor noise is removed**, so that the only noise in the picture is the film's grain. The noise in the
     luma is removed at three levels of detail. How strong it is, is read from the frame itself, so it works with
     any camera and at any ISO: a frame at ISO 100 stays almost unchanged, and one at ISO 3200 is cleaned until it
     reaches the noise of ISO 100. The edges and the texture that are clearly above the noise are kept. **The colour
     noise** is smoothed (about 2 pixels): film has no such noise. This way the grain looks the same at any ISO
     (`filmcheck/runs/2026-12-06-sensor-dn`);
   - b) **the softness of the film** (`soft`, a sigma in pixels at 5184): a 35 mm frame on film, scanned, resolves
     less than the sensor; the red layer is the softest (×1.25), the blue ×1.1;
   - c) **the edge effect** of the developer (`edge`): a light sharpness on the logarithm of the brightness, at
     about 2 pixels, strongest in colour negative (0.3), weaker in black and white (0.2) and slide (0.15).
4. **Vignette.**
5. **Halation** around the bright places: the light above the threshold is taken from every pixel (so a lamp that
   is a few pixels big glows too) and spread with a long tail (about 30 and 90 pixels), strongest in red.
6. **The film's colour table** (`core/data/tables/LOOKnn.LUT`, tetrahedral interpolation). **The grain** is added
   right before it, in the table's logarithmic scale, so that the film's curve shapes it by tone: strongest in the
   midtones, weaker in the deep shadows and the brightest areas. Its size and strength are those of the camera,
   seen at one and the same size: the camera puts one random number per pixel of its 720 × 480 print (the one on
   the card), that is, a grain of 1/720 of the frame's width (about 7 pixels here); here the grains are soft clumps
   of two sizes with the same share of the frame (`grain_size` changes it: 1 is the camera's size), and the
   strength is such that the picture, reduced to 720 wide, has the same noise as the camera's print. In colour
   film the three layers have partly their own grain, the blue the coarsest.
7. **Extras**, only if asked for: `--dust` (specks and hairs: white on negative, black on slide), `--border` (the
   black edge of the film around the frame), `--date` (the date at the bottom right, as the camera prints it).
8. **JPEG:** quality 95, 4:4:4 colour.

The exposure (2) is computed on the picture at the size of the camera's screen (720 × 480), as the camera does for
its big prints. This way the frame is exposed as in the camera.

**Verified** against the camera's code (M-Film 0.2.3, `devtest`, size Large) on frames from a 650D, before steps
3a–3c: the same exposure (±0.02 EV) and a mean colour difference of 0.3–0.5 dE. M-Film's own criterion for "the
same picture" is under 1 on average and under 3 at the worst place.

## Setup

```bash
./setup.sh
```

It makes the project's own Python environment in `.venv` and **installs nothing globally**. It uses the system
numpy and Pillow (`python3-numpy`, `python3-pil`) and builds the core for this computer
(`core/tools/build_host.sh`, in `core/build/host/`). This needs `cmake` and `g++`; LibRaw and libjpeg-turbo are in
`core/third_party/`. After a change in `core/` the core is built again with the same script.

## The films and the tables

`core/data/films.json` and `core/data/tables/` are taken from the M-Film source code (the version is recorded in
`films.json`) and are shared by both apps. They are updated from a new version of M-Film like this
(the source tree is a checkout of https://github.com/HNGSeries/mfilm-canon-film-simulation):

```bash
core/tools/update_from_mfilm.sh /path/to/mfilm-canon-film-simulation
```

This needs gcc and make. The first time, the Film-Luts tables are downloaded as well (about 40 MB, with a SHA-256
check). `core/tools/filmdump.c` extracts the films' parameters from the camera's code, so that there is no
discrepancy, and `core/tools/film_extras.py` adds what the camera's table does not have: `soft` from `films.py` and
`edge` by process.

## Packaging (AppImage)

```bash
tools/build_appimage.sh
```

It makes a single file, `dist/Enlarger-0.2.0-x86_64.AppImage` (about 155 MB), that runs on another Linux (x86_64)
**without Python, numpy and Pillow**: the Python part is frozen with PyInstaller and is inside it together with the
core (`libmfdev.so`) and the film data.

- You need `python3` with `venv`, `cmake` and `g++`, Node.js and npm, and the internet for the first packaging (the
  packages from PyPI, Electron and the electron-builder tools). Nothing is installed globally and sudo is not
  needed: everything for Python goes to a separate environment `build/pyenv`, and electron-builder to
  `gui/node_modules`.
- The version is `version` in `gui/package.json` (the third number for fixes, the second for new features; on a
  release it is raised and a tag `vX.Y.Z` is made). The app shows it at the bottom of the left column together with
  the number of commits and the commit it was packaged from (`0.2.0 (4·a1b2c3d)`; `+` means there were uncommitted
  changes).
- The script can be run again: the environment is reused, and the AppImage is made anew (about 2 minutes).
- It is started with `./Enlarger-0.2.0-x86_64.AppImage`, and `--card FOLDER` works as with `./gui.sh`. Without FUSE:
  `./Enlarger-0.2.0-x86_64.AppImage --appimage-extract-and-run`.
- The Python in the package is Debian 13's, so glibc 2.38 or newer is needed (Debian 13, Ubuntu 24.04, Fedora 39 and
  newer).

## License

This project is under GPL-3.0-or-later (see `LICENSE` and the root README). The developing logic is ported from M-Film,
which is published under the GNU GPL. The colour tables are under CC BY-SA 4.0 (Pat David / Film-Luts and spektrafilm; details in
`core/data/tables/TABLES.txt` and in M-Film's `THIRD_PARTY.md`). The core contains LibRaw (LGPL 2.1 or CDDL 1.0, used under the
LGPL 2.1) and libjpeg-turbo; their licences go into the AppImage as well.
