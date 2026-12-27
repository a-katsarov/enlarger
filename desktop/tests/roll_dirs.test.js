// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// gui/roll_dirs.js: which folders "Delete from the computer" (main.js trash-roll) may move to the trash.
//
//   node --test desktop/tests/
const test = require('node:test');
const assert = require('node:assert');
const path = require('path');
const fs = require('fs');
const os = require('os');
const { isRollDir, trashTarget, flatPrints, trashRoll } = require('../gui/roll_dirs');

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

// ---- the whole of it, on a folder of its own; the trash is a folder beside it
async function inFolder(files, fn) {
  const top = fs.mkdtempSync(path.join(os.tmpdir(), 'enlarger-trash-')), out = path.join(top, 'M-Film'), bin = path.join(top, 'trash');
  try {
    fs.mkdirSync(bin);
    for (const f of files) { fs.mkdirSync(path.dirname(path.join(out, f)), { recursive: true }); fs.writeFileSync(path.join(out, f), 'x'); }
    const gone = [];
    const trash = async (p) => { gone.push(path.relative(out, p)); fs.renameSync(p, path.join(bin, String(gone.length))); };
    const left = () => fs.readdirSync(out, { recursive: true }).map(String).sort();
    await fn({ out, gone, left, take: (dir, what) => trashRoll({ dir: path.join(out, dir), out, what }, trash) });
  } finally { fs.rmSync(top, { recursive: true, force: true }); }
}
const R = '009-2026-12-27', SHEET = `${R}/${R}-contact.jpg`;

test('with the last version of its prints the roll\'s folder goes, and the contact sheet of them all with it', () => inFolder(
  [`${R}/${R}-hp5/IMG_1.jpg`, `${R}/${R}-hp5__f25/IMG_2.jpg`, SHEET], async ({ gone, left, take }) => {
    assert.deepStrictEqual(await take(`${R}/${R}-hp5`, 'all'), { ok: true });
    assert.deepStrictEqual(left(), [R, `${R}/${R}-contact.jpg`, `${R}/${R}-hp5__f25`, `${R}/${R}-hp5__f25/IMG_2.jpg`]);    // another version is there: so is the sheet
    assert.deepStrictEqual(await take(`${R}/${R}-hp5__f25`, 'all'), { ok: true });
    assert.deepStrictEqual([gone, left()], [[`${R}/${R}-hp5`, `${R}/${R}-hp5__f25`, SHEET], []]);
  }));

test('anything else in the folder, and nothing of it goes with the last version', async () => {
  for (const other of [`${R}/IMG_9.jpg`, `${R}/notes.txt`, `${R}/RAW/IMG_1.CR2`, `${R}/008-2026-12-27-contact.jpg`, `${R}/${R}-contact.jpg.bak`, `${R}/${R}-hp5-contact.jpg`]) {
    await inFolder([`${R}/${R}-hp5/IMG_1.jpg`, SHEET, other], async ({ gone, take, out }) => {
      assert.deepStrictEqual(await take(`${R}/${R}-hp5`, 'all'), { ok: true });
      assert.deepStrictEqual(gone, [`${R}/${R}-hp5`], other);
      assert.ok(fs.existsSync(path.join(out, SHEET)) && fs.existsSync(path.join(out, other)), other);
    });
  }
  // a folder by the sheet's name is not our sheet; another file alone is not either
  await inFolder([`${R}/${R}-hp5/IMG_1.jpg`, `${SHEET}/x`], async ({ gone, take }) => { await take(`${R}/${R}-hp5`, 'all'); assert.deepStrictEqual(gone, [`${R}/${R}-hp5`]); });
  await inFolder([`${R}/${R}-hp5/IMG_1.jpg`, `${R}/IMG_9.jpg`], async ({ gone, take }) => { await take(`${R}/${R}-hp5`, 'all'); assert.deepStrictEqual(gone, [`${R}/${R}-hp5`]); });
});

test('the whole roll, its RAW copies, the prints right in its folder, and what is refused', () => inFolder(
  [`${R}/${R}-hp5/IMG_1.jpg`, `${R}/IMG_1.jpg`, `${R}/RAW/IMG_1.CR2`, '010-2026-12-27/IMG_1.jpg'], async ({ gone, take }) => {
    assert.deepStrictEqual(await take(R, 'raw'), { ok: true });
    assert.deepStrictEqual(await take(R, 'prints'), { ok: true });
    assert.deepStrictEqual(gone, [`${R}/RAW`, `${R}/IMG_1.jpg`]);
    assert.deepStrictEqual(await take(R, 'raw'), { error: 'not_found' });
    assert.deepStrictEqual(await take('..', 'all'), { error: 'bad_request' });
    assert.deepStrictEqual(await take(R, 'all'), { ok: true });
    assert.deepStrictEqual(gone.slice(2), [R]);
  }));
