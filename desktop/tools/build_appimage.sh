#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
#
# Enlarger as one AppImage, which runs without Python, numpy or Pillow on the machine:
#   1. a build venv of its own in build/pyenv (PyInstaller, numpy, Pillow from PyPI; nothing global)
#      and the darkroom's C++ core (../core, libmfdev.so: the same as in the mobile app)
#   2. the Python side frozen into build/backend/enlarger-backend (PyInstaller, one folder), with
#      libmfdev.so and the films' data (core/data)
#   3. electron-builder (gui/) packs the window with the backend into dist/Enlarger-VERSION-x86_64.AppImage
#   4. dist/SHA256SUMS (sha256sum of the AppImage) and, with minisign and the owner's secret key
#      (MINISIGN_KEY=~/.minisign/enlarger.key, never in the repository), dist/Enlarger-...AppImage.minisig:
#      a release carries all three, and the window's update (gui/updates.js) installs only an AppImage whose
#      sum and signature are right
# Can be run again: what is already there is reused. Needs python3 (with venv), cmake and g++,
# Node.js and npm, and the internet the first time.
set -euo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"
CORE="$(cd "$HERE/../core" && pwd)"
cd "$HERE"
BUILD="$HERE/build"
VENV="$BUILD/pyenv"
PY="$VENV/bin/python"
mkdir -p "$BUILD"

command -v npm > /dev/null || { echo "needs Node.js and npm: sudo apt-get install nodejs npm"; exit 1; }

# ---- 1. the build venv (not --system-site-packages: the backend takes PyPI's wheels, not the system's)
if [ ! -x "$PY" ] || ! "$PY" -m pip --version > /dev/null 2>&1; then
    rm -rf "$VENV"
    python3 -m venv "$VENV" || { echo "needs python3-venv: sudo apt-get install python3-venv"; exit 1; }
fi
REQS="pyinstaller numpy pillow"
if ! "$PY" -c "import PyInstaller, numpy, PIL" 2> /dev/null; then
    "$PY" -m pip install --disable-pip-version-check --only-binary=:all: $REQS
fi
"$PY" -c "import PyInstaller, numpy, PIL; print('build venv: PyInstaller', PyInstaller.__version__, \
'numpy', numpy.__version__, 'Pillow', PIL.__version__)"
# the darkroom: the shared C++ core, built for this computer
"$CORE/tools/build_host.sh"

# ---- 2. the frozen backend: build/backend/enlarger-backend/enlarger-backend
"$PY" -m PyInstaller --noconfirm --clean --log-level WARN \
    --onedir --name enlarger-backend \
    --distpath "$BUILD/backend" --workpath "$BUILD/pyinstaller" --specpath "$BUILD/pyinstaller" \
    --paths "$HERE" --paths "$CORE/python" \
    --hidden-import develop --hidden-import gui_api --hidden-import sources --hidden-import darkroom \
    --add-binary "$CORE/build/host/libmfdev.so:." \
    --add-data "$CORE/data/films.json:data" \
    --add-data "$CORE/data/papers.json:data" \
    --add-data "$CORE/data/grain.json:data" \
    --add-data "$CORE/data/filters.json:data" \
    --add-data "$CORE/data/filters.bin:data" \
    --add-data "$CORE/data/tables:data/tables" \
    --exclude-module tkinter \
    "$HERE/tools/enlarger_backend.py"
BACKEND="$BUILD/backend/enlarger-backend/enlarger-backend"
# a quick check that it runs at all and finds its films, and that it develops with each (every file of core/data it needs)
"$BACKEND" api scan --out "$BUILD" | grep -q '"films": \[{' || { echo "the frozen backend does not work"; exit 1; }
"$BACKEND" api self-check || { echo "the frozen backend does not develop every film (a file of core/data missing above?)"; exit 1; }
echo "backend: $BACKEND ($(du -sh "$BUILD/backend/enlarger-backend" | cut -f1))"

# the licence texts that go along (electron-builder's extraResources)
mkdir -p "$BUILD/licenses"
cp "$CORE/data/tables/TABLES.txt" "$BUILD/licenses/TABLES.txt"
cp "$CORE/data/tables/TABLES-NOTICE.txt" "$BUILD/licenses/TABLES-NOTICE.txt"
# the libraries inside libmfdev.so: LibRaw (LGPL 2.1 or CDDL 1.0) and libjpeg-turbo
cp "$CORE/third_party/LibRaw/LICENSE.LGPL" "$BUILD/licenses/LibRaw-LICENSE.LGPL.txt"
cp "$CORE/third_party/LibRaw/LICENSE.CDDL" "$BUILD/licenses/LibRaw-LICENSE.CDDL.txt"
cp "$CORE/third_party/LibRaw/COPYRIGHT" "$BUILD/licenses/LibRaw-COPYRIGHT.txt"
cp "$CORE/third_party/libjpeg-turbo/LICENSE.md" "$BUILD/licenses/libjpeg-turbo-LICENSE.md"
# code ported into libmfdev.so from NumPy, Pillow and rawpy (core/third_party/README.md)
cp "$CORE/third_party/NUMPY_LICENSE.txt" "$BUILD/licenses/NumPy-LICENSE.txt"
cp "$CORE/third_party/PILLOW_LICENSE.txt" "$BUILD/licenses/Pillow-LICENSE.txt"
cp "$CORE/third_party/RAWPY_LICENSE.txt" "$BUILD/licenses/rawpy-LICENSE.txt"
cp "$HERE/../LICENSE" "$BUILD/licenses/LICENSE-GPL-3.0.txt"   # Enlarger itself: GPL-3.0-or-later

# ---- 3. the AppImage
cd "$HERE/gui"
if [ ! -x node_modules/.bin/electron-builder ] || [ ! -x node_modules/.bin/electron ]; then
    npm install --no-audit --no-fund
fi
rm -f "$HERE"/dist/Enlarger-*.AppImage "$HERE"/dist/Enlarger-*.AppImage.minisig "$HERE"/dist/SHA256SUMS
# the version the window shows: package.json's, the number of commits, the commit (+ when the tree had changes)
"$PY" - "$HERE" <<'PYEOF'
import json, subprocess, sys
h = sys.argv[1]
git = lambda *a: subprocess.run(["git", "-C", h, *a], capture_output=True, text=True).stdout.strip()
info = {"version": json.load(open(f"{h}/gui/package.json"))["version"], "build": git("rev-list", "--count", "HEAD") or "?",
        "commit": git("rev-parse", "--short", "HEAD") or "?", "dirty": bool(git("status", "--porcelain", "--untracked-files=no"))}
json.dump(info, open(f"{h}/gui/build.json", "w"))
print("version", info)
PYEOF
npx --no-install electron-builder --linux AppImage --x64 --publish never

# ---- 4. the checksum and the signature that go into the release beside the AppImage
cd "$HERE/dist"
APPIMAGE="$(ls Enlarger-*.AppImage)"
sha256sum "$APPIMAGE" > SHA256SUMS
if [ -n "${MINISIGN_KEY:-}" ] && command -v minisign > /dev/null; then
    # minisign asks for the key's password; it signs the file's BLAKE2b-512 ("ED"), as updates.js checks. No -t:
    # minisign's own trusted comment names the file (file:NAME), which updates.js requires
    minisign -S -s "$MINISIGN_KEY" -m "$APPIMAGE"
    # checked at once with the public key, when it is at hand (MINISIGN_PUB, else NAME.pub beside NAME.key)
    PUB="${MINISIGN_PUB:-${MINISIGN_KEY%.key}.pub}"
    if [ -f "$PUB" ]; then
        minisign -V -p "$PUB" -m "$APPIMAGE" -q || { echo "the new signature does not check with $PUB"; exit 1; }
    fi
else
    echo "WARNING: not signed (no minisign, or MINISIGN_KEY not set): the window will not install this"
    echo "         version as an update; sign it with: minisign -S -s KEY -m dist/$APPIMAGE"
fi
ls -lh "$HERE"/dist/Enlarger-*.AppImage* "$HERE/dist/SHA256SUMS"
