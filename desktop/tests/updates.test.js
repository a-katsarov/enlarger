// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// gui/updates.js without the network: GitHub's answers are made up here, the "AppImage" is a file in a
// folder of the system's temp, and the minisign key is made here (node:crypto's Ed25519) and signs as minisign
// does.
//
//   node --test desktop/tests/
const test = require('node:test');
const assert = require('node:assert');
const crypto = require('crypto');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { parseVersion, newer, parseSums, createUpdater, parsePublicKey, assetVersion, trustedFile, REPO, PUBLIC_KEY, openedBefore } = require('../gui/updates');
const { jsBlake2b512 } = require('../gui/blake2b');

const { minisignKey } = require('./fake_release');
const KEY = minisignKey();

const REPO_T = 'someone/enlarger';
const NEW = Buffer.from('#!/bin/sh\necho the new Enlarger\n'.repeat(4000));
const sha = (b) => crypto.createHash('sha256').update(b).digest('hex');
const ASSET = 'Enlarger-0.3.0-x86_64.AppImage';
const DL = 'https://github.com/someone/enlarger/releases/download/v0.3.0/';

function release({ tag = 'v0.3.0', sums = `${sha(NEW)}  ${ASSET}\n`, digest, assets, sig = KEY.sign(NEW, { file: ASSET }) } = {}) {
  const list = assets || [
    { name: ASSET, size: NEW.length, browser_download_url: DL + ASSET, ...(digest ? { digest } : {}) },
    { name: 'Enlarger-0.3.0-arm64.AppImage', size: 5, browser_download_url: DL + 'arm64' },
  ];
  if (sums !== null) list.push({ name: 'SHA256SUMS', size: sums.length, browser_download_url: DL + 'SHA256SUMS' });
  if (sig !== null) list.push({ name: `${ASSET}.minisig`, size: sig.length, browser_download_url: DL + ASSET + '.minisig' });
  return {
    sig,
    json: { tag_name: tag, name: `Enlarger ${tag}`, body: '- contact sheets\n- own LUTs', html_url: 'https://github.com/someone/enlarger/releases/tag/' + tag, published_at: '2026-12-20T10:00:00Z', assets: list },
    sums,
  };
}

// a fetch that answers from rel and remembers what it was asked; body: what the AppImage's URL gives
function fakeFetch(rel, { status = 200, body = NEW, fail = false } = {}) {
  const asked = [];
  const fn = async (url, init) => {
    asked.push({ url, init });
    if (fail) throw new TypeError('fetch failed');
    if (url === `https://api.github.com/repos/${REPO_T}/releases/latest`) {
      return new Response(JSON.stringify(rel.json), { status, headers: { 'content-type': 'application/json' } });
    }
    if (url === DL + 'SHA256SUMS') return new Response(rel.sums);
    if (url === DL + ASSET + '.minisig') return new Response(rel.sig);
    if (url === DL + ASSET) return new Response(body, { headers: { 'content-length': String(body.length) } });
    return new Response('not found', { status: 404 });
  };
  fn.asked = asked;
  return fn;
}

function appImage() {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'enlarger-update-'));
  const p = path.join(dir, 'Enlarger-0.2.0-x86_64.AppImage');
  fs.writeFileSync(p, 'the old one', { mode: 0o755 });
  return { dir, p };
}

function updater(fetch, more = {}) {
  const events = [];
  const u = createUpdater({ current: '0.2.0', fetch, repo: REPO_T, publicKey: KEY.pub, platform: 'linux', arch: 'x64', env: {}, onEvent: (e) => events.push(e), ...more });
  u.events = events;
  return u;
}

test('versions', () => {
  assert.deepStrictEqual(parseVersion('v1.2.3'), [1, 2, 3]);
  assert.deepStrictEqual(parseVersion('0.10.0'), [0, 10, 0]);
  assert.strictEqual(parseVersion('v1.2.3-beta.1'), null);
  assert.ok(newer('0.10.0', '0.9.9'));
  assert.ok(newer('1.0.0', '0.99.99'));
  assert.ok(!newer('0.2.0', '0.2.0'));
  assert.ok(!newer('0.1.9', '0.2.0'));
  assert.ok(!newer('nonsense', '0.2.0'));
});

test('SHA256SUMS', () => {
  const h = 'a'.repeat(64);
  assert.deepStrictEqual(parseSums(`${h}  Enlarger.AppImage\n${'B'.repeat(64)} *dist/x.bin\nrubbish\n`),
    { 'Enlarger.AppImage': h, 'x.bin': 'b'.repeat(64) });
});

test('no repository: no check, nothing asked of the network', async () => {
  const f = fakeFetch(release());
  const u = createUpdater({ current: '0.2.0', fetch: f, repo: '', platform: 'linux', env: {} });
  assert.deepStrictEqual(await u.check(), { current: '0.2.0', available: false, error: 'not_configured' });
  assert.strictEqual(f.asked.length, 0);
  assert.strictEqual(REPO, 'a-katsarov/enlarger', "the owner's repository");
});

test('a newer release, with what is new', async () => {
  const f = fakeFetch(release());
  const u = updater(f, { env: { APPIMAGE: '/x/Enlarger.AppImage' } });
  const info = await u.check();
  assert.strictEqual(f.asked[0].url, `https://api.github.com/repos/${REPO_T}/releases/latest`);
  assert.strictEqual(f.asked[0].init.headers.Accept, 'application/vnd.github+json');
  assert.deepStrictEqual(
    { current: info.current, latest: info.latest, available: info.available, notes: info.notes, canApply: info.canApply, size: info.size },
    { current: '0.2.0', latest: '0.3.0', available: true, notes: '- contact sheets\n- own LUTs', canApply: true, size: NEW.length });
  assert.match(info.url, /releases\/tag\/v0\.3\.0$/);
});

test('the same or an older release is not new', async () => {
  for (const tag of ['v0.2.0', 'v0.1.5']) {
    const info = await updater(fakeFetch(release({ tag }))).check();
    assert.strictEqual(info.available, false);
    assert.strictEqual(info.canApply, false);
  }
});

test('GitHub not answering, or no release', async () => {
  assert.strictEqual((await updater(fakeFetch(release(), { fail: true })).check()).error, 'network');
  assert.strictEqual((await updater(fakeFetch(release(), { status: 404 })).check()).error, 'no_release');
  assert.strictEqual((await updater(fakeFetch(release(), { status: 403 })).check()).error, 'rate_limited');
});

// Windows and macOS: tests/update_platforms.test.js
test('from the source: told, not applied', async () => {
  const u = updater(fakeFetch(release()));
  const info = await u.check();
  assert.deepStrictEqual([info.available, info.canApply, info.reason], [true, false, 'not_packaged']);
  assert.deepStrictEqual(await u.apply(), { error: 'not_packaged', url: info.url });
});

test('applied: fetched, checked, put in place of the running AppImage', async () => {
  const { dir, p } = appImage();
  const u = updater(fakeFetch(release()), { env: { APPIMAGE: p } });
  const res = await u.apply();
  assert.deepStrictEqual(res, { ok: true, version: '0.3.0', restart: true });
  assert.ok(fs.readFileSync(p).equals(NEW));
  assert.strictEqual(fs.statSync(p).mode & 0o777, 0o755);
  assert.deepStrictEqual(fs.readdirSync(dir), [path.basename(p)]);
  const kinds = u.events.map((e) => e.event);
  assert.strictEqual(kinds[0], 'start');
  assert.ok(kinds.includes('progress'));
  assert.deepStrictEqual(kinds.slice(-2), ['verifying', 'ready']);
  const last = u.events.filter((e) => e.event === 'progress').pop();
  assert.deepStrictEqual([last.received, last.total], [NEW.length, NEW.length]);
});

test('a download that does not match its SHA-256 is thrown away', async () => {
  const { dir, p } = appImage();
  const bad = Buffer.from(NEW); bad[100] ^= 1;
  const u = updater(fakeFetch(release(), { body: bad }), { env: { APPIMAGE: p } });
  const res = await u.apply();
  assert.strictEqual(res.error, 'checksum_mismatch');
  assert.strictEqual(fs.readFileSync(p, 'utf8'), 'the old one');
  assert.deepStrictEqual(fs.readdirSync(dir), [path.basename(p)]);
  assert.ok(!u.events.some((e) => e.event === 'ready'));
});

test("GitHub's own digest: alone it is enough, against SHA256SUMS they must agree", async () => {
  let { p } = appImage();
  let u = updater(fakeFetch(release({ sums: null, digest: `sha256:${sha(NEW)}` })), { env: { APPIMAGE: p } });
  assert.strictEqual((await u.apply()).ok, true);
  ({ p } = appImage());
  u = updater(fakeFetch(release({ digest: `sha256:${'0'.repeat(64)}` })), { env: { APPIMAGE: p } });
  assert.strictEqual((await u.apply()).error, 'checksum_conflict');
  assert.strictEqual(fs.readFileSync(p, 'utf8'), 'the old one');
});

test('no SHA-256 at all: refused, nothing fetched', async () => {
  const { p } = appImage();
  const f = fakeFetch(release({ sums: null }));
  const u = updater(f, { env: { APPIMAGE: p } });
  assert.strictEqual((await u.apply()).error, 'no_checksum');
  assert.ok(!f.asked.some((a) => a.url === DL + ASSET));
  assert.strictEqual(fs.readFileSync(p, 'utf8'), 'the old one');
});

test('nothing newer: nothing to apply', async () => {
  const { p } = appImage();
  const u = updater(fakeFetch(release({ tag: 'v0.2.0' })), { env: { APPIMAGE: p } });
  assert.deepStrictEqual(await u.apply(), { error: 'no_update' });
});

test('a folder that cannot be written', { skip: process.getuid && process.getuid() === 0 }, async () => {
  const { dir, p } = appImage();
  fs.chmodSync(dir, 0o555);
  try {
    const res = await updater(fakeFetch(release()), { env: { APPIMAGE: p } }).apply();
    assert.strictEqual(res.error, 'not_writable');
  } finally {
    fs.chmodSync(dir, 0o755);
  }
});

// ------------------------------------------------------------------ minisign

test('BLAKE2b-512 in JavaScript, as node has it (Electron has none)', () => {
  for (const n of [0, 1, 127, 128, 129, 256, 257, 100000]) {
    const d = crypto.randomBytes(n);
    assert.strictEqual(jsBlake2b512().update(d).digest().toString('hex'), crypto.createHash('blake2b512').update(d).digest('hex'), `${n} bytes`);
  }
  const d = crypto.randomBytes(1000), h = jsBlake2b512();
  for (let i = 0; i < d.length; i += 77) h.update(d.subarray(i, i + 77));
  assert.strictEqual(h.digest().toString('hex'), crypto.createHash('blake2b512').update(d).digest('hex'));
});

test('a public key as minisign writes it: the base64 line, or the whole minisign.pub', () => {
  const k = parsePublicKey(KEY.pub);
  assert.strictEqual(k.id.length, 8);
  assert.strictEqual(parsePublicKey(`untrusted comment: minisign public key ABC\n${KEY.pub}\n`).id.toString('hex'), k.id.toString('hex'));
  assert.throws(() => parsePublicKey(''), { code: 'no_key' });
  assert.throws(() => parsePublicKey('RWQnotakey'), { code: 'bad_key' });
});

test('signed both ways: the file itself ("Ed") and its BLAKE2b-512 ("ED")', async () => {
  for (const prehash of [true, false]) {
    const { p } = appImage();
    const u = updater(fakeFetch(release({ sig: KEY.sign(NEW, { prehash }) })), { env: { APPIMAGE: p } });
    assert.deepStrictEqual(await u.apply(), { ok: true, version: '0.3.0', restart: true }, `prehash ${prehash}`);
    assert.ok(fs.readFileSync(p).equals(NEW));
  }
});

test('no key in this build: told of, never installed, nothing fetched', async () => {
  const { p } = appImage();
  const f = fakeFetch(release());
  const u = updater(f, { env: { APPIMAGE: p }, publicKey: '' });
  const info = await u.check();
  assert.deepStrictEqual([info.available, info.canApply, info.reason], [true, false, 'no_key']);
  assert.strictEqual((await u.apply()).error, 'no_key');
  assert.ok(!f.asked.some((a) => a.url.startsWith(DL)));
  assert.strictEqual(fs.readFileSync(p, 'utf8'), 'the old one');
  // the owner's key (made 13.12.2026, minisign 0.12): an Ed25519 key the updater takes
  assert.strictEqual(parsePublicKey(PUBLIC_KEY).key.asymmetricKeyType, 'ed25519', "the owner's minisign key, an Ed25519 public key");
});

test('no signature in the release: not installed, the AppImage not fetched', async () => {
  const { p } = appImage();
  const f = fakeFetch(release({ sig: null }));
  const u = updater(f, { env: { APPIMAGE: p } });
  const info = await u.check();
  assert.deepStrictEqual([info.canApply, info.reason], [false, 'no_signature']);
  assert.strictEqual((await u.apply()).error, 'no_signature');
  assert.ok(!f.asked.some((a) => a.url === DL + ASSET));
  assert.strictEqual(fs.readFileSync(p, 'utf8'), 'the old one');
});

test('a wrong signature is refused and the download thrown away', async () => {
  const other = minisignKey();
  const flipped = Buffer.from(NEW); flipped[7] ^= 1;
  const cases = {
    'another key': other.sign(NEW),
    'another key with our id': other.sign(NEW, { keyId: parsePublicKey(KEY.pub).id }),
    'another file': KEY.sign(flipped),
    'another file, unhashed': KEY.sign(flipped, { prehash: false }),
    'a changed trusted comment': KEY.sign(NEW, { tamper: 'timestamp:1\tfile:evil' }),
    'not a signature': 'hello\n',
  };
  for (const [what, sig] of Object.entries(cases)) {
    const { dir, p } = appImage();
    const u = updater(fakeFetch(release({ sig })), { env: { APPIMAGE: p } });
    const res = await u.apply();
    assert.strictEqual(res.error, 'bad_signature', what);
    assert.strictEqual(fs.readFileSync(p, 'utf8'), 'the old one', what);
    assert.deepStrictEqual(fs.readdirSync(dir), [path.basename(p)], what);
    assert.ok(!u.events.some((e) => e.event === 'ready'), what);
  }
});


// ------------------------------------------------------------------ an older signed package is not taken for the latest

test("the version in a package's name, the file a trusted comment names", () => {
  assert.strictEqual(assetVersion('Enlarger-0.3.0-x86_64.AppImage'), '0.3.0');
  assert.strictEqual(assetVersion('Enlarger-Setup-1.12.0-x64.exe'), '1.12.0');
  assert.strictEqual(assetVersion('Enlarger-0.3.0-mac-arm64.zip'), '0.3.0');
  assert.strictEqual(assetVersion('Enlarger.AppImage'), null);
  assert.strictEqual(trustedFile(`timestamp:1765000000\tfile:${ASSET}\thashed`), ASSET);
  assert.strictEqual(trustedFile(`timestamp:1765000000\tfile:${ASSET}`), ASSET);
  assert.strictEqual(trustedFile(`Enlarger ${ASSET}`), null);
});

test('an older signed package renamed as the latest is refused before it is fetched', async () => {
  const old = 'Enlarger-0.2.5-x86_64.AppImage';
  const cases = {
    'signed as another file': KEY.sign(NEW, { file: old }),
    'a trusted comment naming no file': KEY.sign(NEW, { trusted: `Enlarger ${ASSET}` }),
    'a trusted comment naming it inside another name': KEY.sign(NEW, { trusted: `timestamp:1\tfile:x${ASSET}` }),
  };
  for (const [what, sig] of Object.entries(cases)) {
    const { dir, p } = appImage();
    const f = fakeFetch(release({ sig }));
    const u = updater(f, { env: { APPIMAGE: p } });
    const res = await u.apply();
    assert.strictEqual(res.error, 'bad_signature', what);
    assert.ok(!f.asked.some((a) => a.url === DL + ASSET), what);
    assert.strictEqual(fs.readFileSync(p, 'utf8'), 'the old one', what);
    assert.deepStrictEqual(fs.readdirSync(dir), [path.basename(p)], what);
  }
});

test("a package whose name is not of the release's version: told why, never fetched", async () => {
  const { p } = appImage();
  const name = 'Enlarger-0.2.5-x86_64.AppImage';
  const rel = release({
    sums: `${sha(NEW)}  ${name}\n`, sig: KEY.sign(NEW, { file: name }),
    assets: [{ name, size: NEW.length, browser_download_url: DL + ASSET }],
  });
  rel.json.assets.push({ name: `${name}.minisig`, size: 10, browser_download_url: DL + ASSET + '.minisig' });
  const f = fakeFetch(rel);
  const u = updater(f, { env: { APPIMAGE: p } });
  const info = await u.check();
  assert.deepStrictEqual([info.latest, info.available, info.canApply, info.reason], ['0.3.0', true, false, 'version_mismatch']);
  assert.strictEqual((await u.apply()).error, 'version_mismatch');
  assert.ok(!f.asked.some((a) => a.url.startsWith(DL)));
  assert.strictEqual(fs.readFileSync(p, 'utf8'), 'the old one');
});

// ------------------------------------------------------------------ a download that hangs

test('a download that stops sending is given up, and another can start', async () => {
  const { dir, p } = appImage();
  const base = fakeFetch(release());
  let hang = true;
  const f = async (url, init) => {
    if (url !== DL + ASSET || !hang) return base(url, init);
    const body = new ReadableStream({ start(c) { c.enqueue(NEW.subarray(0, 1000)); } });    // and nothing more
    return new Response(body, { headers: { 'content-length': String(NEW.length) } });
  };
  const u = updater(f, { env: { APPIMAGE: p }, stallMs: 150 });
  const t0 = Date.now();
  const res = await u.apply();
  assert.strictEqual(res.error, 'stalled');
  assert.ok(Date.now() - t0 < 5000);
  assert.deepStrictEqual(fs.readdirSync(dir), [path.basename(p)]);
  hang = false;
  assert.deepStrictEqual(await u.apply(), { ok: true, version: '0.3.0', restart: true });
  assert.ok(fs.readFileSync(p).equals(NEW));
});

test('a download that cannot be written ends at once', async () => {
  const { p } = appImage();
  fs.mkdirSync(`${p}.update-part`);               // the download's place is taken by a folder
  const u = updater(fakeFetch(release()), { env: { APPIMAGE: p }, stallMs: 60000 });
  const t0 = Date.now();
  const res = await u.apply();
  assert.ok(res.error && res.error !== 'busy', JSON.stringify(res));
  assert.ok(Date.now() - t0 < 5000);
  assert.strictEqual(fs.readFileSync(p, 'utf8'), 'the old one');
  assert.notStrictEqual((await u.apply()).error, 'busy');
});

test('a settings file without "opened" is from an Enlarger that has opened before', () => {
  assert.equal(openedBefore(null), false);             // no settings file: the first opening
  assert.equal(openedBefore({ opened: true }), true);
  assert.equal(openedBefore({ out: '/home/me/Photos/M-Film', updates: true }), true);
  assert.equal(openedBefore({}), true);                // there, but not readable
});
