#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
#
# Builds the developing core for this computer (core/tools/build_host.sh) and runs the Dart FFI engine
# test on it (test_native/native_engine_test.dart). MFDEV_TEST_RAW=... picks another CR2.
set -euo pipefail
M="$(cd "$(dirname "$0")/.." && pwd)"
CORE="$(cd "$M/../core" && pwd)"
FLUTTER="${FLUTTER:-$HOME/development/flutter/bin/flutter}"
command -v "$FLUTTER" >/dev/null || FLUTTER=flutter
"$CORE/tools/build_host.sh"
cd "$M" && MFDEV_LIB="$CORE/build/host/libmfdev.so" MFDEV_CLI="$CORE/build/host/mfdev" \
  "$FLUTTER" test test_native/native_engine_test.dart "$@"
