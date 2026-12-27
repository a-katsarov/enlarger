#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
#
# Enlarger for Windows and macOS, as tools/build_appimage.sh makes it for Linux, run on that system itself
# (the frozen Python and the core are made for the system they are built on):
#   Windows   dist/Enlarger-Setup-X.Y.Z-x64.exe        NSIS, installed for the user alone (no administrator),
#                                                      which the window also runs, silently, to update itself
#   macOS     dist/Enlarger-X.Y.Z-mac-LABEL-ARCH.dmg   to install; ARCH is this Mac's (arm64 or x64), LABEL
#                                                      M-chip for arm64, Intel for x64
#             dist/Enlarger-X.Y.Z-mac-ARCH.zip         the same app, which the window updates itself from
# Then, with the packages of every system in one folder: tools/sign_release.sh (SHA256SUMS and minisign).
#
# NOT YET RUN on Windows or macOS: written to the tools' documentation; to be tried on each system.
#
# Windows: in MSYS2's UCRT64 shell (bash, cmake, mingw-w64 gcc for the core), with python.org's Python 3
# (py -3) and Node.js on the PATH; the camera helper built before, with MSVC (tools/camera/build_win.cmd).
# macOS: Xcode's command line tools (also for the camera helper, tools/camera/build_mac.sh), cmake, python3
# and Node.js.
#
#   tools/build_package.sh [--backend-only]   --backend-only: the core and the frozen backend, checked, without
#                                             the camera helper and the package (the pull requests' check)
# PYTHON=... the Python the build venv is made from (default: py -3 on Windows, python3 on macOS).
# macOS: MACOSX_DEPLOYMENT_TARGET (default 12.0, Electron's oldest) is the oldest macOS the package runs on;
# numpy's and Pillow's wheels are taken for it, not for the Mac that builds, and every Mach-O file of the
# backend is checked against it.
#
# Signing, from the environment (electron-builder reads it; without it the package is built unsigned):
#   Windows   WIN_CSC_LINK and WIN_CSC_KEY_PASSWORD (a .pfx), or win.azureSignOptions in gui/package.json
#             for Azure Trusted Signing
#   macOS     CSC_LINK and CSC_KEY_PASSWORD (the "Developer ID Application" certificate, .p12), or CSC_NAME
#             for one in the keychain; notarised when APPLE_ID, APPLE_APP_SPECIFIC_PASSWORD and APPLE_TEAM_ID
#             (or APPLE_API_KEY, APPLE_API_KEY_ID, APPLE_API_ISSUER) are set; without CSC_LINK and CSC_NAME the
#             app is signed ad hoc (identity "-"): Gatekeeper still cannot check who made it (Open Anyway), but its
#             seal is whole, where an unsigned one keeps the Electron binary's own linker signature, which no longer
#             matches the bundle, and Apple silicon then calls the app "damaged"
set -euo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"
CORE="$(cd "$HERE/../core" && pwd)"
cd "$HERE"
BUILD="$HERE/build"
mkdir -p "$BUILD"

case "$(uname -s)" in
    Darwin) OS=mac ;;
    MINGW*|MSYS*|CYGWIN*) OS=win ;;
    *) echo "for Windows and macOS; on Linux: tools/build_appimage.sh"; exit 1 ;;
esac
BACKEND_ONLY=0
[ "${1:-}" = --backend-only ] && BACKEND_ONLY=1
[ "$BACKEND_ONLY" = 1 ] || command -v npm > /dev/null || { echo "needs Node.js and npm"; exit 1; }
# a path for the system's own programs (Windows' Python takes C:/..., not MSYS2's /c/...)
nat() { if [ "$OS" = win ]; then cygpath -m "$1"; else echo "$1"; fi; }

# ---- 1. the build venv: python.org's Python on Windows (py -3), python3 on macOS
VENV="$BUILD/pyenv"
if [ "$OS" = win ]; then PY="$VENV/Scripts/python.exe"; BASEPY="${PYTHON:-py -3}"; else PY="$VENV/bin/python"; BASEPY="${PYTHON:-python3}"; fi
if [ ! -x "$PY" ] || ! "$PY" -m pip --version > /dev/null 2>&1; then
    rm -rf "$VENV"
    $BASEPY -m venv "$(nat "$VENV")"
fi
PIP=("$PY" -m pip install --disable-pip-version-check --only-binary=:all:)
if [ "$OS" = mac ]; then
    export MACOSX_DEPLOYMENT_TARGET="${MACOSX_DEPLOYMENT_TARGET:-12.0}"
    # pip takes the wheels of the Mac it runs on (numpy's for macOS 14 on a new Mac): these are for the oldest
    # macOS the package is for (pip takes a wheel of that version or older)
    MACPLAT="macosx_$(echo "$MACOSX_DEPLOYMENT_TARGET" | tr . _)_$(uname -m)"
    if [ "$(cat "$VENV/.mac-target" 2> /dev/null)" != "$MACPLAT" ]; then
        rm -rf "$BUILD/wheels"
        "$PY" -m pip download --disable-pip-version-check --only-binary=:all: --platform "$MACPLAT" \
            -d "$BUILD/wheels" numpy pillow
        "${PIP[@]}" --force-reinstall --no-deps "$BUILD"/wheels/*.whl
        echo "$MACPLAT" > "$VENV/.mac-target"
    fi
fi
if ! "$PY" -c "import PyInstaller, numpy, PIL" 2> /dev/null; then
    "${PIP[@]}" pyinstaller numpy pillow
fi

# ---- 2. the core, built for this system; its library's name is the system's
"$CORE/tools/build_host.sh"
LIB=""
for f in libmfdev.dylib libmfdev.dll mfdev.dll; do
    [ -f "$CORE/build/host/$f" ] && LIB="$CORE/build/host/$f" && break
done
[ -n "$LIB" ] || { echo "the core's library is not in $CORE/build/host"; exit 1; }

# ---- 3. the frozen backend (as in build_appimage.sh)
SEP=":"; [ "$OS" = win ] && SEP=";"
"$PY" -m PyInstaller --noconfirm --clean --log-level WARN \
    --onedir --name enlarger-backend \
    --distpath "$(nat "$BUILD/backend")" --workpath "$(nat "$BUILD/pyinstaller")" \
    --specpath "$(nat "$BUILD/pyinstaller")" \
    --paths "$(nat "$HERE")" --paths "$(nat "$CORE/python")" \
    --hidden-import develop --hidden-import gui_api --hidden-import sources --hidden-import cameras \
    --hidden-import darkroom \
    --add-binary "$(nat "$LIB")${SEP}." \
    --add-data "$(nat "$CORE/data/films.json")${SEP}data" \
    --add-data "$(nat "$CORE/data/papers.json")${SEP}data" \
    --add-data "$(nat "$CORE/data/grain.json")${SEP}data" \
    --add-data "$(nat "$CORE/data/filters.json")${SEP}data" \
    --add-data "$(nat "$CORE/data/filters.bin")${SEP}data" \
    --add-data "$(nat "$CORE/data/tables")${SEP}data/tables" \
    --exclude-module tkinter \
    "$(nat "$HERE/tools/enlarger_backend.py")"
BACKEND="$BUILD/backend/enlarger-backend/enlarger-backend"
[ "$OS" = win ] && BACKEND="$BACKEND.exe"
"$BACKEND" api scan --out "$(nat "$BUILD")" | grep -q '"films": \[{' || { echo "the frozen backend does not work"; exit 1; }
"$BACKEND" api self-check || { echo "the frozen backend does not develop every film (a file of core/data missing above?)"; exit 1; }
if [ "$OS" = mac ]; then
    # no file of the backend may ask for a newer macOS than MACOSX_DEPLOYMENT_TARGET (otool's minos, or
    # LC_VERSION_MIN_MACOSX's version in older files)
    newer=0
    while IFS= read -r -d '' f; do
        file -b "$f" | grep -q Mach-O || continue
        v="$(otool -l "$f" | awk '/LC_BUILD_VERSION|LC_VERSION_MIN_MACOSX/{c=1} c && ($1=="minos" || $1=="version"){print $2; exit}')"
        [ -n "$v" ] || continue
        if [ "$(printf '%s\n%s\n' "$v" "$MACOSX_DEPLOYMENT_TARGET" | sort -V | tail -1)" != "$MACOSX_DEPLOYMENT_TARGET" ]; then
            echo "needs macOS $v: ${f#"$BUILD/"}"; newer=1
        fi
    done < <(find "$BUILD/backend" -type f -print0)
    [ "$newer" = 0 ] || { echo "the backend would not run on macOS $MACOSX_DEPLOYMENT_TARGET (above)"; exit 1; }
fi
echo "backend: $BACKEND ($(du -sh "$BUILD/backend/enlarger-backend" | cut -f1))"
[ "$BACKEND_ONLY" = 1 ] && exit 0

# the licence texts, as in build_appimage.sh
mkdir -p "$BUILD/licenses"
cp "$CORE/data/tables/TABLES.txt" "$BUILD/licenses/TABLES.txt"
cp "$CORE/data/tables/TABLES-NOTICE.txt" "$BUILD/licenses/TABLES-NOTICE.txt"
cp "$CORE/third_party/LibRaw/LICENSE.LGPL" "$BUILD/licenses/LibRaw-LICENSE.LGPL.txt"
cp "$CORE/third_party/LibRaw/LICENSE.CDDL" "$BUILD/licenses/LibRaw-LICENSE.CDDL.txt"
cp "$CORE/third_party/LibRaw/COPYRIGHT" "$BUILD/licenses/LibRaw-COPYRIGHT.txt"
cp "$CORE/third_party/libjpeg-turbo/LICENSE.md" "$BUILD/licenses/libjpeg-turbo-LICENSE.md"
cp "$CORE/third_party/NUMPY_LICENSE.txt" "$BUILD/licenses/NumPy-LICENSE.txt"
cp "$CORE/third_party/PILLOW_LICENSE.txt" "$BUILD/licenses/Pillow-LICENSE.txt"
cp "$CORE/third_party/RAWPY_LICENSE.txt" "$BUILD/licenses/rawpy-LICENSE.txt"
cp "$HERE/../LICENSE" "$BUILD/licenses/LICENSE-GPL-3.0.txt"

# ---- 4. the camera helper (tools/camera/README.md), which the package takes into resources/camera/
if [ "$OS" = mac ]; then
    "$HERE/tools/camera/build_mac.sh"
elif [ ! -f "$HERE/tools/camera/build/enlarger-camera.exe" ]; then
    # MSVC with the Windows SDK, which this shell does not have
    echo "first build the camera helper in Visual Studio's \"x64 Native Tools Command Prompt\":"
    echo "    desktop\\tools\\camera\\build_win.cmd"
    exit 1
fi

# ---- 5. the package
cd "$HERE/gui"
[ -x node_modules/.bin/electron-builder ] || npm install --no-audit --no-fund
"$PY" - "$HERE" <<'PYEOF'
import json, subprocess, sys
h = sys.argv[1]
git = lambda *a: subprocess.run(["git", "-C", h, *a], capture_output=True, text=True).stdout.strip()
info = {"version": json.load(open(f"{h}/gui/package.json"))["version"], "build": git("rev-list", "--count", "HEAD") or "?",
        "commit": git("rev-parse", "--short", "HEAD") or "?", "dirty": bool(git("status", "--porcelain", "--untracked-files=no"))}
json.dump(info, open(f"{h}/gui/build.json", "w"))
print("version", info)
PYEOF
# an empty signing variable is not an unset one to electron-builder: the release workflow passes a secret that is
# not set as CSC_LINK="", which electron-builder takes for a certificate at the path "" (gui/: "not a file")
for v in CSC_LINK CSC_KEY_PASSWORD CSC_NAME WIN_CSC_LINK WIN_CSC_KEY_PASSWORD APPLE_ID APPLE_APP_SPECIFIC_PASSWORD \
         APPLE_TEAM_ID APPLE_API_KEY APPLE_API_KEY_ID APPLE_API_ISSUER; do
    [ -n "${!v:-}" ] || unset "$v"
done
if [ "$OS" = win ]; then
    npx --no-install electron-builder --win nsis --x64 --publish never
    ls -l "$HERE"/dist/Enlarger-Setup-*.exe
else
    # the backend is this Mac's own, so the package is for this Mac's processor only
    ARCH=x64; [ "$(uname -m)" = arm64 ] && ARCH=arm64
    [ -n "${APPLE_ID:-}${APPLE_API_KEY:-}" ] || echo "NOTE: no APPLE_ID / APPLE_API_KEY: the app is not notarised"
    SIGN=()
    if [ -z "${CSC_LINK:-}${CSC_NAME:-}" ]; then
        echo "NOTE: no CSC_LINK / CSC_NAME: the app is signed ad hoc, not by a Developer ID"
        SIGN=(-c.mac.identity=-)
    fi
    npx --no-install electron-builder --mac dmg zip --"$ARCH" --publish never ${SIGN[@]+"${SIGN[@]}"}
    # a sound seal, signed by anybody: what macOS checks before it calls a download "damaged"
    for app in "$HERE"/dist/mac*/Enlarger.app; do
        codesign --verify --deep --strict --verbose=2 "$app"
    done
    # the disk image, which people download by hand, says which Mac it is for in words they know (an M chip or
    # Intel), the processor's name after it; the zip keeps electron-builder's name, which the window's updater
    # looks for in a release (gui/update_platforms.js), the versions already installed included
    LABEL=Intel; [ "$ARCH" = arm64 ] && LABEL=M-chip
    VERSION="$(node -p 'require("./package.json").version')"
    rm -f "$HERE/dist/Enlarger-$VERSION-mac-$ARCH.dmg.blockmap"
    mv "$HERE/dist/Enlarger-$VERSION-mac-$ARCH.dmg" "$HERE/dist/Enlarger-$VERSION-mac-$LABEL-$ARCH.dmg"
    ls -l "$HERE"/dist/Enlarger-*-mac-*
fi
echo "next: gather every system's packages in one folder and run tools/sign_release.sh"
