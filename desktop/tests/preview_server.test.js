// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// gui/preview_server.js with a made-up process in place of gui_api.py serve: what it is told, and what it does when
// the process ends.
//
//   node --test desktop/tests/
const test = require('node:test');
const assert = require('node:assert');
const { createPreviewServer } = require('../gui/preview_server');

// the processes started: each with the lines written to it, and a way to answer or end it
function fakeStart() {
  const procs = [];
  const start = ({ onLine, onExit }) => {
    const p = {
      lines: [], ended: false,
      write: (t) => { if (p.ended) throw new Error('EPIPE'); p.lines.push(...t.trim().split('\n').map((x) => JSON.parse(x))); },
      end: () => { p.ended = true; },
      say: (o) => onLine(o),
      exit: () => { p.ended = true; onExit(); },
    };
    procs.push(p);
    return p;
  };
  return { procs, start };
}

const G = (files, film = 'portra400', ev = 0) => ({ files, args: ['--film', film, '--ev', String(ev)], ev, film });

test('one process for every request; each frame passed on, then the promise says done', async () => {
  const { procs, start } = fakeStart();
  const events = [];
  const pv = createPreviewServer({ start, onEvent: (o) => events.push(o) });
  assert.equal(pv.running, false);
  const done = pv.preview([G(['/a.CR2', '/b.CR2'], 'portra400', 0.5)]);
  assert.equal(procs.length, 1);
  assert.deepEqual(procs[0].lines[0], { cmd: 'preview', id: 1, groups: [G(['/a.CR2', '/b.CR2'], 'portra400', 0.5)] });
  procs[0].say({ cr2: '/a.CR2', ev: 0.5, film: 'portra400', preview: '/pv/a.jpg' });
  procs[0].say({ event: 'info', text: 'not a frame' });
  procs[0].say({ cr2: '/b.CR2', ev: 0.5, film: 'portra400', error: 'bad' });
  procs[0].say({ event: 'done', id: 1 });
  assert.equal(await done, true);
  assert.deepEqual(events.map((e) => e.cr2), ['/a.CR2', '/b.CR2']);
  const again = pv.preview([G(['/c.CR2'])]);
  assert.equal(procs.length, 1);                       // the same process
  procs[0].say({ event: 'done', id: 2 });
  assert.equal(await again, true);
});

test('a newer request stops the one before: its promise says false, its late done is not taken for the new one', async () => {
  const { procs, start } = fakeStart();
  const pv = createPreviewServer({ start, onEvent: () => {} });
  const first = pv.preview([G(['/a.CR2'])]);
  const second = pv.preview([G(['/b.CR2'])]);
  assert.equal(await first, false);
  assert.deepEqual(procs[0].lines.map((l) => l.id), [1, 2]);   // the process cancels 1 itself when 2 comes
  procs[0].say({ event: 'done', id: 1, cancelled: true });
  let settled = false;
  second.then(() => { settled = true; });
  await new Promise((r) => setImmediate(r));
  assert.equal(settled, false);
  procs[0].say({ event: 'done', id: 2 });
  assert.equal(await second, true);
});

test('the prefetch: asked of the process, paused while a roll is developed, asked again after', () => {
  const { procs, start } = fakeStart();
  const pv = createPreviewServer({ start, onEvent: () => {} });
  pv.prefetch({ files: [], focus: null, args: [] });
  assert.equal(procs.length, 0);                       // nothing to read: no process for that
  const roll = { files: ['/1.CR2', '/2.CR2', '/3.CR2'], focus: '/2.CR2', args: ['--film', 'portra400'] };
  pv.prefetch(roll);
  assert.deepEqual(procs[0].lines.pop(), { cmd: 'prefetch', ...roll });
  pv.pause();
  assert.deepEqual(procs[0].lines.pop(), { cmd: 'prefetch', files: [], focus: null, args: [] });
  pv.prefetch({ ...roll, focus: '/3.CR2' });           // the page moves on meanwhile: kept for later
  assert.equal(procs[0].lines.length, 0);
  pv.resume();
  assert.deepEqual(procs[0].lines.pop(), { cmd: 'prefetch', ...roll, focus: '/3.CR2' });
});

test('a process that ends is started again: the request it was on asked once more, then failed', async () => {
  const { procs, start } = fakeStart();
  const events = [];
  const pv = createPreviewServer({ start, onEvent: (o) => events.push(o) });
  const roll = { files: ['/1.CR2'], focus: '/1.CR2', args: ['--film', 'portra400'] };
  pv.prefetch(roll);
  const done = pv.preview([G(['/a.CR2'], 'custom:x', 1)]);
  procs[0].exit();
  assert.equal(procs.length, 2);
  assert.deepEqual(procs[1].lines.map((l) => l.cmd), ['preview', 'prefetch']);
  assert.equal(procs[1].lines[0].id, 1);
  procs[1].exit();                                     // again: given up, each frame says so
  assert.equal(await done, false);
  assert.deepEqual(events, [{ cr2: '/a.CR2', ev: 1, film: 'custom:x', error: 'preview_failed' }]);
  // the prefetch is not asked again of a third (a RAW that ends it each time), until the page asks anew
  assert.equal(procs.length, 2);
  pv.prefetch(roll);
  assert.equal(procs.length, 3);
});

test('stop: the process is told to quit and its stdin closed', async () => {
  const { procs, start } = fakeStart();
  const pv = createPreviewServer({ start, onEvent: () => {} });
  const p = pv.preview([G(['/a.CR2'])]);
  pv.stop();
  assert.equal(await p, false);
  assert.deepEqual(procs[0].lines.pop(), { cmd: 'quit' });
  assert.equal(procs[0].ended, true);
  assert.equal(pv.running, false);
  procs[0].exit();                                     // its end after stop starts nothing
  assert.equal(procs.length, 1);
});

test("a frame's print size: asked of the process, its answer passed to onSize and not taken for a preview", () => {
  const { procs, start } = fakeStart();
  const events = [], sizes = [];
  const pv = createPreviewServer({ start, onEvent: (o) => events.push(o), onSize: (o) => sizes.push(o) });
  pv.size([]);
  assert.equal(procs.length, 0);                       // nothing to ask: no process for that
  pv.size(['/a.CR2']);
  assert.deepEqual(procs[0].lines, [{ cmd: 'size', files: ['/a.CR2'] }]);
  procs[0].say({ event: 'size', cr2: '/a.CR2', frame: [5184, 3456, 70] });
  procs[0].say({ event: 'size', cr2: '/b.CR2', frame: null });
  assert.deepEqual(sizes.map((o) => [o.cr2, o.frame]), [['/a.CR2', [5184, 3456, 70]], ['/b.CR2', null]]);
  assert.deepEqual(events, []);
});
