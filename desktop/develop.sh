#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
#
# Develops the M-Film rolls on the card in the computer at full resolution (develop.py --help).
HERE="$(cd "$(dirname "$0")" && pwd)"
[ -x "$HERE/.venv/bin/python" ] || { echo "run ./setup.sh first"; exit 1; }
exec "$HERE/.venv/bin/python" "$HERE/develop.py" "$@"
