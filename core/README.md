# The core: the developing of both apps

This is the only code that develops frames: the C++ library `libmfdev` (LibRaw, libjpeg-turbo and the darkroom
steps) and the film data. The desktop app (`../desktop`) calls it from Python through `python/darkroom.py`
(ctypes), and the mobile app (`../mobile`) through `dart:ffi`. So a frame developed on the computer and on the
phone comes out of the same code, and a change to the filters is made and tested once.

| | |
|---|---|
| `src/` | the steps: `raw.cpp` (RAW to linear sRGB), `darkroom.cpp` (exposure, noise, softness, halation, grain, table), `engine.cpp` (a whole frame to JPEG with EXIF, the preview and the C interface) |
| `src/params.h` | the darkroom's constants in one place |
| `include/mfdev.h` | the C interface used by both apps |
| `python/darkroom.py` | the Python binding: `linear()`, `develop()`, `develop_frame()` and the parts that `filmcheck` measures |
| `data/` | `films.json` and the colour tables (`tables/`), shared by both apps; the mobile app takes them through the link `mobile/assets/data` |
| `cli/` | the build for the computer: `libmfdev.so`, the `mfdev` tool and `mfdev_stress` |
| `tools/` | building, stress tests, updating the films from M-Film |
| `third_party/` | LibRaw 0.22.2 and libjpeg-turbo, unchanged |

## Building

```bash
core/tools/build_host.sh          # for the computer: core/build/host/libmfdev.so and mfdev
```

`cmake` and `g++` are needed. For the phone, the core is built by the mobile app's Gradle (`core/CMakeLists.txt`).
`desktop/setup.sh` calls the same script.

## Settings for trying things out

`tools/filmcheck.py` tries other values of the five constants `GRAIN_SHARED`, `GRAIN_SCALES`, `GRAIN_RGB`,
`CHROMA_SIGMA` and `SENSOR_QUIET`. They are passed with every frame (`"knobs"` in `mfdev_develop_linear`); without
them the values from `params.h` apply, that is, the ones the apps develop with.

## Checks

- `tools/stress_host.sh`: the C interface under load from many threads, usually with AddressSanitizer and
  ThreadSanitizer as well.
- `tools/build_android_stress.sh` and `tools/device_stress.sh`: the same on a phone.
- `mobile/tools/test_engine_host.sh`: the Dart side of the mobile app against `mfdev`, byte by byte.
