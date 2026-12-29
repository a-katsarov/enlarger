# The core: the developing of both apps

This is the only code that develops frames: the C++ library `libmfdev` (LibRaw, libjpeg-turbo and the darkroom
steps) and the film data. The desktop app (`../desktop`) calls it from Python through `python/darkroom.py`
(ctypes), and the mobile app (`../mobile`) through `dart:ffi`. So a frame developed on the computer and on the
phone comes out of the same code, and a change to the filters is made and tested once.

| | |
|---|---|
| `src/` | the steps: `raw.cpp` (RAW to linear sRGB), `darkroom.cpp` (exposure, noise, softness, halation, grain, table), `lut.cpp` (own LUTs: a .cube in place of a film's table), `engine.cpp` (a whole frame to JPEG with EXIF, the preview and the C interface) |
| `src/paper.h` | the print on another photographic paper (`data/papers.json`) |
| `src/filter.h` | the colour filters for black-and-white film (`data/filters.json`, `filters.bin`) |
| `src/grain.h` | the grain of a film's layers (`data/grain.json`) |
| `src/params.h` | the darkroom's constants in one place |
| `include/mfdev.h` | the C interface used by both apps |
| `python/darkroom.py` | the Python binding: `linear()`, `preview_linear()`, `develop()`, `develop_frame()`, `lut_check()`, `load_lut()` and the parts that `filmcheck` measures |
| `data/` | `films.json`, the colour tables (`tables/`), the photographic papers (`papers.json`), the colour filters (`filters.json`, `filters.bin`) and the grain of the layers (`grain.json`), shared by both apps; the mobile app takes them through the link `mobile/assets/data` |
| `cli/` | the build for the computer: `libmfdev.so`, the `mfdev` tool and `mfdev_stress` |
| `tools/` | building, stress tests, updating the films from M-Film, a film's table of the grain of its layers |
| `third_party/` | LibRaw 0.22.2 and libjpeg-turbo, unchanged |

## Building

```bash
core/tools/build_host.sh          # for the computer: core/build/host/libmfdev.so and mfdev
```

`cmake` and `g++` are needed. For the phone, the core is built by the mobile app's Gradle (`core/CMakeLists.txt`).
`desktop/setup.sh` calls the same script.

## The exposure preview

The preview (`mfdev_preview_opts` on the phone; `mfdev_preview_linear`, then `mfdev_develop_linear` on the
computer, so both show the same print) reads the RAW at half size: LibRaw's `half_size` makes each 2 x 2 block of
the sensor one pixel, without demosaicing, and the picture is then box-shrunk to `PREVIEW_W` (1296) on its longer side, as
before, so its grain and softness keep their scale. That takes a quarter of the reading and none of the
demosaicing; against the whole RAW shrunk alike, a developed preview differs by under 1 of 255 on average (up to
about 6 at the 99th percentile, more on single sharp edges), its brightness the same. The camera's crop is
halved with it (`frame_crop`). A sensor less than twice the preview's width, or one without a colour filter
pattern, is read whole. The prints themselves are always developed from the whole RAW.

The phone keeps the last four frames read small (`preview_jpeg`'s cache) and reads the next and the previous
frame of the one on the easel ahead into it (`mfdev_preview_prefetch`, not developed); a preview asked for while
its frame is read ahead waits for that read instead of reading it again.

LibRaw runs on threads of the core's own that never end (`raw.cpp`, for OpenMP's sake on Android): one at first,
more with `mfdev_set_raw_threads`, so the desktop reads several frames of a roll at once in one process
(`gui_api.py serve`).

The print's size, for the caption under the frame on the easel, comes from the RAW's tags (`mfdev_frame_size`;
`darkroom.frame_size` in Python): LibRaw opens the file without unpacking it, and a RAW just read for its preview is
not opened again (`raw_meta` keeps the tags of the last frames read). It gives the frame as the print is developed
from the whole RAW (the camera's crop, an upright frame upright) and the width the film border adds on each side;
the print is that plus twice the border with *border*, each side halved and rounded up with *half*.

## Settings for trying things out

`tools/filmcheck.py` tries other values of the five constants `GRAIN_SHARED`, `GRAIN_SCALES`, `GRAIN_RGB`,
`CHROMA_SIGMA` and `SENSOR_QUIET`. They are passed with every frame (`"knobs"` in `mfdev_develop_linear`); without
them the values from `params.h` apply, that is, the ones the apps develop with.

## Own LUTs

A `.cube` file (Adobe Cube LUT 1.0, 1D or 3D, up to 256 points a side on a computer, see below for a phone) can
take the place of a film's colour
table: the rest of the film (exposure, softness, edge effect, halation, grain, dust, border) stays.
`src/lut.h` turns the .cube into a table of the darkroom's own kind, so the grain still works before the table (the
grain of the layers works after it: below).
The .cube's input is one of `logc3` (ARRI LogC3 EI 800, ALEXA Wide Gamut 3), `slog3` (Sony S-Log3,
S-Gamut3.Cine), `slog3sg3` (Sony S-Log3, S-Gamut3), `cineon`, `rec709`, `srgb`, `linear`; its output is taken as the print's sRGB. In the C
interface: `mfdev_lut_check`, `mfdev_lut_inputs`, `mfdev_preview_lut` and the options `"lut"`, `"lut_input"`
of `mfdev_develop` and `mfdev_develop_linear`; in Python `darkroom.load_lut(path, input)`, which `develop()`
and `develop_frame(..., lut=...)` take; on the command line `mfdev develop ... --lut F.cube --lut-input srgb`.
The desktop app has no .cube reader of its own: the window's check when a profile gets a .cube
(`gui_api.py profile-check`), `develop.py --lut` and the preview all go through `lut_check()` and `load_lut()`, so
they accept and refuse the same files, with the same error codes (`LutError.code`), which the window translates.

Its 3D table may have up to 256 points a side (the specification's most; 256^3 takes 201 MB), and on a computer
that is what is accepted. A phone or tablet is sparing: `mfdev_lut_check` reads the file without loading it and
says in `"bytes"` what loading it will take, the app compares that with the memory free and warns, and refuses
with a plain reason only when it really does not fit; the develop and preview calls take `"lut_max_size"` to
refuse a bigger table (`too_big`) before its memory is taken.

## Own profiles

A stock film stays as it is in `data/films.json`; an own profile is a base film, optionally an own LUT, and
the base's values scaled (`src/profile.h`): `grain_size`, `grain_amount`, `halation`, `softness` (times the
base's), `no_grain`, `film_wb` (the base film's white balance) and `kelvin` (another one). Without them the
base film develops exactly as itself. In Python: `darkroom.Profile(base, **settings)`, the base a film's table
(`load_table`) or an own LUT (`load_lut`); `PROFILE_LIMITS` gives the ranges. ISO does not change the
developing: the core measures each frame's noise itself (`sensor_quiet`), so a profile's ISO is only the label on
its box in the apps.

The desktop app keeps its profiles in its settings (with a copy of each .cube in its data) and hands
`develop.py` and the preview (`gui_api.py preview` and `serve`) the one a roll is developed with as options: `--film BASE --lut F.cube
--lut-input FORMAT --grain-size X --grain-amount X --halation X --softness X --kelvin K --no-grain --film-wb`.
A roll loaded by hand (another make, no roll log) is developed with `film_wb`, an M-Film roll without it (the
camera already shot at the film's white balance); a profile's own `kelvin` wins over both.

## Photographic papers

A film's table is the finished print on one paper: ILFORD MULTIGRADE IV RC (filter 2) for black and white, KODAK PORTRA
ENDURA for a colour negative. The option `"paper"` (a key of `data/papers.json`) prints it on another one, as a second
step after the table (`src/paper.h`): each tone goes back through the usual paper's characteristic curve to the light
the paper got, and through the other's, both put together at the grey of 18 %. So the contrast is the paper's, its
black is as deep as its density says, the grain goes through its slope, and a warm or a cool paper has its tint. With
no paper, or with the usual one, the print is the same bit for bit. A paper here is similar to the product it names, not a
copy of it, and the EXIF description says so: `Enlarger, like ILFORD HP5 Plus on a paper like KODAK Ektalure`. A slide has no paper, and a paper is only for its
kind of film (`"bw"`, `"colour"`); every black-and-white film takes the first kind, whatever its process.

The curves are read from the drawings of the makers' data sheets by coordinates; `papers.json` says which sheet and
page each is from. They are averages of new material under the sheet's conditions, and nothing here was compared with a
print from a real darkroom. The tints are our own rounded estimates after the makers' words. Only the table of HP5 Plus
is made from the makers' curves; for the other films, and for own LUTs, the paper is a change against the present
picture, taken as a print on the usual paper.

`mfdev_papers` gives the apps the tones of every paper of a film's kind, so a finished picture on the usual paper can be
shown on the others without developing it again; in Python `darkroom.papers()`, `paper_tones()` and `Profile(base,
paper=KEY)`; on the command line `mfdev develop ... --paper KEY`.

## Colour filters

The option `"filter"` (a key of `data/filters.json`: `"8"`, `"15"`, `"21"`, `"25"`, `"11"`, `"58"`, `"47"`, the Wratten numbers, or
`"collodion"`) shoots a black-and-white film through a coloured glass (`src/filter.h`). It is the first of three things that know
nothing of each other: the filter, the film, the paper. A pixel's three channels are multiplied by one number, the film's exposure
with the filter over its exposure without it, before the film; the film and the paper stay as they are. A grey keeps its tone: the
exposure is judged without the filter, and nothing is made up for. Without the option, or with `""` or `"none"`, the print is the
same bit for bit; a colour film and a slide do without it. The EXIF description says it: `Enlarger, like ILFORD HP5 Plus through a red
filter on a paper like KODAK Ektalure`.

The number is worked out from whole spectra, light x reflectance x filter x the film's sensitivity, and kept in a table by the
pixel's colour for each group of films and light (`tools/filter_table.py` makes both files and says where the numbers come from;
its `ratio()` is what the core is checked against). The light is the one that the camera's white balance was for. A picture read with a film's white balance goes back to it by a
matrix (`"light"` and `"to_light"` of `mfdev_linear`'s info, to be handed on to `mfdev_develop_linear`), without reading the RAW again.

The sensor's noise in the colours is no part of the scene's colour, so the ratio goes by the colour with that noise taken away, as
`sensor_quiet` does it for the brightness, and the picture itself is only multiplied: a filter brings no grain of its own, and there
is no line round a coloured edge. That is most of what the step costs, about a third more time a frame. What the camera cut at
white has lost its colour in part: with the camera's balance it is white, so a filter leaves it; with another balance a channel that is cut
counts as at least what a white of the scene would have there.

A camera does not see infrared: KODAK HIE Infrared and ROLLEI Infrared 400 have no Wood effect.

`mfdev_filters` gives the apps the filters of a film (none for a film that takes none); in Python `darkroom.filters()` and `Profile(base,
filter=KEY)`; on the command line `mfdev develop ... --filter KEY`.

## The grain of the layers

A film whose `films.json` entry has `"grain_table"` (now KODAK Portra 400 and ILFORD HP5 Plus) has the grain of its layers
(`src/grain.h`) in place of a fingerprint of scans of that film. How the grain changes with the density of each layer is
worked out from the maker's data sheet; a few numbers that the films share are measured on scans. Every other film has the
grain it had, bit for bit. The grain is the negative's: each of the three layers has its own, as strong as the density that
layer has at the pixel, and it goes through the paper with the picture (and through another photographic paper after it, if
one is chosen). It moves no tone: the mean of every grey and colour stays within half a level.

`data/grain.json` holds three things, each with its source. **The scan**: how a scan shows the grain, one set of numbers for
every kind of film: how strong it is as a whole and how much stronger in the dark, by each colour's own level there (from
scans of Portra 400), and the spread of the grain, 5 µm (chosen against clean scans of several films, made with film
scanners, cameras and minilabs). **The kinds**: what is the same for all films of a kind,
colour negative (`c41`) and black and white silver film (`silver`): how strong the layers are against each other and the
reader (from scans of Portra 400 and Portra 160), and how the layers' densities mix on the negative (from documents). Silver
film has one layer and nothing of this to set. **The films**: a table for each, made from its sheet by

```bash
core/tools/grain_table.py KNOWLEDGE portra400   # about 5 minutes; KNOWLEDGE: the particle model and the sheets' curves
core/tools/grain_table.py KNOWLEDGE hp5         # seconds
```

The tool keeps its finished parts under a fingerprint of all that they are made from, so a stopped run goes on and a
corrected curve starts anew. The core refuses a file with a number missing, not finite or out of reason, or with layers
that cannot be told apart, with an error that says which; it opens the file only for a film that has such grain switched on.

A new film of a known kind is data alone: its curves in the model's folder, a line in the tool's `SHEETS`, the tool, and
`"grain_table": KEY` in its `films.json` entry.

**Black and white.** A silver film's table has one layer, and the three colours get the very same grain, by the brightness
of the pixel, so a toned LUT and a warm paper keep their tone. It fades out at the black and at the white of the film's own
table. The scan's numbers were found on colour negatives and are taken as they are: nothing is fitted to scans of HP5 Plus.
A chromogenic film (XP2 Super) has dye for grain and is not of this kind.

The size is fixed in micrometres on the film, at any size of the picture: the core makes the filter of the noise and
works out how much weaker the grain is in larger pixels, so one table serves the preview (36 pixels a mm) and the whole
RAW (152 and more). The noise depends only on the seed and on the pixel's place in the frame, so a crop has the grain of
its frame, whatever the threads. It is made row by row and takes no memory of the picture's size. An own profile's
`grain_size` and `grain_amount` work on it too; the constants for trying things out above do not.

This grain is made on the finished print, so an own LUT does not work on it by itself. Its colour goes with the LUT's:
the core compares how far the colours of the LUT and of the film's own table are from grey, and leaves the grain that
share of its colour, its brightness untouched. A black-and-white LUT, toned or not, gets one grain in the three colours,
as strong as the brightness of the film's; one with as much colour as the film's table, or more, the film's own grain.

The sums are the same on every system (no fused multiply-add), but `exp`, `log`, `erfc` and `cos` come from the system's
own library and may differ in the last bit, on ARM as elsewhere: a value on the edge between two levels may then print one
level away, about one in a hundred thousand. `tools/test_lut.py` holds every system to a small sample made on Linux.

## Other makes

LibRaw reads every make's RAW (CR2, CR3, NEF, ARW, ORF, RW2, RWL, PEF, DNG, ...) the same way: black and white
levels, the camera's white balance and LibRaw's colour matrix for the model. An M-Film camera shoots at its
film's white balance; for other makes `"film_wb"` gives the film's own in place of the camera's: the white of
the film's colour temperature (CIE daylight from 4000 K, a Planckian radiator below) through the same colour
matrix LibRaw renders with, made grey. Where a frame clips is found for
12-, 14- and 16-bit RAWs; the tags (camera, date, exposure) and the JPEG inside are read from the TIFF
directories, or through LibRaw where a make keeps them elsewhere. `tools/check_brands.py` develops sample RAWs
of each make (public domain, from raw.pixls.us) and compares them with the camera's own JPEG.

## The date in the corner

The options `"date"` and `"when"` put the date there as the back of a compact camera exposes it on the film: `'26 12  6`,
seven-segment digits 0.72 mm high on a frame 36 mm long, 3.5 mm from the right edge and 2.1 mm from the bottom one of the
frame as it lies in the camera. So its share of the picture is the same at any size, in the preview and with the film
border round it; it turns with a frame shot with the camera on its side (bottom left and read downwards, or top right
and read upwards), and a crop cuts it. The size and the place are after measurements of published photographs from several
cameras, 1986 to 2005; the shape of the digits is after them by eye.

It is laid over the finished picture, grain and paper too: an orange glow (Screen, and Multiply for what it takes from a
light ground), over it white digits with a soft edge, both at 70 %. The colours were chosen by eye. On black and white
film it is white light alone: the glow has the same shape and softness and is white, at 70 % too (`DATE_BW_GLOW`), laid on
with Screen, and takes nothing from the ground, so no pixel is darker than without the date. It is in the tones of the
paper and gets no lighter than the paper's white, so on a white ground it fades away, as on real film. With an own LUT on
colour film the date keeps the share of its colour that the LUT leaves of the film's own (`lut_colour()`): it is that of
black and white film with a black-and-white LUT, and half-way to it with one of half the colour. What is no day of the
calendar is not printed. On a slide the dust lies dark over it. `date_shape()` in `darkroom.cpp` makes the shape,
`date_on()` lays it on, and all that it looks like is the numbers of `DATE_LOOK` and `DATE_BW_GLOW` in `params.h`.

## Checks

- `tools/test_host.sh`: the core's own checks that need no RAW (`cli/mfdev_test.cpp`, `tools/test_lut.py`), and the colour filters against `tools/filter_table.py`;
  it builds the core first. The desktop's tests (`desktop/README.md`, *Tests*) use the built core as well.
- `tools/check_brands.py`: other makes' RAWs through the core (`--fetch DIR` downloads the samples).
- `tools/stress_host.sh`: the C interface under load from many threads, usually with AddressSanitizer and
  ThreadSanitizer as well.
- `tools/build_android_stress.sh` and `tools/device_stress.sh`: the same on a phone.
- `mobile/tools/test_engine_host.sh`: the Dart side of the mobile app against `mfdev`, byte by byte.
