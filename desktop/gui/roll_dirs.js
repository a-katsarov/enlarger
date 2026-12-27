// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// A roll's folder in the photos folder, as develop.py names it (develop.roll_dir, ROLL_DIR_NAME): NNN-YYYY-MM-DD,
// or -2, -3 ... after it for a second roll of the same number and day (the camera counts from 001 again on a new
// card). For main.js, which takes a roll off the computer only when its folder is one of these, right inside the
// photos folder, or a folder of its prints in one (print_dirs.js); tested in tests/roll_dirs.test.js.
const fs = require('fs');
const path = require('path');
const { parsePrintDir } = require('./print_dirs');

const ROLL_DIR = /^\d{3}-\d{4}-\d{2}-\d{2}(?:-(?:[2-9]|[1-9]\d+))?$/;

const isRollDir = (name) => ROLL_DIR.test(String(name || ''));

// what trash-roll moves to the trash: the roll's folder (what 'all') or its RAW copies (what 'raw'); for a folder of
// its prints in it (a version of a roll with only its prints), that folder ('all'). null when dir is neither a roll's
// folder right inside out nor a folder of prints in one
function trashTarget(dir, out, what) {
  if (!dir || !out) return null;
  const d = path.resolve(String(dir)), o = path.resolve(String(out)), up = path.dirname(d);
  if (up === o && isRollDir(path.basename(d))) return what === 'raw' ? path.join(d, 'RAW') : d;
  if (what === 'all' && path.dirname(up) === o && isRollDir(path.basename(up))
    && parsePrintDir(path.basename(up), path.basename(d))) return d;
  return null;
}

// the prints right in a roll's folder, for one whose other versions are in folders beside them and stay (what
// 'prints'): names is what the folder holds
const flatPrints = (names) => names.filter((n) => /\.jpe?g$/i.test(n));

// a roll taken off the computer: only its RAW copies (RAW/) or its whole folder, into the desktop's trash (trash, a
// promise), never deleted outright; only a roll folder (NNN-YYYY-MM-DD) right inside the prints' folder. Of a roll with
// only its prints, one version: its folder in the roll's, or the prints right in the roll's ('prints')
async function trashRoll({ dir, out, what }, trash) {
  const target = trashTarget(dir, out, what === 'prints' ? 'all' : what);
  if (!target) return { error: 'bad_request' };
  if (!fs.existsSync(target)) return { error: 'not_found' };
  try {
    const gone = what === 'prints' ? flatPrints(fs.readdirSync(target)).map((n) => path.join(target, n)) : [target];
    for (const p of gone) await trash(p);
  } catch (e) { return { error: 'trash_failed', detail: String(e) }; }
  const roll = path.dirname(target);
  if (roll !== path.resolve(String(out))) await trashEmpty(roll, trash);
  return { ok: true };
}

// a roll's folder after a version of its prints went from it: when that was the last one the folder goes too, and with it
// the one contact sheet of prints in several folders (develop.contact_sheet_path), if that alone is left
async function trashEmpty(roll, trash) {
  try {
    const sheet = `${path.basename(roll)}-contact.jpg`, left = fs.readdirSync(roll, { withFileTypes: true });
    if (left.length === 1 && left[0].name === sheet && left[0].isFile()) await trash(path.join(roll, sheet));
    fs.rmdirSync(roll);                     // takes only an empty one
  } catch { /* not empty: it stays */ }
}

module.exports = { ROLL_DIR, isRollDir, trashTarget, flatPrints, trashRoll };
