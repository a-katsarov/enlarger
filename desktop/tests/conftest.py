# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
"""The tests of desktop/ (pytest). They need the core built (core/tools/build_host.sh) or $MFDEV_LIB, as
gui_api.py does: develop.py imports the darkroom. Fake cards, photos folders and cameras are made in tmp_path;
no real RAW is read.

    .venv/bin/python -m pytest tests        (from desktop/, with pytest installed)
"""

import sys
from pathlib import Path

DESKTOP = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(DESKTOP))
sys.path.insert(0, str(DESKTOP.parent / "core/python"))
