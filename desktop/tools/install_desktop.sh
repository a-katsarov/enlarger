#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
#
# Puts Enlarger in the desktop's list of applications, for this user only (no sudo):
# its name and icon in the dock, the top bar and the app grid. GNOME on Wayland
# matches a window to its .desktop file by the window's app id, which Electron
# takes from package.json's desktopName (enlarger.desktop); without the file the
# window gets a plain cog and the bare package name.
#
#   tools/install_desktop.sh                      runs ./gui.sh from this folder
#   tools/install_desktop.sh PATH/Enlarger.AppImage   runs the AppImage
#   tools/install_desktop.sh --remove             takes it away again
set -e
HERE="$(cd "$(dirname "$0")/.." && pwd)"
APPS="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
ICONS="${XDG_DATA_HOME:-$HOME/.local/share}/icons/hicolor"
DESKTOP="$APPS/enlarger.desktop"

if [ "$1" = "--remove" ]; then
    rm -f "$DESKTOP" "$ICONS/512x512/apps/enlarger.png" "$ICONS/scalable/apps/enlarger.svg"
    update-desktop-database "$APPS" 2>/dev/null || true
    echo "removed"
    exit 0
fi

if [ -n "$1" ]; then
    EXEC="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
    [ -x "$EXEC" ] || { echo "not an executable file: $1"; exit 1; }
else
    EXEC="$HERE/gui.sh"
fi

mkdir -p "$APPS" "$ICONS/512x512/apps" "$ICONS/scalable/apps"
cp "$HERE/gui/img/enlarger-app.png" "$ICONS/512x512/apps/enlarger.png"
cp "$HERE/gui/img/enlarger-app.svg" "$ICONS/scalable/apps/enlarger.svg"
cat > "$DESKTOP" <<EOF
[Desktop Entry]
Type=Application
Name=Enlarger
Comment=Develops M-Film rolls from the card at every pixel of the RAW
Exec="$EXEC" %U
Icon=enlarger
Terminal=false
Categories=Graphics;Photography;
StartupWMClass=enlarger
EOF
update-desktop-database "$APPS" 2>/dev/null || true
gtk-update-icon-cache -q -t "$ICONS" 2>/dev/null || true
echo "installed: $DESKTOP -> $EXEC"
