// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// Own profiles in the main process (gui/profiles.js): what is kept of what the page sends, the options develop.py and
// gui_api.py preview get for a profile, and the LUTs of the version before moved into profiles.
//
//   node --test desktop/tests/
const test = require('node:test');
const assert = require('node:assert');
const prof = require('../gui/profiles');

const ID = 'a'.repeat(16), LUT = 'b'.repeat(16);
const newId = () => 'c'.repeat(16);
const lutPath = (id) => `/data/luts/${id}.cube`;
const KEPT = { id: ID, name: 'Warm Portra', base: 'portra400', iso: 320, colors: null, grainSize: 1.5, grainAmount: 1, halation: 0.5,
  softness: 1, kelvin: null, noGrain: false, lut: { id: LUT, name: 'warm', input: 'slog3sg3' }, updated: 1 };

test('a profile as the page sent it is kept clean', () => {
  const p = prof.cleanProfile({ name: '  Топъл Portra ', base: 'portra400', iso: '320', grainSize: 1.234, kelvin: '4300',
    colors: { bg: '#e9b949', ink: '#1a1410', band: '#c8102e', bandInk: '#fff4e8' }, noGrain: 1, lut: { id: 'x' } }, null, { newId, now: 7 });
  assert.deepStrictEqual(p, { id: newId(), name: 'Топъл Portra', base: 'portra400', updated: 7, iso: 320,
    colors: { bg: '#E9B949', ink: '#1A1410', band: '#C8102E', bandInk: '#FFF4E8' }, grainSize: 1.23, grainAmount: 1, halation: 1,
    softness: 1, kelvin: 4300, noGrain: true, lut: null });
  // a change keeps the profile's id and its .cube; what the page says of the .cube is not taken
  const q = prof.cleanProfile({ ...KEPT, name: 'Other', id: 'z' }, KEPT, { newId });
  assert.strictEqual(q.id, ID);
  assert.deepStrictEqual(q.lut, KEPT.lut);
  // a colour that is not one, an ISO out of reason: none
  const r = prof.cleanProfile({ name: 'x', base: 'hp5', iso: -3, colors: { bg: 'red' } }, null, { newId });
  assert.strictEqual(r.iso, null);
  assert.strictEqual(r.colors, null);
});

test('a profile that cannot be is refused', () => {
  assert.deepStrictEqual(prof.cleanProfile({ base: 'hp5' }, null, { newId }), { error: 'no_name' });
  assert.strictEqual(prof.cleanProfile({ base: 'hp5' }, null, { newId, draft: true }).name, '');
  assert.deepStrictEqual(prof.cleanProfile({ name: 'x', base: '../x y' }, null, { newId }), { error: 'bad_film' });
  assert.deepStrictEqual(prof.cleanProfile({ name: 'x', base: 'hp5', grainSize: 5 }, null, { newId }), { error: 'bad_profile', detail: 'grainSize' });
  assert.deepStrictEqual(prof.cleanProfile({ name: 'x', base: 'hp5', halation: -0.1 }, null, { newId }), { error: 'bad_profile', detail: 'halation' });
  assert.deepStrictEqual(prof.cleanProfile({ name: 'x', base: 'hp5', kelvin: 1500 }, null, { newId }), { error: 'bad_profile', detail: 'kelvin' });
  assert.strictEqual(prof.cleanProfile({ name: 'x', base: 'hp5', grainAmount: 0 }, null, { newId }).grainAmount, 0);
});

test('the profiles a hand-edited settings file broke are left out', () => {
  const list = [KEPT, { ...KEPT, id: 'short' }, { ...KEPT, id: 'd'.repeat(16), lut: { id: LUT, input: 'nope' } }, { ...KEPT, id: 'e'.repeat(16), name: '' }, null];
  assert.deepStrictEqual(prof.validProfiles(list).map((p) => p.id), [ID]);
  assert.deepStrictEqual(prof.validProfiles(undefined), []);
});

test('develop.py gets the base and what the profile changes', () => {
  assert.deepStrictEqual(prof.filmArgs(null, [KEPT], lutPath), []);
  assert.deepStrictEqual(prof.filmArgs('hp5', [KEPT], lutPath), ['--film', 'hp5']);
  assert.deepStrictEqual(prof.filmArgs('custom:' + ID, [KEPT], lutPath), ['--film', 'portra400', '--lut', lutPath(LUT), '--lut-input',
    'slog3sg3', '--grain-size', '1.5', '--halation', '0.5', '--profile-name=Warm Portra']);
  assert.strictEqual(prof.filmArgs('custom:' + 'f'.repeat(16), [KEPT], lutPath), null);
  // on another paper: after an @, with the film or without one
  assert.deepStrictEqual(prof.filmArgs('hp5@kodak-ektalure', [KEPT], lutPath), ['--film', 'hp5', '--paper', 'kodak-ektalure']);
  assert.deepStrictEqual(prof.filmArgs('@kodak-ektalure', [KEPT], lutPath), ['--paper', 'kodak-ektalure']);
  const onPaper = prof.filmArgs('custom:' + ID + '@kodak-endura-premier', [KEPT], lutPath);
  assert.deepStrictEqual(onPaper.filter((a) => a !== '--paper' && a !== 'kodak-endura-premier'), prof.filmArgs('custom:' + ID, [KEPT], lutPath));
  assert.strictEqual(onPaper[onPaper.indexOf('--paper') + 1], 'kodak-endura-premier');
  assert.strictEqual(prof.filmArgs('custom:' + 'f'.repeat(16) + '@kodak-ektalure', [KEPT], lutPath), null);
  assert.strictEqual(prof.filmArgs('hp5@--out=/x', [KEPT], lutPath), null);
  assert.strictEqual(prof.profileOf('custom:' + ID + '@kodak-ektalure', [KEPT]), KEPT);
  const bare = { ...KEPT, lut: null, grainSize: 1, halation: 1, kelvin: 3200, noGrain: true, name: '-x' };
  assert.deepStrictEqual(prof.filmArgs('custom:' + ID, [bare], lutPath), ['--film', 'portra400', '--kelvin', '3200', '--no-grain', '--profile-name=-x']);
});

test('through a filter: after a ~, before the paper', () => {
  assert.deepStrictEqual(prof.splitLook('hp5~25@kodak-azo'), { film: 'hp5', filter: '25', paper: 'kodak-azo' });
  assert.deepStrictEqual(prof.splitLook('~collodion'), { film: '', filter: 'collodion', paper: '' });
  assert.deepStrictEqual(prof.splitLook(null), { film: '', filter: '', paper: '' });
  assert.deepStrictEqual(prof.filmArgs('hp5~25@kodak-azo', [KEPT], lutPath), ['--film', 'hp5', '--filter', '25', '--paper', 'kodak-azo']);
  assert.deepStrictEqual(prof.filmArgs('~25', [KEPT], lutPath), ['--filter', '25']);
  assert.strictEqual(prof.profileOf('custom:' + ID + '~25', [KEPT]), KEPT);
  assert.strictEqual(prof.filmArgs('hp5~--out=/x', [KEPT], lutPath), null);
  assert.deepStrictEqual(prof.previewArgs({ film: 'hp5~collodion' }, [KEPT], lutPath), ['--film', 'hp5', '--filter', 'collodion']);
  // a frame's own, as develop.py --frame-look takes it
  assert.strictEqual(prof.lookArg({ filter: '25', paper: 'kodak-azo' }), '25:kodak-azo');
  assert.strictEqual(prof.lookArg({ filter: '', paper: '' }), ':');
  assert.strictEqual(prof.lookArg({ filter: '25', paper: '--x y' }), null);
});

test('the preview: a film, a profile kept, one being made, a roll loaded by hand', () => {
  assert.deepStrictEqual(prof.previewArgs({ film: 'hp5' }, [KEPT], lutPath), ['--film', 'hp5']);
  assert.deepStrictEqual(prof.previewArgs({ film: 'hp5', filmWb: true }, [KEPT], lutPath), ['--film', 'hp5', '--film-wb']);
  assert.deepStrictEqual(prof.previewArgs({ film: 'hp5@kodak-azo' }, [KEPT], lutPath), ['--film', 'hp5', '--paper', 'kodak-azo']);
  // to be looked at over the whole window: made large
  assert.deepStrictEqual(prof.previewArgs({ film: 'hp5@kodak-azo', filmWb: true, large: true }, [KEPT], lutPath),
    ['--film', 'hp5', '--paper', 'kodak-azo', '--film-wb', '--large']);
  // the day for the frame's corner; none, or not one: without it
  assert.deepStrictEqual(prof.previewArgs({ film: 'hp5', date: '2026-12-06', large: true }, [KEPT], lutPath), ['--film', 'hp5', '--date', '2026-12-06', '--large']);
  // as the log has it, read as the core reads it for the print (2026-1-6: the first ten letters of a day it does not read)
  for (const date of ['2026:12:06', '2026/12/06', '2026-13-45']) assert.deepStrictEqual(prof.previewArgs({ film: 'hp5', date }, [KEPT], lutPath), ['--film', 'hp5', '--date', date]);
  for (const date of ['', undefined, '--out', '2026-1-6 1', '--out=/a/b']) assert.deepStrictEqual(prof.previewArgs({ film: 'hp5', date }, [KEPT], lutPath), ['--film', 'hp5']);
  assert.deepStrictEqual(prof.previewArgs({ film: 'custom:' + ID }, [KEPT], lutPath).slice(0, 6),
    ['--film', 'portra400', '--lut', lutPath(LUT), '--lut-input', 'slog3sg3']);
  assert.ok(!prof.previewArgs({ film: 'custom:' + ID }, [KEPT], lutPath).some((a) => a.startsWith('--profile-name')));
  assert.strictEqual(prof.previewArgs({ film: 'custom:' + 'f'.repeat(16) }, [KEPT], lutPath), null);
  // being made: the .cube chosen is read where it is
  assert.deepStrictEqual(prof.previewArgs({ film: 'hp5', profile: { base: 'hp5', lutFile: '/home/me/a.cube', lutInput: 'logc3', softness: 2 } }, [], lutPath),
    ['--film', 'hp5', '--lut', '/home/me/a.cube', '--lut-input', 'logc3', '--softness', '2']);
  // being changed: its own .cube, read as another input; or without it
  assert.deepStrictEqual(prof.previewArgs({ profile: { ...KEPT, lut: undefined, lutInput: 'rec709' } }, [KEPT], lutPath).slice(0, 6),
    ['--film', 'portra400', '--lut', lutPath(LUT), '--lut-input', 'rec709']);
  assert.ok(!prof.previewArgs({ profile: { ...KEPT, dropLut: true } }, [KEPT], lutPath).includes('--lut'));
  assert.strictEqual(prof.previewArgs({ profile: { base: '' } }, [], lutPath), null);
});

test('the LUTs of the version before become profiles on their film', () => {
  const luts = [{ id: LUT, name: 'warm', film: 'portra400', input: 'logc3', size: 33, title: 'Warm' },
    { id: 'd'.repeat(16), name: 'gone', film: 'hp5', input: 'srgb' },       // its file is gone
    { id: ID, name: 'had', film: 'hp5', input: 'srgb' },                    // moved already
    { id: 'e'.repeat(16), film: 'hp5', input: 'nope' }];
  const moved = prof.lutsToProfiles(luts, [KEPT], (id) => id !== 'd'.repeat(16), 9);
  assert.deepStrictEqual(moved, [{ id: LUT, name: 'warm', base: 'portra400', iso: null, colors: null,
    lut: { id: LUT, name: 'warm', input: 'logc3', size: 33, title: 'Warm' }, grainSize: 1, grainAmount: 1, halation: 1, softness: 1,
    kelvin: null, noGrain: false, updated: 9 }]);
  assert.deepStrictEqual(prof.validProfiles(moved).length, 1);
  assert.deepStrictEqual(prof.lutsToProfiles(undefined, [], () => true), []);
});
