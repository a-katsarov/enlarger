#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
# Based on M-Film by HNGSeries (https://github.com/HNGSeries/mfilm-canon-film-simulation),
# GNU GPL; changed for full-resolution RAWs.
#
# (the upstream repository: https://github.com/HNGSeries/mfilm-canon-film-simulation)
# Takes the films and their colour tables from an M-Film source tree, so this
# darkroom develops as that version of the camera does:
#   core/tools/update_from_mfilm.sh /path/to/mfilm-canon-film-simulation
# Needs gcc and make; the first time, M-Film's films/getluts.py fetches the
# Film-Luts tables (about 40 MB, checked against their SHA-256).
set -euo pipefail
HERE="$(cd "$(dirname "$0")/.." && pwd)"
M="$(cd "${1:?usage: update_from_mfilm.sh <M-Film source tree>}" && pwd)"
F="$M/ml-dev/filmos"
VERSION=$(tr -d ' \r\n' < "$M/VERSION")
( cd "$M/ml-dev/films" && python3 getluts.py --check > /dev/null 2>&1 || python3 getluts.py )
rm -rf "$F/sim/out/tables"
make -C "$F/sim" out/devtest out/tables/TABLES.txt
mkdir -p "$HERE/build" "$HERE/data/tables"
gcc -O2 -std=gnu99 -ffunction-sections -fdata-sections -Wl,--gc-sections -I"$F" -DFOS_DEV_TEST \
    -DMFILM_VERSION="\"$VERSION\"" -o "$HERE/build/filmdump" "$HERE/tools/filmdump.c" \
    "$F/fos_film.c" "$F/fos_looks.c" "$F/fos_dev.c" -lm 2> /dev/null
# the grain calibrated against film scans (grain, grain_*) is carried over from the films.json before
PREV="$HERE/build/films.before-update.json"
rm -f "$PREV"; [ -f "$HERE/data/films.json" ] && cp "$HERE/data/films.json" "$PREV"
"$HERE/build/filmdump" "$F/sim/out/FOSFILMS.BIN" > "$HERE/data/films.json"
# what the camera's table does not carry (softness, edge effect), from films.py; the grain from before
PY="$HERE/../desktop/.venv/bin/python"; [ -x "$PY" ] || PY=python3
PYTHONDONTWRITEBYTECODE=1 "$PY" -B "$HERE/tools/film_extras.py" "$M" "$HERE/data/films.json" "$PREV"
rm -f "$HERE"/data/tables/LOOK*.LUT
cp "$F"/sim/out/tables/LOOK*.LUT "$F/sim/out/tables/TABLES.txt" "$HERE/data/tables/"
# TABLES.txt's notes point at M-Film's own files (THIRD_PARTY, SPEKTRAFILM_CHANGELOG.txt); here they are
# summed up and linked in TABLES-NOTICE.txt, which is checked by hand against a new M-Film
sed -i -e 's/THIRD_PARTY says what was changed\./TABLES-NOTICE.txt says what was changed./' \
    -e 's/rendered and changed by M-Film (SPEKTRAFILM_CHANGELOG.txt)\./rendered and changed by M-Film (TABLES-NOTICE.txt)./' \
    -e "s/^# \"look\": mixed from M-Film's own film model\.\$/# \"look\": mixed from M-Film's own film model, part of M-Film and under the GNU GPL (TABLES-NOTICE.txt)./" \
    "$HERE/data/tables/TABLES.txt"
# the films whose tones come from the makers' own curves of the film and the paper (print_curves.json)
PYTHONDONTWRITEBYTECODE=1 "$PY" -B "$HERE/tools/print_table.py" --all
echo "films and tables of M-Film $VERSION in $HERE/data (both apps)"
