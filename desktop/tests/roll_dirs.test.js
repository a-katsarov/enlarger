// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// gui/roll_dirs.js: which folders "Delete from the computer" (main.js trash-roll) may move to the trash.
//
//   node --test desktop/tests/
const test = require('node:test');
const assert = require('node:assert');
const path = require('path');
const { isRollDir, trashTarget, flatPrints } = require('../gui/roll_dirs');

const OUT = path.resolve('/home/anna/Photos/M-Film');

test("a roll's folder: NNN-YYYY-MM-DD, and -2 and on for a second roll of a number and day", () => {
  for (const n of ['001-2026-02-10', '001-2026-02-10-2', '001-2026-02-10-9', '001-2026-02-10-10', '999-2025-06-01-37']) assert.ok(isRollDir(n), n);
  for (const n of ['001-2026-02-10-1', '001-2026-02-10-0', '001-2026-02-10-02', '001-2026-02-10-x', '1-2026-02-10',
    '001-2026-2-10', '001-2026-02-10-contact.jpg', '001-2026-02-10 ', '..', '', 'Photos']) assert.ok(!isRollDir(n), n);
});

test('trash-roll takes a roll folder right in the photos folder, with -2 too, and nothing else', () => {
  assert.strictEqual(trashTarget(path.join(OUT, '001-2026-02-10-2'), OUT, 'all'), path.join(OUT, '001-2026-02-10-2'));
  assert.strictEqual(trashTarget(path.join(OUT, '001-2026-02-10-2'), OUT, 'raw'), path.join(OUT, '001-2026-02-10-2', 'RAW'));
  assert.strictEqual(trashTarget(path.join(OUT, '001-2026-02-10'), OUT, 'all'), path.join(OUT, '001-2026-02-10'));
  for (const d of [path.join(OUT, '001-2026-02-10-1'), path.join(OUT, 'x', '001-2026-02-10'), OUT, path.dirname(OUT),
    path.join(OUT, '001-2026-02-10-2', '..', '..'), path.join(OUT, '001-2026-02-10-2', 'RAW'), '', null]) {
    assert.strictEqual(trashTarget(d, OUT, 'all'), null, String(d));
  }
  assert.strictEqual(trashTarget(path.join(OUT, '001-2026-02-10'), '', 'all'), null);
});

test("trash-roll takes one folder of a roll's prints, whole, and nothing else in the roll's folder", () => {
  const roll = path.join(OUT, '001-2026-02-10');
  for (const n of ['001-2026-02-10-hp5', '001-2026-02-10-hp5_мек-2']) assert.strictEqual(trashTarget(path.join(roll, n), OUT, 'all'), path.join(roll, n));
  assert.strictEqual(trashTarget(path.join(roll, '001-2026-02-10-hp5'), OUT, 'raw'), null);
  for (const n of ['RAW', 'x', '002-2026-02-10-hp5', '001-2026-02-10-2', path.join('001-2026-02-10-hp5', '001-2026-02-10-hp5-hp5')]) {
    assert.strictEqual(trashTarget(path.join(roll, n), OUT, 'all'), null, n);
  }
  assert.strictEqual(trashTarget(path.join(OUT, 'x', '001-2026-02-10-hp5'), OUT, 'all'), null);
});

test("the prints right in a roll's folder: its JPEGs, not its folders", () => {
  assert.deepStrictEqual(flatPrints(['IMG_1.jpg', 'IMG_2.JPG', 'RAW', '001-2026-02-10-hp5', '001-2026-02-10-contact.jpg', 'notes.txt']),
    ['IMG_1.jpg', 'IMG_2.JPG', '001-2026-02-10-contact.jpg']);
});
