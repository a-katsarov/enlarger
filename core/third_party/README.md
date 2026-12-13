# Third-party code in the native core

| what | version | where | licence |
|---|---|---|---|
| LibRaw | 0.22.2 (the version rawpy 0.28.0 bundles), unchanged; only `libraw/`, `internal/`, `src/` and the licence files kept | `LibRaw/` | LGPL 2.1 or CDDL 1.0, at your choice; used here under the LGPL 2.1, which is compatible with this project's GPL-3.0-or-later (CDDL is not) (`LibRaw/LICENSE.LGPL`, `LibRaw/LICENSE.CDDL`, `LibRaw/COPYRIGHT`). Linked statically into libmfdev.so; the LGPL's relinking terms are met by shipping this source and the build files (`core/CMakeLists.txt`). |
| libjpeg-turbo | 3.1.2, unchanged; test images, Java and fuzz folders removed | `libjpeg-turbo/` | IJG licence + BSD-3-Clause + zlib (`libjpeg-turbo/LICENSE.md`, `README.ijg`) |
| NumPy | 2.2.4: the ziggurat tables copied (`src/ziggurat_constants.h`), SeedSequence / PCG64 / distributions ported (`src/nprandom.cpp`), pairwise sum (`src/common.cpp`) | — | BSD-3-Clause (`NUMPY_LICENSE.txt`); PCG64 by Melissa O'Neill, dual-licensed Apache-2.0 / MIT; used here under its MIT option |
| rawpy | 0.28.0: `data_helper.h` (the black levels) and the way `apply_params` sets LibRaw up, ported in part (`src/raw.cpp`) | — | MIT (`RAWPY_LICENSE.txt`) |
| Pillow | 11.1.0: Resample.c, Reduce.c, BoxBlur.c, Draw.c ported in part (`src/pil.cpp`) | — | MIT-CMU / HPND (`PILLOW_LICENSE.txt`) |

The film tables in `core/data/tables/` carry their own licences: 62 are under CC BY-SA 4.0 (Pat David's tables
and spektrafilm's) and the 6 "look" tables, mixed from M-Film's own film model, are under the GNU GPL. Which is which,
with the credits and the changes, is in `core/data/tables/TABLES-NOTICE.txt`.
