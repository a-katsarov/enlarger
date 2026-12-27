// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The folders of a roll's prints, as develop.py makes them (develop.print_tag, plan_prints): one for each time the
// roll was developed, named after the roll and the film, NNN-YYYY-MM-DD-portra400 (through a filter: -hp5__f25; on another
// paper than the film's usual one: -portra400_on_kodak_endura_premier), then -2 and on, so neither another film, filter or
// paper nor the same again writes over the prints already there. develop.py decides where a print goes; the page
// needs the same rules to show which frames are developed as the film chosen and where the next ones will go. Loaded
// before app.js (index.html), used by roll_dirs.js too; tested in tests/print_dirs.test.js on the cases of
// tests/print_dirs.json, which develop.py's and the phone's tests share.
//
//   versions: the roll's "prints" in the scan's answer, [{ dir, tag, k, names }], k 0: right in the roll's folder

const PRINT_TAG_MAX = 40;

// paper: the paper chosen (a key of papers.json), '' for the one the film's own table is printed on; filter: a key of
// filters.json, by its number, '' or 'none' for none. The two _ before it come out of no profile's name
function printTag(film, profile = '', paper = '', filter = '') {
  const through = !filter || filter === 'none' ? '' : /^\d+$/.test(filter) ? `__f${filter}` : `__${filter}`;
  const on = through + (paper ? `_on_${paper.replace(/-/g, '_')}` : '');
  if (!profile) return film + on;
  const slug = profile.toLowerCase().replace(/[^\p{L}\p{N}]+/gu, '_').replace(/^_+|_+$/g, '');
  return `${film}_${Array.from(slug).slice(0, PRINT_TAG_MAX).join('').replace(/_+$/, '') || 'own'}${on}`;
}

// the prints of a tag were shot through a filter: another picture, so never the frame's print "as any film"
const throughFilter = (tag) => tag.includes('__');

const printDirName = (rollName, tag, k) => (k <= 1 ? `${rollName}-${tag}` : `${rollName}-${tag}-${k}`);

// { tag, k } of a folder of prints in the roll's folder rollName, or null when name is not one
function parsePrintDir(rollName, name) {
  if (!name.startsWith(`${rollName}-`)) return null;
  const m = /^(?![0-9]+(?:-|$))([\p{L}\p{N}_]+)(?:-([2-9]|[1-9][0-9]+))?$/u.exec(name.slice(rollName.length + 1));
  return m ? { tag: m[1], k: +(m[2] || 1) } : null;
}

// the newest version of the film's (tag) that has the frame's print, or null
function printVersion(versions, tag, name) {
  return versions.reduce((a, v) => (v.tag === tag && v.names.includes(name) && (!a || v.k > a.k) ? v : a), null);
}

// where the print of each frame of names goes (develop.plan_prints): { name: a version's dir, or the name of a folder
// to be made in the roll's }, without the frames that would not be developed
function planPrints(rollName, tag, versions, names, mode = 'skip', anyFilm = false) {
  const mine = versions.filter((v) => v.tag === tag);
  const main = mine.reduce((a, v) => (!a || v.names.length > a.names.length || (v.names.length === a.names.length && v.k > a.k) ? v : a), null);
  const first = main ? main.dir : printDirName(rollName, tag, 1);
  const out = {};
  if (mode === 'new' && names.some((n) => printVersion(mine, tag, n))) {
    const last = mine.reduce((a, v) => (v.k > a.k ? v : a));
    const dst = names.some((n) => last.names.includes(n)) ? printDirName(rollName, tag, last.k + 1) : last.dir;
    for (const n of names) out[n] = dst;
    return out;
  }
  for (const n of names) {
    const v = printVersion(mine, tag, n);
    if (v) { if (mode === 'replace') out[n] = v.dir; }
    else if (!(mode === 'skip' && anyFilm && versions.some((x) => !throughFilter(x.tag) && x.names.includes(n)))) out[n] = first;
  }
  return out;
}

if (typeof module !== 'undefined') module.exports = { printTag, throughFilter, printDirName, parsePrintDir, printVersion, planPrints };
