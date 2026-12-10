#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
#
# Builds the developing core for this computer: core/build/host/libmfdev.so (the desktop app's darkroom,
# also used by the mobile app's Dart tests on the host), the mfdev tool and mfdev_stress.
# Uses the system cmake (Ninja if there is one, else make); CMAKE=... picks another cmake.
set -euo pipefail
CORE="$(cd "$(dirname "$0")/.." && pwd)"
B="${MFDEV_BUILD:-$CORE/build/host}"
CMAKE="${CMAKE:-cmake}"
GEN=()
command -v ninja >/dev/null && GEN=(-G Ninja)
[ -f "$B/CMakeCache.txt" ] && GEN=()          # an existing build keeps its generator
"$CMAKE" -S "$CORE/cli" -B "$B" "${GEN[@]}" -DCMAKE_BUILD_TYPE=Release >/dev/null
"$CMAKE" --build "$B" --target mfdev mfdev_so -j"$(nproc)"
echo "built $B/libmfdev.so and $B/mfdev"
