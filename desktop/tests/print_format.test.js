// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// gui/print_format.js: the print's format and size in the caption under the easel.
//
//   node --test desktop/tests/
const test = require('node:test');
const assert = require('node:assert');
const { printSize, printRatio, printLabel } = require('../gui/print_format');

test('the size as it will come out: the whole frame, with the film border, at half size', () => {
  const f = [5184, 3456, 70];
  assert.deepEqual(printSize(f), [5184, 3456]);
  assert.deepEqual(printSize(f, { half: true }), [2592, 1728]);
  assert.deepEqual(printSize(f, { border: true }), [5324, 3596]);
  assert.deepEqual(printSize(f, { half: true, border: true }), [2662, 1798]);   // the core's develop gave the same
  // an odd side halved: rounded up, as the core bins 2 x 2
  assert.deepEqual(printSize([5975, 3983, 81], { half: true }), [2988, 1992]);
});

test('an upright frame stays upright: W × H with H the longer', () => {
  assert.deepEqual(printSize([3456, 5184, 70], { half: true }), [1728, 2592]);
  assert.equal(printRatio(1728, 2592), '3:2');
  assert.equal(printRatio(3456, 5184), printRatio(5184, 3456));
});

test('until the size is known there is none', () => {
  for (const f of [null, undefined, [], [0, 3456, 70], [5184]]) assert.equal(printSize(f), null);
  assert.equal(printRatio(0, 0), '');
});

test('the format: the reduced ratio when small, else a common one within 1 %, else the decimal', () => {
  assert.equal(printRatio(5184, 3456), '3:2');
  assert.equal(printRatio(5472, 3648), '3:2');
  assert.equal(printRatio(4736, 3552), '4:3');
  assert.equal(printRatio(5184, 3888), '4:3');
  assert.equal(printRatio(1920, 1080), '16:9');
  assert.equal(printRatio(4000, 4000), '1:1');
  assert.equal(printRatio(5000, 4000), '5:4');
  assert.equal(printRatio(3500, 2500), '7:5');
  // large reduced numbers: the common ratio they are close to
  assert.equal(printRatio(5976, 3992), '3:2');       // 747:499
  assert.equal(printRatio(6048, 4024), '3:2');       // 756:503
  assert.equal(printRatio(6500, 2400), '65:24');     // a panorama (XPan)
  assert.equal(printRatio(6490, 2400), '65:24');
  assert.equal(printRatio(4667, 4000), '7:6');
  // more than 1 % from any: the decimal, in the language's sign
  assert.equal(printRatio(5324, 3596), '1.48:1');    // the 650D's frame with its film border
  assert.equal(printRatio(5324, 3596, ','), '1,48:1');
  assert.equal(printRatio(2662, 1798), '1.48:1');
});

test("the caption: the frame's own format, the whole file's size (with the border too)", () => {
  const f = [5472, 3648, 74];
  assert.deepEqual(printLabel(f), { format: '3:2', size: '5472 × 3648' });
  assert.deepEqual(printLabel(f, { border: true }), { format: '3:2', size: '5620 × 3796' });
  assert.deepEqual(printLabel(f, { border: true, half: true }), { format: '3:2', size: '2810 × 1898' });
  assert.deepEqual(printLabel([3456, 5184, 70], { border: true, half: true }, ','), { format: '3:2', size: '1798 × 2662' });
  assert.deepEqual(printLabel([5976, 3992, 81], {}, ','), { format: '3:2', size: '5976 × 3992' });
  assert.equal(printLabel(null, { border: true }), null);
  // a print without its RAW: its JPEG's size, no border of its own to leave out
  assert.deepEqual(printLabel([2592, 1728]), { format: '3:2', size: '2592 × 1728' });
});
