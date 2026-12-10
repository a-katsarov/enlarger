#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
#
# mfdev_stress (core/cli/mfdev_stress.cpp) for an arm64 Android device, built with the app's
# NDK and flags (static OpenMP), in two variants:
#   core/build/android-stress/fixed/mfdev_stress   LibRaw on its one long-lived thread (as the app now)
#   core/build/android-stress/old/mfdev_stress     LibRaw on the calling threads (as before the fix)
# Run on a device (USB/wifi adb; ANDROID_SERIAL picks it):
#   core/tools/build_android_stress.sh && core/tools/device_stress.sh [old|fixed] [ROUNDS]
set -euo pipefail
CORE="$(cd "$(dirname "$0")/.." && pwd)"
SDK="${ANDROID_SDK_ROOT:-$HOME/Android/Sdk}"
NDK="${NDK:-$SDK/ndk/30.0.16248370}"
CMAKE="${CMAKE:-$(ls -d "$SDK"/cmake/*/bin 2>/dev/null | sort -V | tail -1)/cmake}"
NINJA="$(dirname "$CMAKE")/ninja"
ABI="${ABI:-arm64-v8a}"
for v in fixed old; do
  B="$CORE/build/android-stress/$v"
  "$CMAKE" -S "$CORE/cli" -B "$B" -G Ninja -DCMAKE_MAKE_PROGRAM="$NINJA" -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_TOOLCHAIN_FILE="$NDK/build/cmake/android.toolchain.cmake" -DANDROID_ABI="$ABI" \
    -DANDROID_PLATFORM=android-24 -DANDROID_STL=c++_static -DMF_NO_RAW_THREAD=$([ $v = old ] && echo ON || echo OFF) >/dev/null
  "$NINJA" -C "$B" mfdev_stress >/dev/null
  echo "built $B/mfdev_stress"
done
