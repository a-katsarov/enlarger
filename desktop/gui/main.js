// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// Enlarger: M-Film rolls developed at the RAW's full resolution, in a window. The work is done by the
// project's Python (develop.py, gui_api.py in ..), run from its own .venv; in the AppImage by the same
// Python frozen into resources/backend/enlarger-backend (tools/build_appimage.sh).
const { app, BrowserWindow, ipcMain, dialog, shell, protocol, net } = require('electron');
const { spawn } = require('child_process');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { pathToFileURL } = require('url');

const ROOT = path.resolve(__dirname, '..');
// packaged: the frozen backend, whose subcommands stand for the two scripts
const PACKAGED = app.isPackaged;
const PY = PACKAGED ? path.join(process.resourcesPath, 'backend', 'enlarger-backend', 'enlarger-backend')
  : path.join(ROOT, '.venv', 'bin', 'python');
const SUBCOMMAND = { 'develop.py': 'develop', 'gui_api.py': 'api' };
const CACHE = path.join(app.getPath('userData'), 'thumbs');
const PREVIEWS = path.join(app.getPath('userData'), 'previews');   // small prints for the exposure preview (gui_api.py preview)
const SETTINGS = path.join(app.getPath('userData'), 'settings.json');
const DEFAULTS = {
  out: path.join(os.homedir(), 'Photos', 'M-Film'),
  quality: 95, half: false, jobs: 3, demosaic: 'AHD',
  dust: false, border: false, date: false,     // the extras (develop.py --dust, --border, --date)
  keepRaw: false,                              // a copy of each RAW beside its print (develop.py --keep-raw)
  language: 'system',                          // 'system' (the computer's: systemLanguage()), 'en' or 'bg'
};

let win = null;
// ./gui.sh --card DIR: open that card or folder straight away
const argCard = (() => {
  const a = process.argv;
  const i = a.indexOf('--card');
  const v = i >= 0 ? a[i + 1] : (a.find((x) => x.startsWith('--card=')) || '').slice(7);
  return v ? path.resolve(v) : null;
})();
let job = null;            // the develop.py now running: { proc, stopped }

// pictures from disk (thumbnails, prints) through a scheme of our own, so the page needs no file:// access
protocol.registerSchemesAsPrivileged([{ scheme: 'pic', privileges: { standard: true, secure: true, supportFetchAPI: true } }]);

// gone settings, never read and dropped at the next save: ev was an exposure for every frame, replaced by each
// frame's own (develop.py --frame-ev), so an old file must not develop with a hidden offset
const GONE = ['ev'];
const without = (s) => { const o = { ...s }; for (const k of GONE) delete o[k]; return o; };

function readSettings() {
  try { return without({ ...DEFAULTS, ...JSON.parse(fs.readFileSync(SETTINGS, 'utf8')) }); } catch { return { ...DEFAULTS }; }
}

function writeSettings(s) {
  fs.mkdirSync(path.dirname(SETTINGS), { recursive: true });
  fs.writeFileSync(SETTINGS, JSON.stringify(without(s), null, 2));
}

// the cards in the computer: a folder with DCIM under /media/$USER or /run/media/$USER (develop.py find_cards)
function findCards() {
  const user = os.userInfo().username;
  const out = [];
  for (const base of [path.join('/media', user), path.join('/run/media', user)]) {
    let names = [];
    try { names = fs.readdirSync(base).sort(); } catch { continue; }
    for (const n of names) {
      const p = path.join(base, n);
      try { if (fs.statSync(path.join(p, 'DCIM')).isDirectory()) out.push(p); } catch { /* not a card */ }
    }
  }
  return out;
}

// a Python run that answers with JSON lines; onLine gets each object, the promise the exit code and stderr
function runPy(args, onLine, opts = {}) {
  return new Promise((resolve) => {
    if (PACKAGED) args = [SUBCOMMAND[args[0]], ...args.slice(1)];
    const proc = spawn(PY, args, { cwd: PACKAGED ? process.resourcesPath : ROOT, detached: !!opts.detached, env: { ...process.env, PYTHONUNBUFFERED: '1' } });
    if (opts.onSpawn) opts.onSpawn(proc);
    let buf = '', err = '';
    proc.stdout.on('data', (d) => {
      buf += d.toString();
      let i;
      while ((i = buf.indexOf('\n')) >= 0) {
        const line = buf.slice(0, i).trim();
        buf = buf.slice(i + 1);
        if (!line) continue;
        try { onLine(JSON.parse(line)); } catch { onLine({ event: 'info', text: line }); }
      }
    });
    proc.stderr.on('data', (d) => { err += d.toString(); });
    proc.on('error', (e) => resolve({ code: -1, err: String(e) }));
    proc.on('close', (code, signal) => resolve({ code, signal, err }));
  });
}

function send(channel, data) {
  if (win && !win.isDestroyed()) win.webContents.send(channel, data);
}

function createWindow() {
  win = new BrowserWindow({
    width: +process.env.MFILM_SHOT_W || 1280, height: 820, minWidth: 980,   // MFILM_SHOT_W: pictures at another width minHeight: 640, show: !process.env.MFILM_SHOT,
    backgroundColor: '#0f0e0d',
    title: 'Enlarger',
    icon: path.join(__dirname, 'img', 'enlarger-app.png'),
    autoHideMenuBar: true,
    webPreferences: { preload: path.join(__dirname, 'preload.js'), contextIsolation: true, sandbox: true, offscreen: !!process.env.MFILM_SHOT },
  });
  win.removeMenu();
  win.loadFile(path.join(__dirname, 'index.html'));
  if (process.env.MFILM_SHOT) {
    win.webContents.once('did-finish-load', () => setTimeout(async () => {
      if (process.env.MFILM_SHOT_JS) console.log('shot js:', await win.webContents.executeJavaScript(process.env.MFILM_SHOT_JS).catch((e) => 'error ' + e));
      // MFILM_SHOT_AT=20,70: pictures that many seconds on, as NAME-1.png, NAME-2.png
      const at = (process.env.MFILM_SHOT_AT || '').split(',').filter(Boolean).map(Number);
      if (!at.length) at.push(+(process.env.MFILM_SHOT_AFTER || 800) / 1000);
      at.forEach((t, i) => setTimeout(async () => {
        const name = at.length > 1 ? process.env.MFILM_SHOT.replace(/\.png$/, `-${i + 1}.png`) : process.env.MFILM_SHOT;
        fs.writeFileSync(name, (await win.webContents.capturePage()).toPNG());
        if (i === at.length - 1) app.quit();
      }, t * 1000));
    }, +(process.env.MFILM_SHOT_MS || 3000)));
  }
  win.webContents.setWindowOpenHandler(() => ({ action: 'deny' }));
}

// the exposure previews are only for the moment: what is older than three days goes
function prunePreviews() {
  let names = [];
  try { names = fs.readdirSync(PREVIEWS); } catch { return; }
  const old = Date.now() - 3 * 864e5;
  for (const n of names) {
    if (!/^(pv|lin)-[0-9a-f]+-/.test(n)) continue;
    const p = path.join(PREVIEWS, n);
    try { if (fs.statSync(p).mtimeMs < old) fs.unlinkSync(p); } catch { /* gone */ }
  }
}

app.whenReady().then(() => {
  prunePreviews();
  protocol.handle('pic', (req) => {
    // pic://f/<encoded absolute path>
    const p = decodeURIComponent(new URL(req.url).pathname.slice(1));
    return net.fetch(pathToFileURL(p).toString());
  });

  // "0.2.0 (4·a1b2c3d)": the version in package.json, and the commit the AppImage was built from
  // (build.json, written by tools/build_appimage.sh); when run from the source, the version alone, and the page
  // says so in its own language (source: true)
  function appVersion() {
    try {
      const b = JSON.parse(fs.readFileSync(path.join(__dirname, 'build.json'), 'utf8'));
      return { version: `${b.version} (${b.build}·${b.commit}${b.dirty ? '+' : ''})`, source: false };
    } catch (_e) {
      return { version: app.getVersion(), source: true };
    }
  }

  // the language the computer is set to, for the setting 'system': Bulgarian when its first preferred language
  // is, else English
  function systemLanguage() {
    let first = '';
    try { first = (app.getPreferredSystemLanguages() || [])[0] || ''; } catch { /* older Electron */ }
    if (!first) first = app.getLocale() || '';
    return /^bg/i.test(first) ? 'bg' : 'en';
  }

  ipcMain.handle('env', () => ({
    python: fs.existsSync(PY), root: ROOT, settings: readSettings(), card: argCard, ...appVersion(),
    systemLanguage: systemLanguage(),
  }));
  ipcMain.handle('settings:save', (_e, s) => { writeSettings({ ...readSettings(), ...s }); return readSettings(); });
  ipcMain.handle('cards', () => findCards());

  ipcMain.handle('scan', async (_e, { card, out }) => {
    const args = ['gui_api.py', 'scan', '--out', out, '--cache', CACHE];   // the frames' shutter speeds and ISOs kept with the thumbnails
    if (card) args.push('--card', card);
    let res = null;
    const r = await runPy(args, (o) => { res = o; });
    if (!res) return { error: 'scan_failed', detail: r.err };
    return res;
  });

  // the only write to the card: rolls the camera is done with (rewound or broken), never while developing
  ipcMain.handle('delete-rolls', async (_e, { card, out, rolls, dry }) => {
    if (job) return { error: 'busy' };
    if (!card || !Array.isArray(rolls) || !rolls.length) return { error: 'bad_request' };
    const args = ['gui_api.py', 'delete', '--card', card];
    if (out) args.push('--out', out);
    for (const n of rolls) args.push('--roll', String(parseInt(n, 10)));
    if (dry) args.push('--dry-run');
    let res = null;
    const r = await runPy(args, (o) => { res = o; });
    if (!res || !res.rolls) return { error: 'delete_failed', detail: r.err };
    return res;
  });

  // rewinding the roll still in the camera: a line in its log and one setting of the camera's (gui_api.py rewind)
  ipcMain.handle('rewind-roll', async (_e, { card, roll, dry }) => {
    if (job) return { error: 'busy' };
    const n = parseInt(roll, 10);
    if (!card || !(n >= 0)) return { error: 'bad_request' };
    const args = ['gui_api.py', 'rewind', '--card', card, '--roll', String(n)];
    if (dry) args.push('--dry-run');
    let res = null;
    const r = await runPy(args, (o) => { res = o; });
    return res || { error: 'rewind_failed', detail: r.err };
  });

  // putting the card's last roll back in the camera to shoot the rest of it (gui_api.py reopen)
  ipcMain.handle('reopen-roll', async (_e, { card, roll, out, dry }) => {
    if (job) return { error: 'busy' };
    const n = parseInt(roll, 10);
    if (!card || !(n >= 0)) return { error: 'bad_request' };
    const args = ['gui_api.py', 'reopen', '--card', card, '--roll', String(n)];
    if (out) args.push('--out', out);
    if (dry) args.push('--dry-run');
    let res = null;
    const r = await runPy(args, (o) => { res = o; });
    return res || { error: 'reopen_failed', detail: r.err };
  });

  // the exposure preview: chosen frames developed small, in groups of one film and one exposure (gui_api.py preview
  // takes one --ev), one group after another; a newer request stops the one still running
  let pvProc = null, pvGen = 0;
  ipcMain.handle('preview', async (_e, { groups }) => {
    const gen = ++pvGen;
    if (pvProc) { try { pvProc.kill(); } catch { /* gone */ } pvProc = null; }
    if (!Array.isArray(groups)) return false;
    for (const { files, film, ev } of groups) {
      if (gen !== pvGen) return false;
      if (!Array.isArray(files) || !files.length || !film) continue;
      let me = null;
      await runPy(['gui_api.py', 'preview', PREVIEWS, '--film', String(film), '--ev', String(+ev || 0), ...files],
        (o) => send('preview', o), { onSpawn: (p) => { me = p; pvProc = p; } });
      if (pvProc === me) pvProc = null;
    }
    return gen === pvGen;
  });

  // thumbnails come back one by one, as 'thumb' events
  ipcMain.handle('thumbs', async (_e, { files, size }) => {
    if (!files.length) return;
    const chunk = 24;
    for (let i = 0; i < files.length; i += chunk) {
      await runPy(['gui_api.py', 'thumbs', CACHE, '--size', String(size || 480), ...files.slice(i, i + chunk)],
        (o) => send('thumb', o));
    }
  });

  ipcMain.handle('pick-folder', async (_e, { title, start }) => {
    const r = await dialog.showOpenDialog(win, { title, defaultPath: start, properties: ['openDirectory', 'createDirectory'] });
    return r.canceled ? null : r.filePaths[0];
  });

  ipcMain.handle('open-path', (_e, p) => shell.openPath(p));
  ipcMain.handle('show-item', (_e, p) => shell.showItemInFolder(p));

  // the RAWs of rolls already developed, copied to the computer (gui_api.py keep); its events go to the page
  // as 'keep'. It holds the job, so nothing is developed, deleted or rewound meanwhile.
  ipcMain.handle('keep-rolls', async (_e, { card, out, rolls }) => {
    if (job) return { error: 'busy' };
    if (!card || !out || !Array.isArray(rolls) || !rolls.length) return { error: 'bad_request' };
    job = { proc: null, stopped: false };
    const args = ['gui_api.py', 'keep', '--card', card, '--out', out];
    for (const n of rolls) args.push('--roll', String(parseInt(n, 10)));
    let last = null;
    const r = await runPy(args, (o) => { last = o; send('keep', o); }, { onSpawn: (p) => { job.proc = p; } });
    job = null;
    return last && last.event === 'done' ? last : { error: 'keep_failed', detail: r.err };
  });

  // a roll taken off the computer: only its RAW copies (RAW/) or its whole folder, into the desktop's trash,
  // never deleted outright; only a roll folder (NNN-YYYY-MM-DD) right inside the prints' folder
  ipcMain.handle('trash-roll', async (_e, { dir, out, what }) => {
    if (job) return { error: 'busy' };
    const d = path.resolve(String(dir || '')), o = path.resolve(String(out || ''));
    if (!out || path.dirname(d) !== o || !/^\d{3}-\d{4}-\d{2}-\d{2}$/.test(path.basename(d))) return { error: 'bad_request' };
    const target = what === 'raw' ? path.join(d, 'RAW') : d;
    if (!fs.existsSync(target)) return { error: 'not_found' };
    try { await shell.trashItem(target); } catch (e) { return { error: 'trash_failed', detail: String(e) }; }
    return { ok: true };
  });

  // rolls one after another, each a run of develop.py --json; its events go to the page as 'dev'
  ipcMain.handle('develop', async (_e, { card, out, jobs, settings }) => {
    if (job) return { error: 'busy' };
    job = { proc: null, stopped: false };
    const results = [];
    for (let k = 0; k < jobs.length && !job.stopped; k++) {
      const j = jobs[k];
      // a roll is read from the card, or from its RAWs kept on the computer (j.src: the prints' folder)
      const args = ['develop.py', '--json', '--card', j.src || card, '--out', out, '--roll', String(j.roll),
        '--jobs', String(settings.jobs || 3), '--quality', String(settings.quality), '--demosaic', settings.demosaic || 'AHD'];
      if (j.film) args.push('--film', j.film);
      for (const [n, ev] of Object.entries(j.frameEv || {})) if (+ev) args.push('--frame-ev', `${n}=${+ev}`);
      if (settings.half) args.push('--half');
      if (settings.dust) args.push('--dust');
      if (settings.border) args.push('--border');
      if (settings.date) args.push('--date');
      if (settings.keepRaw) args.push('--keep-raw');   // the RAWs copied to NNN-YYYY-MM-DD/RAW/ as they are developed
      if (j.force) args.push('--force');   // "Develop again": replace the prints already there
      for (const n of j.only || []) args.push('--only', n);
      send('dev', { event: 'roll', k, roll: j.roll });
      // develop.py and its workers (spawned after it starts, so they inherit it) give way to the window, which
      // stays smooth while every core develops
      const r = await runPy(args, (o) => send('dev', { ...o, k, roll: o.roll ?? j.roll }),
        { detached: true, onSpawn: (p) => { job.proc = p; try { os.setPriority(p.pid, 10); } catch { /* as it is */ } } });
      results.push(r);
      if (r.code !== 0 && !job.stopped && r.err.trim()) send('dev', { event: 'error', k, roll: j.roll, text: r.err.trim().split('\n').pop() });
    }
    const stopped = job.stopped;
    job = null;
    // a print cut off half-way is left as .part: take it away
    for (const j of jobs) {
      try { for (const f of fs.readdirSync(j.dir)) if (f.endsWith('.part')) fs.unlinkSync(path.join(j.dir, f)); } catch { /* no folder */ }
    }
    send('dev', { event: 'all-done', stopped });
    return { stopped, results: results.map((r) => r.code) };
  });

  ipcMain.handle('stop', () => {
    if (!job) return false;
    job.stopped = true;
    // develop.py and its workers are one process group
    try { if (job.proc) process.kill(-job.proc.pid, 'SIGTERM'); } catch { /* gone */ }
    return true;
  });

  createWindow();
  app.on('activate', () => { if (BrowserWindow.getAllWindows().length === 0) createWindow(); });
});

// a develop.py still running must not outlive the window, however the app quits
function killJob() {
  if (job && job.proc) { job.stopped = true; try { process.kill(-job.proc.pid, 'SIGTERM'); } catch { /* gone */ } }
}
app.on('before-quit', killJob);
app.on('window-all-closed', () => { killJob(); app.quit(); });
