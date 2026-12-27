<p align="center">
  <img src="docs/images/enlarger-logo.png" width="128" height="128" alt="The Enlarger logo">
</p>

<h1 align="center">Enlarger</h1>

<p align="center">Develops M-Film rolls at the full resolution of the RAW files, on the computer and on the phone,<br>
  to look like the film you chose, with grain measured from scans of the real film or worked out from its data sheet.</p>

<p align="center">
  <a href="https://github.com/a-katsarov/enlarger/actions/workflows/checks.yml"><img src="https://github.com/a-katsarov/enlarger/actions/workflows/checks.yml/badge.svg?branch=master" alt="Checks"></a>
  <a href="https://github.com/a-katsarov/enlarger/releases/latest"><img src="https://img.shields.io/github/v/release/a-katsarov/enlarger?style=flat&amp;label=release" alt="Latest release"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-GPL--3.0--or--later-informational?style=flat" alt="License: GPL-3.0-or-later"></a>
  <a href="#install"><img src="https://img.shields.io/badge/platforms-Linux%20%7C%20Windows%20%7C%20macOS%20%7C%20Android-informational?style=flat" alt="Platforms: Linux, Windows, macOS, Android"></a>
  <a href="desktop/README.md"><img src="https://img.shields.io/badge/desktop-Electron-informational?style=flat" alt="Desktop: Electron"></a>
  <a href="mobile/README.md"><img src="https://img.shields.io/badge/phone-Flutter-informational?style=flat" alt="Phone: Flutter"></a>
</p>

<p align="center">
  <a href="https://a-katsarov.github.io/enlarger/"><b>Website</b></a> ·
  <a href="https://github.com/a-katsarov/enlarger/releases/latest"><b>Download</b></a> ·
  <a href="#install">Install</a> ·
  <a href="#features">Features</a>
</p>

[M-Film](https://github.com/HNGSeries/mfilm-canon-film-simulation) is a film simulation for Canon EOS cameras running
Magic Lantern; Enlarger develops its rolls from the camera's memory card.

![The desktop window: three rolls as film boxes marked "similar to" the film they name, a frame of the roll like Ilford HP5 Plus on the easel, the darkroom timer and the paper on the right, and the roll's frames below](docs/images/desktop-enlarger.webp)

Every film and paper in Enlarger is a profile of its own, made to look **similar to** the product it names. None of them
is a copy of it, and the makers have no part in Enlarger.

## Film grain

The colours of a film are only half of its look; the other half is its grain. Enlarger simulates the grain of most
films from a fingerprint measured on scans of that film:

- **How big the grain is.** How much of it there is at each size, in 16 narrow bands from the finest to clumps
  about 40 pixels across.
- **How it looks.** How bright and how dark its specks are, which makes the difference between soft, cloudy grain
  and sharp, gritty grain.
- **Its colour.** How much of it the colour layers share, and how strong it is in each of them.
- **By tone.** All of it in the shadows, the midtones and the highlights, since a film's grain changes with the
  exposure.

The core builds the grain of a frame from that fingerprint, at the frame's real size, so a print of the whole RAW
has grain of the right size and not a texture stretched over it. Each fingerprint is checked against its scans on
21 measures (strength, size, softness, clumps, specks, colour and more), and a film only gets one when it measures
closer to the scans than before. 39 of the 68 films get their grain this way so far, and 27 keep their earlier grain.

**The film like Kodak Portra 400 gets its grain in a new way**, from the film itself: a model of the dye clouds in its
three layers, worked out from the curves and the Print Grain Index in Kodak's data sheet. Each layer has its own grain, as
strong as the negative is dense at that place. How strong it is as a whole, its colour, and how much stronger a scan shows
it in the dark still come from scans, of Portra 400 and Portra 160; these few numbers are meant for every colour negative
([how it works](core/README.md#the-grain-of-the-layers)).

**The film like Ilford HP5 Plus gets its grain the same way**: a model of its silver grains, worked out from the curve and the
granularity that Ilford publishes. Black and white film has one layer, so the grain is one for the three colours. Nothing is
fitted to scans of HP5 Plus; how strong a scan shows the grain, and how much stronger in the dark, are the same numbers as
for the colour negatives.

**[See the grain of each film on the website](https://a-katsarov.github.io/enlarger/films/)**: a real scan and Enlarger
side by side, how closely they match, and which films still need scans.

The more good scans there are of a film, the closer its grain gets. [Help measure real film grain](#help-measure-real-film-grain)
says how to send them, and [docs/film-scans/status.md](docs/film-scans/status.md) shows which films need them most.

## Features

- **Film grain from the real film.** Besides each film's colours, Enlarger simulates its grain, and the grain is
  measured, not guessed: from good scans of the real film, per tone, in the shadows, the midtones and the
  highlights, or from the maker's data sheet (see [Film grain](#film-grain) above).
- Each frame is developed from its RAW file at the RAW's full resolution: 5184 × 3456 on an 18 MP Canon, where the
  camera reaches 2592 × 1728 at most. A roll is developed with the film it was shot on, read from the roll log the
  camera writes.
- 68 films, each similar to a real one: colour negative, slide, black and white, and cinema film.
- The frame on the easel shows its print as the film will make it. The timer works as in a darkroom: a brighter
  print (+) takes half the time, a darker one (−) twice as long, and *Roll exposure* sets an EV for all of the roll.
- Colour filters for black and white film, as on the lens: yellow 8, deep yellow 15, orange 21, red 25,
  yellow-green 11, green 58 and blue 47, and *like wet collodion*, which is no filter but another sensitivity to
  colours. A filter changes the tones by the colours of the scene and the film's own sensitivity to them; a grey stays
  as it is. It is worked out from the camera's three colours, so it is an approximation, the more so for very saturated
  colours.
- 14 photographic papers, each similar to a real one. A roll can be printed on another paper than its film's usual one:
  nine for black and white (like papers of ILFORD, KODAK, AGFA and FOMA) and five for colour negatives (like papers of
  KODAK and FUJIFILM), by the curves their makers published: the contrast, the depth of the black and, in black and white,
  the tone. A real print also depends on the developer and the darkroom, so this is an approximation.
- The filter, the film and the paper stand in the order they work. The filter and the paper are chosen from a list
  under their row, for the *whole roll* or *frame by frame*, and the choice is kept after the app is closed.
  Each combination of filter and paper is developed into a folder of its own.
- A roll can be developed as another film. Own profiles are a stock film with one's changes: the grain, the
  halation, the softness, the white balance, or a `.cube` LUT in place of the film's colours.
- Extras: dust and hairs, the film border, the date in the corner, a contact sheet of the roll, and a copy of the
  RAW files beside the prints.
- The rolls come from a card in the computer, the photos folder, a card reader on the phone, or a camera on a USB
  cable, which is only read. Photos from cameras without M-Film (Canon, Sony, Nikon, Olympus/OM System, Panasonic
  Lumix, Pentax, Leica, DNG) can be loaded by hand as a roll of a chosen film.
- The camera's EXIF is kept (the camera, the lens, the exposure, the date and the GPS), and the
  description says which film, filter and paper the print is like: `Enlarger, like ILFORD HP5 Plus through a red filter`.
- On the phone, developing goes on with the screen locked, and the prints show up in the gallery.
- The window looks for a new version on GitHub and installs it only when its SHA-256 and its minisign signature
  check out. On the phone, the store the app came from updates it.
- In English and Bulgarian.

<table>
  <tr>
    <td width="58%"><img src="docs/images/desktop-darkroom.webp" alt="The desktop darkroom while a roll develops: the print in the tray, the prints on the line, the timer and the frames left"></td>
    <td width="21%"><img src="docs/images/phone-enlarger.webp" alt="The phone's enlarger screen: the roll's film box, the frame on the easel, the spring timer and the frames"></td>
    <td width="21%"><img src="docs/images/phone-film.webp" alt="The phone's film choice: the warning, the search, the sections and the film boxes"></td>
  </tr>
  <tr>
    <td>The darkroom on the computer, while three rolls develop</td>
    <td>The enlarger on the phone</td>
    <td>Choosing another film for a roll</td>
  </tr>
</table>

![Choosing a filter on the computer, frame by frame: a frame of a black-and-white roll on the easel, seen through the red filter, and the list of filters down under its row on the right](docs/images/desktop-filters.webp)

The pictures are of the app itself. The guitar and the cat are photos of our own, developed in it; the landscapes on the phone are made up.

## Install

The packages are on the [latest release](https://github.com/a-katsarov/enlarger/releases/latest), to download and
install directly, with no app store in between. Each comes with a minisign signature (`.minisig`), and
`SHA256SUMS` lists them all. Linux and Android are the systems Enlarger is used on now; the macOS and Windows
packages are built and checked on GitHub's machines, and the Mac one for an M chip has been tried on a real Mac;
the Intel Mac one and the Windows one not yet.

| System | Package | Signed |
|---|---|---|
| Linux (x86_64) | `Enlarger-X.Y.Z-x86_64.AppImage` | minisign |
| Android 7 and newer (64-bit) | `Enlarger-X.Y.Z-android.apk` | the owner's Android release key; minisign |
| Windows 10 and 11 (x64) | `Enlarger-Setup-X.Y.Z-x64.exe` | minisign; not by Microsoft yet |
| macOS 12 and newer | `Enlarger-X.Y.Z-mac-M-chip-arm64.dmg` (a Mac with an M1, M2, M3, M4 … chip), `Enlarger-X.Y.Z-mac-Intel-x64.dmg` (a Mac with an Intel processor), and a `.zip` of each | minisign; not by Apple yet |

- **Linux.** The AppImage is one file that runs without Python: `chmod +x Enlarger-X.Y.Z-x86_64.AppImage`, then
  `./Enlarger-X.Y.Z-x86_64.AppImage` (without FUSE, add `--appimage-extract-and-run`). It needs glibc 2.39 or newer
  (Ubuntu 24.04, Debian 13, Fedora 40). The window replaces it in place with a new version.
- **Android.** Download the APK on the phone and open it; Android asks once to allow installing from that browser or
  file manager. It is the build without Google libraries. A new version is downloaded and installed the same way,
  over the old one.
- **Windows.** The installer is not signed by Microsoft yet, so SmartScreen says *Windows protected your PC*: choose
  *More info*, then *Run anyway*. After that the window installs new versions itself.
- **macOS.** Take the disk image for your Mac: *M-chip* for a Mac with an M1, M2, M3, M4 … chip, *Intel* for an
  older one (Apple menu → *About This Mac* says which: *Chip: Apple M…* or *Processor: … Intel …*). Open the `.dmg`
  and drag Enlarger into *Applications*.

  The app is not signed by Apple yet (that takes a paid Apple developer account), so the first time macOS stops it
  with *“Enlarger” Not Opened — Apple could not verify “Enlarger” is free of malware…*. This is expected, and it
  is done once:

  1. Open Enlarger from *Applications*. When the warning comes, choose **Done** (not *Move to Bin*).
  2. Open *System Settings → Privacy & Security* and scroll down to *Security*. It says *“Enlarger” was blocked to
     protect your Mac*; choose **Open Anyway**.
  3. Confirm with your password or Touch ID, and choose **Open Anyway** once more.

  From then on Enlarger opens as any other app, and the window installs new versions itself. On macOS 14 and older
  it is simpler: right-click Enlarger in *Applications*, choose *Open*, then *Open* again. Those at home in the
  Terminal can do the same with `xattr -dr com.apple.quarantine /Applications/Enlarger.app`.

  If macOS says instead that Enlarger *is damaged and can't be opened*, that is version 0.3.5, which was built
  wrong: take 0.3.6 or newer.
- There is no iOS package: on iPhone and iPad an app can only come through Apple.

To check a download by hand, with [minisign](https://jedisct1.github.io/minisign/) and the key the window itself
trusts (`PUBLIC_KEY` in `desktop/gui/updates.js`):

```bash
minisign -Vm SHA256SUMS -P RWRX6pDjJKjqgd/FPe/s2AtbeTq4MS6tn3SoMQOl4YRGb4LNFuFGcrJf
sha256sum -c --ignore-missing SHA256SUMS
```

## The repository

| | |
|---|---|
| `core/` | the shared core: the C++ library that develops the frames, and the film data ([core/README.md](core/README.md)) |
| `desktop/` | the desktop app: the `develop.sh` command line, the window (Electron) and `filmcheck` ([desktop/README.md](desktop/README.md)) |
| `mobile/` | the mobile app (Flutter) ([mobile/README.md](mobile/README.md)) |

Both apps develop with the same code: a change to the filters is made in `core/` and applies to both.

```bash
desktop/setup.sh      # the Python environment of the desktop app, and the core for the computer
desktop/develop.sh    # develops the card in the computer
desktop/gui.sh        # the window
```

The repository brings together what were two projects, `enlarger-desktop` and `enlarger-mobile`; their history is not
carried over.

## Help measure real film grain

The grain of most films is tuned against scans of real film, and many films still lack samples in the dark, mid or
light tones. If you have good scans of these films, see [docs/film-scans/README.md](docs/film-scans/README.md): what
a useful scan is, how to send it, and what we do with it. [docs/film-scans/status.md](docs/film-scans/status.md)
ranks the films by how much they need new scans. [The website](https://a-katsarov.github.io/enlarger/help.html) says the same in
short, for sending scans without a GitHub account too.

## Languages

Both apps are in English by default. Bulgarian is picked automatically when the operating system's language is
Bulgarian, or it can be chosen in Settings → Language.

## License

This project is licensed under the GNU General Public License, version 3 or (at your option) any later version
([LICENSE](LICENSE); SPDX: `GPL-3.0-or-later`). The developing logic
is ported from [M-Film](https://github.com/HNGSeries/mfilm-canon-film-simulation), which is published under the GNU
GPL; its source files carry no licence notice that limits them to one version of the GPL.

- The colour tables in `core/data/tables/` are M-Film's. 62 of the 68 are under CC BY-SA 4.0: 53 adapted from Pat
  David's film emulation tables (through Film-Luts), and 9 derived from spektrafilm by Andrea Volpato. The other 6,
  the "look" tables of CineStill 800T, Superia 400, Velvia 50, HP5 Plus, Tri-X 400 and CineStill 400T, are mixed from
  M-Film's own film model and are under the GNU GPL like the rest of M-Film. HP5 Plus has since had its tones from the
  film's and the paper's own measured curves (`core/tools/print_table.py`). The credits, the changes and the links
  are in `core/data/tables/TABLES-NOTICE.txt`; `TABLES.txt` marks the source of each table.
- Third-party code in `core/third_party/` (see `core/third_party/README.md`): LibRaw (LGPL-2.1 or CDDL-1.0, used here under the LGPL-2.1),
  libjpeg-turbo (IJG, BSD-3-Clause and zlib), NumPy (BSD-3-Clause), Pillow (HPND), rawpy (MIT), and PCG64, used under its MIT
  licence option.
- The fonts are under the SIL Open Font License 1.1 (`desktop/gui/fonts/OFL.txt`; in `mobile/assets/fonts/`,
  `OFL-SofiaSans.txt`, which covers Sofia Sans Condensed too, `OFL-OverpassMono.txt` and `OFL-Oswald.txt`).

This project is not part of M-Film and was not made by its authors (HNGSeries). It is not affiliated with Canon,
Kodak, Fujifilm, Ilford, CineStill, Agfa, Foma or any other maker of film or paper. The names of films and papers are
trade marks of their owners, used only to say which product a profile is similar to; the profiles are Enlarger's own and
not copies of the products.
