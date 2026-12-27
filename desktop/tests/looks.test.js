// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// gui/looks.js: the choice of a filter and a paper, for the whole roll or frame by frame, and what of it is kept
// between two openings of the window.
//
//   node --test desktop/tests/
const test = require('node:test');
const assert = require('node:assert');
const { newLooks, chosenLook, setLook, applyLook, undoLook, lookTargets, looksKept, looksText, readLooks, LOOKS_MAX } = require('../gui/looks');

const look = (c, n) => { const l = chosenLook(c, n); return `${l.filter}:${l.paper}`; };
const frames = (own = {}, roll = {}) => Object.assign(newLooks(), { mode: 'frame', roll: { filter: '', paper: '', ...roll }, own });

test('the whole roll has one choice', () => {
  const c = newLooks();
  setLook(c, 'filter', '25', ['A']);
  assert.deepStrictEqual([look(c, 'A'), look(c, 'B'), c.own], ['25:', '25:', {}]);
});

test("a frame follows the roll but in what is its own, and what is the roll's again is not kept", () => {
  const c = frames({}, { filter: '8' });
  setLook(c, 'paper', 'kodak-azo', ['A']);
  setLook(c, 'filter', '25', ['B']);
  assert.deepStrictEqual([look(c, 'A'), look(c, 'B'), look(c, 'C'), look(c)], ['8:kodak-azo', '25:', '8:', '8:']);
  setLook(c, 'filter', '', ['A']);                       // no filter is a choice too, under a roll that has one
  assert.deepStrictEqual(c.own.A, { paper: 'kodak-azo', filter: '' });
  setLook(c, 'filter', '8', ['A', 'B']);
  assert.deepStrictEqual(c.own, { A: { paper: 'kodak-azo' } });
  setLook(c, 'paper', '', ['A']);
  assert.deepStrictEqual(c.own, {});
});

test('from frame by frame to the whole roll and back: nothing is lost', () => {
  const c = frames({ A: { filter: '25' }, B: { paper: 'kodak-azo' } });
  assert.strictEqual(looksKept(c), 0);
  c.mode = 'roll';
  assert.deepStrictEqual([look(c, 'A'), looksKept(c)], [':', 2]);
  setLook(c, 'filter', '8', ['A']);
  c.mode = 'frame';
  assert.deepStrictEqual([look(c, 'A'), look(c, 'B'), look(c, 'C')], ['25:', '8:kodak-azo', '8:']);
});

test("a frame's look for the whole roll, and back until another change", () => {
  const c = frames({ A: { filter: '25' }, B: { filter: '8', paper: 'kodak-azo' } }, { paper: 'kodak-ektalure' });
  c.group = new Set(['A', 'B']);
  const was = [look(c, 'A'), look(c, 'B'), look(c, 'C')];
  applyLook(c, 'A');
  assert.deepStrictEqual([look(c, 'A'), look(c, 'B'), look(c, 'C'), c.own, c.group.size], ['25:kodak-ektalure', '25:kodak-ektalure', '25:kodak-ektalure', {}, 0]);
  undoLook(c);
  assert.deepStrictEqual([look(c, 'A'), look(c, 'B'), look(c, 'C')], was);
  undoLook(c);                                           // once
  assert.deepStrictEqual(look(c, 'A'), was[0]);
  applyLook(c, 'A');
  setLook(c, 'filter', '47', ['C']);
  assert.strictEqual(c.undo, null);
});

test('a choice is for the frames chosen together, else for the one on the easel', () => {
  const c = frames();
  assert.deepStrictEqual(lookTargets(c, 'A'), ['A']);
  c.group = new Set(['B', 'C']);
  assert.deepStrictEqual(lookTargets(c, 'A'), ['B', 'C']);
});

test('kept between two openings: the choices, not the frames chosen together nor the way back', () => {
  const c = frames({ A: { filter: '25' } }, { paper: 'kodak-azo' });
  c.group = new Set(['A', 'B']);
  c.at = 5;
  c.out = ['C'];
  applyLook(c, 'A');
  setLook(c, 'filter', '', ['B']);
  const back = readLooks(looksText({ one: c, plain: newLooks() }));
  assert.deepStrictEqual(back, { one: { ...newLooks(), at: 5, mode: 'frame', roll: { filter: '25', paper: 'kodak-azo' }, own: { B: { filter: '' } }, out: ['C'] } });
});

test('the rolls last changed are kept, and what cannot be read is left out', () => {
  const many = Object.fromEntries(Array.from({ length: LOOKS_MAX + 5 }, (_, i) => [`r${i}`, Object.assign(newLooks(), { at: i, roll: { filter: '8', paper: '' } })]));
  const kept = Object.keys(readLooks(looksText(many)));
  assert.deepStrictEqual([kept.length, kept.includes('r0'), kept.includes(`r${LOOKS_MAX + 4}`)], [LOOKS_MAX, false, true]);
  for (const bad of [null, '', 'x{', '[]', '7', 'null']) assert.deepStrictEqual(readLooks(bad), {}, String(bad));
  assert.deepStrictEqual(readLooks('{"a": null, "b": {"mode": "x", "roll": {"filter": 7}, "own": {"A": {"filter": 3}, "B": {"paper": "p"}, "C": null}, "out": [1, "D"]}}'),
    { a: { ...newLooks(), at: 0 }, b: { ...newLooks(), at: 0, own: { B: { paper: 'p' } }, out: ['D'] } });
});
