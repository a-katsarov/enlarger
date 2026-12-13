// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// A new version on each system (gui/updates.js with gui/update_platforms.js), without the network and without
// the systems themselves: one release with the packages of Linux, Windows and macOS, signed with a key made
// here; the "installed" Enlarger is a folder in the system's temp; macOS' ditto and codesign are stand-ins.
//
//   node --test desktop/tests/
const test = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { createUpdater } = require('../gui/updates');
const { minisignKey, multiRelease, releaseFetch } = require('./fake_release');

const KEY = minisignKey();
const FILES = {
  'Enlarger-0.3.0-x86_64.AppImage': Buffer.from('the new AppImage\n'.repeat(3000)),
  'Enlarger-Setup-0.3.0-x64.exe': Buffer.from('MZ the new installer\n'.repeat(2000)),
  'Enlarger-0.3.0-mac-arm64.zip': Buffer.from('PK the new app for Apple silicon\n'.repeat(1500)),
  'Enlarger-0.3.0-mac-x64.zip': Buffer.from('PK the new app for Intel\n'.repeat(1700)),
  'Enlarger-0.3.0-mac-arm64.dmg': Buffer.from('a disk image, to install by hand'),
};
const tmp = () => fs.mkdtempSync(path.join(os.tmpdir(), 'enlarger-update-'));

function updater(platform, more = {}, relOpts = {}, fetchOpts = {}) {
  const rel = multiRelease(KEY, FILES, relOpts);
  const fetch = releaseFetch(rel, fetchOpts);
  const events = [];
  const u = createUpdater({
    current: '0.2.0', fetch, repo: rel.repo, publicKey: KEY.pub, platform, arch: 'x64', env: {}, packaged: true,
    cacheDir: path.join(tmp(), 'updates'), onEvent: (e) => events.push(e), ...more,
  });
  return Object.assign(u, { events, fetch, rel });
}

// an Enlarger installed on Windows: the folder with Enlarger.exe and the NSIS uninstaller
function windowsInstall({ uninstaller = true } = {}) {
  const dir = path.join(tmp(), 'Programs', 'Enlarger');
  fs.mkdirSync(dir, { recursive: true });
  fs.writeFileSync(path.join(dir, 'Enlarger.exe'), 'MZ the old one');
  if (uninstaller) fs.writeFileSync(path.join(dir, 'Uninstall Enlarger.exe'), 'MZ');
  return { dir, exe: path.join(dir, 'Enlarger.exe') };
}

// an Enlarger.app in an Applications folder
function macInstall() {
  const apps = path.join(tmp(), 'Applications');
  const app = path.join(apps, 'Enlarger.app');
  fs.mkdirSync(path.join(app, 'Contents', 'MacOS'), { recursive: true });
  fs.writeFileSync(path.join(app, 'Contents', 'MacOS', 'Enlarger'), 'the old one');
  return { apps, app, exe: path.join(app, 'Contents', 'MacOS', 'Enlarger') };
}

// macOS' ditto and codesign: ditto "unpacks" the zip into an Enlarger.app holding the zip's text, so the test
// can tell which package was put in place; codesign --verify answers code (0: the signature is sound), codesign -dv
// the signer of the app running (mine) and of the new one (theirs): a team's id (Developer ID), 'adhoc', or null
// (not signed)
function macCommands({ codesign = 0, appInZip = true, mine = 'TEAM123456', theirs = 'TEAM123456' } = {}) {
  const calls = [];
  const signer = (team) => {
    if (!team) return { code: 1, stdout: '', stderr: 'code object is not signed at all' };
    if (team === 'adhoc') return { code: 0, stdout: '', stderr: 'Identifier=Enlarger\nSignature=adhoc\nTeamIdentifier=not set\n' };
    return { code: 0, stdout: '', stderr: `Identifier=org.katsarov.enlarger\nAuthority=Developer ID Application: Someone (${team})\nAuthority=Developer ID Certification Authority\nAuthority=Apple Root CA\nTeamIdentifier=${team}\n` };
  };
  const run = async (cmd, args) => {
    calls.push([cmd, ...args]);
    if (cmd === 'codesign' && args[0] === '-dv') return signer(args[args.length - 1].includes('.update') ? theirs : mine);
    if (cmd === 'ditto') {
      const [, , zip, dest] = args;
      const inside = path.join(dest, appInZip ? 'Enlarger.app' : 'README', 'Contents', 'MacOS');
      fs.mkdirSync(inside, { recursive: true });
      fs.writeFileSync(path.join(inside, 'Enlarger'), fs.readFileSync(zip));
      return { code: 0, stdout: '', stderr: '' };
    }
    if (cmd === 'codesign') return { code: codesign, stdout: '', stderr: codesign ? 'a sealed resource is missing or invalid' : '' };
    throw new Error(`unexpected command ${cmd}`);
  };
  run.calls = calls;
  return run;
}

// ------------------------------------------------------------------ each system finds its own package

test('each system and processor finds its own package in the release', async () => {
  const cases = [
    ['linux', 'x64', { env: { APPIMAGE: '/x/E.AppImage' } }, 'Enlarger-0.3.0-x86_64.AppImage'],
    ['win32', 'x64', { execPath: windowsInstall().exe }, 'Enlarger-Setup-0.3.0-x64.exe'],
    ['darwin', 'arm64', { execPath: macInstall().exe }, 'Enlarger-0.3.0-mac-arm64.zip'],
    ['darwin', 'x64', { execPath: macInstall().exe }, 'Enlarger-0.3.0-mac-x64.zip'],
  ];
  for (const [platform, arch, more, name] of cases) {
    const info = await updater(platform, { arch, ...more }).check();
    assert.deepStrictEqual([info.available, info.canApply, info.reason, info.size], [true, true, null, FILES[name].length], `${platform} ${arch}`);
  }
});

test('a system with no package of its own, or none at all', async () => {
  const rel = { 'Enlarger-0.3.0-x86_64.AppImage': FILES['Enlarger-0.3.0-x86_64.AppImage'] };
  const u = createUpdater({ current: '0.2.0', fetch: releaseFetch(multiRelease(KEY, rel)), repo: 'someone/enlarger', publicKey: KEY.pub, platform: 'win32', arch: 'x64', packaged: true, execPath: windowsInstall().exe, env: {} });
  assert.strictEqual((await u.check()).reason, 'no_asset');
  const f = createUpdater({ current: '0.2.0', fetch: releaseFetch(multiRelease(KEY, FILES)), repo: 'someone/enlarger', publicKey: KEY.pub, platform: 'freebsd', env: {} });
  const info = await f.check();
  assert.deepStrictEqual([info.available, info.canApply, info.reason], [true, false, 'unsupported_platform']);
  assert.strictEqual((await f.apply()).error, 'unsupported_platform');
});

// ------------------------------------------------------------------ Linux

test('Linux: the AppImage replaced, and started again with the same arguments', async () => {
  const dir = tmp();
  const p = path.join(dir, 'Enlarger-0.2.0-x86_64.AppImage');
  fs.writeFileSync(p, 'the old one', { mode: 0o755 });
  const u = updater('linux', { env: { APPIMAGE: p }, argv: ['--card', '/media/x/EOS'] });
  assert.deepStrictEqual(await u.apply(), { ok: true, version: '0.3.0', restart: true });
  assert.ok(fs.readFileSync(p).equals(FILES['Enlarger-0.3.0-x86_64.AppImage']));
  assert.strictEqual(fs.statSync(p).mode & 0o777, 0o755);
  assert.deepStrictEqual(u.pending, { cmd: p, args: ['--card', '/media/x/EOS'], cleanEnv: ['APPIMAGE', 'APPDIR', 'ARGV0', 'OWD'] });
});

// ------------------------------------------------------------------ Windows

test('Windows: the installer fetched and checked; it runs silently at the restart, or as the window closes', async () => {
  const { exe } = windowsInstall();
  const u = updater('win32', { execPath: exe });
  assert.deepStrictEqual(await u.apply(), { ok: true, version: '0.3.0', restart: true });
  const setup = u.pending.cmd;
  assert.strictEqual(path.basename(setup), 'Enlarger-Setup-0.3.0-x64.exe');
  assert.ok(fs.readFileSync(setup).equals(FILES['Enlarger-Setup-0.3.0-x64.exe']));
  assert.deepStrictEqual(fs.readdirSync(path.dirname(setup)), ['Enlarger-Setup-0.3.0-x64.exe']);   // no .part left
  assert.deepStrictEqual(u.pending.args, ['/S', '--updated', '--force-run']);
  assert.deepStrictEqual(u.pending.onQuit, { cmd: setup, args: ['/S', '--updated'] });
  assert.strictEqual(fs.readFileSync(exe, 'utf8'), 'MZ the old one');            // the installer replaces it later
  assert.deepStrictEqual(u.events.map((e) => e.event).slice(-2), ['verifying', 'ready']);
});

test('Windows: only an Enlarger installed by its installer is updated', async () => {
  let info = await updater('win32', { execPath: windowsInstall({ uninstaller: false }).exe }).check();
  assert.deepStrictEqual([info.canApply, info.reason], [false, 'not_installed']);
  const u = updater('win32', { packaged: false, execPath: 'C:\\node\\electron.exe' });
  info = await u.check();
  assert.deepStrictEqual([info.canApply, info.reason], [false, 'not_packaged']);
  assert.strictEqual((await u.apply()).error, 'not_packaged');
});

test('Windows: an installer whose signature is wrong never runs', async () => {
  const name = 'Enlarger-Setup-0.3.0-x64.exe';
  const u = updater('win32', { execPath: windowsInstall().exe }, { sigs: { [name]: KEY.sign(Buffer.from('another file'), { file: name }) } });
  const res = await u.apply();
  assert.strictEqual(res.error, 'bad_signature');
  assert.strictEqual(u.pending, null);
  assert.ok(!u.events.some((e) => e.event === 'ready'));
});

test('Windows: an installer that does not match SHA256SUMS is thrown away', async () => {
  const name = 'Enlarger-Setup-0.3.0-x64.exe';
  const bad = Buffer.from(FILES[name]); bad[10] ^= 1;
  const cacheDir = path.join(tmp(), 'updates');
  const u = updater('win32', { execPath: windowsInstall().exe, cacheDir }, {}, { replace: { [`https://github.com/someone/enlarger/releases/download/v0.3.0/${name}`]: bad } });
  assert.strictEqual((await u.apply()).error, 'checksum_mismatch');
  assert.deepStrictEqual(fs.readdirSync(cacheDir), []);
  assert.strictEqual(u.pending, null);
});

// ------------------------------------------------------------------ macOS

test('macOS: the zip unpacked beside the app, its code signature checked, the app swapped, relaunched', async () => {
  const { apps, app, exe } = macInstall();
  const run = macCommands();
  const u = updater('darwin', { arch: 'arm64', execPath: exe, run });
  assert.deepStrictEqual(await u.apply(), { ok: true, version: '0.3.0', restart: true });
  assert.ok(fs.readFileSync(exe).equals(FILES['Enlarger-0.3.0-mac-arm64.zip']));
  assert.deepStrictEqual(fs.readdirSync(apps), ['Enlarger.app']);                // no .update or .old left
  assert.deepStrictEqual(u.pending, { relaunch: true });
  const [mine, ditto, codesign, theirs] = run.calls;
  assert.deepStrictEqual(mine, ['codesign', '-dv', '--verbose=2', app]);
  assert.deepStrictEqual(ditto.slice(0, 3), ['ditto', '-x', '-k']);
  assert.strictEqual(ditto[4], path.join(apps, '.Enlarger.app.update'));
  const fresh = path.join(apps, '.Enlarger.app.update', 'Enlarger.app');
  assert.deepStrictEqual(codesign, ['codesign', '--verify', '--deep', '--strict', fresh]);
  assert.deepStrictEqual(theirs, ['codesign', '-dv', '--verbose=2', fresh]);
  assert.ok(!fs.existsSync(ditto[3]), 'the zip is taken away');
  assert.ok(app);
});

test('macOS: an app whose code signature does not check stays out, the old one stays', async () => {
  const { apps, exe } = macInstall();
  const u = updater('darwin', { arch: 'arm64', execPath: exe, run: macCommands({ codesign: 1 }) });
  const res = await u.apply();
  assert.strictEqual(res.error, 'bad_package');
  assert.strictEqual(fs.readFileSync(exe, 'utf8'), 'the old one');
  assert.deepStrictEqual(fs.readdirSync(apps), ['Enlarger.app']);
  assert.strictEqual(u.pending, null);
});

test("macOS: a signed app takes only the same team's app", async () => {
  for (const theirs of ['OTHERTEAM1', 'adhoc', null]) {
    const { apps, exe } = macInstall();
    const res = await updater('darwin', { arch: 'arm64', execPath: exe, run: macCommands({ theirs }) }).apply();
    assert.strictEqual(res.error, 'bad_package', String(theirs));
    assert.strictEqual(fs.readFileSync(exe, 'utf8'), 'the old one', String(theirs));
    assert.deepStrictEqual(fs.readdirSync(apps), ['Enlarger.app'], String(theirs));
  }
});

test('macOS: a build without a Developer ID (unsigned or ad hoc) is updated on minisign alone', async () => {
  for (const mine of [null, 'adhoc']) {
    const { exe } = macInstall();
    const run = macCommands({ mine, theirs: mine, codesign: 1 });     // codesign --verify would fail: never asked
    const u = updater('darwin', { arch: 'arm64', execPath: exe, run });
    assert.deepStrictEqual(await u.apply(), { ok: true, version: '0.3.0', restart: true }, String(mine));
    assert.ok(fs.readFileSync(exe).equals(FILES['Enlarger-0.3.0-mac-arm64.zip']), String(mine));
    assert.ok(!run.calls.some((c) => c[1] === '--verify'), String(mine));
  }
});

test('macOS: a zip without the app is refused', async () => {
  const { exe } = macInstall();
  const res = await updater('darwin', { arch: 'arm64', execPath: exe, run: macCommands({ appInZip: false }) }).apply();
  assert.strictEqual(res.error, 'bad_package');
  assert.strictEqual(fs.readFileSync(exe, 'utf8'), 'the old one');
});

test('macOS: run from the disk image, or moved by macOS to run (App Translocation): not updated', async () => {
  for (const p of ['/Volumes/Enlarger 0.2.0/Enlarger.app/Contents/MacOS/Enlarger',
    '/private/var/folders/x/AppTranslocation/1234/d/Enlarger.app/Contents/MacOS/Enlarger']) {
    const info = await updater('darwin', { execPath: p }).check();
    assert.deepStrictEqual([info.canApply, info.reason], [false, 'not_installed'], p);
  }
  const info = await updater('darwin', { packaged: false, execPath: '/usr/local/bin/electron' }).check();
  assert.strictEqual(info.reason, 'not_packaged');
});

test('macOS: a signature that does not match: nothing unpacked', async () => {
  const name = 'Enlarger-0.3.0-mac-arm64.zip';
  const run = macCommands();
  const u = updater('darwin', { arch: 'arm64', execPath: macInstall().exe, run }, { sigs: { [name]: KEY.sign(FILES['Enlarger-0.3.0-mac-x64.zip'], { file: name }) } });
  assert.strictEqual((await u.apply()).error, 'bad_signature');
  assert.deepStrictEqual(run.calls, []);
});

// ------------------------------------------------------------------ the signature, on every system

test('on every system: no key in the build, or no signature in the release, and nothing is installed', async () => {
  const systems = [
    ['linux', { env: { APPIMAGE: '/x/E.AppImage' } }, 'Enlarger-0.3.0-x86_64.AppImage'],
    ['win32', { execPath: windowsInstall().exe }, 'Enlarger-Setup-0.3.0-x64.exe'],
    ['darwin', { arch: 'arm64', execPath: macInstall().exe, run: macCommands() }, 'Enlarger-0.3.0-mac-arm64.zip'],
  ];
  for (const [platform, more, name] of systems) {
    let u = updater(platform, { ...more, publicKey: '' });
    assert.strictEqual((await u.check()).reason, 'no_key', platform);
    assert.strictEqual((await u.apply()).error, 'no_key', platform);
    u = updater(platform, more, { unsigned: [name] });
    assert.strictEqual((await u.check()).reason, 'no_signature', platform);
    assert.strictEqual((await u.apply()).error, 'no_signature', platform);
    assert.ok(!u.fetch.asked.some((url) => url.endsWith(name)), `${platform}: the package is not fetched`);
  }
});
