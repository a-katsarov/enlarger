#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
#
# The last step before a release: in one folder with the packages of every system, built each on its own
# system and gathered here,
#   Enlarger-X.Y.Z-x86_64.AppImage          tools/build_appimage.sh (Linux)
#   Enlarger-Setup-X.Y.Z-x64.exe            tools/build_package.sh (Windows)
#   Enlarger-X.Y.Z-mac-arm64.zip / .dmg     tools/build_package.sh (macOS; the zip is what updates)
#   Enlarger-X.Y.Z-mac-x64.zip / .dmg
#   Enlarger-X.Y.Z-android-fdroid.apk       flutter build apk --flavor fdroid (mobile/; .github/workflows/release.yml)
#   Enlarger-X.Y.Z-android-play.aab         flutter build appbundle --flavor play
# it writes SHA256SUMS (sha256sum's lines) and signs every package and SHA256SUMS itself with minisign
# (FILE.minisig beside each). All of them go up to the GitHub release together. The window takes a new
# version only when the SHA-256 and the minisign signature of its package are right (gui/updates.js).
#
#   tools/sign_release.sh [FOLDER]        default: dist/
#
# The secret key: $MINISIGN_KEY, else ~/.minisign/enlarger.key (made once as desktop/README.md says: minisign -G
# -E -p ~/.minisign/enlarger.pub -s ~/.minisign/enlarger.key; its password is asked once). The public key it is
# checked against: $MINISIGN_PUB, else ~/.minisign/enlarger.pub; it must be the one built into gui/updates.js.
# Needs minisign (apt install minisign / brew install minisign / scoop).
set -euo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"
DIST="$(cd "${1:-$HERE/dist}" && pwd)"
KEY="${MINISIGN_KEY:-$HOME/.minisign/enlarger.key}"
PUB="${MINISIGN_PUB:-$HOME/.minisign/enlarger.pub}"
command -v minisign > /dev/null || { echo "needs minisign: apt install minisign (or brew install minisign)"; exit 1; }
[ -f "$KEY" ] || { echo "no secret key at $KEY (minisign -G, or MINISIGN_KEY=...)"; exit 1; }
[ -f "$PUB" ] || { echo "no public key at $PUB (MINISIGN_PUB=...)"; exit 1; }
# the version: $VERSION (tools/sign_draft_release.sh gives the tag's), else gui/package.json's
VERSION="${VERSION:-$(sed -n 's/^ *"version": *"\([^"]*\)".*/\1/p' "$HERE/gui/package.json" | head -1)}"

cd "$DIST"
shopt -s nullglob
FILES=(Enlarger-"$VERSION"-*.AppImage Enlarger-Setup-"$VERSION"-*.exe Enlarger-"$VERSION"-mac-*.zip
       Enlarger-"$VERSION"-mac-*.dmg Enlarger-"$VERSION"-android-*.apk Enlarger-"$VERSION"-android-*.aab)
[ ${#FILES[@]} -gt 0 ] || { echo "no packages of version $VERSION in $DIST"; exit 1; }
for other in Enlarger-*; do
    case " ${FILES[*]} " in *" $other "*) ;; *)
        case "$other" in *.minisig|*.blockmap) ;; *) echo "left out (not version $VERSION): $other";; esac;;
    esac
done

if command -v sha256sum > /dev/null; then sha256sum "${FILES[@]}" > SHA256SUMS
else shasum -a 256 "${FILES[@]}" > SHA256SUMS; fi           # macOS
cat SHA256SUMS

rm -f ./*.minisig
# one run for all: the key's password is asked once; each signature's trusted comment is minisign's own, with
# the file's name and the time (never -t: gui/updates.js takes a package only when its comment says file:<its name>)
minisign -S -s "$KEY" -m "${FILES[@]}" SHA256SUMS
for f in "${FILES[@]}" SHA256SUMS; do
    minisign -V -q -p "$PUB" -m "$f" || { echo "the signature of $f does not check against $PUB"; exit 1; }
    # its trusted comment names it, as gui/updates.js requires
    sed -n 's/^trusted comment: //p' "$f.minisig" | tr '\t' '\n' | grep -qxF "file:$f" \
        || { echo "the trusted comment of $f.minisig does not say file:$f"; exit 1; }
done
echo "signed: ${FILES[*]} SHA256SUMS; upload them all with their .minisig to the release v$VERSION"
