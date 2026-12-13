// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// A new version of Enlarger, from the releases on GitHub: whether there is one and what is new in it
// (check), and, where this system allows, fetching it, checking its SHA-256 and its minisign signature, and
// putting it in place of the one running (apply); the window then offers to restart. For the main process (main.js), which hands in
// what it has (fetch, the version, the AppImage's path), so this file runs under plain node too and is
// tested without the network (tests/updates.test.js).
//
// How the package is put in place on Linux, Windows and macOS: update_platforms.js (PLATFORMS). The checks
// before it (SHA-256 and the minisign signature) are the same on every system.
const crypto = require('crypto');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { blake2b512 } = require('./blake2b');
const { PLATFORMS, run } = require('./update_platforms');

// The GitHub repository whose releases carry Enlarger, as 'OWNER/NAME' (the owner's decision, 12.12.2026).
// Empty: no check is made and check() answers { error: 'not_configured' }.
const REPO = 'a-katsarov/enlarger';

// The minisign public key the releases are signed with: the second line of the owner's minisign.pub
// (minisign -G; desktop/README.md says how), base64 that starts with "RW". The secret key never comes into
// the repository. Empty: a new version is told of but never installed (reason and error 'no_key').
const PUBLIC_KEY = 'RWRX6pDjJKjqgd/FPe/s2AtbeTq4MS6tn3SoMQOl4YRGb4LNFuFGcrJf';

// A release: tag vX.Y.Z, its notes in the body, and among its assets the AppImage
// (Enlarger-X.Y.Z-x86_64.AppImage, electron-builder's artifactName), SHA256SUMS (sha256sum's lines,
// "<hex>  <name>") and the AppImage's minisign signature (<AppImage>.minisig; tools/build_appimage.sh makes
// all three). GitHub's own digest of an asset ("sha256:<hex>") is taken too, and both sums must agree; the
// signature must be the owner's key's (PUBLIC_KEY).
//
// The signature alone says only that the owner once signed these bytes: an older signed package renamed and put
// up as the latest would pass it. So the package's name must carry the release's version (newer than the one
// running), and the signature's trusted comment, which the key signs too, must name the package exactly
// ("file:<name>": minisign writes "timestamp:N<TAB>file:<name><TAB>hashed" unless told otherwise, and
// tools/sign_release.sh and tools/build_appimage.sh leave it so).
const SUMS = /^(SHA256SUMS|SHA256SUMS\.txt|sha256sums\.txt)$/;
const API = 'https://api.github.com';
// no byte of the package for this long: the download is given up (a connection that hangs, not a slow one)
const STALL_MS = 60000;


// "v0.3.0", "0.3.0" -> [0, 3, 0]; anything else (a pre-release too) -> null
function parseVersion(s) {
  const m = /^v?(\d+)\.(\d+)\.(\d+)$/.exec(String(s || '').trim());
  return m ? m.slice(1).map(Number) : null;
}

function newer(a, b) {
  const x = parseVersion(a), y = parseVersion(b);
  if (!x || !y) return false;
  for (let i = 0; i < 3; i++) if (x[i] !== y[i]) return x[i] > y[i];
  return false;
}

// the version a package's name carries: Enlarger-0.3.0-x86_64.AppImage, Enlarger-Setup-0.3.0-x64.exe,
// Enlarger-0.3.0-mac-arm64.zip -> '0.3.0'; null if none
function assetVersion(name) {
  const m = /^Enlarger-(?:Setup-)?(\d+\.\d+\.\d+)-/.exec(String(name || ''));
  return m ? m[1] : null;
}

// the file a trusted comment names: "timestamp:1765000000<TAB>file:NAME<TAB>hashed" -> NAME; null if none
function trustedFile(trusted) {
  const m = /(?:^|\t)file:([^\t]*)/.exec(String(trusted || ''));
  return m ? m[1] : null;
}

// sha256sum's output: { name: hex }
function parseSums(text) {
  const out = {};
  for (const line of String(text).split(/\r?\n/)) {
    const m = /^([0-9a-fA-F]{64})\s+\*?(.+?)\s*$/.exec(line);
    if (m) out[path.basename(m[2])] = m[1].toLowerCase();
  }
  return out;
}

// ------------------------------------------------------------------ minisign
//
// The format (https://jedisct1.github.io/minisign/): a public key is base64 of "Ed", the key's id (8 bytes)
// and its Ed25519 key (32). A .minisig is four lines: "untrusted comment: ...", base64 of the algorithm ("Ed":
// the file itself is signed; "ED": its BLAKE2b-512), the key's id and the signature (64), "trusted comment:
// ...", and base64 of the global signature (64): the signature and the trusted comment's text, signed again.

function codeError(code, message) {
  const e = new Error(message);
  e.code = code;
  return e;
}

// PUBLIC_KEY (the base64 line, or minisign.pub as it is) -> { id, key }; throws 'no_key' or 'bad_key'
function parsePublicKey(text) {
  const line = String(text || '').split(/\r?\n/).map((l) => l.trim()).filter((l) => l && !/^untrusted comment:/i.test(l)).pop();
  if (!line) throw codeError('no_key', 'no minisign public key in this build');
  const raw = Buffer.from(line, 'base64');
  if (raw.length !== 42 || raw.toString('latin1', 0, 2) !== 'Ed') throw codeError('bad_key', 'not a minisign public key');
  const key = crypto.createPublicKey({ key: { kty: 'OKP', crv: 'Ed25519', x: raw.subarray(10).toString('base64url') }, format: 'jwk' });
  return { id: raw.subarray(2, 10), key };
}

// a .minisig's text -> { alg: 'Ed' | 'ED', id, sig, trusted, global }; throws 'bad_signature'
function parseSignature(text) {
  const lines = String(text || '').split(/\r?\n/);
  const bad = (why) => codeError('bad_signature', `the signature cannot be read: ${why}`);
  if (lines.length < 4 || !/^untrusted comment:/.test(lines[0])) throw bad('no untrusted comment');
  const sig = Buffer.from(lines[1].trim(), 'base64');
  if (sig.length !== 74) throw bad('the signature line');
  const alg = sig.toString('latin1', 0, 2);
  if (alg !== 'Ed' && alg !== 'ED') throw bad(`the algorithm ${JSON.stringify(alg)}`);
  const m = /^trusted comment: (.*)$/.exec(lines[2]);
  if (!m) throw bad('no trusted comment');
  const global = Buffer.from(lines[3].trim(), 'base64');
  if (global.length !== 64) throw bad('the global signature');
  return { alg, id: sig.subarray(2, 10), sig: sig.subarray(10), trusted: m[1], global };
}

// whether sigText is pub's signature with its trusted comment unchanged and naming the file name (when name is
// given). Needs no byte of the file, so it is checked before the file is fetched. Throws 'bad_signature'.
function verifyTrusted(pub, sigText, name) {
  const s = parseSignature(sigText);
  if (!s.id.equals(pub.id)) throw codeError('bad_signature', 'signed with another key');
  if (!crypto.verify(null, Buffer.concat([s.sig, Buffer.from(s.trusted, 'utf8')]), pub.key, s.global)) {
    throw codeError('bad_signature', 'the trusted comment does not match its signature');
  }
  if (name != null && trustedFile(s.trusted) !== name) {
    throw codeError('bad_signature', `the signature is of ${JSON.stringify(trustedFile(s.trusted))}, not of ${name}`);
  }
  return s;
}

// whether sigText is pub's signature of the file: blake (its BLAKE2b-512) for "ED", file() (its bytes) for
// "Ed"; and the trusted comment with it, naming name (when given). Throws 'bad_signature'.
function verifySignature(pub, sigText, { blake, file, name }) {
  const s = verifyTrusted(pub, sigText, name);
  const data = s.alg === 'ED' ? blake : file();
  if (!crypto.verify(null, data, pub.key, s.sig)) throw codeError('bad_signature', 'the signature does not match the file');
  return { alg: s.alg, trusted: s.trusted };
}

// ------------------------------------------------------------------ the update

// our codes as they are; the system's: the folder cannot be written, or failed
function errorCode(e) {
  const c = e && e.code;
  if (['EACCES', 'EPERM', 'EROFS'].includes(c)) return 'not_writable';
  if (['ENOSPC', 'EDQUOT'].includes(c)) return 'no_space';
  return typeof c === 'string' && /^[a-z_]+$/.test(c) ? c : 'failed';
}

// opts: { current: '0.2.0', fetch, platform, arch, env, repo, publicKey, onEvent, userAgent,
//         packaged, execPath, argv (the program's own arguments, for a restart), cacheDir (where Windows'
//         installer and macOS' zip are fetched to), run (the system's commands; tests give stand-ins) }
function createUpdater(opts) {
  const repo = opts.repo !== undefined ? opts.repo : REPO;
  const publicKey = opts.publicKey !== undefined ? opts.publicKey : PUBLIC_KEY;
  const platform = opts.platform || process.platform;
  const arch = opts.arch || process.arch;
  const env = opts.env || process.env;
  const fetchFn = opts.fetch;
  const emit = opts.onEvent || (() => {});
  const headers = { Accept: 'application/vnd.github+json', 'User-Agent': opts.userAgent || 'Enlarger' };
  const layer = PLATFORMS[platform] || null;
  const ctx = {
    env, packaged: !!opts.packaged, execPath: opts.execPath || process.execPath, argv: opts.argv || [],
    cacheDir: opts.cacheDir || path.join(os.tmpdir(), 'enlarger-updates'), run: opts.run || run,
  };
  let pending = null;       // what main.js does to restart into the version put in place (PLATFORMS install)
  let last = null;          // the last release looked at: { info, release }
  let busy = false;

  async function getJson(url) {
    const r = await fetchFn(url, { headers, signal: AbortSignal.timeout(15000) });
    if (!r.ok) {
      const e = new Error(`${url}: HTTP ${r.status}`);
      e.code = r.status === 404 ? 'no_release' : r.status === 403 || r.status === 429 ? 'rate_limited' : 'http';
      throw e;
    }
    return r.json();
  }

  // { current, latest, notes, available, name, url, published, canApply, reason }; or { current, error }
  async function check() {
    const current = opts.current;
    if (!repo) return { current, available: false, error: 'not_configured' };
    let rel;
    try {
      rel = await getJson(`${API}/repos/${repo}/releases/latest`);
    } catch (e) {
      return { current, available: false, error: e.code || 'network', detail: String(e.message || e) };
    }
    const latest = String(rel.tag_name || '').replace(/^v/, '');
    const available = newer(latest, current);
    const asset = layer ? (rel.assets || []).find((a) => layer.asset(arch).test(a.name)) || null : null;
    const where = layer ? layer.where(ctx) : { why: 'unsupported_platform' };
    let canApply = false, reason = null;
    if (where.why) reason = where.why;
    else if (!asset) reason = 'no_asset';
    else if (assetVersion(asset.name) !== latest) reason = 'version_mismatch';
    else if (!String(publicKey || '').trim()) reason = 'no_key';
    else if (!sigAsset(rel, asset)) reason = 'no_signature';
    else canApply = true;
    const info = {
      current, latest, available, notes: rel.body || '', name: rel.name || rel.tag_name || '',
      url: rel.html_url || '', published: rel.published_at || null,
      canApply: available && canApply, reason: available ? reason : null,
      size: asset ? asset.size : null,
    };
    last = { info, release: rel, asset };
    return info;
  }

  // the asset's minisign signature among the release's assets
  function sigAsset(release, asset) {
    return (release.assets || []).find((a) => a.name === `${asset.name}.minisig`) || null;
  }

  async function getText(url, what) {
    const r = await fetchFn(url, { headers: { 'User-Agent': headers['User-Agent'] }, signal: AbortSignal.timeout(15000) });
    if (!r.ok) throw codeError('http', `${what}: HTTP ${r.status}`);
    return r.text();
  }

  // the SHA-256 the asset must have: SHA256SUMS of the release and GitHub's digest, which must agree; at
  // least one of them
  async function expectedSum(release, asset) {
    let fromSums = null, fromDigest = null;
    const sums = (release.assets || []).find((a) => SUMS.test(a.name));
    if (sums) fromSums = parseSums(await getText(sums.browser_download_url, 'SHA256SUMS'))[asset.name] || null;
    const m = /^sha256:([0-9a-fA-F]{64})$/.exec(asset.digest || '');
    if (m) fromDigest = m[1].toLowerCase();
    if (fromSums && fromDigest && fromSums !== fromDigest) {
      const e = new Error('SHA256SUMS and GitHub disagree'); e.code = 'checksum_conflict'; throw e;
    }
    const sum = fromSums || fromDigest;
    if (!sum) { const e = new Error(`no SHA-256 for ${asset.name}`); e.code = 'no_checksum'; throw e; }
    return sum;
  }

  // the asset to part, hashed as it comes (SHA-256, and BLAKE2b-512 for the signature); progress as
  // { event: 'progress', received, total }. Never hangs: no byte for stallMs gives up ('stalled'), and a write that
  // fails (a full disk, a folder gone) ends it at once rather than waiting for room that never comes.
  async function download(asset, part) {
    const stallMs = opts.stallMs || STALL_MS;
    const ac = new AbortController();
    let timer = null;
    const stall = () => {
      clearTimeout(timer);
      timer = setTimeout(() => ac.abort(codeError('stalled', `no data from ${asset.name} for ${stallMs / 1000} s`)), stallMs);
    };
    let out = null, reader = null;
    try {
      stall();
      const r = await fetchFn(asset.browser_download_url, { headers: { 'User-Agent': headers['User-Agent'] }, signal: ac.signal });
      if (!r.ok || !r.body) { const e = new Error(`${asset.name}: HTTP ${r.status}`); e.code = 'http'; throw e; }
      const total = +r.headers.get('content-length') || asset.size || 0;
      const hash = crypto.createHash('sha256'), blake = blake2b512();
      out = fs.createWriteStream(part, { mode: 0o644 });
      let failed = null;
      const done = new Promise((resolve, reject) => { out.on('finish', resolve); out.on('error', (e) => { failed = e; reject(e); }); });
      done.catch(() => {});          // awaited below; a write error must not go unhandled meanwhile
      // room in the stream again, or its error
      const room = () => new Promise((res, rej) => {
        if (failed) { rej(failed); return; }
        const ok = () => { out.off('error', bad); res(); };
        const bad = (e) => { out.off('drain', ok); rej(e); };
        out.once('drain', ok);
        out.once('error', bad);
      });
      // the next piece of the body, or the stall's or the write's error, whichever comes first
      reader = r.body.getReader();
      const aborted = new Promise((_res, rej) => ac.signal.addEventListener('abort', () => rej(ac.signal.reason), { once: true }));
      aborted.catch(() => {});
      let received = 0, shown = -1;
      for (;;) {
        const { done: end, value } = await Promise.race([reader.read(), aborted]);
        if (end) break;
        if (failed) throw failed;
        stall();
        hash.update(value);
        blake.update(value);
        received += value.length;
        if (!out.write(value)) await Promise.race([room(), aborted]);
        const pct = total ? Math.floor((received / total) * 100) : -1;
        if (pct !== shown) { shown = pct; emit({ event: 'progress', received, total }); }
      }
      out.end();
      await Promise.race([done, aborted]);
      return { sum: hash.digest('hex'), blake: Buffer.from(blake.digest()), received };
    } catch (e) {
      if (out) out.destroy();
      if (reader) reader.cancel(e).catch(() => {});     // a fetch that does not heed the signal lets go too
      if (ac.signal.aborted && ac.signal.reason && ac.signal.reason.code === 'stalled') throw ac.signal.reason;
      throw e;
    } finally {
      clearTimeout(timer);
      if (!ac.signal.aborted) ac.abort();       // the connection, if anything is left of it
    }
  }

  // fetches the new version, checks it and puts it in place: { ok, version, restart: true }, or { error }
  async function apply() {
    if (busy) return { error: 'busy' };
    busy = true;
    let part = null;
    try {
      if (!last) {
        const c = await check();
        if (c.error) return { error: c.error };
      }
      const { info, release, asset } = last;
      if (!info.available) return { error: 'no_update' };
      const where = layer ? layer.where(ctx) : { why: 'unsupported_platform' };
      if (where.why) return { error: where.why, url: info.url };
      const { target } = where;
      if (!asset) return { error: 'no_asset', url: info.url };
      // the package must be of the release's version: not an older one under the latest tag
      if (assetVersion(asset.name) !== info.latest) return { error: 'version_mismatch', url: info.url };
      // the owner's key, and the release's signature, before anything large is fetched
      if (!String(publicKey || '').trim()) return { error: 'no_key', url: info.url };
      const pub = parsePublicKey(publicKey);
      const sigA = sigAsset(release, asset);
      if (!sigA) return { error: 'no_signature', url: info.url };
      emit({ event: 'start', version: info.latest, total: asset.size || 0 });
      const want = await expectedSum(release, asset);
      const sigText = await getText(sigA.browser_download_url, sigA.name);
      verifyTrusted(pub, sigText, asset.name);
      for (const dir of layer.dirs(ctx, target)) {
        try {
          await fs.promises.mkdir(dir, { recursive: true });
          await fs.promises.access(dir, fs.constants.W_OK);
        } catch {
          return { error: 'not_writable', detail: dir, url: info.url };
        }
      }
      part = layer.part(ctx, asset, target);
      const got = await download(asset, part);
      emit({ event: 'verifying' });
      if ((asset.size && got.received !== asset.size) || got.sum !== want) {
        return { error: 'checksum_mismatch', detail: `${got.sum} != ${want}` };
      }
      verifySignature(pub, sigText, { blake: got.blake, file: () => fs.readFileSync(part), name: asset.name });
      const plan = await layer.install(ctx, part, target, asset);
      part = null;
      pending = plan;
      emit({ event: 'ready', version: info.latest });
      return { ok: true, version: info.latest, restart: true };
    } catch (e) {
      return { error: errorCode(e), detail: String(e.message || e) };
    } finally {
      if (part) { try { await fs.promises.unlink(part); } catch { /* not there */ } }
      busy = false;
    }
  }

  // pending: the restart plan of the version put in place, or null (main.js, update:restart and quitting)
  return { check, apply, get last() { return last && last.info; }, get pending() { return pending; } };
}

// Whether Enlarger has opened on this computer before, from its settings file (raw: the file read, {} when it is
// there but cannot be read, null when there is none). The first opening asks GitHub nothing (main.js
// checkUpdateOnOpen). settings.opened says it has opened; a settings file without it was written by a version from
// before that setting, so it has opened too: else an update would skip the next check.
function openedBefore(raw) {
  return raw !== null && typeof raw === 'object';
}

module.exports = { REPO, PUBLIC_KEY, PLATFORMS, parseVersion, newer, parseSums, parsePublicKey, parseSignature, verifySignature, verifyTrusted, assetVersion, trustedFile, createUpdater, openedBefore };
