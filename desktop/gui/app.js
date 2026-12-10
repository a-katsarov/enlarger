// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// Enlarger, M-Film rolls at the RAW's full resolution: the page. Screens: connect, rolls (with the film shelf and the
// develop drawer), the darkroom while it develops, and lights on when it is done.
'use strict';

const $ = (s, el = document) => el.querySelector(s);
const $$ = (s, el = document) => [...el.querySelectorAll(s)];
const app = $('#app');

const S = {
  env: null, settings: null,
  screen: 'connect', manual: null,     // manual: a folder chosen by hand instead of a card
  data: null, films: {}, filmList: [],
  redo: new Set(),                     // developed rolls marked "Develop again"
  thumbs: {},                           // file path -> pic: url
  filter: 'todo',
  sel: {},                              // roll number -> Set of frame names
  open: new Set(),
  ev: {},                               // roll number -> { frame name -> stops }: each frame's own correction
  focus: null,                          // the focused frame, { roll, name }: the stepper and the keys act on it
  dev: null,
};

// ------------------------------------------------------------------ small things

const ICONS = {
  card: '<path d="M7 3h8l4 4v13a1 1 0 0 1-1 1H7a1 1 0 0 1-1-1V4a1 1 0 0 1 1-1z"/><path d="M10 7v3M13 7v3M16 8v2"/>',
  folder: '<path d="M3 7a2 2 0 0 1 2-2h4l2 2h8a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z"/>',
  chev: '<path d="m9 6 6 6-6 6"/>',
  down: '<path d="m6 9 6 6 6-6"/>',
  x: '<path d="M6 6l12 12M18 6 6 18"/>',
  tick: '<path d="m5 12 4.5 4.5L19 7"/>',
  refresh: '<path d="M20 11a8 8 0 1 0-2.3 5.7M20 5v6h-6"/>',
  plus: '<path d="M12 5v14M5 12h14"/>',
  stop: '<rect x="7" y="7" width="10" height="10" rx="1.5"/>',
  aperture: '<path d="M12 3 4.2 7.5v9L12 21l7.8-4.5v-9z"/><path d="M12 3l1.8 6.2M19.8 7.5l-4.6 4.4M19.8 16.5l-6.2-1.6M12 21l-1.8-6.2M4.2 16.5l4.6-4.4M4.2 7.5l6.2 1.6"/>',
  save: '<path d="M12 4v11M7.5 10.5 12 15l4.5-4.5M5 19h14"/>',
  trash: '<path d="M4 7h16M10 7V4.5h4V7M6.5 7l1 12.5a1 1 0 0 0 1 .9h7a1 1 0 0 0 1-.9l1-12.5M10 11v6M14 11v6"/>',
};
const ico = (n, cls = 'ico') => `<svg class="${cls}" viewBox="0 0 24 24">${ICONS[n]}</svg>`;
const esc = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const pic = (p) => 'pic://f/' + encodeURIComponent(p);
// the words are in i18n.js: t(key, params), and tn(key, n) for a count
const nn3 = (n) => String(n).padStart(3, '0');
const rollName = (n) => t('roll', { nn: nn3(n) });

function day(s) {
  const m = /^(\d{4})-(\d{2})-(\d{2})/.exec(s || '');
  return m ? `${+m[3]} ${t('months')[+m[2] - 1]} ${m[1]}` : '';
}
function bytes(n) {
  if (n == null) return '';
  if (n >= 1e9) return (n / 1e9).toFixed(n >= 1e10 ? 0 : 1) + ' GB';
  return Math.round(n / 1e6) + ' MB';
}
function clock(s) {
  s = Math.max(0, Math.round(s));
  const h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60), x = String(s % 60).padStart(2, '0');
  return h ? `${h}:${String(m).padStart(2, '0')}:${x}` : `${m}:${x}`;
}
function toast(msg, ms = 3500) {
  const t = $('#toast');
  t.textContent = msg;
  t.classList.remove('hidden');
  clearTimeout(toast.t);
  toast.t = setTimeout(() => t.classList.add('hidden'), ms);
}
function kind(f) {
  if (!f) return '';
  if (f.mono) return t('film.bw');
  if (f.slide) return f.process === 'X-PRO' ? t('film.cross') : t('film.slide');
  return t('film.negative');
}
const filmTitle = (f) => (f ? `${f.brand[0] + f.brand.slice(1).toLowerCase()} ${f.name}` : '');

function thumbImg(path, cls = '') {
  const u = S.thumbs[path];
  return u ? `<img class="${cls}" src="${u}" data-thumb="${esc(path)}" alt="">`
    : `<img class="${cls}" data-thumb="${esc(path)}" alt="" style="visibility:hidden">`;
}
// exposure, per frame: its own correction is all there is (no exposure for the whole development)
const frameEv = (r, name) => (S.ev[r.number] || {})[name] || 0;
const effEv = (r, name) => Math.round(frameEv(r, name) * 100) / 100;
const evText = (e) => `${e > 0 ? '+' : ''}${e.toFixed(1)}`;
function setFrameEv(r, name, v) {
  const m = S.ev[r.number] || (S.ev[r.number] = {});
  if (v) m[name] = v; else delete m[name];
}
const isFocus = (r, name) => !!S.focus && S.focus.roll === r.number && S.focus.name === name;
// which frames show the film print rather than the camera's thumbnail. The focused one always, at 0 as well, so
// stepping its exposure compares print with print (the scanner meters each frame: the print at 0 is not the
// camera's JPEG); one whose print at this exposure is here already; one corrected, chosen or not
function showPv(r, fr) {
  const e = effEv(r, fr.name);
  return isFocus(r, fr.name) || !!S.pv[pvKey(fr.cr2, e)] || !!e;
}

// the exposure preview: a frame whose exposure is corrected shows the print itself, developed small with
// that correction (gui_api.py preview), in place of the camera's thumbnail; until it comes, the last preview of
// that frame (or its thumbnail) stays, marked as waiting
S.pv = {};
S.pvLast = {};                          // cr2 -> the preview last shown for it, at any exposure
const pvKey = (cr2, ev) => `${cr2}|${(+ev).toFixed(2)}`;
window.dr.onPreview((d) => {
  const k = pvKey(d.cr2, d.ev);
  if (d.preview) S.pv[k] = S.pvLast[d.cr2] = pic(d.preview);
  for (const im of $$('img[data-pv]')) {
    if (im.dataset.pv !== k) continue;
    if (d.preview) im.src = S.pv[k];
    im.closest('.photo').classList.remove('waiting');
  }
});
let pvTimer = null;
function requestPreviews() {
  clearTimeout(pvTimer);
  pvTimer = setTimeout(() => {
    // the focused frame first, then the rest of its roll, then the other open rolls; one run per film and exposure
    const want = [];
    const open = rolls().filter((x) => S.open.has(x.number) && rollFilm(x));
    open.sort((a, b) => (S.focus && b.number === S.focus.roll) - (S.focus && a.number === S.focus.roll));
    for (const r of open) {
      const s = selOf(r);
      const fs = usable(r).filter((f) => showPv(r, f) && !S.pv[pvKey(f.cr2, effEv(r, f.name))]);
      fs.sort((a, b) => isFocus(r, b.name) - isFocus(r, a.name));
      for (const f of fs) want.push({ cr2: f.cr2, film: r.film, ev: effEv(r, f.name), first: isFocus(r, f.name) });
    }
    const groups = [];
    for (const w of want) {
      let g = groups.find((x) => !x.first && !w.first && x.film === w.film && x.ev === w.ev);
      if (!g) groups.push(g = { film: w.film, ev: w.ev, files: [], first: w.first });
      g.files.push(w.cr2);
    }
    if (groups.length) window.dr.preview(groups.map(({ film, ev, files }) => ({ film, ev, files })));
  }, 350);
}

window.dr.onThumb((d) => {
  if (!d.thumb) return;
  const u = pic(d.thumb);
  S.thumbs[d.cr2] = u;
  for (const im of $$('img[data-thumb]')) {
    if (im.dataset.thumb === d.cr2) { im.src = u; im.style.visibility = ''; }
  }
});

// ------------------------------------------------------------------ rolls and what is chosen

const rolls = () => (S.data ? S.data.rolls : []);
const rollFilm = (r) => S.films[r.film];   // a roll is developed as the film it was shot on
const usable = (r) => r.frames.filter((f) => f.state === 'ok');
const undeveloped = (r) => usable(r).filter((f) => !f.developed);
function selOf(r) { return S.sel[r.number] || (S.sel[r.number] = new Set()); }
function toDevelop(r) {
  const s = selOf(r);
  // a print already in the folder is made again only for a roll marked "Develop again"
  return usable(r).filter((f) => s.has(f.name) && (!f.developed || S.redo.has(r.number)));
}
function chosen() {
  const list = rolls().filter((r) => selOf(r).size && rollFilm(r));
  return { rolls: list, photos: list.reduce((a, r) => a + selOf(r).size, 0), todo: list.reduce((a, r) => a + toDevelop(r).length, 0) };
}
function defaultSelection() {
  S.sel = {};
  for (const r of rolls()) if (rollFilm(r)) S.sel[r.number] = new Set(undeveloped(r).map((f) => f.name));
}

// ------------------------------------------------------------------ connect

// the card going into its slot, in the icon's colours, with its aperture on the label; it slides in over and over
// while the window waits, and stays in while the card is read (.camera.in)
const CAMERA = `<svg class="camera" viewBox="0 0 300 230">
  <defs><clipPath id="slot-top"><rect x="0" y="0" width="300" height="175"/></clipPath>
  <clipPath id="cb"><circle cx="150" cy="108" r="25"/></clipPath></defs>
  <g clip-path="url(#slot-top)"><g class="card-in">
    <path d="M112 20 H188 a8 8 0 0 1 8 8 V140 L178 158 H112 a8 8 0 0 1 -8 -8 V28 a8 8 0 0 1 8 -8 Z" fill="#e9e2d6"/>
    <g fill="#1a1614"><rect x="116" y="128" width="7" height="20" rx="2"/><rect x="128" y="128" width="7" height="20" rx="2"/>
    <rect x="140" y="128" width="7" height="20" rx="2"/><rect x="152" y="128" width="7" height="20" rx="2"/><rect x="164" y="128" width="7" height="20" rx="2"/></g>
    <g transform="translate(0 -36)"><circle cx="150" cy="108" r="30" fill="#1a1614"/><circle cx="150" cy="108" r="25" fill="#d63a26"/>
    <g clip-path="url(#cb)" stroke="#1a1614" stroke-width="2.2"><line x1="150.0" y1="97.0" x2="196.4" y2="123.8"/><line x1="159.5" y1="102.5" x2="159.5" y2="156.1"/><line x1="159.5" y1="113.5" x2="113.1" y2="140.3"/><line x1="150.0" y1="119.0" x2="103.6" y2="92.2"/><line x1="140.5" y1="113.5" x2="140.5" y2="59.9"/><line x1="140.5" y1="102.5" x2="186.9" y2="75.7"/></g>
    <polygon points="150.0,97.0 159.5,102.5 159.5,113.5 150.0,119.0 140.5,113.5 140.5,102.5" fill="#1a1614"/></g>
  </g></g>
  <rect x="70" y="168" width="160" height="14" rx="7" fill="#1a1614" stroke="#3a3430" stroke-width="2"/>
  <rect x="96" y="173" width="108" height="4" rx="2" fill="#000"/>
  <ellipse cx="150" cy="206" rx="100" ry="6" fill="#000" opacity=".45"/>
</svg>`;

function connectScreen(state) {
  S.screen = 'connect';
  S.connectState = state;              // to draw it again in another language
  document.body.classList.remove('safelight');
  $('#source-pill').classList.add('hidden');
  const frames = '<i></i>'.repeat(16);
  let title = t('connect.title'), lede = t('connect.lede'), below = '';
  if (!S.env.python) {
    title = t('connect.setupTitle');
    lede = '';
    below = `<div class="warn-box">${t('connect.noPython')}</div>`;
  } else if (state && state.loading) {
    title = t('connect.found');
    lede = t('connect.opening');
    below = `<div class="cards-list">${sourceCard(state.loading, t('connect.reading'))}</div>`;
  } else if (state && state.cards && state.cards.length > 1) {
    title = t('connect.which');
    lede = t('connect.many');
    below = `<div class="cards-list">${state.cards.map((c) => sourceCard(c, t('memoryCard'), c)).join('')}</div>`;
  }
  app.innerHTML = `<section class="screen connect">
    <div class="rows"><div class="row">${frames}</div><div class="row">${frames}</div></div>
    <div class="center">
      ${state && state.loading ? CAMERA.replace('class="camera"', 'class="camera in"') : CAMERA}
      <h1 class="${state && state.loading ? '' : (S.env.python ? 'pulse' : '')}">${title}</h1>
      ${lede ? `<p class="lede">${lede}</p>` : ''}
      ${below}
      ${S.env.python && !(state && state.loading) ? `<div class="connect-links"><button class="link-btn" data-act="pick-source">${ico('folder')} ${t('connect.otherFolder')}</button>
        ${S.settings && S.settings.keepRaw ? `<button class="link-btn" data-act="open-kept">${ico('folder')} ${t('keptRolls')}</button>` : ''}</div>` : ''}
    </div></section>`;
  bindCommon();
}
function sourceCard(p, sub, open) {
  const name = p.split('/').pop();
  return `<button class="source-card" ${open ? `data-act="open-card" data-card="${esc(open)}"` : ''}>
    <span class="ic">${ico('card')}</span><span><b>${esc(name)}</b><small>${esc(sub)}</small></span><span class="chev">${ico('chev')}</span></button>`;
}

let pollTimer = null;
function startPolling() {
  clearInterval(pollTimer);
  pollTimer = setInterval(poll, 2000);
  poll();
}
async function poll() {
  if (!S.env.python) return;
  const cards = await window.dr.cards();
  if (S.screen === 'connect' && !S.loading) {
    if (cards.length === 1) openSource(cards[0]);
    else if ((cards.length > 1) !== !!poll.many) { poll.many = cards.length > 1; connectScreen({ cards }); }
  } else if (S.screen === 'rolls' && S.data && (!S.manual || S.data.source === 'kept')) {
    if (S.data.source === 'kept') {
      // reading the copies: a card put in meanwhile is offered (a button to it), not opened over them
      const had = (S.cards || []).join('|');
      S.cards = cards;
      if (cards.join('|') !== had) rollsScreen();
      if (cards.length === 1 && !poll.offered) { poll.offered = true; toast(t('toast.cardIn'), 5000); }
      if (!cards.length) poll.offered = false;
      return;
    }
    const here = cards.includes(S.data.card);
    $('#source-pill').classList.toggle('gone', !here);
    if (!here && !poll.gone) toast(t('card.gone') + '.');
    if (here !== !poll.gone) { poll.gone = !here; $('#source-count').textContent = tn('n.roll', S.data.rolls.length) + (poll.gone ? t('source.gone') : ''); }
  }
}

async function openSource(card, manual = false) {
  S.loading = true;
  if (S.screen === 'connect') connectScreen({ loading: card });
  const [res] = await Promise.all([window.dr.scan(card, S.settings.out), new Promise((r) => setTimeout(r, 700))]);
  S.loading = false;
  if (res.error === 'no_dcim') {
    toast(card === S.settings.out ? t('toast.noKept') : t('toast.noDcim'));
    if (S.screen === 'connect') connectScreen();
    return;
  }
  if (res.error || !res.card) { toast(t('toast.readFailed') + (res.detail || '').split('\n').filter(Boolean).pop()); connectScreen(); return; }
  const same = S.data && S.data.card === res.card;
  S.manual = manual ? card : (same ? S.manual : null);
  setData(res, !same);
  rollsScreen();
}
function setData(res, fresh) {
  S.data = res;
  S.data.rolls.sort((a, b) => b.number - a.number);   // the newest roll on top
  S.filmList = res.films;
  S.films = Object.fromEntries(res.films.map((f) => [f.key, f]));
  if (fresh) {
    S.ev = {}; S.focus = null; S.open = new Set(); S.redo = new Set(); defaultSelection();
    // nothing new on the card: show every roll rather than an empty list
    S.filter = rolls().some((r) => undeveloped(r).length) ? 'todo' : 'all';
  }
  else {
    // keep what was chosen, corrected and focused; drop frames that are gone
    for (const r of rolls()) {
      const names = new Set(usable(r).map((f) => f.name));
      // a developed frame chosen on a roll not being redone was developed by the last run: no longer chosen
      const done = new Set(usable(r).filter((f) => f.developed).map((f) => f.name));
      S.sel[r.number] = new Set([...selOf(r)].filter((n) => names.has(n) && (S.redo.has(r.number) || !done.has(n))));
      for (const n of Object.keys(S.ev[r.number] || {})) if (!names.has(n)) setFrameEv(r, n, 0);
    }
    const fr = S.focus && rolls().find((x) => x.number === S.focus.roll);
    if (S.focus && !(fr && usable(fr).some((f) => f.name === S.focus.name))) S.focus = null;
  }
  const files = rolls().flatMap((r) => usable(r).map((f) => f.cr2)).filter((p) => !S.thumbs[p]);
  window.dr.thumbs(files, 480);
}
// the size of the prints in the tray: small for choosing, large for judging the exposure (then they are
// fetched again at a size that stays sharp)
const THUMB_SIZES = { s: ['size.s', 160], m: ['size.m', 260], l: ['size.l', 420] };   // the word's key, the size
S.thumbSize = THUMB_SIZES[localStorage.getItem('thumbSize')] ? localStorage.getItem('thumbSize') : 's';
S.big = new Set();
function bigThumbs() {
  if (S.thumbSize !== 'l') return;
  const files = rolls().filter((r) => S.open.has(r.number)).flatMap((r) => usable(r).map((f) => f.cr2)).filter((p) => !S.big.has(p));
  files.forEach((p) => S.big.add(p));
  if (files.length) window.dr.thumbs(files, 1100);
}

async function rescan() {
  if (!S.data) return;
  const res = await window.dr.scan(S.data.card, S.settings.out);
  if (res.error && S.data.source === 'kept') { S.data = null; connectScreen(); return; }
  if (res.error || !res.card) { toast(t('toast.rereadFailed')); return; }
  setData(res, false);
  if (S.screen === 'rolls') rollsScreen();
}

// ------------------------------------------------------------------ rolls

function rollsScreen() {
  S.screen = 'rolls';
  document.body.classList.remove('safelight');
  const d = S.data;
  const pill = $('#source-pill');
  pill.classList.remove('hidden');
  const kept = d.source === 'kept';
  pill.classList.toggle('kept', kept);
  if (kept) pill.classList.remove('gone');
  $('#source-name').textContent = kept ? t('source.computer') : d.card_name;
  $('#source-count').textContent = tn('n.roll', d.rolls.length) + (!kept && poll.gone ? t('source.gone') : '');
  pill.title = kept ? t('pill.kept', { dir: d.card }) + (S.cards && S.cards.length === 1 ? t('pill.openCard') : t('pill.other')) : (poll.gone ? t('card.gone') : t('pill.cardIn'));
  const scroll = $('.main') ? $('.main').scrollTop : 0;

  const all = rolls();
  const photos = all.reduce((a, r) => a + r.frames.length, 0);
  const left = all.reduce((a, r) => a + undeveloped(r).length, 0);
  const raw = all.reduce((a, r) => a + r.bytes, 0);
  const where = S.where || 'all';
  const atWhere = (r) => where === 'all' || (where === 'card' ? r.on_card : (!r.on_card || r.kept_roll));
  const shown = all.filter((r) => atWhere(r) && (S.filter === 'all' || (S.filter === 'todo' ? undeveloped(r).length > 0 : usable(r).length && !undeveloped(r).length)));
  const both = d.source !== 'kept' && all.some((r) => !r.on_card || r.kept_roll);

  app.innerHTML = `<section class="screen rolls" style="animation:none">
    <aside class="side">
      <div class="panel">
        <div class="ic-big">${ico('card')}</div>
        <h2>${esc(d.source === 'kept' ? t('source.computer') : d.card_name)}</h2>
        <div class="muted" style="font-size:13.5px">${d.source === 'kept' ? t('side.keptSub') : (S.manual ? t('side.folder') : t('memoryCard'))}</div>
        <div class="stats">
          <div class="stat"><b>${all.length}</b><span>${t('stat.rolls')}</span></div>
          <div class="stat"><b>${photos}</b><span>${t('stat.photos')}</span></div>
          <div class="stat"><b>${left}</b><span>${t('stat.todo')}</span></div>
          <div class="stat"><b>${bytes(raw)}</b><span>${t('stat.raw')}</span></div>
        </div>
        ${d.source === 'kept' && S.cards && S.cards.length ? S.cards.map((c) => `<button class="btn small to-card" data-act="open-card" data-card="${esc(c)}">${ico('card')} ${t('side.toCard', { name: esc(c.split('/').pop()) })}</button>`).join('') : ''}
        <button class="btn ghost small" data-act="pick-source">${ico('refresh')} ${t('side.otherSource')}</button>
      </div>
      <div class="panel">
        <div class="kicker">${t('photosGoTo')}</div>
        <button class="folder-btn" data-act="pick-out">${ico('folder')}<span><bdi>${esc(S.settings.out)}</bdi></span>${ico('down')}</button>
        <small>${d.free != null ? t('free', { size: bytes(d.free) }) : ''}</small>
        <small>${t('side.foldersLike', { name: esc(all[0] ? all[0].dir.split('/').pop() : '001-2026-12-05') })}</small>
      </div>
      <div class="kicker" style="padding:0 6px">${t('side.films', { v: esc(d.mfilm_version) })}</div>
      <div class="kicker" style="padding:0 6px">Enlarger ${esc(S.env.version || '')}${S.env.source ? ` (${t('version.source')})` : ''}</div>
    </aside>
    <div class="main">
      <div class="main-head">
        <h1>${t('rolls.title')}</h1>
        ${both ? `<div class="seg">
          <button data-act="where" data-v="card" class="${where === 'card' ? 'on' : ''}">${t('where.card')}</button>
          <button data-act="where" data-v="pc" class="${where === 'pc' ? 'on' : ''}">${t('where.pc')}</button>
          <button data-act="where" data-v="all" class="${where === 'all' ? 'on' : ''}">${t('all')}</button>
        </div>` : ''}
        <div class="seg">
          <button data-act="filter" data-v="todo" class="${S.filter === 'todo' ? 'on' : ''}">${t('filter.todo')}</button>
          <button data-act="filter" data-v="all" class="${S.filter === 'all' ? 'on' : ''}">${t('all')}</button>
          <button data-act="filter" data-v="dev" class="${S.filter === 'dev' ? 'on' : ''}">${t('filter.dev')}</button>
        </div>
        <button class="link-btn" data-act="select-all">${t('selectAll')}</button>
      </div>
      ${shown.length ? shown.map(rollCard).join('') : `<div class="empty"><h2>${S.filter === 'todo' ? t('empty.allDone') : t('empty.none')}</h2>
        <p>${all.length ? t('empty.seeAll') : t('empty.noRolls')}</p></div>`}
    </div>
    <div class="dock" id="dock"></div>
  </section>`;
  $('.main').scrollTop = scroll;
  dock();
  // the tools above the prints stick under the page's header as the prints scroll by
  const head = $('.main-head'), main = head && head.closest('.main');
  if (head && main) new ResizeObserver(() => main.style.setProperty('--head-h', (head.offsetHeight - parseFloat(getComputedStyle(head).paddingBottom)) + 'px')).observe(head);
  bindCommon();
}

function rollCard(r) {
  // the camera kept only the last line of this roll's log: no film, no frames
  if (r.broken) {
    const m = /after (\d+) of (\d+)/.exec(r.note || '');
    const had = m ? t('broken.had', { a: m[1], b: m[2] }) : '';
    return `<article class="roll broken" data-roll="${r.number}">
      ${trashBtn(r)}
      <div class="meta-line">${rollName(r.number)}</div>
      <p>${t('broken.text', { had })}</p>
    </article>`;
  }
  const f = rollFilm(r);
  const orig = S.films[r.film];
  const s = selOf(r);
  const u = usable(r);
  const open = S.open.has(r.number);
  const n = u.length, k = [...s].length;
  const st = k === 0 ? '' : (k === n ? 'on' : 'some');
  const dev = n && !undeveloped(r).length;
  const badges = [];
  if (r.on_card && !r.rewound && !r.broken) badges.push(`<button class="badge accent rewind" data-act="rewind-roll" title="${t('badge.rewindTitle')}">${t('badge.rewind')}</button>`);
  if (!f) badges.push(`<span class="badge red">${t('badge.unknownFilm')}</span>`);
  const meta = [t('meta.frames', { n: r.frames.length, m: r.exposures }), bytes(r.bytes), kind(f), f ? `ISO ${f.iso}` : r.film].filter(Boolean).join(' · ');
  const strip = r.frames.slice(0, 40).map((fr) => (fr.state === 'ok' ? thumbImg(fr.cr2, fr.developed ? 'dev' : '') : '<span class="ph"></span>')).join('');
  return `<article class="roll ${k ? 'sel' : ''} ${open ? 'open' : ''}" data-roll="${r.number}">
    <div class="roll-top">
      ${canisterSVG(f || orig || { key: r.film, brand: '', name: r.film, iso: '?' })}
      <div>
        <div class="meta-line">${rollName(r.number)} · ${day(r.loaded)}${placeTags(r)}</div>
        <h3>${esc(f ? filmTitle(f) : r.film)}</h3>
        <div class="sub">${esc(meta)}</div>
      </div>
      <div class="acts">
        <div class="line">${badges.join('')}</div>
        <div class="line">
          ${keepBtn(r)}${trashBtn(r)}
          <button class="frames-btn" data-act="toggle-open">${t('frames')} ${ico('down')}</button>
          ${dev && !S.redo.has(r.number) ? ''
    : `<button class="check ${st}" data-act="toggle-roll" ${n && f ? '' : 'disabled'} title="${t('wholeRoll')}"><svg viewBox="0 0 24 24">${ICONS.tick}</svg></button>`}
        </div>
      </div>
    </div>
    <div class="strip">${strip}</div>
    ${open ? rollBody(r, f) : ''}
  </article>`;
}

function frameHTML(r, fr) {
  if (fr.state !== 'ok') {
    return `<div class="frame na"><div><b>${String(fr.no).padStart(2, '0')}</b><br>${fr.state === 'jpeg' ? t('frame.jpeg') : t('frame.noRaw')}</div></div>`;
  }
  const f = rollFilm(r);
  const on = selOf(r).has(fr.name), focus = isFocus(r, fr.name);
  const time = (fr.when.split(' ')[1] || '').slice(0, 5);
  // the caption: aperture, shutter speed, ISO and the time it was taken, what is known of them; a narrow print
  // drops the time, then shortens the last (app.css), and the whole line is its tooltip
  const shot = [fr.fstop && 'f/' + fr.fstop, fr.shutter, fr.iso && 'ISO ' + fr.iso, time].filter(Boolean);
  const cap = [[fr.fstop && 'f/' + fr.fstop, ''], [fr.shutter, 'sh'], [fr.iso && 'ISO ' + fr.iso, 'iso'], [time, 'tm']]
    .filter(([v]) => v).map(([v, c]) => `<span class="f ${c}">${esc(v)}</span>`).join('');
  // each print lies a little askew in the tray, the same way every time
  const tilt = (((fr.no * 37) % 7) - 3) * 0.28;
  const own = frameEv(r, fr.name), pev = f ? effEv(r, fr.name) : 0;
  const pv = f && showPv(r, fr), u = pv && S.pv[pvKey(fr.cr2, pev)];
  // until the print comes: the last print of this frame, else its thumbnail, dimmed under a spinner
  const img = pv ? `<img data-pv="${esc(pvKey(fr.cr2, pev))}" src="${u || S.pvLast[fr.cr2] || S.thumbs[fr.cr2] || ''}" alt="">` : thumbImg(fr.cr2);
  const tag = own ? `<span class="pv-tag">${evText(own)} EV</span>` : (focus && pv ? '<span class="pv-tag zero">0 EV</span>' : '');
  // a click on the print focuses it; its box in the corner chooses it
  return `<div class="frame ${on ? 'on' : ''} ${focus ? 'focus' : ''}" style="--r:${tilt.toFixed(2)}deg" data-act="focus-frame" data-name="${esc(fr.name)}">
      <div class="photo ${pv && !u ? 'waiting' : ''}">${img}${tag}${pv ? '<i class="pv-spin"></i>' : ''}</div>
      <div class="margin" title="${esc(shot.join(' · '))}"><b>${String(fr.no).padStart(2, '0')}</b>${cap}
        ${fr.developed ? `<span class="devd" title="${esc(fr.jpg)}">${ico('tick', '')}<span class="w">${t('frame.developed')}</span></span>` : ''}</div>
      <button class="check-hit" data-act="toggle-frame" title="${on ? t('frame.unselect') : t('frame.select')}"><span class="check ${on ? 'on' : ''}"><svg viewBox="0 0 24 24">${ICONS.tick}</svg></span></button>
    </div>`;
}

function rollBody(r, f) {
  const s = selOf(r);
  const frames = r.frames.map((fr) => frameHTML(r, fr)).join('');
  return `<div class="roll-body">
    <div class="roll-tools">
      ${stepper(r)}
      <div class="seg small" title="${t('tools.size')}">${Object.entries(THUMB_SIZES).map(([k, [w]]) => `<button data-act="thumb-size" data-v="${k}" class="${k === S.thumbSize ? 'on' : ''}">${t(w)}</button>`).join('')}</div>
      <span class="spacer"></span>
      <span class="badge grey" title="${t('tools.chosen', { k: s.size, n: usable(r).length })}"><span class="long">${t('tools.chosen', { k: s.size, n: usable(r).length })}</span><span class="short">${s.size}/${usable(r).length}</span></span>
      <button class="link-btn" data-act="sel-frames" data-v="all">${t('all')}</button>
      <button class="link-btn" data-act="sel-frames" data-v="new">${t('sel.new')}</button>
      <button class="link-btn" data-act="sel-frames" data-v="none">${t('sel.none')}</button>
    </div>
    <div class="tray-bed"><div class="grid" style="--thumb:${THUMB_SIZES[S.thumbSize][1]}px">${frames}</div></div>
  </div>`;
}

// the exposure of the roll's focused frame: + brighter, − darker; without a focused frame it waits for one
function stepper(r) {
  const fr = S.focus && S.focus.roll === r.number && usable(r).find((x) => x.name === S.focus.name);
  if (!fr) {
    // short, so the toolbar keeps to one line; what to do is in the tooltip
    return `<div class="stepper off" title="${t('stepper.offTitle')}">
      <button data-act="ev" data-d="-0.3" disabled>−</button><b>EV —</b><button data-act="ev" data-d="0.3" disabled>+</button></div>`;
  }
  return `<div class="stepper" title="${t('stepper.title')}">
    <button data-act="ev" data-d="-0.3">−</button><b>${t('stepper.frame', { no: String(fr.no).padStart(2, '0'), ev: evText(frameEv(r, fr.name)) })}</b><button data-act="ev" data-d="0.3">+</button></div>`;
}

function dock() {
  const el = $('#dock');
  if (!el) return;
  const c = chosen();
  el.innerHTML = c.photos ? `<div class="bar">
    <div><b>${tn('n.roll', c.rolls.length)} · ${tn('n.photo', c.photos)}</b>
      <small>${c.todo === c.photos ? t('dock.todo', { n: c.todo }) : t('dock.todoDone', { n: c.todo, m: c.photos - c.todo })}</small></div>
    <button class="link-btn" data-act="clear">${t('dock.clear')}</button>
    <button class="btn" data-act="open-drawer">${ico('aperture')} ${t('dock.develop')}</button>
  </div>` : '';
}

// focus moves without redrawing the prints: only the rings and the steppers of the rolls it leaves and enters
function setFocus(f, scroll = false) {
  const old = S.focus;
  S.focus = f;
  for (const n of new Set([old && old.roll, f && f.roll].filter((x) => x != null))) {
    const r = rolls().find((x) => x.number === n), el = $(`.roll[data-roll="${n}"]`);
    if (!r || !el) continue;
    // the frame focus leaves and the one it enters are drawn again: the focused one shows its film print
    for (const fe of $$('.frame[data-name]', el)) {
      const name = fe.dataset.name;
      if (!(old && old.roll === n && old.name === name) && !(f && f.roll === n && f.name === name)) continue;
      const fr = usable(r).find((x) => x.name === name);
      if (fr) fe.outerHTML = frameHTML(r, fr);
    }
    const st = $('.stepper', el);
    if (st) st.outerHTML = stepper(r);
  }
  if (scroll && f) {
    const fe = $$(`.roll[data-roll="${f.roll}"] .frame[data-name]`).find((x) => x.dataset.name === f.name);
    if (fe) fe.scrollIntoView({ block: 'nearest' });
  }
  requestPreviews();
}

// the focused frame's exposure, d stops more; what is chosen stays as it is
function nudgeEv(r, name, d) {
  if (!rollFilm(r)) { toast(t('unknownFilmToast')); return; }
  const v = Math.max(-3, Math.min(3, Math.round((frameEv(r, name) + d) * 10) / 10));
  setFrameEv(r, name, v);
  rerenderRoll(r.number);
}

function rerenderRoll(n) {
  const r = rolls().find((x) => x.number === n);
  const el = $(`.roll[data-roll="${n}"]`);
  if (!r || !el) return rollsScreen();
  el.outerHTML = rollCard(r);
  dock();
  requestPreviews();
}

// ------------------------------------------------------------------ deleting a roll from the card

// only a roll the camera is done with: rewound, or broken (its log lost the header). A roll
// still in the camera keeps growing its log; deleting it would leave a broken one.
// where the roll is: on the card, on the computer (its prints or its RAWs), and how many of its RAWs are kept there
function placeTags(r) {
  const n = r.frames.length;
  const kept = r.frames.filter((x) => x.kept).length, prints = r.frames.filter((x) => x.developed).length;
  const tags = [];
  if (r.on_card) tags.push(`<span class="place ${poll.gone ? 'off' : 'card'}" title="${poll.gone ? t('card.gone') : t('place.cardTitle')}">${t('place.card')}</span>`);
  const u = usable(r).length;      // the frames that can be developed: the share of them developed
  if (prints) tags.push(`<span class="place dev ${prints < u ? 'part' : ''}" title="${t('place.devTitle', { photos: tn('n.devPhoto', prints), dir: esc(r.dir) })}">${t('place.dev')}${prints < u ? ` ${prints}/${u}` : ''}</span>`);
  if (kept) tags.push(`<span class="place raw ${kept < n ? 'part' : ''}" title="${t('place.rawTitle', { k: kept, n, dir: esc(r.dir) })}">${t('place.raw')}${kept < n ? ` ${kept}/${n}` : ''}</span>`);
  return tags.length ? `<span class="places">${tags.join('')}</span>` : '';
}

function keepBtn(r) {
  if (!r.on_card || r.broken) return '';
  const ok = usable(r).filter((f) => f.kept).length;
  if (ok === usable(r).length) return '';
  return `<button class="trash" data-act="keep-roll" title="${t('keep.title', { already: ok ? t('keep.already', { k: ok, n: usable(r).length }) : '' })}">${ico('save')}</button>`;
}

function trashBtn(r) {
  if (!r.on_card) return `<button class="trash" data-act="trash-roll" title="${t('trash.computer')}">${ico('trash')}</button>`;
  const ok = r.rewound || r.broken;
  return `<button class="trash ${ok ? '' : 'off'}" data-act="delete-roll" aria-disabled="${!ok}"
    title="${ok ? t('trash.card') : t('trash.inCamera')}">${ico('trash')}</button>`;
}

// the RAWs of a roll already developed, copied to the computer without developing it again
async function keepRoll(r) {
  const nn = String(r.number).padStart(3, '0');
  toast(t('keep.copying', { nn }), 60000);
  const res = await window.dr.keepRolls(S.data.card, S.settings.out, [r.number]);
  if (res.error === 'busy') { toast(t('busy.copy')); return; }
  if (res.error) { toast(t('keep.failed', { nn }), 6000); return; }
  toast(res.failed ? t('keep.partFailed', { nn, k: res.failed }) : t('keep.done', { nn, total: res.total }), 5000);
  await rescan();
}
window.dr.onKeep((o) => {
  if (o.event === 'frame') toast(t('keep.progress', { nn: nn3(o.roll), done: o.done, total: o.total }), 60000);
});

// taking a roll off the computer: its RAW copies only, or the whole folder with the prints; into the trash
function computerDeleteModal(r) {
  const nn = String(r.number).padStart(3, '0');
  const kept = usable(r).filter((f) => f.kept).length, prints = usable(r).filter((f) => f.developed).length;
  const fromKept = !r.on_card;
  let what = kept ? 'raw' : 'all';
  const root = $('#modal-root');
  const choice = (k, title, sub, off) => `<label class="del-choice ${off ? 'off' : ''}"><input type="radio" name="what" value="${k}" ${k === what ? 'checked' : ''} ${off ? 'disabled' : ''}>
    <span><b>${title}</b><small>${sub}</small></span></label>`;
  root.innerHTML = `<div class="overlay"><div class="modal del-modal">
    <div class="modal-head"><h2>${t('cdel.title', { nn })}</h2><button class="close" data-x>${ico('x')}</button></div>
    <div class="del-body">
      <p>${t('cdel.in', { dir: esc(r.dir) })}</p>
      ${choice('raw', t('cdel.raw'), kept ? t('cdel.rawSub', { files: tn('n.rawFile', kept) }) + (fromKept ? t('cdel.rawSubKept') : '') : t('cdel.noRaw'), !kept)}
      ${choice('all', t('wholeRoll'), t('cdel.allSub', { photos: tn('n.photo', prints), copies: kept ? t('cdel.and', { copies: tn('n.rawCopy', kept) }) : '' }), false)}
      <p class="del-total">${t('cdel.total')}</p>
    </div>
    <div class="modal-foot">
      <button class="btn ghost small" data-x>${t('cancel')}</button>
      <button class="btn danger small" data-go>${ico('trash')} ${t('cdel.go')}</button>
    </div>
  </div></div>`;
  const close = () => { root.innerHTML = ''; };
  const ov = $('.overlay', root), go = $('[data-go]', root);
  ov.addEventListener('change', (e) => { if (e.target.name === 'what') what = e.target.value; });
  ov.addEventListener('click', async (e) => {
    if (e.target === ov || e.target.closest('[data-x]')) return close();
    if (!e.target.closest('[data-go]') || go.disabled) return;
    go.disabled = true;
    const res = await window.dr.trashRoll(r.dir, S.settings.out, what);
    close();
    if (res.error === 'busy') toast(t('busy.copy'));
    else if (res.error) toast(t('cdel.failed', { nn }), 5000);
    else toast(what === 'raw' ? t('cdel.rawDone', { nn }) : t('cdel.allDone', { nn }), 5000);
    await rescan();
  });
}

// rewinding from here: what the camera's "Rewind roll" does, written to the card for it
async function rewindModal(r) {
  const card = S.data.card, nn = String(r.number).padStart(3, '0');
  const dry = await window.dr.rewindRoll(card, r.number, true);
  if (dry.error === 'busy') { toast(t('busy.write')); return; }
  if (dry.error) { toast(dry.error === 'already' ? t('rewind.already') : t('card.unreadable')); return; }
  const left = dry.exposures - dry.shot;
  const root = $('#modal-root');
  root.innerHTML = `<div class="overlay"><div class="modal del-modal">
    <div class="modal-head"><h2>${t('rewind.title', { nn })}</h2><button class="close" data-x>${ico('x')}</button></div>
    <div class="del-body">
      <p>${t('rewind.text')}</p>
      <ul class="del-list">
        <li><b>${t('rewind.shot')}</b><span>${t('nOfM', { n: dry.shot, m: dry.exposures })}</span></li>
        <li><b>${t('rewind.logLine')}</b><span>${esc(base(dry.log))}</span></li>
        ${dry.cfg ? `<li><b>${t('rewind.noRoll')}</b><span>ML/SETTINGS/${esc(base(dry.cfg))}</span></li>` : ''}
      </ul>
      ${left > 0 ? `<div class="del-warn">${tn('rewind.lost', left)}</div>` : ''}
      <p class="del-total">${t('rewind.final')}</p>
    </div>
    <div class="modal-foot">
      <button class="btn ghost small" data-x>${t('cancel')}</button>
      <button class="btn small" data-go>${t('rewindRoll')}</button>
    </div>
  </div></div>`;
  const close = () => { root.innerHTML = ''; };
  const ov = $('.overlay', root), go = $('[data-go]', root);
  ov.addEventListener('click', async (e) => {
    if (e.target === ov || e.target.closest('[data-x]')) return close();
    if (!e.target.closest('[data-go]') || go.disabled) return;
    go.disabled = true;
    const res = await window.dr.rewindRoll(card, r.number, false);
    close();
    if (res.error === 'busy') toast(t('busy.write'));
    else if (!res.rewound) toast(t('rewind.failed', { nn, why: res.error === 'log_failed' ? t('rewind.logFailed') : '' }), 6000);
    else toast(t('rewind.done', { nn }), 4000);
    await rescan();
  });
}

// putting the card's last roll back in the camera: rewound early, or finished by frames the camera counted
// that are not there (shots it didn't take for the roll, such as a test with the roll still in)
function canReopen(r) {
  if (!r.on_card || r.broken || S.data.source !== 'card') return false;
  const last = Math.max(...S.data.rolls.filter((x) => x.on_card).map((x) => x.number));
  if (r.number !== last) return false;
  const real = r.frames.filter((f) => f.state !== 'missing').length;
  return real < r.exposures && (r.rewound || r.frames.length >= r.exposures);
}

async function reopenModal(r) {
  const card = S.data.card, nn = String(r.number).padStart(3, '0');
  const dry = await window.dr.reopenRoll(card, r.number, S.settings.out, true);
  if (dry.error === 'busy') { toast(t('busy.write')); return; }
  if (dry.error) {
    toast({ not_last: t('reopen.notLast'),
      full: t('reopen.full'),
      open: t('reopen.open'),
      no_cfg: t('reopen.noCfg') }[dry.error] || t('card.unreadable'), 5000);
    return;
  }
  const left = dry.exposures - dry.shot;
  const gone = dry.removed.length;
  const span = gone ? tn('reopen.span', gone, { a: dry.shot + 1, b: dry.shot + gone }) : '';
  const root = $('#modal-root');
  root.innerHTML = `<div class="overlay"><div class="modal del-modal">
    <div class="modal-head"><h2>${t('reopen.title', { nn })}</h2><button class="close" data-x>${ico('x')}</button></div>
    <div class="del-body">
      <p>${t('reopen.text', { from: dry.shot + 1, left: tn('n.frame', left) })}</p>
      <ul class="del-list">
        <li><b>${t('rewind.shot')}</b><span>${t('nOfM', { n: dry.shot, m: dry.exposures })}${dry.shot_now !== dry.shot ? t('reopen.shotNow', { n: dry.shot_now }) : ''}</span></li>
        ${gone ? `<li><b>${t('reopen.removed', { span })}</b><span>${t('reopen.notOnCard')}</span></li>` : ''}
        ${dry.was_rewound ? `<li><b>${t('reopen.removeRewound')}</b><span>${esc(base(dry.log))}</span></li>` : ''}
        <li><b>${t('reopen.loaded')}</b><span>ML/SETTINGS/${esc(base(dry.cfg))}</span></li>
      </ul>
      ${gone ? `<div class="del-warn">${tn('reopen.warn', gone, { span: span[0].toUpperCase() + span.slice(1) })}</div>` : ''}
      <p class="del-total">${t('reopen.final')}</p>
    </div>
    <div class="modal-foot">
      <button class="btn ghost small" data-x>${t('cancel')}</button>
      <button class="btn small" data-go>${t('reopen.go')}</button>
    </div>
  </div></div>`;
  const close = () => { root.innerHTML = ''; };
  const ov = $('.overlay', root), go = $('[data-go]', root);
  ov.addEventListener('click', async (e) => {
    if (e.target === ov || e.target.closest('[data-x]')) return close();
    if (!e.target.closest('[data-go]') || go.disabled) return;
    go.disabled = true;
    const res = await window.dr.reopenRoll(card, r.number, S.settings.out, false);
    close();
    if (res.error === 'busy') toast(t('busy.write'));
    else if (!res.reopened) toast(t('reopen.failed', { nn, why: res.error === 'cfg_failed' ? t('reopen.cfgFailed') : '' }), 6000);
    else toast(t('reopen.done', { nn, from: res.shot + 1 }), 5000);
    await rescan();
  });
}

const kb = (n) => (n < 1e6 ? `${Math.max(1, Math.round(n / 1e3))} KB` : bytes(n));
const base = (p) => p.split('/').pop();

async function deleteModal(r) {
  const card = S.data.card, nn = String(r.number).padStart(3, '0');
  const dry = await window.dr.deleteRolls(card, [r.number], true, S.settings.out);
  if (dry.error === 'busy') { toast(t('busy.delete')); return; }
  const p = dry.rolls && dry.rolls[0];
  if (!p || p.error) {
    toast(p && p.error === 'in_camera' ? t('inCamera') : t('card.unreadable'));
    return;
  }
  if (!p.files.length) { toast(t('del.nothing')); return; }
  const logs = p.files.filter((f) => /\/ROLL_\d{3}\.TXT$/i.test(f)).map(base);
  const decs = [...new Set(p.files.filter((f) => /\/(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)\d{4}([a-z]|\s[^/]*)?\/[^/]+\.jpe?g$/i.test(f)).map((f) => f.split('/').slice(-2)[0]))];
  const rows = [];
  if (p.raw) rows.push(`<li><b>${tn('n.rawFile', p.raw)}</b><span>${kb(p.raw_bytes)}${p.kept ? t('del.kept', { k: p.kept === p.raw ? t('del.allKept') : p.kept }) : ''}</span></li>`);
  if (p.jpegs) rows.push(`<li><b>${tn('n.jpeg', p.jpegs)}</b><span>RAW+JPEG</span></li>`);
  if (p.prints) rows.push(`<li><b>${tn('n.cameraPrint', p.prints)}</b><span>${esc(decs.join(', '))}</span></li>`);
  rows.push(`<li><b>${t('del.log', { n: logs.length > 1 ? 2 : 1 })}</b><span>${esc(logs.join(', ') || '—')}</span></li>`);
  const u = p.undeveloped;
  const warn = u ? `<div class="del-warn">${tn('del.warn', u)}
      <label><input type="checkbox" data-ok> ${tn('del.understand', u)}</label></div>` : '';
  const root = $('#modal-root');
  root.innerHTML = `<div class="overlay"><div class="modal del-modal">
    <div class="modal-head"><h2>${t('del.title', { nn })}</h2><button class="close" data-x>${ico('x')}</button></div>
    <div class="del-body">
      <p>${r.broken ? t('del.brokenIntro') : t('del.intro')}</p>
      <ul class="del-list">${rows.join('')}</ul>
      <p class="del-total">${t('del.total', { files: tn('n.file', p.files.length), size: kb(p.bytes) })}</p>
      ${warn}
    </div>
    <div class="modal-foot">
      <button class="btn ghost small" data-x>${t('cancel')}</button>
      <button class="btn danger small" data-go ${u ? 'disabled' : ''}>${ico('trash')} ${t('deleteFromCard')}</button>
    </div>
  </div></div>`;
  const close = () => { root.innerHTML = ''; };
  const ov = $('.overlay', root), go = $('[data-go]', root);
  const ok = $('[data-ok]', root);
  if (ok) ok.addEventListener('change', () => { go.disabled = !ok.checked; });
  ov.addEventListener('click', async (e) => {
    if (e.target === ov || e.target.closest('[data-x]')) return close();
    if (!e.target.closest('[data-go]') || go.disabled) return;
    go.disabled = true;
    const res = await window.dr.deleteRolls(card, [r.number], false, S.settings.out);
    close();
    const d = res.rolls && res.rolls[0];
    if (res.error === 'busy') toast(t('busy.delete'));
    else if (!res.deleted || !d) toast(t('del.notDeleted'));
    else if (d.error) {
      const k = (d.failed || []).length;
      toast(t('del.partial', { nn, left: tn('del.left', k) }), 6000);
    }
    else toast(t('del.done', { nn, size: kb(d.bytes) }), 5000);
    delete S.sel[r.number];
    await rescan();
  });
}

// ------------------------------------------------------------------ the develop drawer

function drawer() {
  const root = $('#modal-root');
  const st = S.settings;
  function body() {
    const c = chosen();
    const rs = c.rolls.map((r) => {
      const f = rollFilm(r);
      const corr = toDevelop(r).filter((x) => frameEv(r, x.name)).length;
      return `<div class="droll">${canisterSVG(f, { leader: false })}<div><b>${esc(filmTitle(f))}</b>
        <small>${rollName(r.number)} · ${tn('n.photo', toDevelop(r).length)}${corr ? t('drawer.corr', { frames: tn('n.frame', corr) }) : ''}${S.redo.has(r.number) ? t('drawer.redo') : ''} → ${esc(r.dir.split('/').pop())}</small></div></div>`;
    }).join('');
    const opt = (name, sub, ctl) => `<div class="opt"><div class="txt"><b>${name}</b><small>${sub}</small></div>${ctl}</div>`;
    return `<div class="kicker">${t('rolls.title')}</div>${rs}
      <div class="kicker">${t('drawer.saveTo')}</div>
      <button class="folder-btn" data-d="out">${ico('folder')}<span><bdi>${esc(st.out)}</bdi></span>${ico('down')}</button>
      <small class="muted" style="font-size:12.5px">${S.data.free != null ? t('free', { size: bytes(S.data.free) }) : ''}</small>
      <div class="kicker">${t('drawer.photo')}</div>
      ${opt(t('drawer.size'), st.half ? t('drawer.sizeHalf') : t('drawer.sizeFull'),
        `<div class="seg"><button data-d="full" class="${st.half ? '' : 'on'}">${t('drawer.full')}</button><button data-d="half" class="${st.half ? 'on' : ''}">${t('drawer.half')}</button></div>`)}
      ${opt(t('drawer.quality'), t('drawer.qualitySub'),
        `<input type="range" min="70" max="100" step="1" value="${st.quality}" data-d="quality"><span class="val" id="v-quality">${st.quality}</span>`)}
      ${opt(t('drawer.jobs'), t('drawer.jobsSub'),
        `<input type="range" min="1" max="8" step="1" value="${st.jobs}" data-d="jobs"><span class="val" id="v-jobs">${st.jobs}</span>`)}
      <div class="kicker">${t('drawer.extras')}</div>
      ${opt(t('drawer.dust'), t('drawer.dustSub'), toggle('dust'))}
      ${opt(t('drawer.border'), t('drawer.borderSub'), toggle('border'))}
      ${opt(t('drawer.date'), t('drawer.dateSub'), toggle('date'))}`;
  }
  // the extras: off or on, as the size's two buttons
  const toggle = (k) => `<div class="seg"><button data-d="${k}:0" class="${st[k] ? '' : 'on'}">${t('no')}</button><button data-d="${k}:1" class="${st[k] ? 'on' : ''}">${t('yes')}</button></div>`;
  function foot() {
    const c = chosen();
    return `<small>${t('drawer.foot', { photos: tn('n.photo', c.todo) })}</small>
      <button class="btn" data-d="start" ${c.todo ? '' : 'disabled'}>${ico('aperture')} ${t('drawer.start')}</button>`;
  }
  root.innerHTML = `<div class="drawer-wrap"><div class="shade"></div><div class="drawer">
    <div class="modal-head"><h2>${t('drawer.title')}</h2><button class="close" data-x>${ico('x')}</button></div>
    <div class="drawer-body">${body()}</div>
    <div class="drawer-foot">${foot()}</div></div></div>`;
  const close = () => { root.innerHTML = ''; dock(); };
  const save = () => window.dr.saveSettings(S.settings);
  const wrap = $('.drawer-wrap', root);
  const redraw = () => { $('.drawer-body', root).innerHTML = body(); $('.drawer-foot', root).innerHTML = foot(); };
  wrap.addEventListener('click', async (e) => {
    if (e.target.classList.contains('shade') || e.target.closest('[data-x]')) return close();
    const b = e.target.closest('[data-d]');
    if (!b || b.tagName === 'INPUT') return;
    const d = b.dataset.d;
    if (d === 'full' || d === 'half') { st.half = d === 'half'; save(); redraw(); }
    else if (/^(dust|border|date):[01]$/.test(d)) { const [k, v] = d.split(':'); st[k] = v === '1'; save(); redraw(); }
    else if (d === 'out') { if (await pickOut()) redraw(); }
    else if (d === 'start') { close(); startDeveloping(); }
  });
  wrap.addEventListener('input', (e) => {
    const d = e.target.dataset.d;
    if (!d) return;
    st[d] = +e.target.value;
    $('#v-' + d, root).textContent = st[d];
    save();
  });
}

// ------------------------------------------------------------------ settings: the whole window's, not one development's

function settingsDrawer() {
  const root = $('#modal-root');
  const st = S.settings;
  const toggle = (k) => `<div class="seg"><button data-s="${k}:0" class="${st[k] ? '' : 'on'}">${t('no')}</button><button data-s="${k}:1" class="${st[k] ? 'on' : ''}">${t('yes')}</button></div>`;
  const opt = (name, sub, ctl) => `<div class="opt"><div class="txt"><b>${name}</b><small>${sub}</small></div>${ctl}</div>`;
  // the language: the computer's, or English or Bulgarian, each by its own name
  const lang = st.language || 'system';
  const langs = [['system', t('settings.system')], ...Object.entries(LANG_NAMES)];
  const body = () => `<div class="kicker">${t('settings.raw')}</div>
    ${opt(t('settings.keepRaw'), t('settings.keepRawSub'), toggle('keepRaw'))}
    <div class="kicker">${t('photosGoTo')}</div>
    <button class="folder-btn" data-s="out">${ico('folder')}<span><bdi>${esc(st.out)}</bdi></span>${ico('down')}</button>
    ${S.screen === 'connect' || (S.data && S.data.source !== 'kept') ? `<div class="kicker">${t('settings.noCard')}</div>
    ${opt(t('keptRolls'), t('settings.keptSub'),
      `<button class="btn ghost small" data-s="kept">${ico('folder')} ${t('settings.open')}</button>`)}` : ''}
    <div class="kicker">${t('settings.language')}</div>
    <div class="seg">${langs.map(([k, name]) => `<button data-s="lang:${k}" class="${k === lang ? 'on' : ''}" ${k === 'system' ? '' : `lang="${k}"`}>${name}</button>`).join('')}</div>`;
  root.innerHTML = `<div class="drawer-wrap"><div class="shade"></div><div class="drawer">
    <div class="modal-head"><h2>${t('settings.title')}</h2><button class="close" data-x>${ico('x')}</button></div>
    <div class="drawer-body">${body()}</div></div></div>`;
  const close = () => { root.innerHTML = ''; if (S.screen === 'rolls') dock(); };
  const wrap = $('.drawer-wrap', root);
  wrap.addEventListener('click', async (e) => {
    if (e.target.classList.contains('shade') || e.target.closest('[data-x]')) return close();
    const b = e.target.closest('[data-s]');
    if (!b) return;
    const d = b.dataset.s;
    if (/^keepRaw:[01]$/.test(d)) { st.keepRaw = d.endsWith('1'); await window.dr.saveSettings(st); $('.drawer-body', root).innerHTML = body(); }
    else if (d === 'out') { if (await pickOut()) $('.drawer-body', root).innerHTML = body(); }
    else if (d === 'kept') { close(); openSource(st.out, true); }
    else if (d.startsWith('lang:')) {
      st.language = d.slice(5);
      await window.dr.saveSettings(st);
      applyLang();
      redrawScreen();
      settingsDrawer();
    }
  });
}

// the language the page speaks: the one chosen in the settings, or the computer's (main.js systemLanguage)
function applyLang() {
  const l = S.settings && S.settings.language;
  setLang(l === 'en' || l === 'bg' ? l : S.env.systemLanguage);
}

// the screen now shown, drawn again in the language just chosen
function redrawScreen() {
  if (S.screen === 'connect') connectScreen(S.connectState);
  else if (S.screen === 'rolls' && S.data) rollsScreen();
  else if (S.screen === 'darkroom' && S.dev) darkroomScreen();
  else if (S.screen === 'lit' && S.dev) litScreen();
}

async function pickOut() {
  const p = await window.dr.pickFolder(t('pick.out'), S.settings.out);
  if (!p) return false;
  S.settings.out = p;
  await window.dr.saveSettings(S.settings);
  if (!S.data) return true;
  const res = await window.dr.scan(S.data.card, p);
  if (!res.error) setData(res, false);
  if (S.screen === 'rolls') rollsScreen();
  return true;
}

// ------------------------------------------------------------------ the darkroom

function startDeveloping() {
  const c = chosen();
  const st = S.settings;
  const jobs = c.rolls.map((r) => ({
    roll: r.number,
    // each frame's own exposure (develop.py --frame-ev)
    frameEv: Object.fromEntries([...selOf(r)].filter((n) => frameEv(r, n)).map((n) => [n, frameEv(r, n)])),
    only: [...selOf(r)],
    dir: r.dir,
    force: S.redo.has(r.number),
    src: r.src,
    expect: toDevelop(r),
  })).filter((j) => j.expect.length);
  if (!jobs.length) { toast(t('dev.nothing')); return; }
  for (const j of jobs) if (j.force) { S.redo.delete(j.roll); S.sel[j.roll] = new Set(); }
  S.dev = {
    jobs, k: 0, total: jobs.reduce((a, j) => a + j.expect.length, 0), started: {}, runs: {},
    done: [], failed: 0, t0: Date.now(), tFrame: Date.now(), secs: [], finished: false, stopped: false, errors: [],
  };
  darkroomScreen();
  window.dr.develop({ card: S.data.card, out: st.out, jobs, settings: st });
}

window.dr.onDev((e) => {
  const D = S.dev;
  if (!D) return;
  if (e.event === 'roll') { D.k = e.k; }
  else if (e.event === 'start') {
    D.runs[e.k] = (e.frames || []).map((f) => f.cr2);
    // what develop.py found to do replaces what was expected for this roll
    D.total += (e.total || 0) - D.jobs[e.k].expect.length;
    D.jobs[e.k].expect = (e.frames || []);
    D.jobsN = e.jobs || S.settings.jobs;
    D.tFrame = Date.now();
  } else if (e.event === 'frame') {
    D.done.push({ ...e });
    if (!e.ok) D.failed++;
    if (e.secs) D.secs.push(e.secs);
    D.tFrame = Date.now();
    if (e.ok) {
      window.dr.thumbs([e.jpg], 900);
      // developed with its correction: the correction is done with
      const r = rolls().find((x) => x.number === e.roll);
      // ...and so is its tick: a developed frame stays chosen only when picked again (then it is redone)
      const nm = e.jpg.split('/').pop().replace(/\.jpg$/i, '');
      if (r) { setFrameEv(r, nm, 0); selOf(r).delete(nm); }
    }
  } else if (e.event === 'error') {
    D.errors.push(e.text);
    toast(t('dev.error') + e.text, 6000);
  } else if (e.event === 'all-done') {
    D.finished = true;
    D.stopped = e.stopped;
    D.t1 = Date.now();
    setTimeout(litScreen, e.stopped ? 200 : 1200);
    return;
  }
  if (S.screen === 'darkroom') updateDarkroom();
});

function darkroomScreen() {
  S.screen = 'darkroom';
  document.body.classList.add('safelight');
  $('#source-pill').classList.add('hidden');
  const D = S.dev;
  // the timer: a spring darkroom timer: the dial, its numbers turned to the centre, is wound to the time
  // and turns back under the fixed pointer at the top until 0 is there
  const pt = (deg, r) => [100 + Math.sin(deg * Math.PI / 180) * r, 100 - Math.cos(deg * Math.PI / 180) * r].map((v) => v.toFixed(2));
  const ticks = Array.from({ length: 60 }, (_, i) => {
    const big = i % 5 === 0, [x1, y1] = pt(i * 6, big ? 70 : 74), [x2, y2] = pt(i * 6, 78);
    const dot = big && i % 10 ? `<circle cx="${pt(i * 6, 61)[0]}" cy="${pt(i * 6, 61)[1]}" r="1.6" class="dot"/>` : '';
    return `<line x1="${x1}" y1="${y1}" x2="${x2}" y2="${y2}" class="${big ? 'tk big' : 'tk'}"/>${dot}`;
  }).join('');
  const nums = [0, 10, 20, 30, 40, 50].map((n) => {
    const [x, y] = pt(n * 6, 61);
    return `<text class="num" x="${x}" y="${y}" text-anchor="middle" dominant-baseline="central" transform="rotate(${n * 6} ${x} ${y})">${n}</text>`;
  }).join('');
  app.innerHTML = `<section class="screen dark">
    <div class="specks"></div>
    <div class="line-wrap"><div class="clothes" id="clothes"></div></div>
    <div class="dark-mid">
      <div class="tray"><div class="liquid"></div><div id="print"></div><div class="label">${t('dev.tray')}</div></div>
      <div class="dark-side">
        <div class="kicker" id="d-roll"></div>
        <h1 id="d-film"></h1>
        <div class="sub" id="d-sub"></div>
        <div class="dial">
          <svg viewBox="0 0 200 200"><circle cx="100" cy="100" r="93" class="rim"/><circle cx="100" cy="100" r="78" class="face"/>
            <path id="d-win" class="win"/></svg>
          <div class="dial-scale" id="d-scale"><svg viewBox="0 0 200 200">${ticks}${nums}</svg></div>
          <svg viewBox="0 0 200 200">
            <circle cx="100" cy="100" r="78" class="edge"/>
            <circle cx="100" cy="100" r="47" class="inner"/>
            <circle cx="100" cy="100" r="47" class="run" id="d-run" pathLength="100" stroke-dasharray="0 100" transform="rotate(-90 100 100)"/>
            <text x="100" y="103" text-anchor="middle" class="l">${t('dev.seconds')}</text>
            <path d="M93.5 9 L106.5 9 L100 19.5 Z" class="mark"/>
          </svg>
        </div>
        <h2 id="d-phase">${D.stopping ? t('dev.stopping') : t('dev.phase')}</h2>
        <div class="sub" id="d-what"></div>
        <div class="dark-stats">
          <div><b id="d-done">0/0</b><span>${t('dev.done')}</span></div>
          <div><b id="d-left">–</b><span>${t('dev.left')}</span></div>
          <div><b id="d-jobs">${S.settings.jobs}</b><span>${t('dev.jobs')}</span></div>
        </div>
        <button class="btn stop" id="d-stop" ${D.stopping ? 'disabled' : ''}>${ico('stop')} ${t('dev.stop')}</button>
      </div>
    </div>
    <div class="chips" id="chips"></div>
  </section>`;
  $('#d-stop').addEventListener('click', async () => {
    $('#d-stop').disabled = true;
    D.stopping = true;
    $('#d-phase').textContent = t('dev.stopping');
    await window.dr.stop();
  });
  D.shown = null; D.drawn = {}; D.nowKey = null;
  cancelAnimationFrame(D.raf);
  D.raf = requestAnimationFrame(tick);
  updateDarkroom();
}

function pending() {
  const D = S.dev;
  const doneSet = new Set(D.done.map((d) => d.cr2));
  const run = D.runs[D.k] || D.jobs[D.k].expect.map((f) => f.cr2);
  return run.filter((p) => !doneSet.has(p));
}

function updateDarkroom() {
  const D = S.dev;
  const j = D.jobs[D.k];
  const r = rolls().find((x) => x.number === j.roll);
  const f = S.films[j.film || r.film];
  const doneHere = D.done.filter((d) => d.roll === j.roll).length;
  const inRoll = (D.runs[D.k] || j.expect).length;
  $('#d-roll').textContent = rollName(j.roll);
  $('#d-film').textContent = filmTitle(f);
  $('#d-sub').textContent = t('dev.sub', { a: Math.min(doneHere + 1, inRoll), b: inRoll, c: D.k + 1, d: D.jobs.length });
  $('#d-done').textContent = `${D.done.length}/${D.total}`;
  $('#d-jobs').textContent = D.jobsN || S.settings.jobs;

  const pend = pending();
  // develop.py names a frame by its path on the card; the roll's frames may be read from the kept copy
  const byPath = Object.fromEntries((r ? r.frames : []).flatMap((fr) => [[fr.cr2, fr], [fr.card || fr.cr2, fr]]));
  const now = pend.slice(0, D.jobsN || S.settings.jobs);
  D.now = now;
  const no = (p) => String((byPath[p] || {}).no || '?').padStart(2, '0');
  // only what changed is drawn again: a whole new screen per event restarts every animation on it
  const nowKey = now.join('|');
  if (D.nowKey !== nowKey) {
    D.nowKey = nowKey;
    $('#d-what').textContent = now.length ? tn('dev.what', now.length, { list: now.map(no).join(', ') }) : t('dev.drying');
    $('#chips').innerHTML = now.map((p) => `<div class="chip">${thumbImg((byPath[p] || {}).cr2 || p)}<span>${t('dev.chip', { no: no(p) })}</span></div>`).join('');
  }

  // the clothes line: a peg for every print, filled as they come
  const cl = $('#clothes');
  while (cl.children.length > D.total) cl.lastElementChild.remove();
  while (cl.children.length < D.total) cl.insertAdjacentHTML('beforeend', '<div class="print-slot"><i class="peg"></i><div class="p"></div></div>');
  D.done.forEach((d, i) => {
    const el = cl.children[i];
    if (!el || el.dataset.key === d.jpg) return;
    el.outerHTML = `<div class="print-slot done ${d.ok ? '' : 'fail'}" data-key="${esc(d.jpg)}"><i class="peg"></i><div class="p">${d.ok ? thumbImg(d.jpg) : ''}<span class="n">${String(d.no).padStart(2, '0')}</span></div></div>`;
  });
  if (D.shownDone !== D.done.length) {
    D.shownDone = D.done.length;
    const lastDone = cl.children[Math.max(0, D.done.length - 1)];
    if (lastDone) lastDone.scrollIntoView({ inline: 'center', block: 'nearest', behavior: 'smooth' });
  }

  const last = [...D.done].reverse().find((d) => d.ok);
  // the tray: the frames in the developer as paper prints, the newest on top, each
  // coming up as it develops; with none in it (between rolls) the last print, finished
  const pr = $('#print');
  D.inAt = D.inAt || {};
  const inTray = now.length ? now : (last ? [last.jpg] : []);
  for (const el of [...pr.children]) if (!inTray.includes(el.dataset.key)) el.remove();
  inTray.forEach((p, i) => {
    let el = [...pr.children].find((c) => c.dataset.key === p);
    if (!el) {
      if (now.length && !D.inAt[p]) D.inAt[p] = Date.now();
      pr.insertAdjacentHTML('beforeend', `<div class="print" data-key="${esc(p)}"><div class="pic">${thumbImg(p)}</div></div>`);
      el = pr.lastElementChild;
      if (now.length) comeUp(el, D.inAt[p]);
      else el.style.setProperty('--p', 1);
    }
    el.dataset.pos = inTray.length - 1 - i;   // 0: on top
    el.style.zIndex = i + 1;
  });
  pr.dataset.n = inTray.length;
  $('#d-run').setAttribute('stroke-dasharray', `${D.total ? ((D.done.length / D.total) * 100).toFixed(2) : 0} 100`);
}

const avgSecs = (D) => (D.secs.length ? D.secs.reduce((a, b) => a + b, 0) / D.secs.length : 17);

// a print comes up over the time a frame takes: nothing at first, then the image rising out of the paper, never
// quite done until the frame is. Its opacity only, run by the compositor: no repaint of the tray per frame
function comeUp(el, at) {
  const im = $('img', el);
  if (!im) return;
  const ms = (avgSecs(S.dev) / 0.98) * 1000;
  const a = im.animate([
    { opacity: 0.03, offset: 0 },
    { opacity: 0.03, offset: 0.08, easing: 'cubic-bezier(.5, 1, .89, 1)' },
    { opacity: 0.96, offset: 1 },
  ], { duration: ms, fill: 'forwards' });
  a.currentTime = Math.min(ms, Date.now() - at);
}

// the timer, every animation frame: wound to how long a frame takes, the dial turns back to 0 under the pointer
// for the oldest frame in the developer. It counts down continuously and never turns back while that frame is in
// the developer: a new reckoning (a finished frame, a new average) only makes it run slower or faster, eased in
// over about 0.3 s. Only a new frame winds it up, as a deliberate turn of its own; it never reaches 0 while a
// frame is in the developer
function tick(t) {
  const D = S.dev;
  if (!D || S.screen !== 'darkroom') return;
  D.raf = requestAnimationFrame(tick);
  const dt = Math.min(0.1, Math.max(0, (t - (D.tPrev || t)) / 1000));
  D.tPrev = t;
  const avg = avgSecs(D);
  let key = '', oldest = 0;
  for (const p of D.now || []) {
    const at = D.inAt && D.inAt[p];
    if (at && (!oldest || at < oldest)) { oldest = at; key = p; }
  }
  // a frame taking longer than the average slows down into the last second instead of stopping at 0
  const rem = avg - (Date.now() - oldest) / 1000;
  const target = oldest && !D.finished ? (rem >= 2 ? rem : 1 + Math.exp(rem - 2)) : 0;
  if (D.shown == null) { D.shown = target; D.rate = 1; D.dialKey = key; D.dialMode = 'run'; }
  if (key && key !== D.dialKey) { D.dialKey = key; D.dialMode = 'wind'; }
  if (D.dialMode === 'wind') {
    // winding: eased, no faster than 1.5 turns a second, then it runs from there
    const step = (target - D.shown) * (1 - Math.exp(-dt / 0.12));
    D.shown += Math.max(-90 * dt, Math.min(90 * dt, step));
    if (Math.abs(target - D.shown) < 0.05) { D.shown = target; D.dialMode = 'run'; D.rate = 1; }
  } else {
    // running: the rate closes the gap to the reckoning in about half a second, never below 0
    const want = Math.max(0, Math.min(6, 1 + (D.shown - target) / 0.5));
    D.rate += (want - D.rate) * (1 - Math.exp(-dt / 0.1));
    D.shown = Math.max(0, D.shown - Math.max(0, D.rate) * dt);
  }
  const span = Math.min(359.5, D.shown * 6);
  // the scale is a layer of its own, turned by the compositor; only the window over it is drawn again
  if (Math.abs(span - (D.drawn.span ?? -1)) > 0.01) {
    D.drawn.span = span;
    $('#d-scale').style.transform = `rotate(${(-span).toFixed(3)}deg)`;
    const r = 85.5, rad = (span * Math.PI) / 180;
    $('#d-win').setAttribute('d', span < 0.5 ? '' : `M${100 - Math.sin(rad) * r} ${100 - Math.cos(rad) * r} A${r} ${r} 0 ${span > 180 ? 1 : 0} 1 100 ${100 - r}`);
  }
  const left = D.total - D.done.length;
  const jobs = D.jobsN || S.settings.jobs;
  // before the first print the clock runs down the first batch, but never below the batches still to start
  const est = Math.max((Math.ceil(left / jobs) - 1) * avg, (left / jobs) * avg - (D.secs.length ? 0 : (Date.now() - D.tFrame) / 1000));
  const txt = left ? clock(est) : '0:00';
  if (D.drawn.left !== txt) { D.drawn.left = txt; $('#d-left').textContent = txt; }
}

// ------------------------------------------------------------------ lights on

function litScreen() {
  S.screen = 'lit';
  document.body.classList.remove('safelight');
  const D = S.dev;
  const ok = D.done.filter((d) => d.ok).sort((a, b) => a.roll - b.roll || a.no - b.no);
  const byRoll = [];
  for (const j of D.jobs) {
    const prints = ok.filter((d) => d.roll === j.roll);
    if (prints.length) byRoll.push({ j, prints });
  }
  let cur = 0;
  const secs = ((D.t1 || Date.now()) - D.t0) / 1000;
  const line = ok.map((d) => `<div class="print-slot done"><i class="peg"></i><div class="p">${thumbImg(d.jpg)}<span class="n">${String(d.no).padStart(2, '0')}</span></div></div>`).join('');
  function sheet() {
    const b = byRoll[cur];
    if (!b) return `<div class="empty"><h2>${D.stopped ? t('lit.stoppedEarly') : t('lit.noNew')}</h2>${D.stopped ? '' : `<p class="muted">${t('lit.already')}</p>`}</div>`;
    const r = rolls().find((x) => x.number === b.j.roll);
    const f = S.films[b.j.film || r.film];
    return `<div class="sheet"><div class="hdr">${t('lit.sheet', { nn: nn3(b.j.roll), film: esc(filmTitle(f).toUpperCase()), k: b.prints.length, m: r.exposures, date: esc(r.loaded.slice(0, 10)) })}</div>
      <div class="film">${b.prints.map((d) => `<img src="${S.thumbs[d.jpg] || ''}" data-thumb="${esc(d.jpg)}" data-jpg="${esc(d.jpg)}" title="${esc(d.jpg.split('/').pop())}">`).join('')}</div></div>
      <div class="tabs">${byRoll.map((x, i) => `<button data-tab="${i}" class="${i === cur ? 'on' : ''}">${esc(x.j.dir.split('/').pop())}</button>`).join('')}</div>`;
  }
  app.innerHTML = `<section class="screen lit">
    <div class="line-wrap"><div class="clothes">${line}</div></div>
    <div class="lit-mid">
      <div id="sheet">${sheet()}</div>
      <div class="lit-side">
        <div class="kicker">${D.stopped ? t('lit.stopped') : ok.length ? t('lit.developed') : t('lit.nothing')}</div>
        <h1>${t('lit.title')}</h1>
        <div class="sub">${t('lit.sub', { photos: tn('n.photo', ok.length), time: clock(secs) })}${byRoll.length ? ' · ' + tn('n.roll', byRoll.length) : ''}${D.failed ? ` · <span style="color:#ff8c7a">${t('lit.failed', { n: D.failed })}</span>` : ''}</div>
        ${byRoll.map(({ j, prints }) => {
          const r = rolls().find((x) => x.number === j.roll);
          return `<div class="lroll">${canisterSVG(S.films[j.film || r.film], { leader: false })}<div class="txt"><b>${esc(j.dir.split('/').pop())}</b><small>${tn('n.photo', prints.length)} · ${esc(filmTitle(S.films[j.film || r.film]))}</small></div>
            <button class="btn ghost small" data-open="${esc(j.dir)}" title="${t('openFolder')}">${ico('folder')}</button></div>`;
        }).join('')}
        <div class="lit-acts">
          <button class="btn" data-open="${esc(byRoll[0] ? byRoll[0].j.dir : S.settings.out)}">${ico('folder')} ${t('lit.show')}</button>
          <button class="btn ghost" id="more">${ico('plus')} ${t('lit.more')}</button>
        </div>
      </div>
    </div></section>`;
  app.querySelector('.lit').addEventListener('click', (e) => {
    const o = e.target.closest('[data-open]');
    if (o) return window.dr.openPath(o.dataset.open);
    const im = e.target.closest('[data-jpg]');
    if (im) return window.dr.openPath(im.dataset.jpg);
    const t = e.target.closest('[data-tab]');
    if (t) { cur = +t.dataset.tab; $('#sheet').innerHTML = sheet(); }
  });
  $('#more').addEventListener('click', async () => {
    S.dev = null;
    await rescan();
    rollsScreen();
  });
}

// ------------------------------------------------------------------ events

// ------------------------------------------------------------------ right click

function closeMenu() { const m = $('#ctx'); if (m) m.remove(); }

// a roll is "developed again" (its prints replaced) exactly while a developed frame of it is chosen
function syncRedo(r) {
  const s = selOf(r);
  if (usable(r).some((f) => f.developed && s.has(f.name))) S.redo.add(r.number); else S.redo.delete(r.number);
}

function redo(r, names) {
  S.redo.add(r.number);
  const s = selOf(r);
  for (const n of names) s.add(n);
  rerenderRoll(r.number);
  dock();
}

function contextMenu(e) {
  const rollEl = e.target.closest('.roll');
  const r = rollEl ? rolls().find((x) => x.number === +rollEl.dataset.roll) : null;
  if (!r) return;
  e.preventDefault();
  closeMenu();
  const frEl = e.target.closest('.frame[data-name]');
  const fr = frEl ? usable(r).find((x) => x.name === frEl.dataset.name) : null;
  const done = usable(r).filter((x) => x.developed);
  const items = [];
  if (fr) {
    if (fr.developed && rollFilm(r)) items.push([t('developAgain'), () => redo(r, [fr.name])]);
    if (fr.developed) items.push([t('menu.showPhoto'), () => window.dr.showItem(fr.jpg)]);
  } else {
    if (done.length && rollFilm(r)) items.push([t('developAgain'), () => redo(r, done.map((x) => x.name))]);
    if (done.length) items.push([t('openFolder'), () => window.dr.openPath(r.dir)]);
    if (keepBtn(r)) items.push([t('menu.keepRaw'), () => keepRoll(r)]);
    if (done.length || usable(r).some((x) => x.kept)) items.push([t('menu.deletePc'), () => computerDeleteModal(r)]);
    if (r.on_card && !r.rewound && !r.broken) items.push([t('rewindRoll'), () => rewindModal(r)]);
    if (canReopen(r)) items.push([t('reopen.menu'), () => reopenModal(r)]);
    if (r.on_card && (r.rewound || r.broken)) items.push([t('deleteFromCard'), () => deleteModal(r), 'danger']);
  }
  if (!items.length) return;
  const m = document.createElement('div');
  m.id = 'ctx';
  m.className = 'ctx';
  m.innerHTML = items.map((it, i) => `<button data-i="${i}" class="${it[2] || ''}">${it[0]}</button>`).join('');
  document.body.appendChild(m);
  const x = Math.min(e.clientX, innerWidth - m.offsetWidth - 8), y = Math.min(e.clientY, innerHeight - m.offsetHeight - 8);
  m.style.left = x + 'px';
  m.style.top = y + 'px';
  m.onclick = (ev) => { const b = ev.target.closest('[data-i]'); if (b) { closeMenu(); items[+b.dataset.i][1](); } };
}

document.addEventListener('mousedown', (e) => { if (!e.target.closest('#ctx')) closeMenu(); });
document.addEventListener('keydown', (e) => { if (e.key === 'Escape') closeMenu(); });
window.addEventListener('blur', closeMenu);
document.addEventListener('scroll', closeMenu, true);

function bindCommon() {
  app.oncontextmenu = contextMenu;
  app.onclick = async (e) => {
    const b = e.target.closest('[data-act]');
    if (!b) return;
    const act = b.dataset.act;
    const rollEl = b.closest('.roll');
    const r = rollEl ? rolls().find((x) => x.number === +rollEl.dataset.roll) : null;
    switch (act) {
      case 'open-kept': openSource(S.settings.out, true); break;
      case 'pick-source': {
        const p = await window.dr.pickFolder(t('pick.source'), S.data ? S.data.card : '/media');
        if (p) openSource(p, true);
        break;
      }
      case 'open-card': openSource(b.dataset.card); break;
      case 'pick-out': pickOut(); break;
      case 'filter': S.filter = b.dataset.v; rollsScreen(); break;
      case 'where': S.where = b.dataset.v; rollsScreen(); break;
      case 'select-all':
        for (const x of rolls()) if (rollFilm(x)) S.sel[x.number] = new Set((S.redo.has(x.number) ? usable(x) : undeveloped(x)).map((f) => f.name));
        rollsScreen();
        break;
      case 'clear': S.sel = {}; rollsScreen(); break;
      case 'open-drawer': drawer(); break;
      case 'toggle-open':
        if (S.open.has(r.number)) S.open.delete(r.number); else S.open.add(r.number);
        if (!S.open.has(r.number) && S.focus && S.focus.roll === r.number) S.focus = null;
        rerenderRoll(r.number);
        bigThumbs();
        break;
      case 'toggle-roll': {
        const s = selOf(r);
        if (S.redo.has(r.number) && s.size) { S.redo.delete(r.number); S.sel[r.number] = new Set(); rerenderRoll(r.number); break; }
        S.sel[r.number] = s.size === usable(r).length ? new Set() : new Set(usable(r).map((f) => f.name));
        syncRedo(r);
        rerenderRoll(r.number);
        break;
      }
      case 'toggle-frame': {
        if (!rollFilm(r)) { toast(t('unknownFilmToast')); break; }
        const s = selOf(r), n = b.closest('.frame').dataset.name;
        // a developed frame can be chosen as well: it is developed again (e.g. with another exposure) and replaced
        if (s.has(n)) s.delete(n); else s.add(n);
        syncRedo(r);
        rerenderRoll(r.number);
        break;
      }
      case 'focus-frame': setFocus({ roll: r.number, name: b.dataset.name }); break;
      case 'sel-frames': {
        const v = b.dataset.v;
        S.sel[r.number] = new Set(v === 'none' ? [] : (v === 'new' ? undeveloped(r) : usable(r)).map((f) => f.name));
        syncRedo(r);
        rerenderRoll(r.number);
        break;
      }
      case 'rewind-roll': rewindModal(r); break;
      case 'keep-roll': keepRoll(r); break;
      case 'trash-roll': computerDeleteModal(r); break;
      case 'delete-roll':
        if (r.rewound || r.broken) deleteModal(r);
        else toast(t('inCamera'));
        break;
      case 'thumb-size':
        S.thumbSize = b.dataset.v;
        localStorage.setItem('thumbSize', S.thumbSize);
        for (const x of rolls()) if (S.open.has(x.number)) rerenderRoll(x.number);
        bigThumbs();
        break;
      case 'ev':
        if (S.focus && S.focus.roll === r.number) nudgeEv(r, S.focus.name, +b.dataset.d);
        break;
    }
  };
}

document.addEventListener('keydown', (e) => {
  if (e.key === 'Escape' && $('#modal-root').innerHTML) { $('#modal-root').innerHTML = ''; dock(); return; }
  // the focused frame from the keyboard: ←/→ along its roll, + and − its exposure, Space chooses it, Esc lets it go
  if (S.screen !== 'rolls' || !S.focus || $('#modal-root').innerHTML || $('#ctx') || e.ctrlKey || e.altKey || e.metaKey) return;
  if (e.target.closest && e.target.closest('input, textarea, select')) return;
  const r = rolls().find((x) => x.number === S.focus.roll);
  if (!r) return;
  const u = usable(r), i = u.findIndex((f) => f.name === S.focus.name);
  if (e.key === 'ArrowLeft' || e.key === 'ArrowRight') {
    const n = u[i + (e.key === 'ArrowLeft' ? -1 : 1)];
    if (n) setFocus({ roll: r.number, name: n.name }, true);
  } else if (e.key === '+' || e.key === '=' || e.code === 'NumpadAdd') nudgeEv(r, S.focus.name, 0.3);
  else if (e.key === '-' || e.key === '−' || e.code === 'NumpadSubtract') nudgeEv(r, S.focus.name, -0.3);
  else if (e.key === ' ') {
    if (!rollFilm(r)) toast(t('unknownFilmToast'));
    else {
      const s = selOf(r);
      if (s.has(S.focus.name)) s.delete(S.focus.name); else s.add(S.focus.name);
      syncRedo(r);
      rerenderRoll(r.number);
    }
  } else if (e.key === 'Escape') setFocus(null);
  else return;
  e.preventDefault();
});
$('#refresh').addEventListener('click', () => {
  if (S.screen === 'rolls') rescan().then(() => toast(t('toast.reread')));
  else if (S.screen === 'connect') poll();
});
$('#settings-btn').addEventListener('click', () => settingsDrawer());
$('#source-pill').addEventListener('click', async () => {
  if (S.screen !== 'rolls') return;
  // on the copies with one card in the computer: straight to the card
  if (S.data && S.data.source === 'kept' && S.cards && S.cards.length === 1) { openSource(S.cards[0]); return; }
  const p = await window.dr.pickFolder(t('pick.source'), S.data ? S.data.card : '/media');
  if (p) openSource(p, true);
});

(async function init() {
  S.env = await window.dr.env();
  S.settings = S.env.settings;
  applyLang();
  connectScreen();
  if (S.env.card) openSource(S.env.card, true);
  startPolling();
})();
