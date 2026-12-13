#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
#
# The owner's step of a release, on the owner's own computer. GitHub Actions (.github/workflows/release.yml)
# builds the packages for a tag vX.Y.Z and leaves them in a draft release with SHA256SUMS; this
#   1. downloads the draft's packages and checks them against its SHA256SUMS,
#   2. signs every package and SHA256SUMS with tools/sign_release.sh (minisign; the secret key never leaves
#      this computer and is never given to GitHub),
#   3. uploads the .minisig files (and SHA256SUMS again, the same lines) to the draft.
# The draft is then read over and published on GitHub (Publish release), or with --publish here. Until it is
# published nobody sees it: the window asks GitHub for the latest published release only.
#
#   tools/sign_draft_release.sh vX.Y.Z [--publish]
#
# Needs gh (logged in with write access to the repository: gh auth login), minisign, and the key as for
# tools/sign_release.sh (MINISIGN_KEY, MINISIGN_PUB). REPO=owner/name picks another repository.
set -euo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"
TAG="${1:-}"
case "$TAG" in v[0-9]*) ;; *) echo "usage: tools/sign_draft_release.sh vX.Y.Z [--publish]"; exit 1 ;; esac
PUBLISH=0
[ "${2:-}" = --publish ] && PUBLISH=1
REPO="${REPO:-a-katsarov/enlarger}"
command -v gh > /dev/null || { echo "needs gh (GitHub's command line): https://cli.github.com"; exit 1; }

draft="$(gh release view "$TAG" --repo "$REPO" --json isDraft --jq .isDraft)"
[ "$draft" = true ] || { echo "$TAG in $REPO is not a draft release (already published?)"; exit 1; }

W="$(mktemp -d)"
trap 'rm -rf "$W"' EXIT
gh release download "$TAG" --repo "$REPO" --dir "$W" --pattern 'Enlarger-*' --pattern SHA256SUMS
rm -f "$W"/*.minisig "$W"/*.blockmap
# what came down is what the build put up
if command -v sha256sum > /dev/null; then (cd "$W" && sha256sum -c SHA256SUMS)
else (cd "$W" && shasum -a 256 -c SHA256SUMS); fi           # macOS

VERSION="${TAG#v}" "$HERE/tools/sign_release.sh" "$W"
gh release upload "$TAG" --repo "$REPO" --clobber "$W"/*.minisig "$W/SHA256SUMS"
if [ "$PUBLISH" = 1 ]; then
    gh release edit "$TAG" --repo "$REPO" --draft=false --latest
    echo "published: https://github.com/$REPO/releases/tag/$TAG"
else
    echo "signed. Read the draft over and publish it: https://github.com/$REPO/releases"
fi
