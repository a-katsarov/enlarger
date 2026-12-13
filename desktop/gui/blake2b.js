// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// BLAKE2b-512 (RFC 7693), for the minisign signatures of a new version (updates.js): minisign signs the
// BLAKE2b-512 of a large file ("ED"), and Electron's crypto (BoringSSL) has no BLAKE2b, though node's
// (OpenSSL) has. node's is used where there is one; this is the rest, unkeyed, 64 bytes out. The 64-bit words
// are kept as pairs of 32-bit halves (low, high), as V8 is quick with those.
const crypto = require('crypto');

const IV = new Uint32Array([
  0xf3bcc908, 0x6a09e667, 0x84caa73b, 0xbb67ae85, 0xfe94f82b, 0x3c6ef372, 0x5f1d36f1, 0xa54ff53a,
  0xade682d1, 0x510e527f, 0x2b3e6c1f, 0x9b05688c, 0xfb41bd6b, 0x1f83d9ab, 0x137e2179, 0x5be0cd19,
]);
const SIGMA = [
  0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15,
  14, 10, 4, 8, 9, 15, 13, 6, 1, 12, 0, 2, 11, 7, 5, 3,
  11, 8, 12, 0, 5, 2, 15, 13, 10, 14, 3, 6, 7, 1, 9, 4,
  7, 9, 3, 1, 13, 12, 11, 14, 2, 6, 5, 10, 4, 0, 15, 8,
  9, 0, 5, 7, 2, 4, 10, 15, 14, 1, 11, 12, 6, 8, 3, 13,
  2, 12, 6, 10, 0, 11, 8, 3, 4, 13, 7, 5, 15, 14, 1, 9,
  12, 5, 1, 15, 14, 13, 4, 10, 0, 7, 6, 3, 9, 2, 8, 11,
  13, 11, 7, 14, 12, 1, 3, 9, 5, 0, 15, 4, 8, 6, 2, 10,
  6, 15, 14, 9, 11, 3, 0, 8, 12, 2, 13, 7, 1, 4, 10, 5,
  10, 2, 8, 4, 7, 6, 1, 5, 15, 11, 9, 14, 3, 12, 13, 0,
];
// twelve rounds (the first two again), as indices into the 32 halves of the message block
const S2 = Uint8Array.from([...SIGMA, ...SIGMA.slice(0, 32)], (x) => x * 2);

const v = new Uint32Array(32);
const m = new Uint32Array(32);

// v[a] += v[b], 64-bit
function add(a, b) {
  const lo = v[a] + v[b];
  v[a + 1] = v[a + 1] + v[b + 1] + (lo >= 0x100000000 ? 1 : 0);
  v[a] = lo;
}
// v[a] += (lo, hi), 64-bit
function addm(a, lo0, hi0) {
  const lo = v[a] + lo0;
  v[a + 1] = v[a + 1] + hi0 + (lo >= 0x100000000 ? 1 : 0);
  v[a] = lo;
}

function g(a, b, c, d, ix, iy) {
  add(a, b); addm(a, m[ix], m[ix + 1]);
  let x0 = v[d] ^ v[a], x1 = v[d + 1] ^ v[a + 1];
  v[d] = x1; v[d + 1] = x0;                                            // >>> 32
  add(c, d);
  x0 = v[b] ^ v[c]; x1 = v[b + 1] ^ v[c + 1];
  v[b] = (x0 >>> 24) ^ (x1 << 8); v[b + 1] = (x1 >>> 24) ^ (x0 << 8);  // >>> 24
  add(a, b); addm(a, m[iy], m[iy + 1]);
  x0 = v[d] ^ v[a]; x1 = v[d + 1] ^ v[a + 1];
  v[d] = (x0 >>> 16) ^ (x1 << 16); v[d + 1] = (x1 >>> 16) ^ (x0 << 16); // >>> 16
  add(c, d);
  x0 = v[b] ^ v[c]; x1 = v[b + 1] ^ v[c + 1];
  v[b] = (x1 >>> 31) ^ (x0 << 1); v[b + 1] = (x0 >>> 31) ^ (x1 << 1);  // >>> 63
}

// one block of 128 bytes, b from off
function compress(st, b, off, last) {
  for (let i = 0; i < 16; i++) { v[i] = st.h[i]; v[i + 16] = IV[i]; }
  v[24] ^= st.t % 0x100000000;
  v[25] ^= Math.floor(st.t / 0x100000000);
  if (last) { v[28] = ~v[28]; v[29] = ~v[29]; }
  for (let i = 0, j = off; i < 32; i++, j += 4) m[i] = b[j] | (b[j + 1] << 8) | (b[j + 2] << 16) | (b[j + 3] << 24);
  for (let r = 0; r < 12; r++) {
    const s = r * 16;
    g(0, 8, 16, 24, S2[s], S2[s + 1]);
    g(2, 10, 18, 26, S2[s + 2], S2[s + 3]);
    g(4, 12, 20, 28, S2[s + 4], S2[s + 5]);
    g(6, 14, 22, 30, S2[s + 6], S2[s + 7]);
    g(0, 10, 20, 30, S2[s + 8], S2[s + 9]);
    g(2, 12, 22, 24, S2[s + 10], S2[s + 11]);
    g(4, 14, 16, 26, S2[s + 12], S2[s + 13]);
    g(6, 8, 18, 28, S2[s + 14], S2[s + 15]);
  }
  for (let i = 0; i < 16; i++) st.h[i] ^= v[i] ^ v[i + 16];
}

// the pure JavaScript BLAKE2b-512: update(bytes) as often as needed, then digest() (a Buffer of 64)
function jsBlake2b512() {
  const st = { h: new Uint32Array(IV), b: new Uint8Array(128), c: 0, t: 0 };
  st.h[0] ^= 0x01010000 ^ 64;                 // no key, 64 bytes out
  return {
    update(data) {
      let i = 0;
      const len = data.length;
      while (i < len) {
        if (st.c === 128) { st.t += 128; compress(st, st.b, 0, false); st.c = 0; }
        // whole blocks straight from data, when more follows (the last block is kept for digest)
        if (st.c === 0) {
          while (len - i > 128) { st.t += 128; compress(st, data, i, false); i += 128; }
        }
        const n = Math.min(128 - st.c, len - i);
        for (let k = 0; k < n; k++) st.b[st.c + k] = data[i + k];
        st.c += n; i += n;
      }
      return this;
    },
    digest() {
      st.t += st.c;
      st.b.fill(0, st.c);
      compress(st, st.b, 0, true);
      const out = Buffer.alloc(64);
      for (let i = 0; i < 64; i++) out[i] = st.h[i >> 2] >>> (8 * (i & 3));
      return out;
    },
  };
}

// node's own where it has one (OpenSSL), else the one above (Electron)
function blake2b512() {
  try { return crypto.createHash('blake2b512'); } catch { return jsBlake2b512(); }
}

module.exports = { blake2b512, jsBlake2b512 };
