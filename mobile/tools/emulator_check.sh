#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
#
# Develops CR2 files on a connected phone (USB debugging on) or emulator with the native core,
# pulls the results back and compares them with the host build (lib/engine/debug_develop_main.dart).
#
#   tools/emulator_check.sh OUTDIR RAW.CR2 [RAW2.CR2 ...] [-- '{"film": "portra800", "half": false}']
#
# Builds and installs the debug APK with the debug entry point (it replaces the app's UI until
# the normal app is installed again; the app's data is kept), pushes the RAWs into the app's
# files/debug/, starts it, waits for result.json (timing, peak memory) and copies result.json
# and the JPEGs to OUTDIR. Then develops the same frames with core/build/host/mfdev
# (core/tools/build_host.sh) and prints how far the device's prints are from the host's
# (bytes identical, or max / mean pixel difference). ANDROID_SERIAL picks the device.
set -euo pipefail
M="$(cd "$(dirname "$0")/.." && pwd)"
CORE="$(cd "$M/../core" && pwd)"
SDK="${ANDROID_SDK_ROOT:-$HOME/Android/Sdk}"
ADB="$SDK/platform-tools/adb"
FLUTTER="${FLUTTER:-$HOME/development/flutter/bin/flutter}"
PKG=dev.mfilm.mfilm_enlarger
OUT="$1"; shift
RAWS=(); JOB='{}'
while [ $# -gt 0 ]; do
  if [ "$1" = "--" ]; then JOB="$2"; break; fi
  RAWS+=("$1"); shift
done
mkdir -p "$OUT"
if [ "${SKIP_BUILD:-0}" != 1 ]; then
  (cd "$M" && JAVA_HOME="${JAVA_HOME:-$HOME/src/android-studio/jbr}" "$FLUTTER" build apk --debug --flavor fdroid \
     -t lib/engine/debug_develop_main.dart --target-platform android-x64,android-arm64)
fi
"$ADB" install -r "$M/build/app/outputs/flutter-apk/app-fdroid-debug.apk" >/dev/null
"$ADB" shell am force-stop $PKG
"$ADB" shell run-as $PKG sh -c "'mkdir -p files/debug && rm -f files/debug/*'"
for r in "${RAWS[@]}"; do
  n="$(basename "$r")"
  "$ADB" push "$r" "/data/local/tmp/$n" >/dev/null
  "$ADB" shell "cat /data/local/tmp/$n | run-as $PKG sh -c 'cat > files/debug/$n'"
  "$ADB" shell rm -f "/data/local/tmp/$n"
done
echo "$JOB" | "$ADB" shell "run-as $PKG sh -c 'cat > files/debug/job.json'"
"$ADB" logcat -c || true
"$ADB" shell am start -n $PKG/.MainActivity >/dev/null
echo "waiting for the device..."
for i in $(seq 1 900); do
  if "$ADB" shell run-as $PKG ls files/debug/result.json >/dev/null 2>&1; then break; fi
  sleep 1
done
for f in $("$ADB" shell run-as $PKG ls files/debug | tr -d '\r'); do
  case "$f" in
    *.json|*.jpg) "$ADB" exec-out run-as $PKG cat "files/debug/$f" > "$OUT/$f";;
  esac
done
cat "$OUT/result.json"
if [ -x "$CORE/build/host/mfdev" ]; then
  for r in "${RAWS[@]}"; do
    stem="$(basename "$r")"; stem="${stem%.*}"
    mapfile -t args < <(python3 -c 'import json,sys; j=json.loads(sys.argv[1]); a=["--film", j.get("film","portra400"), "--ev", str(j.get("ev",0)), "--demosaic", j.get("demosaic","AHD")]
for k in ("half","dust","border","date"):
    a += ["--"+k] if j.get(k) else []
a += ["--when", j["when"]] if j.get("when") else []
print("\n".join(a))' "$JOB")
    film=$(python3 -c 'import json,sys; print(json.loads(sys.argv[1]).get("film","portra400"))' "$JOB")
    dev="$OUT/out_${stem}_$film.jpg"; host="$OUT/host_${stem}_$film.jpg"
    "$CORE/build/host/mfdev" develop "$r" "$host" --data "$CORE/data" "${args[@]}" >/dev/null
    python3 -c 'import sys, numpy as np; from PIL import Image
a, b = open(sys.argv[1],"rb").read(), open(sys.argv[2],"rb").read()
if a == b: print(sys.argv[1], "identical to the host print"); sys.exit()
x = np.asarray(Image.open(sys.argv[1])).astype(int) - np.asarray(Image.open(sys.argv[2])).astype(int)
print(sys.argv[1], "vs host: max", abs(x).max(), "mean", abs(x).mean(), "differ %", 100 * (x != 0).any(2).mean())' "$dev" "$host"
  done
fi
