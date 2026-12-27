// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// gui/print_dirs.js: the folders of a roll's prints, on the cases develop.py's and the phone's tests share
// (print_dirs.json).
//
//   node --test desktop/tests/
const test = require('node:test');
const assert = require('node:assert');
const { printTag, printDirName, parsePrintDir, planPrints } = require('../gui/print_dirs');
const CASES = require('./print_dirs.json');

const ROLL = '001-2026-12-05';

test('the tag of a film and of an own profile', () => {
  for (const c of CASES.tags) assert.strictEqual(printTag(c.film, c.profile, c.paper, c.filter), c.tag);
});

test("the names of the prints' folders", () => {
  for (const c of CASES.names) {
    assert.deepStrictEqual(parsePrintDir(c.roll, c.name), c.tag ? { tag: c.tag, k: c.k } : null, c.name);
    if (c.tag) assert.strictEqual(printDirName(c.roll, c.tag, c.k), c.name);
  }
});

for (const c of CASES.plans) {
  test(`where the prints go: ${c.about}`, () => {
    const versions = c.versions.map((v) => ({ ...v, ...(v.dir ? parsePrintDir(ROLL, v.dir) : { k: 0 }) }));
    for (const mode of ['skip', 'new', 'replace']) {
      assert.deepStrictEqual(planPrints(ROLL, c.tag, versions, c.frames, mode, !!c.any_film), c[mode], mode);
    }
  });
}
