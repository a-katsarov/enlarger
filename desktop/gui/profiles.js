// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// Own profiles (decided 12.12.2026), the main process's part that needs no Electron (main.js uses it; tested by
// tests/profiles.test.js). A profile is a stock film as its base (films.json is never changed), optionally a .cube
// with its input, the box's colours and an ISO for its label only (the core does not use a film's ISO), and the
// base's grain, halation, softness and white balance changed:
//
//   { id, name, base, iso, colors: { bg, ink, band, bandInk } | null, lut: { id, name, input, size, kind, title } | null,
//     grainSize, grainAmount, halation, softness (x the base's), kelvin (K, null: as the base), noGrain, updated }
//
// Kept in settings.profiles by main alone (profile:save, profile:remove), each .cube copied into the app's data as
// <lut.id>.cube. The page names a profile 'custom:<id>' wherever it names a film; develop.py and gui_api.py preview
// get its base as --film and the rest as their options (profileArgs, develop.add_profile_args).
//
// What a frame is shot through and printed on comes after the film: a filter (core/data/filters.json) after a ~, another
// paper than the film's usual one (core/data/papers.json) after an @: 'hp5~25@kodak-ektalure', 'custom:<id>@kodak-ektalure',
// and '~25' or '@kodak-ektalure' for the roll's own film (splitLook).
'use strict';

const LUT_INPUTS = ['logc3', 'slog3', 'slog3sg3', 'cineon', 'rec709', 'srgb', 'linear'];   // darkroom.LUT_INPUTS
const CUSTOM = 'custom:';
const HEX16 = /^[0-9a-f]{16}$/;
// the scales: the option of develop.py and gui_api.py preview, and the core's range (darkroom.PROFILE_LIMITS)
const PROFILE_SCALES = { grainSize: ['--grain-size', 0.25, 4], grainAmount: ['--grain-amount', 0, 4], halation: ['--halation', 0, 4], softness: ['--softness', 0, 4] };
const KELVIN = [2000, 12000];
const BOX_COLORS = ['bg', 'ink', 'band', 'bandInk'];

// a profile as the page sent it, made safe to keep, or { error, detail } when it cannot be. old: the profile it
// changes (its id and .cube stay); draft: for a preview, a name may still be missing; newId: a new profile's id
function cleanProfile(q, old, { draft = false, newId, now = Date.now() } = {}) {
  q = q || {};
  const p = { id: old ? old.id : newId(), name: String(q.name || '').trim().slice(0, 60), base: String(q.base || ''), updated: now };
  if (!p.name && !draft) return { error: 'no_name' };
  if (!/^[\w.+-]{1,40}$/.test(p.base)) return { error: 'bad_film' };
  const iso = Math.round(+q.iso);
  p.iso = iso >= 1 && iso <= 1e5 ? iso : null;
  const c = q.colors;
  p.colors = c && BOX_COLORS.every((k) => /^#[0-9a-f]{6}$/i.test(String(c[k]))) ? Object.fromEntries(BOX_COLORS.map((k) => [k, c[k].toUpperCase()])) : null;
  for (const [k, [, lo, hi]] of Object.entries(PROFILE_SCALES)) {
    const v = q[k] == null || q[k] === '' ? 1 : +q[k];
    if (!(v >= lo && v <= hi)) return { error: 'bad_profile', detail: k };
    p[k] = Math.round(v * 100) / 100;
  }
  p.kelvin = q.kelvin == null || q.kelvin === '' || q.kelvin === false ? null : Math.round(+q.kelvin);
  if (p.kelvin != null && !(p.kelvin >= KELVIN[0] && p.kelvin <= KELVIN[1])) return { error: 'bad_profile', detail: 'kelvin' };
  p.noGrain = !!q.noGrain;
  p.lut = old && old.lut ? old.lut : null;
  return p;
}

// the profiles kept, each with what it needs: those a hand-edited file broke are left out
function validProfiles(list) {
  return (Array.isArray(list) ? list : []).filter((p) => p && HEX16.test(p.id) && p.name && p.base
    && (!p.lut || (HEX16.test(p.lut.id) && LUT_INPUTS.includes(p.lut.input))));
}

// what a roll is developed as: { film: a stock film's key, 'custom:<id>' or '', filter: a key of filters.json or '',
// paper: a key of papers.json or '' }
function splitLook(key) {
  const [, film, filter, paper] = /^([^~@]*)(?:~([^@]*))?(?:@(.*))?$/s.exec(String(key || ''));
  return { film, filter: filter || '', paper: paper || '' };
}

// a filter and a paper as develop.py takes them for one frame (--frame-look NAME=FILTER:PAPER), or null when one of
// them cannot be a key
const KEY = /^[a-z0-9-]{0,60}$/;
function lookArg({ filter = '', paper = '' } = {}) {
  return KEY.test(filter) && KEY.test(paper) ? `${filter}:${paper}` : null;
}

function profileOf(key, list) {
  const { film } = splitLook(key);
  return film.startsWith(CUSTOM) ? list.find((p) => p.id === film.slice(CUSTOM.length)) || null : null;
}

// develop.py's and gui_api.py preview's options for a profile beyond --film: the .cube (lutFile, read as the
// profile's input) and the base's changes; nothing for what stays the base's
function profileArgs(p, lutFile) {
  const a = [];
  if (lutFile && p.lut) a.push('--lut', lutFile, '--lut-input', p.lut.input);
  for (const [k, [opt]] of Object.entries(PROFILE_SCALES)) if (p[k] != null && +p[k] !== 1) a.push(opt, String(+p[k]));
  if (p.kelvin) a.push('--kelvin', String(p.kelvin));
  if (p.noGrain) a.push('--no-grain');
  return a;
}

// --film and the rest for a film key: a stock film's key as it is, a profile's base and options (name: and its
// name, for the contact sheet), and the filter and the paper after it; [] for none (the roll's own film); null for a
// profile no longer kept or a key that cannot be one
function filmArgs(key, list, lutPath, { name = true } = {}) {
  const { film, filter, paper } = splitLook(key);
  if (!KEY.test(filter) || !KEY.test(paper)) return null;
  const on = [...(filter ? ['--filter', filter] : []), ...(paper ? ['--paper', paper] : [])];
  if (!film) return on;
  if (!film.startsWith(CUSTOM)) return ['--film', film, ...on];
  const p = profileOf(film, list);
  if (!p) return null;
  return ['--film', p.base, ...profileArgs(p, p.lut && lutPath(p.lut.id)), ...on, ...(name ? [`--profile-name=${p.name}`] : [])];
}

// gui_api.py preview's --film and options for a group of the page's: its film or profile, or a profile being made or
// changed (g.profile, not kept yet: its .cube may still be the file chosen, lutFile, read where it is); and the
// film's white balance for a roll loaded by hand (filmWb); date: the day for its corner as the roll's log has
// it, YYYY-MM-DD (or with : or /, as the core reads it for the print), or ''; large: made large, to be looked at over the
// whole window. null when there is nothing to develop it as.
function previewArgs(g, list, lutPath, newId = () => '0'.repeat(16)) {
  let a;
  if (g.profile) {
    const old = g.profile.id ? list.find((p) => p.id === g.profile.id) : null;
    const p = cleanProfile(g.profile, old, { draft: true, newId });
    if (p.error) return null;
    let lut = null, file = null;
    if (g.profile.lutFile) { lut = { input: g.profile.lutInput }; file = String(g.profile.lutFile); }
    else if (old && old.lut && !g.profile.dropLut) { lut = { ...old.lut, input: g.profile.lutInput || old.lut.input }; file = lutPath(old.lut.id); }
    if (lut && !LUT_INPUTS.includes(lut.input)) lut = file = null;
    a = ['--film', p.base, ...profileArgs({ ...p, lut }, file)];
  } else a = filmArgs(g.film, list, lutPath, { name: false });
  if (!a || !a.length) return null;
  return [...a, ...(g.filmWb ? ['--film-wb'] : []), ...(/^\d{4}\D\d\d\D\d\d$/.test(g.date) ? ['--date', g.date] : []), ...(g.large ? ['--large'] : [])];
}

// the LUTs of the version before own profiles (settings.luts: { id, name, film, input, size, title }, a .cube in
// place of a film's colours) as profiles on their film, so none is lost: same id, the LUT's name, its file kept.
// have: the profiles there already; exists(id): whether its .cube is still there
function lutsToProfiles(luts, have, exists, now = Date.now()) {
  return (Array.isArray(luts) ? luts : []).filter((l) => l && HEX16.test(l.id) && l.film && LUT_INPUTS.includes(l.input)
    && exists(l.id) && !have.some((p) => p.id === l.id))
    .map((l) => ({ id: l.id, name: String(l.name || l.film), base: String(l.film), iso: null, colors: null,
      lut: { id: l.id, name: String(l.name || ''), input: l.input, size: l.size, title: l.title || '' },
      grainSize: 1, grainAmount: 1, halation: 1, softness: 1, kelvin: null, noGrain: false, updated: now }));
}

module.exports = { LUT_INPUTS, CUSTOM, HEX16, PROFILE_SCALES, KELVIN, cleanProfile, validProfiles, splitLook, lookArg, profileOf, profileArgs, filmArgs, previewArgs, lutsToProfiles };
