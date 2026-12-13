#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
#
# The native core under load from many short-lived threads (core/cli/mfdev_stress.cpp), as the
# app's isolates use it: plain, then with AddressSanitizer and ThreadSanitizer builds. Each build
# first runs mfdev_fp_test (a malformed grain fingerprint, a crop out of its frame).
#   core/tools/stress_host.sh [plain|address|thread ...]     (default: all three)
# ROUNDS=N, RAWS="a.CR2 b.CR2 ..." to change the load.
set -euo pipefail
CORE="$(cd "$(dirname "$0")/.." && pwd)"
SDK="${ANDROID_SDK_ROOT:-$HOME/Android/Sdk}"
CMAKE="${CMAKE:-$(ls -d "$SDK"/cmake/*/bin 2>/dev/null | sort -V | tail -1)/cmake}"
NINJA="$(dirname "$CMAKE")/ninja"
R1="${R1:-$HOME/Photos/M-Film/001-2026-12-05/RAW}"; R3="${R3:-$HOME/Photos/M-Film/003-2026-12-05/RAW}"   # folders holding the test RAWs
RAWS="${RAWS:-$R1/IMG_8893.CR2 $R1/IMG_8901.CR2 $R1/IMG_8910.CR2 $R1/IMG_8920.CR2 $R3/IMG_8945.CR2}"
# a RAW that is not there would fail every job with LibRaw's error for an unopenable file (which reads
# "Image too big" or "Input/output error"): say which one is missing instead
missing=0
for r in $RAWS; do
  [ -f "$r" ] || { echo "stress_host.sh: no RAW at $r: set RAWS=\"a.CR2 b.CR2 ...\" (or R1, R3)" >&2; missing=1; }
done
[ "$missing" -eq 0 ] || exit 2
OUT="${OUT:-${TMPDIR:-/tmp}/mfdev_stress}"; mkdir -p "$OUT"
modes=("$@"); [ ${#modes[@]} -eq 0 ] && modes=(plain address thread)
for m in "${modes[@]}"; do
  B="$CORE/build/native-stress-$m"; san=""; [ "$m" != plain ] && san="$m"
  "$CMAKE" -S "$CORE/cli" -B "$B" -G Ninja -DCMAKE_MAKE_PROGRAM="$NINJA" -DCMAKE_BUILD_TYPE=RelWithDebInfo \
    -DMF_SANITIZE="$san" >/dev/null
  "$NINJA" -C "$B" mfdev_stress mfdev_fp_test >/dev/null
  echo "== $m"
  TSAN_OPTIONS="suppressions=$CORE/cli/tsan.supp halt_on_error=0 report_signal_unsafe=0" \
  ASAN_OPTIONS="detect_leaks=1" \
    "$B/mfdev_fp_test" "$CORE/data"
  # libgomp is not built with TSan: its own barriers are reported unless suppressed
  TSAN_OPTIONS="suppressions=$CORE/cli/tsan.supp halt_on_error=0 report_signal_unsafe=0" \
  ASAN_OPTIONS="detect_leaks=1" \
    "$B/mfdev_stress" "$CORE/data" "$OUT" $RAWS --rounds "${ROUNDS:-6}"
done
