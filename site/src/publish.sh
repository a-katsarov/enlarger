#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Prepares the built site for the branch "site": checks site/public, puts it in a temporary repository as one commit and
# prints the command that would push it. It never pushes, and knows no other branch.
#
#   site/src/publish.sh            check, prepare, print the command
#   site/src/publish.sh --check    only check
set -euo pipefail

BRANCH=site
MAIL=enlarger@katsarov.org
SRC=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
PUB=$SRC/../public
stop() { echo "publish.sh: $*" >&2; exit 1; }

only_check=
for a in "$@"; do
  case $a in
    --check) only_check=1 ;;
    "$BRANCH") ;;
    *) stop "'$a': only the branch \"$BRANCH\" can be prepared" ;;
  esac
done

[ -f "$PUB/index.html" ] || stop "there is no built site: run build.py"
[ ! -e "$SRC/../.stage" ] && [ ! -e "$SRC/../.new" ] || stop "a build is not finished: run build.py"

python3 - "$SRC" "$PUB" "$MAIL" <<'PY' || stop "not ready to publish"
import json, re, sys
from pathlib import Path
src, pub, mail = Path(sys.argv[1]), Path(sys.argv[2]).resolve(), sys.argv[3]
bad = []
films = json.load(open(src / "data.json"))["films"].values()
langs = [p for p in src.iterdir() if (p / "strings.json").exists()]
want = len(langs) * (len(films) + sum(f["measured"] for f in films) + 1 + sum(p.suffix == ".html" and p.name != "films.html" for p in langs[0].iterdir()))
pages = list(pub.rglob("*.html"))
if len(pages) != want:
    bad.append(f"{len(pages)} pages instead of {want}")
for p in pub.rglob("*"):
    if p.is_symlink() or p.is_file() and p.suffix not in {".html", ".css", ".js", ".txt", ".svg", ".webp", ".jpg", ".woff2", ".ttf"} and p.name != ".nojekyll":
        bad.append(f"{p.relative_to(pub)}: this does not belong here")
if any("other" not in x for f in films for x in f.get("samples", ())):
    bad.append("data.json was made by an earlier collect.py, which checked less: run it again")
people = json.load(open(src / "contributors.json"))
for x in people:
    if re.search(r"\btest|example\.(org|com)|\bdummy", f"{x.get('name')} {x.get('link')}", re.I):
        bad.append(f"contributors.json: {x.get('name')!r} looks like a test")
for p in pub.rglob("*"):
    if not p.is_file():
        continue
    raw = p.read_bytes()
    if p.suffix in {".html", ".css", ".js", ".svg", ".txt"}:
        t = raw.decode()
        for m in set(re.findall(r"[\w.+-]+@[\w-]+(?:\.[\w-]+)+", t)) - {mail}:
            if p.name != "OFL.txt":                    # the font licence names its authors
                bad.append(f"{p.relative_to(pub)}: the address {m}")
        for m in re.findall(r"/home/\w+|/Users/\w+|file://|[A-Z]:\\\w+|127\.0\.0\.1|localhost", t):
            bad.append(f"{p.relative_to(pub)}: the local path {m}")
        if p.suffix == ".html":
            for u in re.findall(r'(?:src|href)="([^"#?]+)', t):
                if not re.match(r"[a-z]+:", u) and not (p.parent / u).resolve().exists():
                    bad.append(f"{p.relative_to(pub)}: {u} is missing")
    elif re.search(rb"/home/|Exif\0|http://ns\.adobe", raw):
        bad.append(f"{p.relative_to(pub)}: metadata in a picture")
print("\n".join(bad[:30]) or f"{len(pages)} pages, {sum(p.is_file() for p in pub.rglob('*'))} files, {sum(p.stat().st_size for p in pub.rglob('*') if p.is_file()) / 1e6:.1f} MB: complete")
sys.exit(bool(bad))
PY
[ -z "$only_check" ] || exit 0

url=$(git -C "$SRC" remote get-url origin)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/enlarger-site.XXXXXX")
cp -R "$PUB/." "$tmp/"
git -C "$tmp" init -q -b "$BRANCH"
git -C "$tmp" add -A -f
GIT_AUTHOR_NAME="Anton Katsarov" GIT_AUTHOR_EMAIL=anton@katsarov.org GIT_COMMITTER_NAME="Anton Katsarov" GIT_COMMITTER_EMAIL=anton@katsarov.org \
  git -C "$tmp" -c core.hooksPath=/dev/null -c commit.gpgsign=false commit -q -m "The Enlarger website"
echo
echo "Ready in $tmp. Nothing is pushed. To replace the branch \"$BRANCH\", run:"
echo
echo "  git -C $tmp push --force $url $BRANCH:refs/heads/$BRANCH"
echo
