// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// What the frames of a roll are shot through and printed on: the choice of a filter and a paper, one for the whole roll
// or frame by frame. No page and no Electron here (tests/looks.test.js); looks_ui.js shows it. Loaded before app.js.
//
//   { mode: 'roll' | 'frame',             the switch: one choice for all, or each frame may have its own
//     roll: { filter, paper },            the roll's: a key of filters.json and of papers.json, '' for none and the usual one
//     own: { frame's name: { filter?, paper? } },   only what a frame has other than the roll's, as its exposure
//     out: [names],                       the frames not ticked, of those not developed so, as the choice was last changed
//     group: Set of names,                frames chosen to be changed together; undo: what applyLook() took away.
//   }                                     Neither of the two is kept when the window closes

const newLooks = () => ({ mode: 'roll', roll: { filter: '', paper: '' }, own: {}, out: [], group: new Set(), undo: null });

// the filter and the paper of a frame now; without a name, the roll's
const chosenLook = (c, name) => (c.mode === 'frame' ? { ...c.roll, ...(c.own[name] || {}) } : { ...c.roll });

// field ('filter' or 'paper') becomes value: for the roll, or for the frames of names. What is the roll's own again is
// not kept for a frame
function setLook(c, field, value, names) {
  c.undo = null;
  if (c.mode === 'roll') { c.roll[field] = value; return; }
  for (const n of names) {
    const o = { ...(c.own[n] || {}), [field]: value };
    if (value === c.roll[field]) delete o[field];
    if (Object.keys(o).length) c.own[n] = o; else delete c.own[n];
  }
}

// a frame's look for the whole roll, and back (until another change)
function applyLook(c, name) {
  const undo = { roll: c.roll, own: c.own };
  c.roll = chosenLook(c, name);
  c.own = {};
  c.group.clear();
  c.undo = undo;
}
function undoLook(c) {
  if (c.undo) Object.assign(c, { roll: c.undo.roll, own: c.undo.own, undo: null });
}

// the frames a choice is for: the group when there is one, else the one on the easel
const lookTargets = (c, focus) => (c.group.size ? [...c.group] : [focus]);
// how many frames have a choice of their own that is not used now
const looksKept = (c) => (c.mode === 'roll' ? Object.keys(c.own).length : 0);

// ---- kept between two openings of the window: { roll: { at, mode, roll, own, out } } as text, the rolls last changed first
// and at most LOOKS_MAX of them; a roll with nothing chosen is not kept
const LOOKS_MAX = 200;
const isPlain = (c) => c.mode === 'roll' && !c.roll.filter && !c.roll.paper && !Object.keys(c.own).length;

function looksText(all) {
  return JSON.stringify(Object.fromEntries(Object.entries(all).filter(([, c]) => !isPlain(c))
    .sort(([, a], [, b]) => (b.at || 0) - (a.at || 0)).slice(0, LOOKS_MAX)
    .map(([id, { at = 0, mode, roll, own, out }]) => [id, { at, mode, roll, own, out }])));
}

// what looksText() gave, or as much of it as can be read
function readLooks(text) {
  const word = (v) => typeof v === 'string';
  const obj = (v) => (v && typeof v === 'object' ? v : {});
  let kept;
  try { kept = obj(JSON.parse(text || '{}')); } catch { return {}; }
  const out = {};
  for (const [id, k] of Object.entries(kept)) {
    const c = newLooks(), roll = obj(obj(k).roll);
    c.at = +obj(k).at || 0;
    if (obj(k).mode === 'frame') c.mode = 'frame';
    for (const f of ['filter', 'paper']) if (word(roll[f])) c.roll[f] = roll[f];
    for (const [n, o] of Object.entries(obj(obj(k).own))) {
      const own = Object.fromEntries(['filter', 'paper'].filter((f) => word(obj(o)[f])).map((f) => [f, o[f]]));
      if (Object.keys(own).length) c.own[n] = own;
    }
    if (Array.isArray(obj(k).out)) c.out = k.out.filter(word);
    out[id] = c;
  }
  return out;
}

if (typeof module !== 'undefined') module.exports = { newLooks, chosenLook, setLook, applyLook, undoLook, lookTargets, looksKept, looksText, readLooks, LOOKS_MAX };
