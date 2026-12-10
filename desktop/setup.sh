#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
#
# The project's own Python environment (.venv), nothing installed system-wide: the system's numpy and
# Pillow (python3-numpy, python3-pil) are used. The darkroom itself is the shared C++ core (../core),
# built here for this computer (core/build/host/libmfdev.so), as the mobile app builds it for the phone.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
cd "$HERE"
python3 -c "import numpy, PIL" || { echo "needs python3-numpy and python3-pil: sudo apt-get install python3-numpy python3-pil"; exit 1; }
command -v cmake > /dev/null && command -v g++ > /dev/null || { echo "needs cmake and g++: sudo apt-get install cmake g++"; exit 1; }
if [ ! -x .venv/bin/python ]; then
    python3 -m venv --system-site-packages .venv 2>/dev/null || python3 -m venv --without-pip --system-site-packages .venv
fi
"$HERE/../core/tools/build_host.sh"
.venv/bin/python -c "import sys; sys.path.insert(0, '$HERE/../core/python'); import darkroom; print(darkroom.version())"
