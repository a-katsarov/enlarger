#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
#
# The core's own checks that need no RAW, on the host build: cli/mfdev_test.cpp (the .cube reader,
# the input encodings, the table made from a .cube, the other makes' TIFF tags, the grain of the layers, the C
# interface, the colour filters against tools/filter_table.py), tools/test_lut.py (the same through python/darkroom.py) and tools/test_grain_table.py (the tool's parts).
#   core/tools/test_host.sh
# PYTHON=... picks the Python with numpy (default: the desktop app's .venv, else python3).
# mfdev_test runs on Linux only: its memory-cap check reads /proc and relies on RLIMIT_AS (macOS does not
# enforce it), and it is not built on Windows (fork). On macOS and Windows (MSYS2) test_lut.py checks the
# library through Python, the grain against a sample made on Linux too.
set -euo pipefail
CORE="$(cd "$(dirname "$0")/.." && pwd)"
B="${MFDEV_BUILD:-$CORE/build/host}"
CMAKE="${CMAKE:-cmake}"
JOBS="$(nproc 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null || echo 4)"   # macOS has no nproc
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
# quiet when it builds; a failing build shows what the compiler said
"$CORE/tools/build_host.sh" >"$T/build.log" 2>&1 || { cat "$T/build.log"; exit 1; }
PY="${PYTHON:-}"
if [ -z "$PY" ]; then
  PY=python3
  [ -x "$CORE/../desktop/.venv/bin/python" ] && PY="$CORE/../desktop/.venv/bin/python"
fi
LIB="$B/libmfdev.so"
native() { echo "$1"; }
case "$(uname -s)" in
    Linux)
        "$CMAKE" --build "$B" --target mfdev_test -j"$JOBS" >"$T/build.log" 2>&1 || { cat "$T/build.log"; exit 1; }
        "$PY" -B "$CORE/tools/filter_checks.py" "$T/filter_checks.json"   # what the colour filters should give
        "$B/mfdev_test" "$CORE/data" "$T" ;;
    Darwin)
        LIB="$B/libmfdev.dylib" ;;
    MINGW*|MSYS*)
        LIB="$B/libmfdev.dll"
        native() { cygpath -m "$1"; } ;;      # Windows' Python takes C:/... paths
esac
MFDEV_LIB="$(native "$LIB")" "$PY" "$(native "$CORE/tools/test_lut.py")" "$(native "$T")"
if [ "$(uname -s)" = Linux ]; then
    "$PY" "$CORE/tools/test_grain_table.py" "$T" >"$T/table.log" 2>&1 || { cat "$T/table.log"; exit 1; }
    tail -1 "$T/table.log"
fi
