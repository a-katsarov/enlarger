# Enlarger

Develops M-Film rolls at the full resolution of the RAW files, on the computer and on the phone.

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

The repository combines the history of `enlarger-desktop` and `enlarger-mobile`.

## Help measure real film grain

The grain of each film is tuned against scans of real film, and many films still lack samples in the dark, mid or
light tones. If you have good scans of these films, see [docs/film-scans/README.md](docs/film-scans/README.md): what
a useful scan is, how to send it, and what we do with it. [docs/film-scans/status.md](docs/film-scans/status.md)
ranks the films by how much they need new scans.

## Languages

Both apps are in English by default. Bulgarian is picked automatically when the operating system's language is
Bulgarian, or it can be chosen in Settings → Language.

## License

This project is licensed under the GNU General Public License, version 3 or (at your option) any later version
([LICENSE](LICENSE); SPDX: `GPL-3.0-or-later`). The developing logic
is ported from [M-Film](https://github.com/HNGSeries/mfilm-canon-film-simulation), which is published under the GNU
GPL; its source files carry no licence notice that limits them to one version of the GPL.

- The colour tables are under CC BY-SA 4.0 (Pat David / Film-Luts, and spektrafilm by Andrea Volpato); the details
  are in `core/data/tables/TABLES.txt`.
- Third-party code in `core/third_party/` (see `core/third_party/README.md`): LibRaw (LGPL-2.1 or CDDL-1.0, used here under the LGPL-2.1),
  libjpeg-turbo (IJG, BSD-3-Clause and zlib), NumPy (BSD-3-Clause), Pillow (HPND), rawpy (MIT), and PCG64, used under its MIT
  licence option.
- The fonts are under the SIL Open Font License 1.1 (`desktop/gui/fonts/OFL.txt`, `mobile/assets/fonts/OFL.txt`).

This project is not part of M-Film and was not made by its authors (HNGSeries). It is not affiliated with Canon,
Kodak, Fujifilm, Ilford, CineStill or any other film maker; film names are used only to describe the films the
looks imitate.
