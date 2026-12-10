#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
#
# Runs mfdev_stress on a device from /data/local/tmp (no app needed): develops, previews,
# embedded-JPEG reads and cancelled develops from many short-lived threads.
#   core/tools/device_stress.sh [old|fixed] [ROUNDS] [RAW ...]
# "old" is the build from before the fix (expected to crash now and then: SIGSEGV in
# __kmp_acquire_queuing_lock); "fixed" must finish with "failures": 0.
set -euo pipefail
CORE="$(cd "$(dirname "$0")/.." && pwd)"
ADB="${ADB:-${ANDROID_SDK_ROOT:-$HOME/Android/Sdk}/platform-tools/adb}"
V="${1:-fixed}"; ROUNDS="${2:-20}"; shift $(( $# > 2 ? 2 : $# ))
R1="${R1:-$HOME/Photos/M-Film/001-2026-12-05/RAW}"; R3="${R3:-$HOME/Photos/M-Film/003-2026-12-05/RAW}"   # folders holding the test RAWs
RAWS=("$@"); [ ${#RAWS[@]} -eq 0 ] && RAWS=("$R1/IMG_8893.CR2" "$R1/IMG_8901.CR2" "$R1/IMG_8910.CR2" "$R1/IMG_8920.CR2" "$R3/IMG_8945.CR2")
D=/data/local/tmp/mfdev_stress
"$ADB" shell "mkdir -p $D/data $D/out"
"$ADB" push "$CORE/build/android-stress/$V/mfdev_stress" "$D/mfdev_stress_$V" >/dev/null
"$ADB" shell "chmod 755 $D/mfdev_stress_$V"
"$ADB" shell "[ -f $D/data/films.json ]" 2>/dev/null || "$ADB" push "$CORE/data/." "$D/data/" >/dev/null
names=()
for r in "${RAWS[@]}"; do
  n="$(basename "$r")"; names+=("$D/$n")
  "$ADB" shell "[ -f $D/$n ]" 2>/dev/null || "$ADB" push "$r" "$D/$n" >/dev/null
done
"$ADB" shell "cd $D && ./mfdev_stress_$V $D/data $D/out ${names[*]} --rounds $ROUNDS; echo exit=\$?"
echo "remove the files afterwards: $ADB shell rm -r $D"
