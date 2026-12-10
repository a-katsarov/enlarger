#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
#
# Enlarger: the darkroom in a window (gui/, Electron). ./gui.sh --card DIR opens that card or folder straight away.
HERE="$(cd "$(dirname "$0")" && pwd)"
[ -x "$HERE/.venv/bin/python" ] || { echo "run ./setup.sh first"; exit 1; }
if [ ! -x "$HERE/gui/node_modules/.bin/electron" ]; then
    command -v npm > /dev/null || { echo "needs Node.js and npm: sudo apt-get install nodejs npm"; exit 1; }
    ( cd "$HERE/gui" && npm install --no-audit --no-fund ) || exit 1
fi
exec "$HERE/gui/node_modules/.bin/electron" "$HERE/gui" "$@"
