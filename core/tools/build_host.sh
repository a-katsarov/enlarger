#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
#
# Builds the developing core for this computer: core/build/host/libmfdev.so (the desktop app's darkroom,
# also used by the mobile app's Dart tests on the host), the mfdev tool and mfdev_stress.
# Uses the system cmake (Ninja if there is one, else make); CMAKE=... picks another cmake.
#   Linux    libmfdev.so and mfdev
#   macOS    libmfdev.dylib and mfdev, with Xcode's clang, without OpenMP (Apple's clang has none, and
#            Homebrew's libomp would tie the package to the Mac it was built on): only LibRaw's demosaicing
#            uses it, for speed; the pictures are the same. MACOSX_DEPLOYMENT_TARGET sets the oldest macOS.
#   Windows  libmfdev.dll alone, in MSYS2's UCRT64 shell with mingw-w64 gcc (-ffp-contract=off and the rest
#            of core/CMakeLists.txt are gcc's, as on Linux). The C++ runtime, OpenMP, winpthreads and zlib
#            are linked in statically, so the DLL needs only Windows' own DLLs and Python's ctypes loads it
#            from any folder. The mfdev tool and the core's test use POSIX calls and are not built there.
set -euo pipefail
CORE="$(cd "$(dirname "$0")/.." && pwd)"
B="${MFDEV_BUILD:-$CORE/build/host}"
CMAKE="${CMAKE:-cmake}"
JOBS="$(nproc 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null || echo 4)"   # macOS has no nproc
GEN=()
command -v ninja >/dev/null && GEN=(-G Ninja)
[ -f "$B/CMakeCache.txt" ] && GEN=()          # an existing build keeps its generator
LIB=libmfdev.so
TARGETS=(mfdev mfdev_so)
ARGS=()
case "$(uname -s)" in
    Darwin)
        LIB=libmfdev.dylib
        ARGS=(-DCMAKE_DISABLE_FIND_PACKAGE_OpenMP=ON) ;;
    MINGW*|MSYS*)
        LIB=libmfdev.dll
        TARGETS=(mfdev_so)
        # -static: every library from its .a; ws2_32 for LibRaw's byte order functions; mingw-w64's
        # time.h declares localtime_r (exif.cpp) only with _POSIX_THREAD_SAFE_FUNCTIONS
        ARGS=(-DCMAKE_C_COMPILER=gcc -DCMAKE_CXX_COMPILER=g++
              -DCMAKE_CXX_FLAGS=-D_POSIX_THREAD_SAFE_FUNCTIONS=200112L
              -DCMAKE_SHARED_LINKER_FLAGS=-static -DZLIB_USE_STATIC_LIBS=ON
              -DCMAKE_CXX_STANDARD_LIBRARIES=-lws2_32) ;;
esac
# ${A[@]+"${A[@]}"}: an empty array under set -u in macOS' bash 3.2
"$CMAKE" -S "$CORE/cli" -B "$B" ${GEN[@]+"${GEN[@]}"} ${ARGS[@]+"${ARGS[@]}"} -DCMAKE_BUILD_TYPE=Release >/dev/null
"$CMAKE" --build "$B" --target "${TARGETS[@]}" -j"$JOBS"
if [ "$LIB" = libmfdev.dll ] && command -v objdump >/dev/null; then
    # what the DLL loads must be Windows' own: a MinGW runtime DLL (libstdc++-6, libgomp-1, libwinpthread-1,
    # zlib1) would not be beside it in the package
    if objdump -p "$B/$LIB" | grep -iE "DLL Name: (lib.*|zlib1)\.dll"; then
        echo "$LIB needs MinGW's DLLs (above): it must link them statically"; exit 1
    fi
fi
if [ "${#TARGETS[@]}" -gt 1 ]; then echo "built $B/$LIB and $B/mfdev"; else echo "built $B/$LIB"; fi
