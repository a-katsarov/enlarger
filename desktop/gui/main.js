// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// Enlarger: M-Film rolls developed at the RAW's full resolution, in a window. The work is done by the
// project's Python (develop.py, gui_api.py in ..), run from its own .venv; in the AppImage by the same
// Python frozen into resources/backend/enlarger-backend (tools/build_appimage.sh).
const { app, BrowserWindow, ipcMain, dialog, shell, protocol, net } = require('electron');
const { spawn, spawnSync } = require('child_process');
const crypto = require('crypto');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { pathToFileURL } = require('url');
const updates = require('./updates');
const prof = require('./profiles');
const { createPreviewServer } = require('./preview_server');
const rollDirs = require('./roll_dirs');
const { parsePrintDir } = require('./print_dirs');
const { LUT_INPUTS, HEX16 } = prof;

const ROOT = path.resolve(__dirname, '..');
// packaged: the frozen backend, whose subcommands stand for the two scripts
const PACKAGED = app.isPackaged;
// (Windows: enlarger-backend.exe, and the venv's Scripts\python.exe)
const WIN = process.platform === 'win32';
const PY = PACKAGED ? path.join(process.resourcesPath, 'backend', 'enlarger-backend', `enlarger-backend${WIN ? '.exe' : ''}`)
  : path.join(ROOT, '.venv', ...(WIN ? ['Scripts', 'python.exe'] : ['bin', 'python']));
const SUBCOMMAND = { 'develop.py': 'develop', 'gui_api.py': 'api' };
const CACHE = path.join(app.getPath('userData'), 'thumbs');
const PREVIEWS = path.join(app.getPath('userData'), 'previews');   // small prints for the exposure preview (gui_api.py serve)
const SETTINGS = path.join(app.getPath('userData'), 'settings.json');
const DEFAULTS = {
  out: path.join(os.homedir(), 'Photos', 'M-Film'),
  quality: 95, half: false, demosaic: 'AHD',
  speed: 'medium',                             // frames at once from the CPUs and the free memory (develop.py --speed)
  contactSheet: false,                         // one JPEG of the roll's prints beside them (develop.py --contact-sheet)
  profiles: [],                                // own profiles on stock films (profile:save): main's alone
  updates: true,                               // look for a new version when the window opens (not the first time)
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
let job = null;            // the develop.py now running: { proc, stopped: false | 'finish' | 'now', soft }

// pictures from disk (thumbnails, prints) through a scheme of our own, so the page needs no file:// access
protocol.registerSchemesAsPrivileged([{ scheme: 'pic', privileges: { standard: true, secure: true, supportFetchAPI: true } }]);

// gone settings, never read and dropped at the next save: ev was an exposure for every frame, replaced by each
// frame's own (develop.py --frame-ev), so an old file must not develop with a hidden offset
// (and jobs, the frames at once, replaced by the speed; luts, a .cube in place of a film's colours, by own profiles:
// migrateLuts moves them over once)
const GONE = ['ev', 'jobs', 'luts'];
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

// ---- the sources (gui_api.py sources, scan-computer, scan-camera, camera-diag, load-roll, unload-roll; sources.py):
// the cards of every system, the photos folder, a camera on a USB cable (only read), and the rolls loaded by hand
// for cameras that keep no roll log, kept in the app's data until they are developed
const ROLLS = path.join(app.getPath('userData'), 'rolls');
// a camera not read in place (gphoto2; ImageCaptureCore on macOS, WPD on Windows) is copied here (cameras.py)
const CAMERA_CACHE = path.join(app.getPath('userData'), 'camera');
// Enlarger's camera helper (macOS, Windows) comes with the package in resources/camera/ (tools/camera/README.md);
// from the source, cameras.py finds it in tools/camera/build/
if (PACKAGED && !process.env.ENLARGER_CAMERA_HELPER) {
  const helper = path.join(process.resourcesPath, 'camera', process.platform === 'win32' ? 'enlarger-camera.exe' : 'enlarger-camera');
  if (fs.existsSync(helper)) process.env.ENLARGER_CAMERA_HELPER = helper;
}

function sourcesIpc() {
  const once = async (args, fail) => {
    let res = null;
    const r = await runPy(['gui_api.py', ...args], (o) => { res = o; });
    return res || { error: fail, detail: r.err };
  };
  const out = () => readSettings().out;
  ipcMain.handle('sources', () => once(['sources', '--out', out(), '--rolls', ROLLS], 'sources_failed'));
  ipcMain.handle('scan-computer', (_e, { out: o } = {}) =>
    once(['scan-computer', '--out', o || out(), '--cache', CACHE], 'scan_failed'));
  // a camera copied into the cache first: its progress goes to the page as 'camera-sync' events; a newer
  // scanCamera stops the copying still running (what was copied whole stays in the cache)
  let camProc = null;
  ipcMain.handle('scan-camera', async (_e, { id } = {}) => {
    if (!id) return { error: 'bad_request' };
    // with its gphoto2 or helper: one process group (POSIX); on Windows the helper ends when its stdin and
    // stdout close with the backend
    if (camProc) { try { if (process.platform === 'win32') camProc.kill(); else process.kill(-camProc.pid, 'SIGTERM'); } catch { /* gone */ } camProc = null; }
    let res = null, me = null;
    const r = await runPy(['gui_api.py', 'scan-camera', '--id', String(id), '--out', out(), '--cache', CACHE,
      '--rolls', ROLLS, '--camera-cache', CAMERA_CACHE],
    (o) => { if (o.event === 'camera-sync') send('camera-sync', o); else res = o; },
    { detached: process.platform !== 'win32', onSpawn: (p) => { me = p; camProc = p; } });
    if (camProc === me) camProc = null;
    return res || { error: 'scan_failed', detail: r.err };
  });
  ipcMain.handle('camera-diag', () => once(['camera-diag'], 'diag_failed'));
  ipcMain.handle('load-roll', (_e, { source, film, files } = {}) => {
    if (job) return { error: 'busy' };
    if (!source || !film || !Array.isArray(files) || !files.length) return { error: 'bad_request' };
    return once(['load-roll', '--rolls', ROLLS, '--source', String(source), '--film', String(film), '--out', out(),
      '--', ...files.map(String)], 'load_failed');
  });
  ipcMain.handle('unload-roll', (_e, { source, id } = {}) => {
    if (job) return { error: 'busy' };
    const n = parseInt(id, 10);
    if (!source || !(n >= 0)) return { error: 'bad_request' };
    return once(['unload-roll', '--rolls', ROLLS, '--source', String(source), '--roll', String(n)], 'unload_failed');
  });
}

// a Python run that answers with JSON lines; onLine gets each object, the promise the exit code and stderr
function runPy(args, onLine, opts = {}) {
  return new Promise((resolve) => {
    if (PACKAGED) args = [SUBCOMMAND[args[0]], ...args.slice(1)];
    // windowsHide: no console window for the backend on Windows
    const proc = spawn(PY, args, { cwd: PACKAGED ? process.resourcesPath : ROOT, detached: !!opts.detached, windowsHide: true, env: { ...process.env, PYTHONUNBUFFERED: '1' } });
    if (opts.onSpawn) opts.onSpawn(proc);
    if (proc.stdin) proc.stdin.on('error', () => { /* a command to a process already gone */ });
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

// the exposure preview's process (preview_server.js, gui_api.py serve): one for as long as the window is open,
// started when first needed and again if it ends; its stdin closing ends it on every system
const previewServer = createPreviewServer({
  start: ({ onLine, onExit }) => {
    let me = null;
    runPy(['gui_api.py', 'serve', PREVIEWS], onLine, { onSpawn: (p) => { me = p; } }).then(onExit);
    return {
      write: (text) => me.stdin.write(text),
      end: () => { try { me.stdin.end(); } catch { /* gone */ } try { me.kill(); } catch { /* gone */ } },
    };
  },
  onEvent: (o) => send('preview', o),
  onSize: (o) => send('frame-size', o),
});

function send(channel, data) {
  if (win && !win.isDestroyed()) win.webContents.send(channel, data);
}

function createWindow() {
  win = new BrowserWindow({
    width: +process.env.MFILM_SHOT_W || 1280, height: 820,   // MFILM_SHOT_W: pictures at another width
    minWidth: 980, minHeight: 640, show: !process.env.MFILM_SHOT,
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
    if (!/^(pv|lin32)-[0-9a-f]+-/.test(n)) continue;
    const p = path.join(PREVIEWS, n);
    try { if (fs.statSync(p).mtimeMs < old) fs.unlinkSync(p); } catch { /* gone */ }
  }
}

// ------------------------------------------------------------------ developing: the speed, own profiles, a new version
//
// The page's side: window.dr.speedInfo, pickFile, saveProfile, removeProfile, checkUpdate, applyUpdate, restartUpdate,
// onUpdate (preload.js). The settings: speed, contactSheet, profiles, updates (DEFAULTS).

const SPEEDS = ['light', 'medium', 'fast'];

// ---- own profiles (profiles.js): stock films with one's own changes, kept in settings.profiles by main alone
// (profile:save, profile:remove), each .cube copied into the app's data (LUTS/<lut.id>.cube); the page names one
// 'custom:<id>' wherever it names a film
const LUTS = path.join(app.getPath('userData'), 'luts');                            // the .cube files, as <id>.cube
const lutPath = (id) => path.join(LUTS, `${id}.cube`);
const newId = () => crypto.randomBytes(8).toString('hex');
const cleanProfile = (q, old, o = {}) => prof.cleanProfile(q, old, { newId, ...o });
const profiles = (s = readSettings()) => prof.validProfiles(s.profiles);
const { profileArgs } = prof;
const filmArgs = (key, o) => prof.filmArgs(key, profiles(), lutPath, o);
const previewArgs = (g) => prof.previewArgs(g, profiles(), lutPath, newId);

// develop.py's options for one roll (j) beyond the old ones: the speed, the roll's EV (develop.py adds each
// frame's to it), the contact sheet, and the film it is developed as (a profile's base and options); null when
// that profile is gone
function developArgs(j, settings) {
  const args = ['--speed', SPEEDS.includes(settings.speed) ? settings.speed : 'medium'];
  if (+j.ev) args.push('--ev', String(+j.ev));
  if (settings.contactSheet) args.push('--contact-sheet');
  const film = filmArgs(j.film);
  return film ? [...args, ...film] : null;
}

// the LUTs of the version before own profiles (settings.luts: a .cube in place of a film's colours), moved once into
// profiles on their film, so none is lost: the profile has the LUT's name and keeps its file
function migrateLuts() {
  let raw;
  try { raw = JSON.parse(fs.readFileSync(SETTINGS, 'utf8')); } catch { return; }
  if (!raw || !('luts' in raw)) return;
  const have = profiles(raw);
  const moved = prof.lutsToProfiles(raw.luts, have, (id) => fs.existsSync(lutPath(id)), Date.now());
  writeSettings({ ...readSettings(), profiles: [...have, ...moved] });   // luts is GONE: dropped as it is written
}

// the profile-check of gui_api.py: whether the profile can be made on its base, with its .cube read
async function checkProfile(p, lutFile) {
  let res = null;
  const r = await runPy(['gui_api.py', 'profile-check', '--film', p.base, ...profileArgs(p, lutFile)], (o) => { res = o; });
  return res || { error: 'check_failed', detail: r.err };
}

const UPDATES = path.join(app.getPath('userData'), 'updates');
let updater = null, restarting = false;
function getUpdater() {
  if (!updater) {
    updater = updates.createUpdater({
      current: app.getVersion(), fetch: (url, init) => net.fetch(url, init), env: process.env,
      // what update_platforms.js needs: where this Enlarger runs from, its arguments for a restart, and where
      // Windows' installer and macOS' zip are fetched to
      packaged: PACKAGED, execPath: process.execPath, argv: process.argv.slice(1), cacheDir: UPDATES,
      userAgent: `Enlarger/${app.getVersion()}`, onEvent: (e) => send('update', e),
    });
  }
  return updater;
}

// The first time Enlarger opens on a computer it asks GitHub nothing: the setting (on by default) is there to be
// seen, and turned off, before the computer first goes to the network on its own. From the second opening on it
// asks. settings.opened says that it has opened before; a settings file without it is from a version before it
// (updates.openedBefore), so that computer is asked too, and opened is written in.
function firstOpening() {
  let raw = null;
  try { raw = JSON.parse(fs.readFileSync(SETTINGS, 'utf8')); } catch { if (fs.existsSync(SETTINGS)) raw = {}; }
  const before = updates.openedBefore(raw);
  if (!raw || !raw.opened) writeSettings({ ...readSettings(), opened: true });
  return !before;
}

// when the window opens, packaged and not turned off, and not for the first time: a new version is told the page
// as { event: 'available', ... }
function checkUpdateOnOpen() {
  if (!PACKAGED || process.env.MFILM_SHOT || !win) return;
  if (firstOpening() || readSettings().updates === false) return;
  win.webContents.once('did-finish-load', async () => {
    const info = await getUpdater().check();
    if (info.available) send('update', { event: 'available', ...info });
  });
}

function developingExtras() {
  // { light, medium, fast }: frames at once at each speed, now (and cores, memory, frame_memory)
  ipcMain.handle('speed-info', async () => {
    let res = null;
    const r = await runPy(['gui_api.py', 'speed'], (o) => { res = o; });
    return res || { error: 'speed_failed', detail: r.err };
  });

  ipcMain.handle('pick-file', async (_e, { title, filters }) => {
    const ok = Array.isArray(filters) ? filters.filter((f) => f && typeof f.name === 'string' && Array.isArray(f.extensions)) : [];
    const r = await dialog.showOpenDialog(win, { title, filters: ok, properties: ['openFile'] });
    return r.canceled ? null : r.filePaths[0];
  });

  // an own profile made (no id) or changed (its id): checked (gui_api.py profile-check), with a new .cube (lutFile,
  // read as lutInput) copied into the app's data first, and kept in settings.profiles. dropLut: without its .cube
  // from now on; lutInput alone: its .cube read as another input. Answers { ok, profile, profiles } or { error, ... }.
  ipcMain.handle('profile:save', async (_e, q = {}) => {
    if (job) return { error: 'busy' };
    const old = q.id ? profiles().find((p) => p.id === q.id) : null;
    if (q.id && !old) return { error: 'not_found' };
    const p = cleanProfile(q, old);
    if (p.error) return p;
    let lut = old && old.lut && !q.dropLut ? { ...old.lut } : null, part = null;
    if (q.lutFile) {
      if (!LUT_INPUTS.includes(q.lutInput)) return { error: 'bad_input' };
      lut = { id: newId(), name: path.basename(String(q.lutFile)).replace(/\.cube$/i, ''), input: q.lutInput };
      part = `${lutPath(lut.id)}.part`;
      try {
        fs.mkdirSync(LUTS, { recursive: true });
        fs.copyFileSync(String(q.lutFile), part);
      } catch (e) { return { error: 'unreadable', detail: String(e) }; }
    } else if (lut && q.lutInput) {
      if (!LUT_INPUTS.includes(q.lutInput)) return { error: 'bad_input' };
      lut.input = q.lutInput;
    }
    const res = await checkProfile({ ...p, lut }, part || (lut && lutPath(lut.id)));
    if (!res.ok) {
      if (part) { try { fs.unlinkSync(part); } catch { /* gone */ } }
      return { error: res.error || 'check_failed', line: res.line, detail: res.detail };
    }
    if (part) {
      fs.renameSync(part, lutPath(lut.id));
      Object.assign(lut, { size: res.size, kind: res.kind, title: res.title || '' });
    }
    p.lut = lut;
    const s = readSettings(), list = profiles(s);
    const next = list.some((x) => x.id === p.id) ? list.map((x) => (x.id === p.id ? p : x)) : [...list, p];
    writeSettings({ ...s, profiles: next });
    // the .cube it had before, when it has another now or none
    if (old && old.lut && (!lut || lut.id !== old.lut.id)) { try { fs.unlinkSync(lutPath(old.lut.id)); } catch { /* gone */ } }
    return { ok: true, profile: p, profiles: next };
  });

  // an own profile taken away, with its .cube; the stock films are never touched
  ipcMain.handle('profile:remove', (_e, id) => {
    if (job) return { error: 'busy' };
    if (!HEX16.test(String(id))) return { error: 'bad_request' };
    const s = readSettings(), list = profiles(s);
    const p = list.find((x) => x.id === id);
    if (!p) return { error: 'not_found' };
    writeSettings({ ...s, profiles: list.filter((x) => x.id !== id) });
    if (p.lut) { try { fs.unlinkSync(lutPath(p.lut.id)); } catch { /* gone */ } }
    return { ok: true, profiles: profiles() };
  });

  ipcMain.handle('update:check', () => getUpdater().check());
  ipcMain.handle('update:apply', () => getUpdater().apply());

  // the new version started in place of this one, as its system puts it in place (update_platforms.js): the
  // AppImage started again, Windows' installer run silently (it starts the new one), the app relaunched on macOS;
  // never while developing
  ipcMain.handle('update:restart', () => {
    if (job) return { error: 'busy' };
    const plan = updater && updater.pending;
    if (!plan) return { error: 'no_update' };
    restarting = true;
    if (plan.relaunch) app.relaunch();
    else startDetached(plan);
    app.quit();
    return { ok: true };
  });
}

function startDetached({ cmd, args, cleanEnv }) {
  const env = { ...process.env };
  for (const k of cleanEnv || []) delete env[k];
  spawn(cmd, args || [], { detached: true, stdio: 'ignore', env, windowsHide: true }).unref();
}

// Windows: a new version fetched but no restart: its installer runs silently as the window closes, so the next
// start is the new one
app.on('will-quit', () => {
  const plan = updater && updater.pending;
  if (!restarting && plan && plan.onQuit) { restarting = true; startDetached(plan.onQuit); }
});

// the installers and zips of updates already installed: gone at the next start (a day on, so an installer
// still running is left alone)
function pruneUpdates() {
  let names = [];
  try { names = fs.readdirSync(UPDATES); } catch { return; }
  for (const n of names) {
    const p = path.join(UPDATES, n);
    try { if (fs.statSync(p).mtimeMs < Date.now() - 864e5) fs.rmSync(p, { recursive: true, force: true }); } catch { /* gone */ }
  }
}

app.whenReady().then(() => {
  prunePreviews();
  pruneUpdates();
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
  // the profiles are kept by main alone (profile:save, profile:remove): a page's older copy of the list must not
  // undo them
  ipcMain.handle('settings:save', (_e, s) => {
    const { luts: _luts, profiles: _profiles, ...rest } = s || {};
    writeSettings({ ...readSettings(), ...rest });
    return readSettings();
  });
  ipcMain.handle('cards', () => findCards());
  sourcesIpc();

  ipcMain.handle('scan', async (_e, { card, out }) => {
    const args = ['gui_api.py', 'scan', '--out', out, '--cache', CACHE, '--rolls', ROLLS];   // the frames' shutter speeds and ISOs kept with the thumbnails; the rolls loaded by hand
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

  // the exposure preview: chosen frames developed small, in groups of one film, exposure and date, one group after
  // another, by the preview process (previewServer); a newer request stops the one still running
  ipcMain.handle('preview', async (_e, { groups }) => {
    if (!Array.isArray(groups)) return false;
    // each group: { files, film (a stock film's key or 'custom:<id>'), ev, key, filmWb, date, large, profile }; its events go
    // back with film: key (the page's name for this film, its profile's state too), else film
    const ask = [];
    for (const g of groups) {
      const { files, film, ev } = g || {};
      if (!Array.isArray(files) || !files.length || (!film && !g.profile)) continue;
      const fa = previewArgs(g);
      if (!fa) { for (const f of files) send('preview', { cr2: f, ev: +ev || 0, film: g.key || film, error: 'no_film' }); continue; }
      // ev: the roll's and the frame's, added up by the page
      ask.push({ files: files.map(String), args: [...fa, '--ev', String(+ev || 0)], ev: +ev || 0, film: g.key || film });
    }
    return previewServer.preview(ask);
  });
  // the roll in the enlarger read small in the background, so a frame clicked shows at once: { files (the roll's
  // frames in order), focus (the one on the easel), film, filmWb, profile } as a preview group has them; files []
  // stops it. Not while a roll is developed (job): it is asked again when that is over
  ipcMain.handle('prefetch', (_e, g = {}) => {
    const files = Array.isArray(g.files) ? g.files : [];
    const fa = files.length ? previewArgs(g) : [];
    if (!fa) return false;
    previewServer.prefetch({ files, focus: g.focus, args: fa });
    return true;
  });

  // the print size of frames (the one on the easel), from their RAWs' tags by the preview process; each comes back as a
  // 'frame-size' event: { cr2, frame: [w, h, border] | null }
  ipcMain.handle('frame-size', (_e, files) => {
    if (!Array.isArray(files) || !files.length) return false;
    previewServer.size(files);
    return true;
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
    previewServer.pause();
    const args = ['gui_api.py', 'keep', '--card', card, '--out', out];
    for (const n of rolls) args.push('--roll', String(parseInt(n, 10)));
    let last = null;
    // a process group of its own, as develop.py's, so stopping it (killTree) ends it on every system
    const r = await runPy(args, (o) => { last = o; send('keep', o); }, { detached: true, onSpawn: (p) => { job.proc = p; } });
    job = null;
    previewServer.resume();
    return last && last.event === 'done' ? last : { error: 'keep_failed', detail: r.err };
  });

  // a roll taken off the computer: only its RAW copies (RAW/) or its whole folder, into the desktop's trash,
  // never deleted outright; only a roll folder (NNN-YYYY-MM-DD) right inside the prints' folder. Of a roll with only
  // its prints, one version: its folder in the roll's, or the prints right in the roll's ('prints')
  ipcMain.handle('trash-roll', async (_e, { dir, out, what }) => {
    if (job) return { error: 'busy' };
    // only a roll's folder (NNN-YYYY-MM-DD, or -2 and on for a second roll of a number and day) right in out
    const target = rollDirs.trashTarget(dir, out, what === 'prints' ? 'all' : what);
    if (!target) return { error: 'bad_request' };
    if (!fs.existsSync(target)) return { error: 'not_found' };
    try {
      const gone = what === 'prints' ? rollDirs.flatPrints(fs.readdirSync(target)).map((n) => path.join(target, n)) : [target];
      for (const p of gone) await shell.trashItem(p);
    } catch (e) { return { error: 'trash_failed', detail: String(e) }; }
    // the roll's folder, when that was its last version (rmdir takes only an empty one)
    if (path.dirname(target) !== path.resolve(String(out))) { try { fs.rmdirSync(path.dirname(target)); } catch { /* not empty */ } }
    return { ok: true };
  });

  // rolls one after another, each a run of develop.py --json; its events go to the page as 'dev'
  ipcMain.handle('develop', async (_e, { card, out, jobs, settings }) => {
    if (job) return { error: 'busy' };
    job = { proc: null, stopped: false, soft: true };
    previewServer.pause();                 // the prefetch would take CPUs from develop.py
    const results = [], sheets = [];
    for (let k = 0; k < jobs.length && !job.stopped; k++) {
      const j = jobs[k];
      // a roll is read from the card, or from its RAWs kept on the computer (j.src: the prints' folder)
      const more = developArgs(j, settings);
      if (!more) { send('dev', { event: 'error', k, roll: j.roll, code: 'profile_gone', text: `roll ${j.roll}: the profile ${j.film} is no longer there` }); continue; }
      const args = ['develop.py', '--json', '--card', j.src || card, '--out', out, '--roll', String(j.roll),
        '--quality', String(settings.quality), '--demosaic', settings.demosaic || 'AHD', '--stdin-control', ...more];
      // the roll's own folder: the photos folder can hold two rolls of one number (the camera counts from 001 again
      // on a new card), and a card's roll can have the number of one kept on the computer
      if (j.dir) args.push('--roll-dir', String(j.dir));
      for (const [n, ev] of Object.entries(j.frameEv || {})) if (+ev) args.push('--frame-ev', `${n}=${+ev}`);
      if (settings.half) args.push('--half');
      if (settings.dust) args.push('--dust');
      if (settings.border) args.push('--border');
      if (settings.date) args.push('--date');
      if (settings.keepRaw) args.push('--keep-raw');   // the RAWs copied to NNN-YYYY-MM-DD/RAW/ as they are developed
      // "Develop again": into a new folder beside the prints already there, or in their place
      if (j.force) args.push(j.replace ? '--replace' : '--force');
      for (const n of j.only || []) args.push('--only', n);
      send('dev', { event: 'roll', k, roll: j.roll });
      // develop.py and its workers (spawned after it starts, so they inherit it) give way to the window, which
      // stays smooth while every core develops
      const r = await runPy(args, (o) => {
        if (o.event === 'contact' && o.ok) sheets.push({ roll: o.roll ?? j.roll, path: o.path, k });
        send('dev', { ...o, k, roll: o.roll ?? j.roll });
      },
        { detached: true, onSpawn: (p) => { job.proc = p; try { os.setPriority(p.pid, 10); } catch { /* as it is */ } } });
      results.push(r);
      if (r.code !== 0 && !job.stopped && r.err.trim()) send('dev', { event: 'error', k, roll: j.roll, text: r.err.trim().split('\n').pop() });
    }
    const stopped = job.stopped;
    job = null;
    previewServer.resume();
    // a print cut off half-way is left as .part, in the roll's folder or a folder of its prints: take it away
    for (const j of jobs) {
      const inside = (d) => { try { return fs.readdirSync(d, { withFileTypes: true }); } catch { return []; } };
      const name = path.basename(String(j.dir || ''));
      const dirs = [j.dir, ...inside(j.dir).filter((e) => e.isDirectory() && parsePrintDir(name, e.name)).map((e) => path.join(j.dir, e.name))];
      for (const d of dirs) {
        for (const e of inside(d)) if (e.name.endsWith('.part')) { try { fs.unlinkSync(path.join(d, e.name)); } catch { /* gone */ } }
      }
    }
    // stopped: whether it was stopped; stop: how ('finish': after the frames in the tray, 'now': at once)
    send('dev', { event: 'all-done', stopped: !!stopped, stop: stopped || null, contact_sheets: sheets });
    return { stopped: !!stopped, stop: stopped || null, results: results.map((r) => r.code), contact_sheets: sheets };
  });

  // stop({ now: false }), "Stop after this frame": develop.py finishes the frames in the tray and starts no other
  // (a line "finish" on its stdin, develop.py --stdin-control), and no other roll is started. stop({ now: true }),
  // "Stop now": develop.py and its workers end at once. Copying RAWs (keep-rolls) has no gentle stop: it ends.
  ipcMain.handle('stop', (_e, { now = true } = {}) => {
    if (!job) return false;
    if (!now && job.soft && job.stopped !== 'now') {
      job.stopped = 'finish';
      try { if (job.proc && job.proc.stdin && job.proc.stdin.writable) job.proc.stdin.write('finish\n'); } catch { /* gone */ }
      send('dev', { event: 'stopping', stop: 'finish' });
      return true;
    }
    job.stopped = 'now';
    // develop.py and its workers are one process group
    if (job.proc) killTree(job.proc);
    if (job.soft) send('dev', { event: 'stopping', stop: 'now' });
    return true;
  });

  developingExtras();
  migrateLuts();
  createWindow();
  checkUpdateOnOpen();
  app.on('activate', () => { if (BrowserWindow.getAllWindows().length === 0) createWindow(); });
});

// develop.py and its workers: one process group (detached) on Linux and macOS; on Windows, which has no process
// groups, the tree under it (taskkill /T: develop.py and the workers it spawned). sync: waited for, as the app
// quits: a taskkill still running would end with the app (Windows ends a non-detached child with its parent)
function killTree(proc, { sync = false } = {}) {
  try {
    if (WIN) {
      const args = ['/pid', String(proc.pid), '/T', '/F'], o = { stdio: 'ignore', windowsHide: true };
      if (sync) spawnSync('taskkill', args, { ...o, timeout: 5000 });
      else spawn('taskkill', args, o).on('error', () => { try { proc.kill(); } catch { /* gone */ } });
    } else {
      try { process.kill(-proc.pid, 'SIGTERM'); } catch { proc.kill('SIGTERM'); }   // not a group of its own: itself
    }
  } catch { /* gone */ }
}

// a develop.py still running must not outlive the window, however the app quits
function killJob() {
  if (job && job.proc) { job.stopped = 'now'; killTree(job.proc, { sync: true }); }
}
app.on('before-quit', () => { killJob(); previewServer.stop(); });
app.on('window-all-closed', () => { killJob(); previewServer.stop(); app.quit(); });
