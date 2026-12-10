// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// A 35 mm canister for a film stock, drawn in SVG from its colours: no maker's artwork, only its name.
(function () {
  // body, band (label stripe), ink on the band, ink of the number
  const LOOKS = [
    [/^portra/, '#ece6da', '#e7a032', '#1d1a16', '#1d1a16'],
    [/^ektar/, '#8f1d2b', '#f2b533', '#1d1a16', '#f8e9c9'],
    [/^gold/, '#f2b533', '#c3272b', '#fff4dc', '#1d1a16'],
    [/^(tmax|trix)/, '#f2b533', '#1b1a18', '#f2b533', '#1b1a18'],
    [/^kodachrome/, '#f2b533', '#c3272b', '#fff4dc', '#1b1a18'],
    [/^(e100|elitechrome|extracolor)/, '#1e3f7c', '#f2b533', '#1b1a18', '#f8e9c9'],
    [/^elite/, '#d79b2a', '#a8231f', '#fff4dc', '#1b1a18'],
    [/^bw400cn/, '#24221f', '#f2b533', '#1b1a18', '#f2b533'],
    [/^hie/, '#5e1a1a', '#1b1a18', '#e9d3c9', '#f3e3da'],
    [/^(superia|xtra)/, '#1e7a46', '#f4f1ea', '#1e7a46', '#f4f1ea'],
    [/^velvia/, '#4d2d7a', '#f4f1ea', '#4d2d7a', '#f4f1ea'],
    [/^provia/, '#245aa8', '#f4f1ea', '#245aa8', '#f4f1ea'],
    [/^astia/, '#b8507f', '#f4f1ea', '#b8507f', '#f4f1ea'],
    [/^sensia/, '#d1532a', '#f4f1ea', '#d1532a', '#f4f1ea'],
    [/^pro\d/, '#e9ece6', '#1e7a46', '#f4f1ea', '#1e7a46'],
    [/^reala/, '#2b6bb3', '#f4f1ea', '#2b6bb3', '#f4f1ea'],
    [/^acros/, '#2a2927', '#1e7a46', '#f4f1ea', '#e9e5dc'],
    [/^neopan/, '#2a2927', '#8a1f3a', '#f4f1ea', '#e9e5dc'],
    [/^cinestill800/, '#2b1c1a', '#d93c2a', '#fff1e8', '#f3e3da'],
    [/^cinestill400/, '#1c2626', '#2a8a8a', '#eefcfa', '#e3f0ee'],
    [/^xp2/, '#e8e3d8', '#c3272b', '#f4f1ea', '#1b1a18'],
    [/^(hp5|hps|fp4|panf|delta)/, '#f4f1ea', '#1b1a18', '#f4f1ea', '#1b1a18'],
    [/^apx/, '#1b3f8a', '#f4f1ea', '#1b3f8a', '#f4f1ea'],
    [/^(vista|ultra|precisa)/, '#c8202e', '#f4f1ea', '#c8202e', '#f4f1ea'],
    [/^(retro|ortho|ir400)/, '#1b2a3b', '#c62828', '#f4f1ea', '#e7edf3'],
    [/^redscale/, '#7d1717', '#e2463a', '#fff1e8', '#f8e0d8'],
    [/^(xproslide|superia200xpro|elite100xpro)/, '#e2463a', '#1b1a18', '#f4f1ea', '#fff1e8'],
  ];

  function look(key) {
    for (const l of LOOKS) if (l[0].test(key || '')) return l.slice(1);
    return ['#8a8178', '#1b1a18', '#efe9e1', '#1b1a18'];
  }

  function esc(s) { return String(s).replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c])); }

  // the word on the band: the film's name without its speed
  function word(film) {
    if (!film) return '?';
    let w = film.name.replace(/\b\d{2,4}\b/g, '').replace(/\s+/g, ' ').trim();
    if (!w) w = film.name;
    if (w.length > 9) w = w.split(' ')[0];       // Elite Color -> ELITE
    return w.toUpperCase().slice(0, 10);
  }

  let uid = 0;
  window.canisterSVG = function (film, opts = {}) {
    const [body, band, bandInk, numInk] = look(film && film.key);
    const id = 'cn' + (++uid);
    const iso = film ? String(film.iso) : '?';
    const brand = film ? film.brand : '';
    const w = word(film);
    const fs = w.length > 7 ? 7 : 8.5;
    const leader = opts.leader !== false;
    return `<svg class="canister" viewBox="0 0 ${leader ? 84 : 66} 104" aria-hidden="true">
  <defs>
    <linearGradient id="${id}s" x1="0" x2="1">
      <stop offset="0" stop-color="#000" stop-opacity=".38"/><stop offset=".22" stop-color="#fff" stop-opacity=".22"/>
      <stop offset=".45" stop-color="#fff" stop-opacity="0"/><stop offset=".85" stop-color="#000" stop-opacity=".18"/>
      <stop offset="1" stop-color="#000" stop-opacity=".45"/></linearGradient>
    <linearGradient id="${id}m" x1="0" x2="1">
      <stop offset="0" stop-color="#5d5a56"/><stop offset=".3" stop-color="#d9d6d1"/><stop offset=".55" stop-color="#9c9893"/><stop offset="1" stop-color="#3e3c39"/></linearGradient>
  </defs>
  ${leader ? `<g class="leader"><rect x="56" y="46" width="24" height="22" rx="1.5" fill="#3a2a1e"/>
    ${[0, 1, 2, 3].map((i) => `<rect x="${58 + i * 5.5}" y="48" width="3" height="3" rx=".6" fill="#120c08"/><rect x="${58 + i * 5.5}" y="63" width="3" height="3" rx=".6" fill="#120c08"/>`).join('')}</g>` : ''}
  <rect x="24" y="2" width="14" height="7" rx="2" fill="url(#${id}m)"/>
  <rect x="5" y="8" width="52" height="8" rx="3" fill="url(#${id}m)"/>
  <rect x="7" y="15" width="48" height="76" rx="3" fill="${body}"/>
  <rect x="7" y="34" width="48" height="15" fill="${band}"/>
  <text x="31" y="27" text-anchor="middle" font-size="4.6" font-weight="700" fill="${numInk}" opacity=".85" letter-spacing=".6">${esc(brand)}</text>
  <text x="31" y="44.6" text-anchor="middle" font-size="${fs}" font-weight="700" fill="${bandInk}" letter-spacing=".5">${esc(w)}</text>
  <text x="31" y="72" text-anchor="middle" font-size="${iso.length > 3 ? 15 : 19}" font-weight="700" fill="${numInk}">${esc(iso)}</text>
  <rect x="7" y="15" width="48" height="76" rx="3" fill="url(#${id}s)"/>
  <rect x="5" y="89" width="52" height="8" rx="3" fill="url(#${id}m)"/>
</svg>`;
  };
})();
