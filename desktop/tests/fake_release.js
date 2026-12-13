// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// For the tests of gui/updates.js: a minisign key made here (node:crypto's Ed25519, signing as minisign
// does), a GitHub release with the packages of every system, signed, and a fetch that answers for it without
// the network.
const crypto = require('crypto');

// a minisign key: { pub (the base64 line of minisign.pub), sign(data, { prehash, file, trusted }) -> .minisig text };
// the trusted comment minisign's own, naming file, unless trusted is given
function minisignKey() {
  const { publicKey, privateKey } = crypto.generateKeyPairSync('ed25519');
  const id = crypto.randomBytes(8);
  const raw = Buffer.from(publicKey.export({ format: 'jwk' }).x, 'base64url');
  const pub = Buffer.concat([Buffer.from('Ed'), id, raw]).toString('base64');
  function sign(data, { prehash = true, file = 'Enlarger-0.3.0-x86_64.AppImage', trusted = `timestamp:1765000000\tfile:${file}\thashed`, keyId = id, tamper } = {}) {
    const msg = prehash ? crypto.createHash('blake2b512').update(data).digest() : data;
    const sig = crypto.sign(null, msg, privateKey);
    const global = crypto.sign(null, Buffer.concat([sig, Buffer.from(trusted)]), privateKey);
    const line = Buffer.concat([Buffer.from(prehash ? 'ED' : 'Ed'), keyId, sig]).toString('base64');
    return `untrusted comment: signature from minisign secret key\n${line}\ntrusted comment: ${tamper || trusted}\n${global.toString('base64')}\n`;
  }
  return { pub, sign };
}

const sha = (b) => crypto.createHash('sha256').update(b).digest('hex');

// a release of version (tag vX.Y.Z) with files { name: Buffer }, as tools/sign_release.sh makes it: SHA256SUMS
// over them all and a .minisig for each (signed by key). unsigned: names left without a signature;
// sigs: names -> signature text in place of the right one
function multiRelease(key, files, { tag = 'v0.3.0', repo = 'someone/enlarger', unsigned = [], sigs = {} } = {}) {
  const dl = `https://github.com/${repo}/releases/download/${tag}/`;
  const served = new Map();
  const assets = [];
  const add = (name, body) => {
    served.set(dl + name, body);
    assets.push({ name, size: body.length, browser_download_url: dl + name });
  };
  for (const [name, body] of Object.entries(files)) add(name, body);
  add('SHA256SUMS', Buffer.from(Object.entries(files).map(([n, b]) => `${sha(b)}  ${n}\n`).join('')));
  for (const [name, body] of Object.entries(files)) {
    if (!unsigned.includes(name)) add(`${name}.minisig`, Buffer.from(sigs[name] || key.sign(body, { file: name })));
  }
  return {
    repo, dl, served,
    json: { tag_name: tag, name: `Enlarger ${tag}`, body: '- what is new', html_url: `https://github.com/${repo}/releases/tag/${tag}`, published_at: '2026-12-20T10:00:00Z', assets },
  };
}

// a fetch answering for rel; replace: { url: Buffer } served in place of the release's own bytes
function releaseFetch(rel, { replace = {} } = {}) {
  const asked = [];
  const fn = async (url, init) => {
    asked.push(url);
    if (url === `https://api.github.com/repos/${rel.repo}/releases/latest`) {
      return new Response(JSON.stringify(rel.json), { headers: { 'content-type': 'application/json' } });
    }
    const body = replace[url] || rel.served.get(url);
    if (!body) return new Response('not found', { status: 404 });
    return new Response(body, { headers: { 'content-length': String(body.length) } });
  };
  fn.asked = asked;
  return fn;
}

module.exports = { minisignKey, multiRelease, releaseFetch, sha };
