# Enlarger: M-Film at full resolution

Develops M-Film rolls straight from the SD card, the way the camera develops them, but at the **full resolution of
the RAW files** (5184 × 3456 on an 18 MP Canon). The camera reaches 2592 × 1728 at most.

## Usage

```bash
./develop.sh                    # the card in the computer → ~/Photos/M-Film/NNN-YYYY-MM-DD/NNN-YYYY-MM-DD-FILM/
./develop.sh --list             # what is on the card, without developing
./develop.sh --roll 3           # only roll 3
./develop.sh --film hp5         # as another film, in a folder of its own
./develop.sh --roll 3 --force   # the roll again, in a new folder beside the old prints
./develop.sh --roll 3 --replace # the roll again, in place of the old prints
./develop.sh --dust --border --date  # with dust and hairs, the film border and the date stamp
./develop.sh --keep-raw         # and a copy of the RAW files in the roll's folder (RAW/)
./develop.sh --card ~/Photos/M-Film --roll 3 --force  # again, from the copies, without the card
./develop.sh --ev 0.5 --frame-ev IMG_8893=-1  # the roll half a stop brighter, that frame half a stop darker
./develop.sh --speed fast       # frames at a time from the CPUs and the free memory (light, medium, fast)
./develop.sh --contact-sheet    # and one JPEG with every print of the roll
./develop.sh --film portra400 --lut my.cube --lut-input logc3  # an own LUT in place of the film's colours
./develop.sh --film portra400 --grain-size 1.5 --halation 0.5  # an own profile: the film's grain and halation changed
./develop.sh --paper kodak-ektalure  # on another photographic paper than the usual one (core/data/papers.json)
./develop.sh --filter 25        # black-and-white film shot through a red filter (its Wratten number, core/data/filters.json)
./develop.sh --frame-look IMG_8893=25:kodak-ektalure  # that frame alone, with its own filter and paper
./develop.sh --help             # all the options
```

- Each roll goes to its own folder: **the roll number from the card and the date it was loaded**, for example
  `001-2026-12-05`. In it each film it is developed as has a folder, and so has each filter and paper; the same
  again gets a new one, so nothing already developed is written over. The frames carry the names of the RAW files (`IMG_8893.jpg`).

  ```
  001-2026-12-05/
      RAW/                          the kept RAW files, once for all of them
      001-2026-12-05-portra400/     the first time
      001-2026-12-05-portra400-2/   the same film again (--force)
      001-2026-12-05-hp5/           another film
      001-2026-12-05-hp5_on_kodak_ektalure/   that film on another paper
      001-2026-12-05-hp5__f25/      that film through a filter (the two _ are in no profile's name)
      001-2026-12-05-hp5__f25_on_kodak_ektalure/   through a filter, on another paper
  ```

  An own profile's folder has its film and its name (`001-2026-12-05-portra400_my_warm`). Frames of a stopped run, or
  corrected one by one, join the newest version as long as it does not have them yet. Photos right in the roll's
  folder, from Enlarger 0.3.7 and older, stay where they are and count as developed as the film in their EXIF.
- The film is read from `DCIM/*/ROLL_nnn.TXT`, the log the camera writes for every roll.
- A frame that is already developed is not made again (except with `--force` or `--replace`), so the script can be run
  again after new rolls. Without `--film`, a roll developed only as another film counts as developed; one
  developed only through a filter does not.
- The command line only reads the card; nothing is written to it. The window can rewind a roll in the camera and
  delete rewound or damaged rolls, but only when asked to and after a confirmation (see below).
- EXIF: the camera, the lens, the exposure, the date and the GPS are taken from the RAW file, and the
  description says what the print is like: `Enlarger, like ILFORD HP5 Plus`, then ` through a red filter` and ` on a paper like
  KODAK Ektalure`. The descriptions of 0.3.7 and older are still read.
- 3 frames at a time, about 12 s per frame and about 1.5 GB of memory for each. `--jobs` changes this, and
  `--speed light | medium | fast` works it out from the CPUs and the free memory instead (light: one frame, the
  computer stays free for other work; fast: all of it).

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

**Where the rolls come from.** The source button at the top chooses where the rolls come from: a card in the computer (Linux
`/media/$USER` and `/run/media/$USER`, macOS `/Volumes`, Windows the removable drives), *the photos folder* (the
rolls already on the computer, so the window works **without a card**; a roll there with only prints and no RAW
copies is shown, but cannot be developed), or **a camera on a USB cable**. The camera is only read: nothing is
rewound, put back or deleted on it. On Linux it is opened through gvfs (gphoto2), as the file manager opens it;
*What does the computer see?* lists what the system finds when a camera does not show up. On macOS the camera is
read through ImageCaptureCore and on Windows through WPD, each by a small helper built with the release
(`tools/camera/`, `cameras.py`), with gphoto2 as the fallback on macOS; the frames are copied into a cache and read
from there. Neither has been tried yet on a real Mac or Windows computer with a camera.

**Other makes.** A camera without M-Film keeps no roll log, so its photos (Canon without M-Film, Sony, Nikon,
Olympus/OM System, Panasonic Lumix, Pentax, Leica, DNG) appear as *photos outside a roll*. Up to 36 of them are
**loaded by hand** as a roll of a chosen film: the window writes a roll log for them into its own data, never to the
card, and the roll is then developed as any other, with the colours of that make's sensor (the core,
`../core/README.md`). *Take the roll away* (the right button) removes only the roll's data; the photos and prints
stay.

**The enlarger.** The frame on the easel shows its print as the film will make it. The timer works as in a darkroom:
the roll is exposed for 16 s, and a brighter print (+, a stop brighter) takes half the time, a darker one (−) twice
as long; the keys `+`, `−` and `0` (back to the roll's exposure) do the same. *Roll exposure* sets an EV for all of the
roll, added to each frame's own. A roll can be developed as another film than it was shot on (*Develop as another
film…*, with a warning: the camera shot it with the loaded film's white balance, ISO and exposure).

Under the frame its caption says the frame's format and the print's size as it will come out: „Frame 1 · 3:2 ·
5472 × 3648“. The format is the picture's own, without the film border; the size is the whole file's, with the
border and at half size as the paper is set (`gui/print_format.js`). The size comes from the RAW's tags: the window
asks the preview process (`gui_api.py serve`, `{"cmd": "size", "files": [...]}`, answered with
`{"event": "size", "cr2", "frame": [w, h, border]}`), which asks the core (`../core/README.md`); until it is known
the caption shows the frame's number alone. A print without its RAW shows its JPEG's own size.

A click on the frame (Enter or Space, when it has the focus) opens it over the whole window: its print, when it has one
as the film and on the paper chosen, else its preview, made again at 2560 pixels (`gui_api.py preview --large`; the
easel's stands there until it comes). The wheel or a double click zooms, dragging moves, and Esc, the cross or a click
beside the picture closes it. A print can be opened from there in another program, as from the frame's menu.

**Developing.** The *pace* (Easy, Steady, Fast: `--speed light | medium | fast`) says how many frames go into the
tray at once. *Stop after this frame* finishes the frames already in the tray and starts no other frame and no other
roll (develop.py reads `finish` on its stdin, `--stdin-control`); pressed again, *Stop now* ends at once. With
*Contact sheet* (under the extras) ticked, each roll gets one more JPEG beside its prints,
`NNN-YYYY-MM-DD-FILM-contact.jpg`: every print, numbered, with the film and the day (a roll stopped half-way gets it
the next time it is finished). A roll whose frames have filters or papers of their own has its prints in several
folders and one sheet for them all, in the roll's folder: `NNN-YYYY-MM-DD-contact.jpg`.

**Developing again.** *Developed* on a frame means as the film chosen for the roll: with another film chosen the roll
is a new one to develop, and its prints go to that film's folder. When frames that this film already has are ticked, a
choice comes above the button: *New version* (`--force`), which keeps the old photos and is there again after each run,
or *Replace the old* (`--replace`).

**The filter, the film and the paper.** Under the timer they stand one under another, in the order they work: the
colour filter before the lens, the film, the photographic paper. Three things that do not depend on one another. A switch
over them says whom the filter and the paper are for: the *whole roll*, or *frame by frame*, where a frame follows the
roll but in what it has of its own, as with the exposure (`gui/looks.js`). *Apply to the whole roll* gives the frame's
choice to all of them, and can be undone; back to the *whole roll* the frames' choices are kept, unused. The film is always
the roll's. A colour film has no filter, a slide no paper either.

The filter and the paper drop a list under their row (`gui/looks_ui.js`): what the pointer is over shows on the easel at
once, without being chosen, and a click chooses it. By the keys: `F` and `P` drop the lists, `↑` and `↓` choose, `←` and
`→` go to the next frame with the list still down, `Enter` puts it away and `Esc` returns the frame it is on. Frame by
frame, `Shift` or `Ctrl` with a click, or `Shift` with `←` and `→`, chooses several frames to change together. A list
that is down has its previews made ahead, one after another, the nearest line first; the next request finishes the one
under way when it asks for it too (`gui_api.py serve`). The choices are kept when the window closes, by the roll's
folder name and the time it was loaded, for the last 200 rolls changed (the page's `localStorage`); opened again, the
roll has the same frames ticked as when it was chosen.

Through another filter or on another paper a frame is a new one to develop, into a folder of its own. The filter's sleeve
and the paper's box are packages of our own; the papers' are in the colours of each one's maker (`box` in `papers.json`).
Which filters there are, and for which films, is `core/data/filters.json`; their colours are in `looks_ui.js` and their
Bulgarian names in `i18n.js`. How a paper is simulated is in [core/README.md](../core/README.md#photographic-papers).

**The names.** Every film and paper is a profile of Enlarger's own, similar to the product it names, not that product. So
“similar to” stands over the name on the boxes and in the titles (`LIKE()` in `app.js`), and in a sentence it is “like
Kodak Portra 400” (`likeFilm`). Keep both in new texts, and never write that something is a copy or an imitation of a product.

**Own profiles.** The stock films never change. A profile of one's own is a stock film as its base with one's
changes: a name (it may be a film's), optionally a `.cube` file (Adobe Cube LUT 1.0, as DaVinci Resolve writes it:
1D, or 3D up to 256 points a side) in place of the base's colours, with its *input* (ARRI LogC3, Sony S-Log3 with
S-Gamut3.Cine or S-Gamut3, Cineon log, Rec. 709, sRGB or linear); the grain's size and strength, the halation and the
softness times the base's; the white balance in kelvin or as the base; no grain at all; and its box's colours and an
ISO for the box's label (developing does not use a film's ISO). Profiles are made, changed and removed in the
settings and in the film picker, where they have their own section, *Own*, as boxes in their colours, with a preview
of the box and of the frame on the easel. They are kept in the settings, the .cube copied into the app's data and
checked by the core (the same check the command line and the phone use). A roll developed as a profile is
`develop.py --film BASE` with the profile's options; the LUTs of the version before became profiles on their film.

**Other makes.** A roll loaded by hand (photos of a camera that keeps no roll log) is developed, and previewed, at
the film's white balance (`--film-wb`); an M-Film roll at the camera's, which the camera set for the film.

**A new version.** The window looks for a new release of `a-katsarov/enlarger` on GitHub when it opens (can be
turned off in the settings). The very first time Enlarger opens on a computer it asks GitHub nothing, so the setting
can be seen and turned off before the computer goes to the network on its own; it first asks at the second opening
(`opened` in the settings file says that it has opened before). *Check now* in the settings asks at any time.
On Linux the AppImage is replaced in place, but only when the download matches its
SHA-256 (`SHA256SUMS` of the release, and GitHub's own digest) **and** its minisign signature (`<AppImage>.minisig`)
is the owner's; then it offers to restart. On Windows (NSIS) and macOS (zip) it installs the same way, after the same checks.
The signature alone would let an older signed package, renamed, pass for the latest: so the package's name must carry
the release's version (newer than the one running), and the signature's trusted comment, which the key signs too,
must name the package exactly (`file:<name>`). minisign writes that comment itself (`timestamp:…<TAB>file:<name><TAB>hashed`)
when it is not given `-t`, and `tools/sign_release.sh` and `tools/build_appimage.sh` leave it so. A download that
stops sending for a minute is given up.

The signing key is made once, by the owner, with [minisign](https://jedisct1.github.io/minisign/):

```bash
minisign -G -E -p ~/.minisign/enlarger.pub -s ~/.minisign/enlarger.key   # minisign 2.x; asks for a password
```

`-E` is for minisign 2.x: without it 2.x makes an SLH-DSA key, which `gui/updates.js` refuses (`bad_key`); it
takes an Ed25519 key, the one minisign 0.11 and 0.12 make with `-G` alone (there leave `-E` out).

The secret key (`enlarger.key`) and its password stay with the owner, outside the repository and backed up: a lost
key means the installed copies can never take an update again. The public key's second line (base64, starting
with `RW`) goes into `PUBLIC_KEY` in `gui/updates.js`, next to `REPO`. While `PUBLIC_KEY` is empty, the window only
says that there is a new version and installs nothing.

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
(for the AppImage: `tools/install_desktop.sh path/to/Enlarger-X.Y.Z-x86_64.AppImage`; removed with `--remove`). For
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
   film the three layers have partly their own grain, the blue the coarsest. A film with a table of its layers in
   `core/data/grain.json` (Portra 400, HP5 Plus) has the grain of the film's own layers instead (`core/README.md`, *The grain of the layers*).
7. **Extras**, only if asked for: `--dust` (specks and hairs: white on negative, black on slide), `--border` (the
   black edge of the film around the frame), `--date` (the date in the corner, as below).
8. **JPEG:** quality 95, 4:4:4 colour.

The date (7) is as small as a compact camera's back exposes it on the film, white with an orange glow, and is there in the
previews too; it turns with an upright frame and is white alone on black and white (`core/README.md`, *The date in the corner*).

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

`core/data/papers.json` holds the photographic papers. It is Enlarger's own, and the update below does not touch it.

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

It makes a single file, `dist/Enlarger-X.Y.Z-x86_64.AppImage` (about 155 MB), that runs on another Linux (x86_64)
**without Python, numpy and Pillow**: the Python part is frozen with PyInstaller and is inside it together with the
core (`libmfdev.so`) and the film data.

- You need `python3` with `venv`, `cmake` and `g++`, Node.js and npm, and the internet for the first packaging (the
  packages from PyPI, Electron and the electron-builder tools). Nothing is installed globally and sudo is not
  needed: everything for Python goes to a separate environment `build/pyenv`, and electron-builder to
  `gui/node_modules`.
- The version is `version` in `gui/package.json` (the third number for fixes, the second for new features; on a
  release it is raised and a tag `vX.Y.Z` is made). The app shows it at the bottom of the left column together with
  the number of commits and the commit it was packaged from (`X.Y.Z (4·a1b2c3d)`; `+` means there were uncommitted
  changes).
- The script can be run again: the environment is reused, and the AppImage is made anew (about 2 minutes).
- Beside the AppImage it writes `dist/SHA256SUMS`, and with `minisign` and the owner's key
  (`MINISIGN_KEY=~/.minisign/enlarger.key tools/build_appimage.sh`) the signature `dist/Enlarger-…AppImage.minisig`.
  A release carries all three: without the signature the window does not install it as an update.
- It is started with `./Enlarger-X.Y.Z-x86_64.AppImage`, and `--card FOLDER` works as with `./gui.sh`. Without FUSE:
  `./Enlarger-X.Y.Z-x86_64.AppImage --appimage-extract-and-run`.
- The Python in the package is Debian 13's, so glibc 2.38 or newer is needed (Debian 13, Ubuntu 24.04, Fedora 39 and
  newer).

## Builds and releases (GitHub Actions)

Two workflows in `.github/workflows/` build Enlarger on GitHub's own machines, for
[a-katsarov/enlarger](https://github.com/a-katsarov/enlarger):

- **`checks.yml`**, on every pull request and every push to `master`: on Linux the core's checks
  (`core/tools/test_host.sh`), the desktop's tests (`pytest`, `node --test`) and the phone's (`flutter analyze`,
  `flutter test`); on macOS (arm64 and Intel) and Windows x64 the core is built and checked through Python
  (`test_host.sh`), and the frozen backend is built, started and made to develop a small picture as every film
  (`tools/build_package.sh --backend-only`).
- **`release.yml`**, on a tag `vX.Y.Z`: every package, in a **draft** release with `SHA256SUMS`. A draft is seen
  by nobody, the window included (it asks GitHub for the latest *published* release), until the owner signs and
  publishes it.

| Package | Built on | Signed with |
|---|---|---|
| `Enlarger-X.Y.Z-x86_64.AppImage` | Ubuntu 24.04, `tools/build_appimage.sh` | minisign (the owner) |
| `Enlarger-X.Y.Z-mac-arm64.zip`, `Enlarger-X.Y.Z-mac-M-chip-arm64.dmg` | macOS 15, Apple silicon, `tools/build_package.sh` | Developer ID, notarised; minisign |
| `Enlarger-X.Y.Z-mac-x64.zip`, `Enlarger-X.Y.Z-mac-Intel-x64.dmg` | macOS 15, Intel, `tools/build_package.sh` | Developer ID, notarised; minisign |
| `Enlarger-Setup-X.Y.Z-x64.exe` | Windows Server 2025, MSYS2, `tools/build_package.sh` | SignPath (Authenticode); minisign |
| `Enlarger-X.Y.Z-android.apk` | Ubuntu 24.04, `flutter build apk --release --flavor fdroid` (`../mobile`) | the owner's Android release key; minisign |

A release carries only packages that anybody can download and install directly, with no app store in between. The
`play` AAB (`flutter build appbundle --release --flavor play`, signed with the same key, the upload key for Google
Play) is built too, but stays the run's artifact `google-play-aab`, for uploading to Google Play by hand.
macOS's packages go into the release once the repository variable `RELEASE_MACOS` is `true`, as Windows' with
`RELEASE_WINDOWS`; without Apple's and Microsoft's keys they go in unsigned by those systems, and the top-level
README says how to open them. Without `CSC_LINK` the Mac app is signed **ad hoc** (`tools/build_package.sh` passes
`-c.mac.identity=-` and checks the seal with `codesign --verify --deep --strict`): Gatekeeper still cannot say who
made it, so it asks for *Open Anyway*, but the seal is whole. A build left wholly unsigned keeps only the Electron
binary's own signature, which no longer matches the bundle, and on Apple silicon macOS calls such an app
*damaged* and offers no way to open it (0.3.5 was such a build).

The phone's packages carry the same version: `versionName` is `X.Y.Z` and `versionCode` is
X × 1 000 000 + Y × 1 000 + Z (0.2.0 → 2000; Y and Z stay below 1000), given to `flutter build` as
`--build-name` and `--build-number`. `mobile/pubspec.yaml` says the same (`version: X.Y.Z+CODE`), so that a build
on a computer, or F-Droid's own build from the source, gets it too; the run stops at once when it does not. The
APK is the `fdroid` build (no Google libraries), for installing by hand; F-Droid builds and signs its own from the
source. The AAB is the `play` build, the one uploaded to Google Play (by hand; nothing here talks to Play).

**Windows comes last.** The releases go out first for Linux and macOS (and Android), Windows later. Until then
the Windows installer is built on every tag, so it is seen to work, but its failure does not stop the release and
it is **not put into the draft**. The repository variable `RELEASE_WINDOWS` set to `true` puts it in; from then on
a failed Windows build stops the release as the others do.

How each system builds the core: Linux with gcc, as on the owner's computer. macOS with Xcode's clang, without
OpenMP (Apple's clang has none, and Homebrew's libomp would tie the package to the Mac that built it; only
LibRaw's demosaicing uses it, for speed). Windows with mingw-w64's gcc in MSYS2 (UCRT64): the core's flags
(`-ffp-contract=off` among them) are gcc's, so it is the same compiler as on Linux, and the C++ runtime,
winpthreads and zlib are linked into `libmfdev.dll` statically, so that it needs only Windows' own DLLs
(`build_host.sh` checks it). MSVC or clang-cl would need the core's CMake flags written twice.
`core/python/darkroom.py` loads `libmfdev.so`, `libmfdev.dylib` or `libmfdev.dll`, by the system. The camera
helper is built with MSVC (`tools/camera/build_win.cmd`), as the Windows SDK's WPD headers want.

The macOS packages run on **macOS 12** and newer (Electron's oldest): `MACOSX_DEPLOYMENT_TARGET=12.0`, numpy's and
Pillow's wheels are taken for macOS 12, and `build_package.sh` stops when any file of the backend asks for a newer
macOS. The AppImage built on Ubuntu 24.04 needs glibc 2.39 or newer (Ubuntu 24.04, Debian 13, Fedora 40).

### What the owner sets up once

The secrets and variables go into the repository on GitHub: *Settings → Secrets and variables → Actions*, the
*Secrets* tab for secrets and the *Variables* tab for variables. Without them every desktop package is still
built, **unsigned**, and the run shows a warning (*macOS … is NOT signed*, *Windows is NOT signed*); Android's are
left out of the release (*Android: not built for this release*, point 4).

1. **The minisign key**, on the owner's computer (`apt install minisign`, `brew install minisign`):

   ```bash
   minisign -G -E -p ~/.minisign/enlarger.pub -s ~/.minisign/enlarger.key   # minisign 0.11 / 0.12: without -E
   ```

   `-E` is needed with minisign 2.x: without it, it makes a post-quantum (SLH-DSA) key, whose signatures
   (`.minisig2`) the window cannot check. The public key's second line goes into `PUBLIC_KEY` in
   `gui/updates.js`. The secret key and its password stay with the owner, backed up, and **never go to GitHub**.
   The signature is the window's second check besides GitHub's own SHA-256: a key kept as a GitHub secret would
   sign whatever anyone able to push a workflow or a tag wants (or a broken action that a workflow uses), so the
   signature would prove nothing beyond GitHub. Kept on the computer, a forged update needs both the GitHub
   account and the owner's computer and password. It costs one command per release (below).
2. **Apple** (the [Apple Developer Program](https://developer.apple.com/programs/)):
   - a *Developer ID Application* certificate (Xcode → Settings → Accounts → Manage Certificates, or
     developer.apple.com → Certificates), exported from Keychain Access with its key as a `.p12` with a
     password;
   - secret `CSC_LINK`: the `.p12` in base64 (`base64 -i DeveloperID.p12 | pbcopy`); secret
     `CSC_KEY_PASSWORD`: its password;
   - secret `APPLE_ID`: the Apple account's e-mail; secret `APPLE_APP_SPECIFIC_PASSWORD`: an app-specific
     password made at [account.apple.com](https://account.apple.com) (Sign-In and Security); secret
     `APPLE_TEAM_ID`: the team's 10 characters (developer.apple.com → Account → Membership details).

   electron-builder signs the app with the hardened runtime (`tools/mac/entitlements.plist`), everything in it
   included (the backend, the camera helper), and has Apple notarise it; the run then checks the signature, the
   stapled ticket and Gatekeeper's verdict.

   How a Mac takes a new version depends on how the app running was built. Signed with a Developer ID (a release
   built with `CSC_LINK`), it takes only an app that `codesign --verify --deep --strict` finds sound **and** that
   is signed by the same team (the same `TeamIdentifier`); an unsigned app in a newer zip is refused
   (`bad_package`). Built without `CSC_LINK` (unsigned, or signed ad hoc), it has no team to hold the new one to,
   so codesign is not asked and the minisign signature alone decides; such a build updates to the next unsigned
   one, and to the first signed one as well.
3. **SignPath** (Windows, when its turn comes): apply to the [SignPath Foundation](https://signpath.org) with the
   public repository (free for open source under an OSI licence; GPL-3.0 is one). Once accepted, in SignPath:
   the project (its *slug*), a signing policy (for example `release-signing`), GitHub as the project's trusted
   build system, the artifact configuration pasted from `.github/signpath/artifact-configuration.xml`, and a CI
   user with an API token that may submit to that policy. Then on GitHub: secret `SIGNPATH_API_TOKEN`; variables
   `SIGNPATH_ORGANIZATION_ID`, `SIGNPATH_PROJECT_SLUG`, `SIGNPATH_SIGNING_POLICY_SLUG`,
   `SIGNPATH_ARTIFACT_CONFIGURATION_SLUG`. The signing can be tried with *Run workflow* (below) before Windows is
   released; then variable `RELEASE_WINDOWS` = `true`.
4. **The Android release key** (made once with `keytool`, as `../mobile/README.md`, *Signing*, says; the same key
   signs every later version, or Android does not install it over the earlier one):
   - secret `ANDROID_RELEASE_KEYSTORE`: the keystore (`.jks`) in base64, on one line
     (`base64 -w0 ~/keys/enlarger-release.jks`; on macOS `base64 -i … | pbcopy`);
   - secret `ANDROID_RELEASE_STORE_PASSWORD`: the keystore's password;
   - secret `ANDROID_RELEASE_KEY_ALIAS`: the key's alias (`enlarger`);
   - secret `ANDROID_RELEASE_KEY_PASSWORD`: the key's password.

   With all four the APK and the AAB are signed, the run checks the signatures (`apksigner`, `jarsigner`) and
   writes the certificate's SHA-256 into its summary, and both go into the draft. Without them (or with one
   missing) Android does not go into the release at all, since Android does not install an unsigned APK: both
   are still built, unsigned, only to check that they build (the run's artifact `android-unsigned-check`), and
   the run's summary and the draft's notes say *Android: not built for this release — signing secrets missing*.
   The desktop release goes on without Android files, and a run made again once the secrets are set adds them
   (and takes that line out of the notes). A failed Android build, or a wrong password, stops the release.
5. **gh**, GitHub's command line, on the owner's computer, logged in once (`gh auth login`).

### A release

1. Raise `version` in `gui/package.json`, and `version` in `../mobile/pubspec.yaml` to the same with its
   versionCode (0.3.0 → `version: 0.3.0+3000`), commit and push.
2. Tag it: `git tag v0.3.0 && git push origin v0.3.0`. The tag must be `v` and that version, else the run stops.
3. GitHub builds (Actions → Release, some 30 to 45 minutes) and leaves the draft *v0.3.0* with the packages and
   `SHA256SUMS`.
4. On the owner's computer, from `desktop/`:

   ```bash
   tools/sign_draft_release.sh v0.3.0     # the key: ~/.minisign/enlarger.key and .pub, else MINISIGN_KEY, MINISIGN_PUB
   ```

   It downloads the draft's packages (the APK and the AAB among them), checks them against its `SHA256SUMS`,
   signs each of them and `SHA256SUMS`
   with minisign (`tools/sign_release.sh`; the key's password is asked once), and uploads the `.minisig` files.
5. Read the draft's notes over on GitHub and publish it (or add `--publish` to the command above). From then on
   the installed windows see the new version.

A failed job can be run again: the draft is filled in again (`--clobber`); a published release is never
changed. *Actions → Release → Run workflow* builds every package (Windows too) as the run's artifacts, without a
release, to try the builds or the signing.

## Tests

```bash
core/tools/build_host.sh                     # the core first: the Python tests use it
.venv/bin/python -m pytest tests             # from desktop/, with pytest installed in some environment
node --test tests/*.test.js                  # the new version (offline) and the main process's own profiles
../core/tools/test_host.sh                   # the core's own checks (the .cube reader, the C interface)
```

`tests/print_dirs.json` has the cases of the prints' folders, which the tests of `develop.py`, of the window and of the
phone share. `tests/test_develop.py` (the roll's EV, the film, the contact sheet, the speed, own LUTs and profiles,
stopping after the frames in the tray), `tests/test_print_dirs.py` (the prints' folders) and `tests/test_sources.py` (cards, the photos folder, cameras, rolls loaded by hand) work on fake cards
in a temporary folder with a stand-in for the core that writes small JPEGs; no real RAW is read and no card is
touched. `tests/picture_view.test.js` (the picture over the whole window) and `tests/look_rows.test.js` (the filter and the
paper) click through the window's page itself in Google Chrome or Chromium without a window (`tests/fake_window.js`;
`$CHROME` names another one), and are skipped where there is none.
`.venv` has no pytest of its own: `pip install --target DIR pytest` and `PYTHONPATH=DIR` keep it out of the
project.

## License

This project is under GPL-3.0-or-later (see `LICENSE` and the root README). The developing logic is ported from M-Film,
which is published under the GNU GPL. 62 of the colour tables are under CC BY-SA 4.0 (Pat David / Film-Luts and
spektrafilm), and the 6 "look" tables, mixed from M-Film's own film model, under the GNU GPL; details in
`core/data/tables/TABLES-NOTICE.txt`. The core contains LibRaw (LGPL 2.1 or CDDL 1.0, used under the LGPL 2.1) and
libjpeg-turbo; their licences go into the AppImage as well, with `TABLES.txt` and `TABLES-NOTICE.txt`.
