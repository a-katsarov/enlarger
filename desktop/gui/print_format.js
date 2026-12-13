// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The print's format and size under the frame on the easel: „Кадър 12 · 3:2 · 5184 × 3456“. The page loads it before
// app.js (index.html); tested in tests/print_format.test.js. The phone has the same rule (mobile/lib/domain/
// print_format.dart).
//
//   printSize([w, h, border], { half, border })   the print as it will come out: frame is the core's (gui_api.py
//       serve: size, darkroom.frame_size): the frame as it is developed, an upright one upright, and the film
//       border's width on each side; with the border it is 2 x border wider and taller, at half size each side is
//       halved, rounded up (as the core's develop does). null when the frame's size is not known.
//   printLabel(frame, { half, border }, dec)   the caption's { format, size }: the format the frame's own (the picture,
//       without the film border), the size the whole file's (printSize); null when the frame's size is not known.
//   printRatio(w, h, dec)   its long side to its short one: the reduced ratio when it is small (3:2, 4:3, 16:9, 7:5),
//       else a common one within 1 % (65:24 for a panorama), else the decimal, dec its decimal sign: 1.48:1.

const RATIOS = [[1, 1], [5, 4], [7, 6], [4, 3], [3, 2], [16, 9], [65, 24]];
const RATIO_SMALL = 16;           // a reduced ratio whose long side is at most this is shown as it is
const RATIO_NEAR = 0.01;          // a common ratio this close (relative) stands for the print's

function printSize(frame, { half = false, border = false } = {}) {
  if (!Array.isArray(frame) || !(frame[0] > 0) || !(frame[1] > 0)) return null;
  let [w, h] = frame;
  const b = border ? Math.max(0, frame[2] | 0) : 0;
  w += 2 * b;
  h += 2 * b;
  if (half) {
    w = Math.ceil(w / 2);
    h = Math.ceil(h / 2);
  }
  return [w, h];
}

function printRatio(w, h, dec = '.') {
  const long = Math.max(w, h), short = Math.min(w, h);
  if (!(short > 0)) return '';
  const gcd = (a, b) => (b ? gcd(b, a % b) : a);
  const g = gcd(long, short);
  if (long / g <= RATIO_SMALL) return `${long / g}:${short / g}`;
  const r = long / short;
  let best = null;
  for (const [a, b] of RATIOS) {
    const d = Math.abs(r - a / b) / (a / b);
    if (d <= RATIO_NEAR && (!best || d < best.d)) best = { a, b, d };
  }
  if (best) return `${best.a}:${best.b}`;
  return `${r.toFixed(2).replace('.', dec)}:1`;
}

function printLabel(frame, paper = {}, dec = '.') {
  const size = printSize(frame, paper);
  if (!size) return null;
  return { format: printRatio(frame[0], frame[1], dec), size: `${size[0]} × ${size[1]}` };
}

if (typeof module !== 'undefined') module.exports = { printSize, printRatio, printLabel };
