#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
#
# Builds Enlarger's camera helper for macOS (ImageCaptureCore) into build/enlarger-camera: arm64 and x86_64 in
# one file, macOS 11 or newer. Needs the Xcode command line tools (swiftc, lipo). The macOS package takes it into
# resources/camera/ (README.md here).
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$HERE/build"
for arch in arm64 x86_64; do
    swiftc -O -target "$arch-apple-macos11.0" -framework ImageCaptureCore \
        -o "$HERE/build/enlarger-camera-$arch" "$HERE/enlarger-camera.swift"
done
lipo -create -output "$HERE/build/enlarger-camera" "$HERE/build/enlarger-camera-arm64" "$HERE/build/enlarger-camera-x86_64"
rm -f "$HERE/build/enlarger-camera-arm64" "$HERE/build/enlarger-camera-x86_64"
echo "$HERE/build/enlarger-camera"
