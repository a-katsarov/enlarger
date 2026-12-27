// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov
//
// The window's page (gui/index.html) in a browser without a window, for picture_view.test.js: the page's own files
// over a small server on this computer, a made-up main process (window.dr) with a card of a few rolls, and real mouse
// and keyboard events. The pictures are drawn here, no RAW or print is read. It needs Google Chrome or Chromium
// ($CHROME, else the usual names on the PATH); without one, findChrome() is null and the tests are skipped.
const fs = require('fs');
const os = require('os');
const path = require('path');
const http = require('http');
const { spawn } = require('child_process');

const GUI = path.join(__dirname, '..', 'gui');
const MIME = { '.html': 'text/html', '.js': 'text/javascript', '.css': 'text/css', '.svg': 'image/svg+xml', '.woff2': 'font/woff2', '.ttf': 'font/ttf' };

function findChrome() {
  if (process.env.CHROME) return process.env.CHROME;
  for (const d of (process.env.PATH || '').split(path.delimiter)) {
    for (const n of ['google-chrome', 'google-chrome-stable', 'chromium', 'chromium-browser']) {
      const p = path.join(d, n);
      if (fs.existsSync(p)) return p;
    }
  }
  return null;
}

// a picture by its path: its colour says what it is (a print, a preview, a thumbnail), its size what the window gets
function picture(p) {
  if (/gone/.test(p) && /\.jpg$/.test(p)) return null;
  const up = /UP/.test(p), print = /\.jpg$/.test(p), large = print || /#large$/.test(p);
  const [w, h] = /thumb$/.test(p) ? [480, 320] : large ? [2560, 1707] : [1296, 864];
  const [a, b] = up ? [h, w] : [w, h];
  const c = print ? '#3a6' : large ? '#36a' : '#a63';
  return `<svg xmlns="http://www.w3.org/2000/svg" width="${a}" height="${b}"><rect width="${a}" height="${b}" fill="${c}"/></svg>`;
}

function serve() {
  const server = http.createServer((req, res) => {
    const url = new URL(req.url, 'http://x');
    const say = (code, type, body) => { res.writeHead(code, { 'Content-Type': type, 'Cache-Control': 'no-store' }); res.end(body); };
    if (url.pathname.startsWith('/pic/')) {
      const svg = picture(decodeURIComponent(url.pathname.slice(5)));
      return svg ? say(200, 'image/svg+xml', svg) : say(404, 'text/plain', '');
    }
    const f = path.join(GUI, url.pathname);
    if (!f.startsWith(GUI) || !fs.existsSync(f)) return say(404, 'text/plain', '');
    let body = fs.readFileSync(f);
    // the pictures' own scheme (main.js, pic://) is this server
    if (url.pathname === '/app.js') body = String(body).replace("'pic://f/'", "'/pic/'");
    return say(200, MIME[path.extname(f)] || 'application/octet-stream', body);
  });
  return new Promise((ok) => server.listen(0, '127.0.0.1', () => ok(server)));
}

// in the page, before its own scripts: the main process. window.T is the test's: what was opened outside, the previews
// asked for (T.asked), whether some are still to come (T.busy) and how long each takes (T.slow, in ms), and T.mode, how the
// large ones go: 'come', 'wait' (until T.go()) or 'fail'
function fakeMain(lang) {
  const H = {}, on = (k) => (fn) => { H[k] = fn; };
  const T = window.T = { opened: [], asked: [], mode: 'come', go: () => {} };
  const OUT = '/home/me/Photos/M-Film', CARD = '/media/me/CARD';
  const film = (key, name, more) => ({ key, brand: 'KODAK', name, iso: 400, kelvin: 5500, process: 'C-41', slide: 0, mono: 0, ...more });
  const paper = (key, name, kind, reference) => ({ key, kind, brand: 'KODAK', name, reference, contrast: 3, black: 3, strip: [], paperWhite: '#eee',
    box: { line1: name, line2: 'X', mark: 'RC', ground: '#fff', ink: '#000', band: '#000', band_ink: '#fff' } });
  const roll = (number, filmKey, names, prints = [], more = {}) => {
    const dir = `${OUT}/0${number}-2026-12-01`, versions = prints.map(([tag, ns]) => ({ tag, k: 1, dir: `${dir}/0${number}-2026-12-01-${tag}`, names: ns }));
    return { number, film: filmKey, known: true, exposures: 36, loaded: `2026-12-01 10:${number}:00`, rewound: true, broken: false, note: '', dir, bytes: 1e8, on_card: true, src: CARD, kept_roll: false,
      frames: names.map((name, i) => {
        // as sources.shown_print: the print as the roll's own film, else as any but through a filter
        const v = versions.find((x) => x.tag === filmKey && x.names.includes(name)) || versions.find((x) => !x.tag.includes('__') && x.names.includes(name));
        return { no: i + 1, name, cr2: `${CARD}/DCIM/100CANON/${name}.CR2`, card: '', when: '2026-12-01 10:00:00', fstop: '4', shutter: '1/60', iso: 400, state: 'ok',
          jpg: `${v ? v.dir : dir}/${name}.jpg`, developed: !!v, kept: false };
      }), prints: versions, ...more };
  };
  const only = (number, names) => {
    const dir = `${OUT}/0${number}-2026-11-01`;
    return { ...roll(number, 'portra400', []), dir, on_card: false, rawless: true, k: 0, prints: undefined, frames: names.map((name, i) => ({ no: i + 1, name, cr2: `${dir}/${name}.jpg`, card: '', when: '',
      fstop: '', state: 'ok', jpg: `${dir}/${name}.jpg`, developed: true, kept: false })) };
  };
  const DATA = { mfilm_version: '1', cards: [CARD], out: OUT, free: 1e11, card: CARD, card_name: 'CARD', source: 'card',
    films: [film('portra400', 'Portra 400'), film('gold200', 'Gold 200'), film('hp5', 'HP5 Plus', { mono: 1, brand: 'ILFORD', process: 'B&W', filters: ['8', '25', 'collodion'] }), film('velvia50', 'Velvia 50', { slide: 1, brand: 'FUJIFILM', process: 'E-6' })],
    papers: [paper('kodak-portra-endura', 'Portra Endura', 'colour', true), paper('kodak-supra-endura', 'Supra Endura', 'colour'),
      paper('ilford-multigrade-iv-rc', 'Multigrade IV RC', 'bw', true), paper('kodak-ektalure', 'Ektalure', 'bw'), paper('kodak-azo', 'Azo', 'bw')],
    filters: [{ key: '8', name: 'yellow', factor: 2 }, { key: '25', name: 'red', factor: 8 }, { key: 'collodion', name: 'wet collodion', factor: 1 }],
    rolls: [roll(20, 'portra400', ['IMG_A', 'IMG_B', 'UP_C', 'gone_D'], [['portra400', ['IMG_A', 'gone_D']], ['portra400_on_kodak_supra_endura', ['IMG_B']]]),
      roll(19, 'velvia50', ['IMG_S']), roll(18, 'nofilm', ['IMG_U']), only(17, ['IMG_P', 'UP_P']),
      // black and white: frame 1 developed as it is, frame 2 through a red filter
      roll(16, 'hp5', Array.from({ length: 13 }, (_, i) => `BW_${i + 1}`), [['hp5', ['BW_1']], ['hp5__f25', ['BW_2']]])] };
  const later = (f, ms = 5) => setTimeout(f, ms);
  let request = 0;
  window.dr = {
    env: async () => ({ version: '1', python: true, card: null, systemLanguage: lang, settings: { language: lang, out: OUT, half: false, quality: 95, speed: 'medium', updates: false, profiles: [] } }),
    saveSettings: async () => {}, scan: async () => JSON.parse(JSON.stringify(DATA)),
    sources: async () => ({ cards: [{ path: CARD, name: 'CARD' }], computer: null, cameras: [] }),
    onPreview: on('preview'), onThumb: on('thumb'), onFrameSize: on('size'), onDev: on('dev'), onKeep: on('keep'),
    frameSize: async (l) => l.forEach((x) => later(() => H.size({ cr2: x, frame: /UP/.test(x) ? [3456, 5184, 70] : [5184, 3456, 70] }))),
    thumbs: async (l) => l.forEach((x) => later(() => H.thumb({ cr2: x, thumb: `${x}-thumb` }))),
    // one after another, a newer request stops the one before (preview_server.js)
    preview: async (groups) => {
      const me = ++request;
      T.busy = true;
      for (const g of groups) for (const f of g.files) {
        T.asked.push({ film: g.film, key: g.key, ev: g.ev, large: !!g.large, date: g.date, file: f.split('/').pop() });
        await new Promise((ok) => (g.large && T.mode === 'wait' ? (T.go = ok) : later(ok, T.slow || 20)));
        if (me !== request) return false;
        const e = { cr2: f, ev: g.ev, film: g.key || g.film };
        H.preview(g.large && T.mode === 'fail' ? { ...e, error: 'Traceback\nreading IMG: no such file' } : { ...e, preview: `${f}${g.large ? '#large' : ''}` });
      }
      T.busy = false;
      return true;
    },
    prefetch: async () => {}, speedInfo: async () => ({ light: 1, medium: 2, fast: 3, cores: 4, memory: 1e10 }),
    openPath: async (p) => { T.opened.push(p); return ''; }, showItem: async () => {}, develop: async (q) => { T.developed = q; return {}; },
  };
}

async function openWindow({ width = 1400, height = 900, lang = 'en' } = {}) {
  const server = await serve();
  const home = fs.mkdtempSync(path.join(os.tmpdir(), 'enlarger-window-'));
  const chrome = spawn(findChrome(), ['--headless=new', '--disable-gpu', '--no-sandbox', '--hide-scrollbars', '--no-first-run', '--remote-debugging-pipe', `--user-data-dir=${home}`, 'about:blank'],
    { stdio: ['ignore', 'ignore', 'ignore', 'pipe', 'pipe'] });
  const ended = new Promise((ok) => { chrome.on('exit', ok); chrome.on('error', ok); });
  const waits = new Map(), errors = [];
  let id = 0, buf = '', session;
  chrome.stdio[3].on('error', () => {});
  chrome.stdio[4].on('data', (d) => {
    buf += d;
    for (let i; (i = buf.indexOf('\0')) >= 0; buf = buf.slice(i + 1)) {
      const m = JSON.parse(buf.slice(0, i));
      if (m.method === 'Runtime.exceptionThrown') { const x = m.params.exceptionDetails; errors.push((x.exception && x.exception.description) || x.text); }
      const w = waits.get(m.id);
      if (w) { waits.delete(m.id); if (m.error) w.no(new Error(m.error.message)); else w.ok(m.result); }
    }
  });
  const send = (method, params = {}) => new Promise((ok, no) => {
    waits.set(++id, { ok, no });
    chrome.stdio[3].write(`${JSON.stringify({ id, method, params, ...(session ? { sessionId: session } : {}) })}\0`);
  });
  const run = async (expression) => {
    const r = await send('Runtime.evaluate', { expression, returnByValue: true, awaitPromise: true });
    if (r.exceptionDetails) throw new Error(`${expression}: ${r.exceptionDetails.exception.description}`);
    return r.result.value;
  };
  const sleep = (ms) => new Promise((ok) => setTimeout(ok, ms));
  const until = async (expression, ms = 8000) => {
    for (const end = Date.now() + ms; Date.now() < end; await sleep(20)) if (await run(`!!(${expression})`)) return;
    throw new Error(`still not so: ${expression}`);
  };
  const mouse = (type, x, y, o = {}) => send('Input.dispatchMouseEvent', { type, x, y, button: 'left', ...o });
  const w = {
    run, until, sleep, errors, send,
    has: (css) => run(`!!document.querySelector(${JSON.stringify(css)})`),
    text: (css) => run(`(document.querySelector(${JSON.stringify(css)}) || {}).innerText || ''`),
    // the middle of an element, or a place in it (0..1)
    at: (css, fx = 0.5, fy = 0.5) => run(`(() => { const b = document.querySelector(${JSON.stringify(css)}).getBoundingClientRect(); return [b.x + b.width * ${fx}, b.y + b.height * ${fy}]; })()`),
    move: ([x, y], o) => mouse('mouseMoved', x, y, { button: 'none', ...o }),
    down: ([x, y], o) => mouse('mousePressed', x, y, { clickCount: 1, buttons: 1, ...o }),
    up: ([x, y], o) => mouse('mouseReleased', x, y, { clickCount: 1, ...o }),
    async click(p, times = 1) { for (let i = 1; i <= times; i++) { await w.down(p, { clickCount: i }); await w.up(p, { clickCount: i }); } },
    wheel: ([x, y], deltaY) => mouse('mouseWheel', x, y, { deltaX: 0, deltaY }),
    async key(key, o = {}) {
      const code = { Escape: 27, Enter: 13, ' ': 32, Tab: 9, ArrowLeft: 37, ArrowUp: 38, ArrowRight: 39, ArrowDown: 40 }[key], text = { Enter: '\r', ' ': ' ' }[key];
      const e = { key, code: key === ' ' ? 'Space' : key, windowsVirtualKeyCode: code, ...o };
      await send('Input.dispatchKeyEvent', { type: 'keyDown', ...(text ? { text } : {}), ...e });
      if (!o.autoRepeat) await send('Input.dispatchKeyEvent', { type: 'keyUp', ...e });
    },
    async close() {
      session = undefined;
      send('Browser.close').catch(() => {});
      await Promise.race([ended, sleep(4000)]);
      if (chrome.exitCode === null) { chrome.kill('SIGKILL'); await ended; }
      server.closeAllConnections();
      server.close();
      fs.rmSync(home, { recursive: true, force: true, maxRetries: 5, retryDelay: 100 });
    },
  };
  try {
    const page = (await send('Target.getTargets')).targetInfos.find((t) => t.type === 'page');
    session = (await send('Target.attachToTarget', { targetId: page.targetId, flatten: true })).sessionId;
    await send('Page.enable');
    await send('Runtime.enable');
    await send('Emulation.setDeviceMetricsOverride', { width, height, deviceScaleFactor: 1, mobile: false });
    await send('Page.addScriptToEvaluateOnNewDocument', { source: `(${fakeMain})(${JSON.stringify(lang)})` });
    await send('Page.navigate', { url: `http://127.0.0.1:${server.address().port}/index.html` });
    await w.until("document.body && document.body.dataset.screen === 'enlarger'");
  } catch (e) { await w.close(); throw e; }
  return w;
}

module.exports = { findChrome, openWindow };
