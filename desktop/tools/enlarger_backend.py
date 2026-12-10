#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
"""enlarger-backend: develop.py and gui_api.py as one program, frozen by
PyInstaller for the AppImage (tools/build_appimage.sh).

    enlarger-backend develop [develop.py's options]
    enlarger-backend api scan|thumbs [gui_api.py's options]

From source it works too: .venv/bin/python tools/enlarger_backend.py develop --list
"""

import importlib
import multiprocessing
import sys
from pathlib import Path

COMMANDS = {"develop": "develop", "api": "gui_api"}


def main():
    # develop.py's workers are spawned: in the frozen program each one starts this executable again,
    # and freeze_support() runs the worker there and exits, so it never gets to the command line below
    multiprocessing.freeze_support()
    if not getattr(sys, "frozen", False):
        here = Path(__file__).resolve().parent.parent
        sys.path.insert(0, str(here))
        sys.path.insert(0, str(here.parent / "core/python"))      # the darkroom (develop.py adds it too)
    if len(sys.argv) < 2 or sys.argv[1] not in COMMANDS:
        sys.exit("usage: enlarger-backend develop [develop.py options] | api scan|thumbs ...")
    cmd = sys.argv[1]
    mod = importlib.import_module(COMMANDS[cmd])
    sys.argv = [f"enlarger-backend {cmd}"] + sys.argv[2:]
    return mod.main()


if __name__ == "__main__":
    sys.exit(main())
