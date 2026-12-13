// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The exposure preview's process (gui_api.py serve, its PreviewServer): one for as long as the window is open, in
// place of a new Python for each request. It keeps the frames it has read small in memory and reads the roll in the
// enlarger in the background (prefetch), so a frame clicked shows in a moment. It speaks JSON lines on its stdin and
// stdout, the same on Linux, Windows and macOS.
//
//   const pv = createPreviewServer({ start, onEvent })
//     start({ onLine, onExit })   starts the process: { write(text), end() }; onLine(obj) for each line it says,
//                                 onExit() once it has ended
//     onEvent(obj)                each frame's preview: { cr2, ev, film, preview | error, lut_error? }
//     onSize(obj)                 a frame's print size, as size() asked: { event: 'size', cr2, frame: [w, h, border] | null }
//   pv.preview(groups)            [{ files, args, ev, film }]: a promise of true when all are done, false when a newer
//                                 request stopped it (the frame it was developing is cancelled in the core, a frame
//                                 it was reading is read to the end and kept) or the process failed on it
//   pv.prefetch({ files, focus, args })   the roll's frames to read in the background, in place of the roll before
//   pv.size(files)                each frame's print size (onSize), from the RAW's tags: for the caption under the easel
//   pv.pause(), pv.resume()       no prefetch while a roll is developed: it would take CPUs from it
//   pv.stop()                     the app quits
//
// It is started when first needed and again when it ends: a request it was on is asked once more of the new one (then
// each of its frames says preview_failed), and the prefetch is asked again once (a RAW that ends the process each time
// it is read is not read again until the page asks for another prefetch).

function createPreviewServer({ start, onEvent, onSize = () => {}, retries = 1 }) {
  let proc = null;
  let seq = 0;
  let pending = null;             // { id, msg, resolve, tries }: the request under way
  let prefetch = null;            // { msg, tries }: the last prefetch the page asked for
  let paused = false;

  function ensure() {
    if (proc) return proc;
    const me = start({
      onLine: (o) => { if (proc === me) said(o); },
      onExit: () => { if (proc === me) { proc = null; ended(); } },
    });
    proc = me;
    return me;
  }

  function tell(msg) {
    try { ensure().write(JSON.stringify(msg) + '\n'); } catch { /* it ended: ended() asks again */ }
  }

  function said(o) {
    if (!o || typeof o !== 'object') return;
    if (o.event === 'done') {
      if (pending && pending.id === o.id) {
        const p = pending;
        pending = null;
        p.resolve(!o.cancelled);
      }
      return;
    }
    if (o.event === 'size') {
      if (o.cr2) onSize(o);
      return;
    }
    if (o.cr2) onEvent(o);
  }

  function ended() {
    const p = pending;
    if (p) {
      if (p.tries < retries) {
        p.tries++;
        tell(p.msg);
      } else {
        pending = null;
        for (const g of p.msg.groups) for (const f of g.files) onEvent({ cr2: f, ev: g.ev, film: g.film, error: 'preview_failed' });
        p.resolve(false);
      }
    }
    if (prefetch && !paused && prefetch.msg.files.length && prefetch.tries < retries) {
      prefetch.tries++;
      tell(prefetch.msg);
    }
  }

  return {
    preview(groups) {
      if (pending) {
        pending.resolve(false);
        pending = null;
      }
      const msg = { cmd: 'preview', id: ++seq, groups: Array.isArray(groups) ? groups : [] };
      return new Promise((resolve) => {
        pending = { id: msg.id, msg, resolve, tries: 0 };
        tell(msg);
      });
    },
    prefetch({ files, focus, args }) {
      const msg = { cmd: 'prefetch', files: (files || []).map(String), focus: focus ? String(focus) : null, args: args || [] };
      prefetch = { msg, tries: 0 };
      // nothing to read and nothing running: no process for that
      if (!paused && (msg.files.length || proc)) tell(msg);
    },
    size(files) {
      const list = (files || []).map(String);
      if (list.length) tell({ cmd: 'size', files: list });
    },
    pause() {
      paused = true;
      if (proc) tell({ cmd: 'prefetch', files: [], focus: null, args: [] });
    },
    resume() {
      paused = false;
      if (prefetch && prefetch.msg.files.length) tell(prefetch.msg);
    },
    stop() {
      const p = proc;
      proc = null;
      if (pending) { pending.resolve(false); pending = null; }
      if (p) {
        try { p.write('{"cmd": "quit"}\n'); } catch { /* gone */ }
        try { p.end(); } catch { /* gone */ }
      }
    },
    get running() { return !!proc; },
  };
}

module.exports = { createPreviewServer };
