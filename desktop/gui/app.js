// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// Enlarger, M-Film rolls at the RAW's full resolution: the page, laid out as an enlarger in a darkroom. Screens:
// connect (the card going into its slot), the source (where the rolls are read from), the enlarger (the rolls on
// the left, one frame on the easel with the frames of its roll under it, the timer and the paper on the right), the
// darkroom while it develops, and the lamp on when it is done.
//
// window.dr is the main process (preload.js). What came with the redesign (sources, scanComputer, scanCamera,
// cameraDiag, loadRoll, unloadRoll, speedInfo, pickFile, saveProfile, removeProfile, checkUpdate, applyUpdate, onUpdate) is
// used only when it is there, so the page also runs on a main process from before it.
'use strict';

const $ = (s, el = document) => el.querySelector(s);
const $$ = (s, el = document) => [...el.querySelectorAll(s)];
const app = $('#app');
const has = (m) => !!window.dr && typeof window.dr[m] === 'function';
const wait = (ms) => new Promise((r) => setTimeout(r, ms));

const S = {
  env: null, settings: null,
  screen: 'connect',
  src: null,                 // the source open: { kind: 'card' | 'folder' | 'computer' | 'camera', path, id, name }
  sources: { cards: [], computer: null, cameras: [] },   // what the computer has now (poll)
  loading: null,             // the source being read
  gone: false,               // the open card is no longer in the computer
  newCard: false,            // a card came in while the rolls on the computer are open
  data: null, films: {}, filmList: [],
  redo: new Set(),           // developed rolls marked "Develop again" (their keys)
  again: 'new',              // where those go: 'new', a new folder beside the old prints; 'replace', in their place
  thumbs: {},                // file path -> pic: url
  filter: 'todo', where: 'all',
  sel: {},                   // roll's key (rid) -> Set of frame names
  ev: {},                    // roll's key -> { frame name -> stops }: each frame's own correction
  rollEv: {},                // roll's key -> stops for the whole roll, added to each frame's
  filmOf: {},                // roll's key -> another film to develop it as
  papers: [],                // the photographic papers (gui_api.py paper_list)
  filters: [],               // the colour filters for black-and-white film (gui_api.py filter_list)
  looks: {},                 // a roll (lookId) -> its choice of a filter and a paper (looks.js), kept from one opening to the next
  cur: null,                 // the roll in the enlarger (its key)
  focus: null,               // the frame on the easel, { roll, name }: the timer and the keys act on it
  dev: null,
  busy: null,                // 'copy' while RAWs are copied, 'develop' while developing: the source stays
  update: null,              // what checkUpdate found
  speedInfo: null,           // frames at a time for each speed (speedInfo), when the main process says
  ui: {},                    // the small open/closed parts of the paper panel
  dialSecs: null,            // the time the enlarger's timer shows now (it winds to a new one)
};

// ------------------------------------------------------------------ small things

const ICONS = {
  folder: '<path d="M3 7a2 2 0 0 1 2-2h4l2 2h8a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z"/>',
  chev: '<path d="m9 6 6 6-6 6"/>',
  down: '<path d="m6 9 6 6 6-6"/>',
  back: '<path d="M15 5l-7 7 7 7"/>',
  x: '<path d="M6 6l12 12M18 6 6 18"/>',
  tick: '<path d="m5 12 4.5 4.5L19 7"/>',
  refresh: '<path d="M20 12a8 8 0 1 1-2.4-5.7"/><path d="M19.5 3.5v4.7h-4.7"/>',
  search: '<circle cx="10.5" cy="10.5" r="6.5"/><path d="m15.5 15.5 5 5"/>',
  info: '<circle cx="12" cy="12" r="9.5"/><path d="M12 11v6M12 7.5v.5"/>',
  warn: '<path d="M12 3.5 21.5 20h-19z"/><path d="M12 10v4.5M12 17.2v.3"/>',
  alert: '<circle cx="12" cy="12" r="9.5"/><path d="M12 6.8v6.4M12 16.6v.4"/>',
  gear: '<path d="M10.29 4.59 10.58 1.9h2.84l.29 2.69a7.6 7.6 0 0 1 2.32.96l2.11-1.7 2.01 2.01-1.7 2.11a7.6 7.6 0 0 1 .96 2.32l2.69.29v2.84l-2.69.29a7.6 7.6 0 0 1-.96 2.32l1.7 2.11-2.01 2.01-2.11-1.7a7.6 7.6 0 0 1-2.32.96l-.29 2.69h-2.84l-.29-2.69a7.6 7.6 0 0 1-2.32-.96l-2.11 1.7-2.01-2.01 1.7-2.11a7.6 7.6 0 0 1-.96-2.32L1.9 13.42v-2.84l2.69-.29a7.6 7.6 0 0 1 .96-2.32l-1.7-2.11 2.01-2.01 2.11 1.7a7.6 7.6 0 0 1 2.32-.96z"/><circle cx="12" cy="12" r="3.2"/>',
  stop: '<rect x="7" y="7" width="10" height="10" rx="1.5"/>',
};
const ico = (n, cls = 'ico') => `<svg class="${cls}" viewBox="0 0 24 24" aria-hidden="true">${ICONS[n]}</svg>`;

// the sources, in the look of the card on the start screen: cream body, dark details and the logo's red lens
const SD_PINS = '<g fill="#1a1614"><rect x="116" y="128" width="7" height="20" rx="2"/><rect x="128" y="128" width="7" height="20" rx="2"/><rect x="140" y="128" width="7" height="20" rx="2"/><rect x="152" y="128" width="7" height="20" rx="2"/><rect x="164" y="128" width="7" height="20" rx="2"/></g>';
const SRC_ICON = {
  card: `<svg width="22" height="32" viewBox="100 16 100 146" aria-hidden="true"><path d="M112 20 H188 a8 8 0 0 1 8 8 V140 L178 158 H112 a8 8 0 0 1 -8 -8 V28 a8 8 0 0 1 8 -8 Z" fill="#e9e2d6"/>${SD_PINS}<circle cx="150" cy="72" r="30" fill="#1a1614"/><circle cx="150" cy="72" r="24" fill="#d63a26"/><polygon points="150,61 159.5,66.5 159.5,77.5 150,83 140.5,77.5 140.5,66.5" fill="#1a1614"/></svg>`,
  camera: '<svg width="36" height="32" viewBox="0 0 36 32" aria-hidden="true"><path d="M12 10 L14 5.6 Q14.5 4.5 15.7 4.5 H20.3 Q21.5 4.5 22 5.6 L24 10 Z" fill="#e9e2d6"/><rect x="26" y="6.5" width="5" height="3.5" rx="1.2" fill="#e9e2d6"/><rect x="1" y="9" width="34" height="20" rx="4" fill="#e9e2d6"/><rect x="4.5" y="12" width="5" height="3" rx="1" fill="#1a1614"/><circle cx="18" cy="19.5" r="7.79" fill="#1a1614"/><circle cx="18" cy="19.5" r="6.25" fill="#d63a26"/><polygon points="18,16.67 20.45,18.08 20.45,20.92 18,22.33 15.55,20.92 15.55,18.08" fill="#1a1614"/></svg>',
  computer: '<svg width="36" height="32" viewBox="0 0 36 32" aria-hidden="true"><rect x="1" y="2" width="34" height="23" rx="3.5" fill="#e9e2d6"/><rect x="4" y="5" width="28" height="17" rx="1.5" fill="#1a1614"/><rect x="15" y="25" width="6" height="3.5" fill="#e9e2d6"/><rect x="10" y="28" width="16" height="3" rx="1.5" fill="#e9e2d6"/><circle cx="18" cy="13.5" r="5.3" fill="#d63a26"/><polygon points="18,11.1 20.08,12.3 20.08,14.7 18,15.9 15.92,14.7 15.92,12.3" fill="#1a1614"/></svg>',
  folder: '<svg width="36" height="32" viewBox="0 0 36 32" aria-hidden="true"><path d="M1 7 Q1 4 4 4 H12 Q13 4 13.7 4.7 L16 7 H32 Q35 7 35 10 V13 H1 Z" fill="#c9bfb1"/><rect x="1" y="10" width="34" height="19" rx="3" fill="#e9e2d6"/><circle cx="18" cy="19.5" r="6.6" fill="#1a1614"/><circle cx="18" cy="19.5" r="5.3" fill="#d63a26"/><polygon points="18,17.1 20.08,18.3 20.08,20.7 18,21.9 15.92,20.7 15.92,18.3" fill="#1a1614"/></svg>',
};

const esc = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const pic = (p) => 'pic://f/' + encodeURIComponent(p);
const base = (p) => String(p || '').split(/[\\/]/).filter(Boolean).pop() || '';
// the words are in i18n.js: t(key, params), and tn(key, n) for a count
const nn3 = (n) => String(n).padStart(3, '0');
const rollName = (n) => t('roll', { nn: nn3(n) });
const locale = () => (LANG === 'bg' ? 'bg-BG' : 'en-GB');
const num = (v, d = 1) => Number(v).toLocaleString(locale(), { minimumFractionDigits: d, maximumFractionDigits: d });
// a path under the home folder as ~/…
const tilde = (p) => String(p || '').replace(/^\/(home|Users)\/[^/]+(?=\/|$)/, '~');
const lastLine = (s) => String(s || '').split('\n').filter(Boolean).pop() || '';

// "7 DEC", "7 DEC 2025" in another year, "TODAY" today
function day(s, { year = false } = {}) {
  const m = /^(\d{4})-(\d{2})-(\d{2})/.exec(s || '');
  if (!m) return '';
  const now = new Date();
  if (+m[1] === now.getFullYear() && +m[2] === now.getMonth() + 1 && +m[3] === now.getDate() && !year) return t('today');
  return `${+m[3]} ${t('months')[+m[2] - 1]}${year || +m[1] !== now.getFullYear() ? ' ' + m[1] : ''}`;
}
// the same in running text: "7 dec" in Bulgarian, "7 Dec" in English
function dayText(s) {
  const d = day(s).toLowerCase();
  return LANG === 'bg' ? d : d.replace(/(^|\s)([a-z])/g, (m, a, b) => a + b.toUpperCase());
}
function bytes(n) {
  if (n == null) return '';
  if (n >= 1e9) return num(n / 1e9, n >= 1e10 ? 0 : 1) + ' GB';
  return Math.round(n / 1e6) + ' MB';
}
const kb = (n) => (n < 1e6 ? `${Math.max(1, Math.round(n / 1e3))} KB` : bytes(n));
function clock(s) {
  s = Math.max(0, Math.round(s));
  const h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60), x = String(s % 60).padStart(2, '0');
  return h ? `${h}:${String(m).padStart(2, '0')}:${x}` : `${m}:${x}`;
}
// "1 min 12 s"
function duration(s) {
  s = Math.max(0, Math.round(s));
  const m = Math.floor(s / 60), x = s % 60;
  return m ? (x ? t('dur.ms', { m, s: x }) : t('dur.m', { m })) : t('dur.s', { s: x });
}
function toast(msg, ms = 3500) {
  const el = $('#toast');
  el.textContent = msg;
  el.classList.remove('hidden');
  clearTimeout(toast.t);
  toast.t = setTimeout(() => el.classList.add('hidden'), ms);
}
const saveSettings = () => window.dr.saveSettings(S.settings);

// ------------------------------------------------------------------ the films and their boxes

// each film's box in its own colours (no maker's artwork, only the words): body, its ink, the band, the band's ink
const BOX = [
  [/^portra160/, '#E9B949', '#1A1410', '#8A1C2B', '#FFF4E8'],
  [/^portra/, '#E9B949', '#1A1410', '#C8102E', '#FFF4E8'],
  [/^ektar/, '#B3262A', '#FFF4E8', '#E9B949', '#1A1410'],
  [/^gold/, '#F2B233', '#1A1410', '#B3262A', '#FFF4E8'],
  [/^(vista|ultra|precisa)/, '#C8202E', '#F4F1EA', '#F4F1EA', '#C8202E'],
  [/^trix/, '#141414', '#F2C230', '#F2C230', '#141414'],
  [/^tmax/, '#F2C230', '#111111', '#111111', '#F2C230'],
  [/^kodachrome/, '#F2B533', '#1B1A18', '#C3272B', '#FFF4DC'],
  [/^(e100|extracolor)/, '#2B4E9B', '#F2F6FF', '#E9B949', '#14213D'],
  [/^elitechrome/, '#1E3F7C', '#F8E9C9', '#F2B533', '#1B1A18'],
  [/^(elite100xpro|superia200xpro|xproslide)/, '#E2463A', '#FFF1E8', '#1B1A18', '#F4F1EA'],
  [/^elite/, '#D79B2A', '#1B1A18', '#A8231F', '#FFF4DC'],
  [/^bw400cn/, '#24221F', '#F2B533', '#F2B533', '#1B1A18'],
  [/^hie/, '#5E1A1A', '#F3E3DA', '#1B1A18', '#E9D3C9'],
  [/^(superia|xtra)/, '#1E7A46', '#F4FFF6', '#D7263D', '#FFFFFF'],
  [/^velvia/, '#123B2A', '#E9F6EE', '#7FC69A', '#0E2A1E'],
  [/^provia/, '#245AA8', '#F4F1EA', '#F4F1EA', '#245AA8'],
  [/^astia/, '#B8507F', '#F4F1EA', '#F4F1EA', '#B8507F'],
  [/^sensia/, '#D1532A', '#F4F1EA', '#F4F1EA', '#D1532A'],
  [/^pro400h/, '#E6EEF0', '#1C3A3A', '#3E8E7A', '#FFFFFF'],
  [/^pro\d/, '#E9ECE6', '#1E7A46', '#1E7A46', '#F4F1EA'],
  [/^reala/, '#2B6BB3', '#F4F1EA', '#F4F1EA', '#2B6BB3'],
  [/^acros/, '#2A2927', '#E9E5DC', '#1E7A46', '#F4F1EA'],
  [/^neopan/, '#2A2927', '#E9E5DC', '#8A1F3A', '#F4F1EA'],
  [/^cinestill800/, '#1C1A1A', '#F5E9DA', '#E23B2E', '#FFFFFF'],
  [/^cinestill400/, '#1C2626', '#E3F0EE', '#2A8A8A', '#EEFCFA'],
  [/^xp2/, '#E8E3D8', '#1B1A18', '#C3272B', '#F4F1EA'],
  [/^(hp5|hps|fp4|panf|delta)/, '#EEEAE2', '#111111', '#111111', '#EEEAE2'],
  [/^apx/, '#1B3F8A', '#F4F1EA', '#F4F1EA', '#1B3F8A'],
  [/^(retro|ortho|ir400)/, '#1B2A3B', '#E7EDF3', '#C62828', '#F4F1EA'],
  [/^redscale/, '#7D1717', '#F8E0D8', '#E2463A', '#FFF1E8'],
];
function look(key) {
  for (const l of BOX) if (l[0].test(key || '')) return l.slice(1);
  return ['#8A8178', '#EFE9E1', '#1B1A18', '#EFE9E1'];
}
// an own profile's box is in its own colours, else in its base film's
const lookOf = (f) => (f && f.colors ? [f.colors.bg, f.colors.ink, f.colors.band, f.colors.bandInk] : look(f && (f.custom ? f.baseKey : f.key)));
const lookStyle = (f) => { const [bg, ink, bb, bi] = lookOf(f); return `--bx-bg:${bg};--bx-ink:${ink};--bx-bb:${bb};--bx-bi:${bi}`; };
// the film's kind, as the picker's tabs sort them: cine film (CineStill), black and white, slide, colour negative
const filmCat = (f) => (!f ? 'neg' : /^cinestill/.test(f.key) ? 'cine' : f.mono ? 'bw' : f.slide ? 'slide' : 'neg');
const kindWord = (f) => t('kind.' + filmCat(f));
const procWord = (f) => (f.process === 'B&W' ? t('kind.bwChip') : f.process);
const din = (iso) => Math.round(10 * Math.log10(iso) + 1);
const brandName = (b) => (b === 'CINESTILL' ? 'CineStill' : b ? b[0] + b.slice(1).toLowerCase() : '');
const filmTitle = (f) => (!f ? '' : f.custom ? f.name : `${brandName(f.brand)} ${f.name}`);
// The films and papers here are Enlarger's own profiles, similar to the products they name, and the window says so: where
// a name stands as a title, a small line above it (LIKE), and in a sentence "like Kodak Portra 400" (likeFilm).
const LIKE = () => `<span class="like">${esc(t('like.above'))}</span>`;
const likeFilm = (f, name = filmTitle(f)) => (!f || f.custom ? name : t('like.in', { name }));
// the name on the box without its speed: Portra 400 -> PORTRA, T-MAX P3200 -> T-MAX P
function shortName(f) {
  const iso = String(f.iso);
  const w = f.name.split(' ').map((x) => (x === iso ? '' : x.endsWith(iso) && /[A-Za-z]$/.test(x.slice(0, -iso.length)) ? x.slice(0, -iso.length) : x))
    .filter(Boolean).join(' ');
  return (w || f.name).toUpperCase();
}
const isoText = (f) => `ISO ${f.iso}/${din(f.iso)}°` + (f.kelvin && f.kelvin !== 5500 ? ` · ${f.kelvin}K` : '');

// the box standing up beside a roll in the list: its lid turned a quarter, the words running up
function spine(f) {
  if (!f) return '<span class="spine unknown" aria-hidden="true"><span class="lid"><span class="lid-top"><span class="short">?</span></span></span></span>';
  // the lid is narrow: a long name keeps its first word (T-MAX P -> T-MAX, HP5 PLUS -> HP5)
  const sn = shortName(f), short = sn.includes(' ') && sn.length > 6 ? sn.split(' ')[0] : sn;
  return `<span class="spine" style="${lookStyle(f)}" aria-hidden="true"><span class="lid"><span class="lid-top"><span class="short">${esc(short)}</span><span class="iso">${f.iso}</span></span><span class="band">${esc(kindWord(f))}</span></span></span>`;
}
// the box in the film picker: the maker, the process, the name and speed big, the kind and speed on the band; an own
// profile's says OWN where the maker is, and its base under the box. still: a picture of it (the profile editor)
function filmBox(f, { on = false, tag = '', still = false } = {}) {
  const under = f.custom ? `<span class="fbase">${esc(t('prof.on', { film: likeFilm(f.baseFilm) }))}${f.profile.lut ? ' · LUT' : ''}</span>` : '';
  const inner = `<span class="flap" style="${lookStyle(f)}">${f.custom ? '' : LIKE()}<span class="flap-top"><span class="maker">${esc(f.custom ? t('prof.maker') : f.brand)}</span><span class="chip">${esc(procWord(f))}</span></span>
      <span class="short">${esc(shortName(f))}</span><span class="iso">${f.iso}</span><span class="band">${esc(kindWord(f))} · ${esc(isoText(f))}</span></span>
    <span class="fname"><b>${esc(f.name)}</b>${tag ? `<span class="tag">${esc(tag)}</span>` : ''}</span>${under}`;
  if (still) return `<div class="fbox still ${f.custom ? 'own' : ''}" aria-hidden="true">${inner}</div>`;
  return `<button class="fbox ${on ? 'on' : ''} ${f.custom ? 'own' : ''}" data-film="${esc(f.key)}" aria-pressed="${on}">${inner}</button>`;
}
// a small box lid with the speed, for a roll in a list of a few
const lidMini = (f) => (f ? `<span class="lid-mini" style="${lookStyle(f)}"><span>${f.iso}</span></span>` : '<span class="lid-mini"><span>?</span></span>');

// ------------------------------------------------------------------ the photographic papers and their boxes
//
// A film's usual paper is the one its colours are printed on already (reference): MULTIGRADE IV RC for black and white,
// PORTRA ENDURA for a colour negative. Another one is printed by its maker's curves (core/src/paper.h). A slide has no
// paper. All papers have one package, our own: the film's box stood up, 8 x 10, with a window. Only the colours of the
// ground and the band recall the maker's (papers.json, box). In the window is the frame on the easel, printed on that paper.

const paperKind = (f) => (!f || f.slide ? '' : f.mono ? 'bw' : 'colour');
const papersFor = (f) => S.papers.filter((p) => p.kind === paperKind(f));
// its key when it is not the usual one, else '': what the prints' folder, the previews and develop.py are told
const otherPaper = (p) => (p && !p.reference ? p.key : '');
// the filters a film can be shot through: none for a colour film, a slide, or one whose sensitivity to colours is not known
const filtersFor = (f) => (f && f.filters ? S.filters.filter((x) => f.filters.includes(x.key)) : []);

// a roll's choice of a filter and a paper. By the name of its folder and when it was loaded: it is the same roll with the
// photos in another folder
const lookId = (r) => `${base(r.dir) || r.number}|${r.loaded || ''}`;
const looks = (r) => S.looks[lookId(r)] || (S.looks[lookId(r)] = newLooks());
const saveLooks = () => { try { localStorage.setItem('looks', looksText(S.looks)); } catch (_e) { /* full */ } };
// of a choice, what is for the film the roll is developed as; the rest is kept, for when it is another film's again
const lookFor = (r, { filter, paper }) => ({ filter: filtersFor(rollFilm(r)).some((f) => f.key === filter) ? filter : '',
  paper: papersFor(rollFilm(r)).some((p) => p.key === paper && !p.reference) ? paper : '' });
// what a frame is shot through and printed on: { filter, paper }, '' for none and for the film's usual paper; without a
// name, what the whole roll is
const frameLook = (r, name) => lookFor(r, chosenLook(looks(r), name));
const paperOf = (r, name) => { const k = frameLook(r, name).paper; return papersFor(rollFilm(r)).find((p) => (k ? p.key === k : p.reference)) || null; };
// the frames with another filter or paper than the roll's
const ownLooks = (r) => { const all = devKey('', frameLook(r)); return usable(r).filter((f) => devKey('', frameLook(r, f.name)) !== all); };
const byFrame = (r) => ownLooks(r).length > 0;
// " on paper like Ektalure" for the roll's line: only when it is one for all, and not the usual one
const rollOnPaper = (r) => (canDevelop(r) && !byFrame(r) && frameLook(r).paper ? t('st.onPaper', { paper: paperOf(r).name }) : '');
const paperSays = (p) => { const k = 'photoPaper.says.' + p.key; return t(k) === k ? '' : t(k); };
// the package of paper p, img the picture in its window; the big line shrinks to its letters
function paperBox(p, img) {
  const b = p.box, size = Math.min(18.5, 88 / (b.line2.length * 0.455)).toFixed(1);
  return `<span class="pp-box" style="--b0:${esc(b.ground)};--b1:${esc(b.ink)};--ba:${esc(b.band)};--bi:${esc(b.band_ink)};--pw:${esc(p.paperWhite)}" aria-hidden="true"><span class="face">
    ${LIKE()}<span class="mk">${esc(p.brand)}</span><span class="chip">${esc(b.mark)}</span><span class="l1">${esc(b.line1)}</span><span class="l2" style="font-size:${size}cqw">${esc(b.line2)}</span>
    <span class="im">${img}</span><span class="band">${esc(t('photoPaper.kind.' + p.kind))}</span></span><span class="edge"></span></span>`;
}
// the picture in the window of a paper's package or a filter's sleeve: the frame on the easel, else the roll's first, as it
// comes out so; the thumbnail until the print comes (onPreview)
function lookPic(r, look) {
  const fr = focusFrame(r) || usable(r)[0];
  if (!fr || fr.state !== 'ok') return '';
  const k = pvKeyOf(r, fr, look), u = S.pv[k];
  return `<span class="pp-pic ${u ? '' : 'waiting'}"><img data-pv="${esc(k)}" data-thumb="${esc(fr.cr2)}" src="${u || S.thumbs[fr.cr2] || ''}" alt=""></span>`;
}

// ------------------------------------------------------------------ own profiles
//
// An own profile (main.js profile:save) is a stock film with changes of one's own: a .cube in place of its colours,
// its grain, halation, softness and white balance scaled, its box in colours of one's own, an ISO for the box's label.
// The stock films never change. The page names a profile 'custom:<id>' wherever it names a film (S.filmOf, a job's
// film, a preview's film): S.films holds it as a film made from its base (profileFilm), S.filmList the stock films.

const CUSTOM = 'custom:';
const isCustom = (key) => String(key || '').startsWith(CUSTOM);
const profilesList = () => (S.settings && Array.isArray(S.settings.profiles) ? S.settings.profiles : []);
const profileById = (id) => profilesList().find((p) => p.id === id) || null;
// the film a profile develops as: its base's values, its own name, ISO (the label), white balance and colours
function profileFilm(p) {
  const b = S.films[p.base];
  if (!b || b.custom) return null;
  return { ...b, key: CUSTOM + p.id, custom: true, profile: p, baseKey: p.base, baseFilm: b, name: p.name || t('prof.unnamed'),
    iso: p.iso || b.iso, kelvin: p.kelvin || b.kelvin, colors: p.colors || null };
}
// S.films with the profiles kept now; a roll set to a profile taken away goes back to its own film
function syncProfiles() {
  for (const k of Object.keys(S.films)) if (isCustom(k)) delete S.films[k];
  for (const p of profilesList()) { const f = profileFilm(p); if (f) S.films[f.key] = f; }
  for (const [n, k] of Object.entries(S.filmOf)) if (isCustom(k) && !S.films[k]) delete S.filmOf[n];
  rolls().forEach(showPrints);              // a profile's name is in its prints' folder
}
const ownFilms = () => profilesList().map((p) => S.films[CUSTOM + p.id]).filter(Boolean);
// the name a preview is kept by: a profile's with the moment it was last changed, so a change makes new prints
function pvFilm(key) {
  if (!isCustom(key)) return key;
  const p = profileById(key.slice(CUSTOM.length));
  return p ? `${key}@${p.updated || 0}` : key;
}

// ------------------------------------------------------------------ rolls and what is chosen

const rolls = () => (S.data ? S.data.rolls : []);
// a roll's key: its folder on the computer. The number alone is not enough: the camera counts from 001 again on a
// new card, so the photos folder can hold 001-2025-06-01 and 001-2026-02-10, and a card's roll can have the number
// of one kept on the computer
const rid = (r) => r.dir || `#${r.number}`;
const rollById = (id) => rolls().find((x) => rid(x) === id);
const curRoll = () => (S.cur == null ? null : rollById(S.cur));
const rollFilmKey = (r) => S.filmOf[rid(r)] || r.film;
const rollFilm = (r) => S.films[rollFilmKey(r)];   // the film the roll is developed as: its own, or the one chosen
const origFilm = (r) => S.films[r.film];
// the roll's film by name: a film this version knows, else what the roll says (a roll with only its prints names it)
const rollLike = (r) => (origFilm(r) ? likeFilm(origFilm(r)) : rollFilmName(r));
const rollFilmName = (r) => (origFilm(r) ? filmTitle(origFilm(r)) : r.film_title || r.film || t('film.unknownName'));
// a camera on a cable is only read: nothing is rewound, put back or deleted on it
const readonly = () => !!(S.data && S.data.readonly) || !!(S.src && S.src.kind === 'camera');
// what the prints' folder of a film is called by (print_dirs.js), as develop.py is told it (profiles.js filmArgs)
const filmTag = (f, { filter, paper }) => (f.custom ? printTag(f.baseKey, f.profile.name, paper, filter) : printTag(f.key, '', paper, filter));
// each frame's print as the film the roll is developed as, through its filter and on its paper: jpg, developed. With no
// other film, filter or paper chosen they are the scan's: a roll developed only as another film is developed all the same,
// but not one developed only through a filter.
// mine: developed as this very film so, so developing it again asks where to (S.again)
function showPrints(r) {
  if (r.rawless || !r.prints) return;
  const f = rollFilm(r);
  for (const fr of r.frames) {
    const l = frameLook(r, fr.name), other = !!S.filmOf[rid(r)] || !!l.filter || !!l.paper;
    if (!fr.scan) fr.scan = { jpg: fr.jpg, developed: fr.developed };
    const v = printVersion(r.prints, f ? filmTag(f, l) : r.film, fr.name);
    fr.mine = !!v;
    fr.developed = other ? fr.mine : fr.scan.developed;
    fr.jpg = other && v ? `${v.dir}${v.dir.includes('\\') ? '\\' : '/'}${fr.name}.jpg` : fr.scan.jpg;
  }
}
// a frame with a print as any film, and all the prints of a roll, every version's
const printed = (r, name) => (r.prints ? r.prints.some((v) => v.names.includes(name)) : r.frames.some((f) => f.name === name && f.developed));
const printCount = (r) => (r.prints ? r.prints.reduce((a, v) => a + v.names.length, 0) : r.frames.filter((f) => f.developed).length);
// the folder of the prints shown, or the roll's when they are in several
const dirOf = (p) => String(p).replace(/[\\/][^\\/]*$/, '');
function printsDir(r) {
  const dirs = new Set(r.frames.filter((f) => f.developed).map((f) => dirOf(f.jpg)));
  return dirs.size === 1 ? [...dirs][0] : r.dir;
}
// a roll with only its prints on the computer (no RAW) is looked at, not developed
const canDevelop = (r) => !!r && !r.broken && !r.rawless && !!rollFilm(r);
const usable = (r) => r.frames.filter((f) => f.state === 'ok');
const viewable = (r) => r.frames.filter((f) => f.state === 'ok' || (r.rawless && f.developed));
const undeveloped = (r) => (r.rawless ? [] : usable(r).filter((f) => !f.developed));
// no frame developed yet: a roll never put through the enlarger. Only such a roll is chosen by itself: on a roll
// developed before, the frames left out were left out on purpose
const untouched = (r) => !usable(r).some((f) => f.developed);
const imgPath = (r, fr) => (r.rawless ? fr.jpg : fr.cr2);
function selOf(r) { return S.sel[rid(r)] || (S.sel[rid(r)] = new Set()); }
function toDevelop(r) {
  const s = selOf(r);
  // a print already in the folder is made again only for a roll marked "Develop again"
  return usable(r).filter((f) => s.has(f.name) && (!f.developed || S.redo.has(rid(r))));
}
function chosen() {
  const list = rolls().filter((r) => selOf(r).size && canDevelop(r));
  return { rolls: list, photos: list.reduce((a, r) => a + selOf(r).size, 0), todo: list.reduce((a, r) => a + toDevelop(r).length, 0) };
}
// what is chosen follows the roll in the enlarger while one roll or none is chosen: a card opened chooses only the
// roll in the enlarger (the newest), not every new roll on it, and another roll put in the enlarger is chosen in
// its place; with two rolls or more chosen (ticked by hand) the choice is the user's and stays as it is
const followsCur = () => Object.values(S.sel).filter((x) => x.size).length <= 1;
// the roll in the enlarger alone, with its frames not yet developed; with a filter or a paper kept from before, without
// those that were not ticked as it was chosen
function autoSelection() {
  S.sel = {};
  S.redo = new Set();
  const r = curRoll();
  if (!r || !canDevelop(r)) return;
  const out = usable(r).some((f) => hasLook(r, f)) ? looks(r).out : [], names = undeveloped(r).map((f) => f.name).filter((n) => !out.includes(n));
  if (names.length) S.sel[rid(r)] = new Set(names);
}
// a roll is "developed again" (S.again: into a new folder, or in place) exactly while a developed frame of it is chosen
function syncRedo(r) {
  const s = selOf(r);
  if (usable(r).some((f) => f.developed && s.has(f.name))) S.redo.add(rid(r)); else S.redo.delete(rid(r));
}
// the whole roll's box: all of it chosen, part, none, or nothing to choose
function rollCheck(r) {
  if (!canDevelop(r) || !usable(r).length) return 'dis';
  const k = selOf(r).size, n = usable(r).length;
  return k === 0 ? 'off' : k === n ? 'on' : 'part';
}

// exposure: each frame's own correction and the whole roll's, added together; in thirds and halves of a stop
const frameEv = (r, name) => (S.ev[rid(r)] || {})[name] || 0;
const rollEv = (r) => S.rollEv[rid(r)] || 0;
const round2 = (v) => Math.round(v * 100) / 100;
const totalEv = (r, name) => round2(rollEv(r) + frameEv(r, name));
const snap = (v) => Math.max(-3, Math.min(3, Math.round(v * 6) / 6));
function setFrameEv(r, name, v) {
  const m = S.ev[rid(r)] || (S.ev[rid(r)] = {});
  if (Math.abs(v) > 1e-6) m[name] = v; else delete m[name];
}
const FRAC = { 1: '⅙', 2: '⅓', 3: '½', 4: '⅔', 5: '⅚' };
// +½, −⅓, +1⅓, ±0
function evText(e) {
  if (Math.abs(e) < 1e-6) return '±0';
  const sign = e > 0 ? '+' : '−', a = Math.abs(e), six = Math.round(a * 6);
  if (Math.abs(a * 6 - six) < 0.03) {
    const w = Math.floor(six / 6), f = six % 6;
    return sign + (w || !f ? w : '') + (f ? FRAC[f] : '');
  }
  return sign + num(a, 1);
}
// the timer: the exposure as the seconds under the enlarger, as in a darkroom: the roll at 16 s, and a print a
// stop brighter (+1 EV, the roll's and the frame's added up) half as long, a stop darker twice as long
const BASE_SECS = 16;   // +2 stops 4 s, +3 stops 2 s: the dial stays readable (the owner's decision of 13.12.2026)
const secsAt = (ev) => BASE_SECS * 2 ** -ev;
const isFocus = (r, name) => !!S.focus && S.focus.roll === rid(r) && S.focus.name === name;
const focusFrame = (r) => (S.focus && S.focus.roll === rid(r) ? r.frames.find((f) => f.name === S.focus.name) : null);

// the frames of the roll in the enlarger: the one on the easel always shows its print (with the film and the
// exposure, gui_api.py preview), and so does one with its own correction, with its print here already, or shot through
// a filter or printed on another paper (hasLook)
const hasLook = (r, fr) => { const l = frameLook(r, fr.name); return !!l.filter || !!l.paper; };
function showPv(r, fr) {
  return isFocus(r, fr.name) || !!frameEv(r, fr.name) || !!S.pv[pvKeyOf(r, fr)] || pvAgain.has(pvKeyOf(r, fr));
}

// ------------------------------------------------------------------ previews and thumbnails

S.pv = {};
S.pvLast = {};                          // cr2 -> the preview last shown for it, at any exposure
// a print is kept by the film it was made as (a profile's with its state: pvFilm), its filter, its paper when that is not
// the film's usual one, whether it has its date in the corner, the frame and the exposure
const pvKey = (cr2, ev, film) => `${film || ''}|${cr2}|${(+ev).toFixed(2)}`;
const pvDated = () => (S.settings.date ? '#date' : '');
const pvName = (r, look) => devKey(pvFilm(rollFilmKey(r)), look) + pvDated();
// the day for the frame's corner, as develop.py --date takes it from the roll's log; '' when it is not asked for
const pvDay = (fr) => (S.settings.date ? String(fr.when || '').slice(0, 10) : '');
const pvKeyOf = (r, fr, look = frameLook(r, fr.name)) => pvKey(fr.cr2, totalEv(r, fr.name), pvName(r, look));
// the film, after a ~ the filter and after an @ the paper: how a print and a job name what they are made as (profiles.js
// splitLook)
const devKey = (film, { filter, paper }) => film + (filter ? `~${filter}` : '') + (paper ? `@${paper}` : '');
// the prints in view on the strip when the date was switched, by the keys they have now: they are made again, those out of
// view only when they are looked at
let pvAgain = new Set();
function framesInView(r, what = '') {
  const strip = $('#strip');
  if (!strip) return [];
  const b = strip.getBoundingClientRect();
  const shown = $$('#strip .sf[data-name]').filter((el) => {
    const e = el.getBoundingClientRect();
    return (!what || el.querySelector(what)) && e.right > b.left && e.left < b.right;
  }).map((el) => el.dataset.name);
  return r.frames.filter((f) => shown.includes(f.name));
}
const pvOnlyShown = new Set();          // prints asked for only to be looked at: another filter's or paper's, and the large ones
window.dr.onPreview((d) => {
  const k = pvKey(d.cr2, d.ev, d.film);
  if (d.preview) {
    S.pv[k] = pic(d.preview);
    if (!pvOnlyShown.has(k)) S.pvLast[d.cr2] = S.pv[k];
  }
  // a LUT that went bad since it was added: the preview came in the film's own colours
  if (d.lut_error && !S.lutWarned) { S.lutWarned = true; toast(t('pv.lutInvalid', { why: lutError(d.lut_error) }), 8000); }
  for (const im of $$('img[data-pv]')) {
    if (im.dataset.pv !== k) continue;
    if (d.preview) im.src = S.pv[k];
    const w = im.closest('.waiting');
    if (w) w.classList.remove('waiting');
    // the large one did not come out (pictureView): the small one stays; a bare code of ours says nothing more
    if (d.error && im.classList.contains('big')) toast(t('view.failed', { why: /^[a-z_]+$/.test(d.error) ? '' : lastLine(d.error) }), 6000);
  }
});
let pvTimer = null;
let pvAhead = false;                    // the last asked for had some made ahead for an open list
// a frame's preview with this look, as the main process is asked for it; a roll loaded by hand (another make) at the film's
// white balance, as develop.py develops it
const pvGroup = (r, fr, look) => ({ film: devKey(rollFilmKey(r), look), key: pvName(r, look), ev: totalEv(r, fr.name), files: [fr.cr2], filmWb: !!r.manual, date: pvDay(fr) });
// after a moment, so frames passed by are not made; sooner with a list down, where one looks from line to line
function requestPreviews(ms = lookUi.open ? 60 : 250) {
  clearTimeout(pvTimer);
  pvTimer = setTimeout(() => {
    const r = curRoll();
    // while the picture is open large nothing else is asked for: it would stop the large one (closeView asks again)
    if (!r || !canDevelop(r) || S.screen !== 'enlarger' || viewOpen()) return;
    // the frame on the easel first, one at a time as each is shown at once: as it stands there, as it is, and as the open
    // list may ask for it next
    const groups = [], asked = new Set(), fr = focusFrame(r);
    const want = (f, look, own) => {
      const k = pvKeyOf(r, f, look);
      if (f.state !== 'ok' || S.pv[k] || asked.has(k)) return null;
      asked.add(k);
      if (own) pvOnlyShown.delete(k); else pvOnlyShown.add(k);
      return pvGroup(r, f, look);
    };
    const put = (g) => { if (g) groups.push(g); };
    if (fr) {
      put(want(fr, easelLook(r, fr), !lookUi.hover));
      put(want(fr, frameLook(r, fr.name), true));
    }
    const ahead = looksAhead(r).map(([f, look]) => want(f, look)).filter(Boolean);
    ahead.forEach(put);
    // then the others of its roll, together where only the frame differs; those with a filter or a paper as they come in view,
    // but not of a camera read over its cable: there only the frame on the easel is worth the wait
    const seen = S.src.kind === 'camera' ? [] : framesInView(r), rest = groups.length;
    for (const f of usable(r)) {
      if (!showPv(r, f) && !(hasLook(r, f) && seen.includes(f))) continue;
      const g = want(f, frameLook(r, f.name), true);
      const same = g && groups.slice(rest).find((x) => x.key === g.key && x.ev === g.ev && x.date === g.date);
      if (same) same.files.push(f.cr2); else put(g);
    }
    if (groups.length || pvAhead) window.dr.preview(groups);      // none: the list is away, what it had made ahead stops
    pvAhead = ahead.length > 0;
    prefetchRoll(r);
  }, ms);
}
// nothing more is made for a window no longer looked at: what is under way stops too (asked again on the way back)
function stopPreviews() {
  clearTimeout(pvTimer);
  pvAhead = false;
  window.dr.preview([]);
}
// the whole roll read small in the background, the frame on the easel first and then its neighbours, so a frame
// clicked shows its print at once; asked again only when the roll, its film or the frame on the easel changes
let pfLast = '';
function prefetchRoll(r) {
  const f = focusFrame(r);
  const g = { files: usable(r).map((x) => x.cr2), focus: f ? f.cr2 : null, film: rollFilmKey(r), filmWb: !!r.manual };
  const k = JSON.stringify([g, pvFilm(g.film)]);
  if (k === pfLast) return;
  pfLast = k;
  window.dr.prefetch(g);
}

window.dr.onThumb((d) => {
  if (!d.thumb) return;
  const u = pic(d.thumb);
  S.thumbs[d.cr2] = u;
  for (const im of $$('img[data-thumb]')) {
    if (im.dataset.thumb !== d.cr2) continue;
    if (im.dataset.pv && S.pv[im.dataset.pv]) continue;   // its print is here: the thumbnail does not replace it
    im.src = u;
    im.style.visibility = '';
  }
});
function thumbImg(path, cls = '') {
  const u = S.thumbs[path];
  return u ? `<img class="${cls}" src="${u}" data-thumb="${esc(path)}" alt="">`
    : `<img class="${cls}" data-thumb="${esc(path)}" alt="" style="visibility:hidden">`;
}

// ------------------------------------------------------------------ sources

const cardSrc = (c) => ({ kind: 'card', path: c.path, name: c.name || base(c.path) });
const camSrc = (c) => ({ kind: 'camera', id: c.id, name: c.name });
// what loadRoll and unloadRoll call the source: the folder the scan read (a card's, a camera's in place under
// gvfs, or the copy of a camera in the cache); a camera's id is not enough (gvfs can change it, and a camera read
// through a copy is not a folder until it is opened)
const srcArg = () => S.data.card;
const srcKey = (s) => (s ? `${s.kind}|${s.path || s.id || ''}` : '');
function srcLabel(s) {
  if (!s) return '';
  if (s.kind === 'card') return t('src.card', { name: s.name || base(s.path) });
  if (s.kind === 'camera') return t('src.camera', { name: s.name || '' });
  if (s.kind === 'computer') return t('src.computer');
  return t('src.folder', { name: base(s.path) });
}

// the cards (and cameras, and the rolls on the computer) the main process sees; before sources() only the cards
async function listSources() {
  if (has('sources')) {
    try {
      const s = await window.dr.sources();
      return { cards: s.cards || [], computer: s.computer || null, cameras: s.cameras || [], full: true };
    } catch (_e) { /* the cards alone, below */ }
  }
  const cards = await window.dr.cards();
  return { cards: cards.map((p) => ({ path: p, name: base(p) })), computer: null, cameras: [], full: false };
}

function scanCall(src) {
  const out = S.settings.out;
  if (src.kind === 'computer') return has('scanComputer') ? window.dr.scanComputer(out) : window.dr.scan(out, out);
  if (src.kind === 'camera') return has('scanCamera') ? window.dr.scanCamera(src.id) : Promise.resolve({ error: 'no_camera' });
  return window.dr.scan(src.path, out);
}

async function openSrc(src) {
  if (S.busy) { toast(t('busy.source')); return; }
  if (S.loading) return;
  S.loading = src;
  S.camSync = null;
  if (S.screen === 'connect') connectScreen(); else if (S.screen === 'source') sourceScreen();
  const [res] = await Promise.all([Promise.resolve(scanCall(src)).catch((e) => ({ error: 'scan_failed', detail: String(e) })), wait(500)]);
  S.loading = null;
  const back = () => { if (S.screen === 'source') sourceScreen(); else if (S.screen === 'connect') connectScreen(); };
  if (res.error === 'no_dcim' || res.error === 'no_rolls') { toast(src.kind === 'computer' ? t('toast.noComputer') : t('toast.noDcim')); back(); return; }
  if (res.error || !Array.isArray(res.rolls)) {
    toast(src.kind === 'camera' ? t(res.error === 'not_open' ? 'toast.cameraNotOpen' : 'toast.cameraFailed', { why: lastLine(res.detail) })
      : t('toast.readFailed', { why: lastLine(res.detail) }), 6000);
    back();
    return;
  }
  const same = !!S.data && srcKey(S.src) === srcKey(src);
  // a camera's id can change as the desktop opens it
  if (src.kind === 'camera' && res.camera) src = { ...src, id: res.camera.id || src.id, name: res.camera.name || src.name };
  S.src = src;
  S.gone = false;
  if (src.kind === 'card') S.newCard = false;
  setData(res, !same);
  enlargerScreen();
}

// ---- a camera copied into the cache first (gphoto2; ImageCaptureCore on macOS, WPD on Windows): main tells how it
// goes as 'camera-sync' events, { phase: list | download | done | error, done, total, bytes, total_bytes, file; at the
// end copied, skipped, removed, failed; on an error error, text }. Shown on the camera's line while it is read (the
// source chooser, the start screen), and as a note in the enlarger when it is read again.
S.camSync = null;
function syncText(d) {
  if (d && d.phase === 'list') return t('sync.list');
  if (d && d.phase === 'download' && d.total) return t('sync.download', { done: d.done || 0, total: d.total, size: bytes(d.bytes || 0), all: bytes(d.total_bytes || 0) });
  return t('src.reading');
}
const syncFrac = (d) => (!d || d.phase !== 'download' || !d.total ? null : d.total_bytes ? Math.min(1, (d.bytes || 0) / d.total_bytes) : (d.done || 0) / d.total);
// the camera's line and its bar, as they are now: indeterminate until the copying is counted
const syncLine = () => `<span class="bar sync"><i id="sync-bar" class="${syncFrac(S.camSync) != null ? 'det' : ''}" style="${syncFrac(S.camSync) != null ? `width:${Math.round(syncFrac(S.camSync) * 100)}%` : ''}"></i></span><span class="mono" id="sync-line">${esc(syncText(S.camSync))}</span>`;
function onCameraSync(d) {
  if (!d) return;
  if (d.phase === 'done' || d.phase === 'error') {
    S.camSync = null;
    const failed = Array.isArray(d.failed) ? d.failed.length : +d.failed || 0;
    if (failed) toast(tn('sync.failed', failed), 6000);
  } else S.camSync = d;
  const line = $('#sync-line'), bar = $('#sync-bar'), f = syncFrac(S.camSync);
  if (line) line.textContent = syncText(S.camSync);
  if (bar) { bar.classList.toggle('det', f != null); bar.style.width = f != null ? `${Math.round(f * 100)}%` : ''; }
  if (S.screen === 'enlarger' && S.camSync) toast(syncText(S.camSync), 3000);
}

function setData(res, fresh) {
  S.data = res;
  // the newest roll on top; of two with one number (a new card counts from 001 again), the later one
  S.data.rolls.sort((a, b) => b.number - a.number || String(b.loaded || '').localeCompare(String(a.loaded || '')));
  if (res.films) {
    S.filmList = res.films;
    S.films = Object.fromEntries(res.films.map((f) => [f.key, f]));
  }
  if (res.papers) S.papers = res.papers;
  if (res.filters) S.filters = res.filters;
  syncProfiles();
  if (fresh) {
    S.ev = {}; S.rollEv = {}; S.filmOf = {}; S.focus = null; S.cur = null; S.redo = new Set(); S.again = 'new'; S.where = 'all';
    rolls().forEach(showPrints);
    // nothing new: every roll rather than an empty list
    S.filter = rolls().some((r) => undeveloped(r).length) ? 'todo' : 'all';
    pickCur();
    autoSelection();            // the roll pickCur put in the enlarger
  } else {
    // keep what was chosen, corrected and focused; drop frames that are gone
    for (const r of rolls()) {
      const names = new Set(usable(r).map((f) => f.name));
      // a developed frame chosen on a roll not being redone was developed by the last run: no longer chosen
      const done = new Set(usable(r).filter((f) => f.developed).map((f) => f.name));
      S.sel[rid(r)] = new Set([...selOf(r)].filter((n) => names.has(n) && (S.redo.has(rid(r)) || !done.has(n))));
      for (const n of Object.keys(S.ev[rid(r)] || {})) if (!names.has(n)) setFrameEv(r, n, 0);
    }
  }
  pickCur();
  const files = rolls().flatMap((r) => viewable(r).map((f) => imgPath(r, f))).filter((p) => p && !S.thumbs[p]);
  if (files.length) window.dr.thumbs(files, 480);
}

async function rescan() {
  if (!S.src) return;
  const res = await Promise.resolve(scanCall(S.src)).catch((e) => ({ error: 'scan_failed', detail: String(e) }));
  if (res.error && S.src.kind === 'computer') { S.data = null; S.src = null; connectScreen(); return; }
  if (res.error || !Array.isArray(res.rolls)) { toast(t('toast.rereadFailed')); return; }
  setData(res, false);
  if (S.screen === 'enlarger') enlargerScreen();
}

// the roll in the enlarger: the one there, else the first in the list; its frame: the one there, else the first
// not developed
function pickCur() {
  if (S.cur == null || !rollById(S.cur)) {
    const list = shownRolls();
    const r = list[0] || rolls()[0];
    S.cur = r ? rid(r) : null;
  }
  ensureFocus();
}
function ensureFocus() {
  const r = curRoll();
  if (!r) { S.focus = null; return; }
  if (focusFrame(r) && viewable(r).some((f) => f.name === S.focus.name)) return;
  const f = undeveloped(r)[0] || viewable(r)[0];
  S.focus = f ? { roll: rid(r), name: f.name } : null;
}

let pollTimer = null;
function startPolling() {
  clearInterval(pollTimer);
  pollTimer = setInterval(poll, 2000);
  poll();
}
async function poll() {
  if (!S.env.python || poll.running) return;
  poll.running = true;
  try {
    const s = await listSources();
    const key = JSON.stringify([s.cards, s.computer, s.cameras]);
    const changed = key !== poll.key;
    poll.key = key;
    S.sources = s;
    const cards = s.cards.map((c) => c.path);
    if (S.screen === 'source') {
      // the chooser opens nothing by itself: a card put in or taken out only comes or goes in its list
      if (changed && !S.loading) sourceScreen();
    } else if (S.screen === 'connect' && !S.loading) {
      // opening the window without a card: the rolls on the computer, when it has developed ones
      if (!poll.first) {
        poll.first = true;
        if (!cards.length && !s.cameras.length && s.computer && s.computer.rolls && !S.env.card) { openSrc({ kind: 'computer' }); return; }
      }
      const n = cards.length + s.cameras.length;
      if (n === 1) openSrc(cards.length ? cardSrc(s.cards[0]) : camSrc(s.cameras[0]));
      else if (n > 1) sourceScreen();
      else if (changed) connectScreen();
    } else if (S.screen === 'enlarger' && S.src) {
      if (S.src.kind === 'card') {
        const here = cards.includes(S.src.path);
        if (!here && !S.gone) toast(t('card.gone') + '.');
        if (here === S.gone) { S.gone = !here; setTop(); drawMain(); drawNav(); }
      } else if (S.src.kind !== 'camera') {
        // reading the computer or a folder: a card put in meanwhile is offered (the source button), not opened
        const had = poll.cards;
        poll.cards = cards;
        if (had && cards.some((c) => !had.includes(c))) { S.newCard = true; setTop(); toast(t('toast.cardIn'), 5000); }
        if (!cards.length && S.newCard) { S.newCard = false; setTop(); }
      }
    }
  } finally {
    poll.running = false;
  }
}

// ------------------------------------------------------------------ the header

const BRAND = '<span class="brand"><img src="img/enlarger.svg" alt="" class="logo"><span class="word">ENLARGER</span></span>';
function setTop() {
  document.body.dataset.screen = S.screen;
  const gear = `<button class="icon-btn" data-top="settings" title="${t('top.settings')}" aria-label="${t('top.settings')}">${ico('gear')}</button>`;
  const upd = S.update && S.update.available && S.screen !== 'darkroom'
    ? `<button class="upd-pill" data-top="settings">${t('upd.pill', { v: esc(S.update.latest) })}</button>` : '';
  let l = BRAND, m = '', r = upd + gear;
  if (S.screen === 'source') {
    l = S.data ? `<button class="back-btn" data-top="back">${ico('back')}<span>${esc(backLabel())}</span></button>` : '';
    m = BRAND;
    r = S.data ? `<span class="esc-hint">${t('src.escHint')}</span>` : '';
  } else if (S.screen === 'enlarger') {
    const title = S.gone ? t('card.gone') : S.newCard ? t('src.newCardTitle') : t('top.sourceTitle');
    m = `<button class="src-btn ${S.gone ? 'gone' : 'live'}" data-top="source" aria-haspopup="dialog" title="${esc(title)}">
        <span class="k">${t('top.source')}</span><b>${esc(srcLabel(S.src))}</b>${S.gone ? `<span class="gone-tag">${t('src.goneTag')}</span>` : ''}${S.newCard ? '<i class="new-dot"></i>' : ''}${ico('down', 'ico chev')}</button>
      <button class="icon-btn" data-top="refresh" title="${t('top.refresh')}" aria-label="${t('top.refresh')}">${ico('refresh')}</button>`;
  } else if (S.screen === 'darkroom') {
    r = `<span class="lamp-note">${t('dev.lampNote')}</span>`;
  } else if (S.screen === 'lit') {
    l = `<span class="lit-title"><i class="bulb"></i>${t('lit.lamp')}</span>`;
    r = `<button class="btn ghost" data-top="back-lit">${t('lit.back')}</button>`;
  }
  $('#top').innerHTML = `<div class="top-l">${l}</div><div class="top-m">${m}</div><div class="top-r">${r}</div>`;
}
const backLabel = () => (curRoll() ? t('src.backRoll', { nn: nn3(S.cur) }) : t('src.back'));

$('#top').addEventListener('click', async (e) => {
  const b = e.target.closest('[data-top]');
  if (!b) return;
  const a = b.dataset.top;
  if (a === 'settings') settingsDlg();
  else if (a === 'source') sourceScreen();
  else if (a === 'back') leaveSource();
  else if (a === 'refresh') { await rescan(); toast(S.src && S.src.kind === 'card' ? t('toast.reread') : t('toast.rereadOther')); }
  else if (a === 'back-lit') { S.dev = null; await rescan(); enlargerScreen(); }
});

// ------------------------------------------------------------------ connect

// the card going into its slot, in the icon's colours, with its aperture on the label; it slides in over and over
// while the window waits, and stays in while the card is read (.camera.in)
const CAMERA = `<svg class="camera" viewBox="0 0 300 230" role="img" aria-hidden="true">
  <defs><clipPath id="slot-top"><rect x="0" y="0" width="300" height="175"/></clipPath>
  <clipPath id="cb"><circle cx="150" cy="108" r="25"/></clipPath></defs>
  <g clip-path="url(#slot-top)"><g class="card-in">
    <path d="M112 20 H188 a8 8 0 0 1 8 8 V140 L178 158 H112 a8 8 0 0 1 -8 -8 V28 a8 8 0 0 1 8 -8 Z" fill="#e9e2d6"/>
    ${SD_PINS}
    <g transform="translate(0 -36)"><circle cx="150" cy="108" r="30" fill="#1a1614"/><circle cx="150" cy="108" r="25" fill="#d63a26"/>
    <g clip-path="url(#cb)" stroke="#1a1614" stroke-width="2.2"><line x1="150.0" y1="97.0" x2="196.4" y2="123.8"/><line x1="159.5" y1="102.5" x2="159.5" y2="156.1"/><line x1="159.5" y1="113.5" x2="113.1" y2="140.3"/><line x1="150.0" y1="119.0" x2="103.6" y2="92.2"/><line x1="140.5" y1="113.5" x2="140.5" y2="59.9"/><line x1="140.5" y1="102.5" x2="186.9" y2="75.7"/></g>
    <polygon points="150.0,97.0 159.5,102.5 159.5,113.5 150.0,119.0 140.5,113.5 140.5,102.5" fill="#1a1614"/></g>
  </g></g>
  <rect x="70" y="168" width="160" height="14" rx="7" fill="#1a1614" stroke="#3a3430" stroke-width="2"/>
  <rect x="96" y="173" width="108" height="4" rx="2" fill="#000"/>
  <ellipse cx="150" cy="206" rx="100" ry="6" fill="#000" opacity=".45"/>
</svg>`;

// the roll last in the enlarger, for the start screen's footer
function rememberRoll(r) {
  if (!r || r.broken) return;
  try { localStorage.setItem('lastRoll', JSON.stringify({ nn: nn3(r.number), film: origFilm(r) ? origFilm(r).key : '', name: rollFilmName(r), loaded: r.loaded })); } catch (_e) { /* full */ }
}
function lastRoll() {
  try { return JSON.parse(localStorage.getItem('lastRoll') || 'null'); } catch (_e) { return null; }
}

function connectScreen() {
  S.screen = 'connect';
  document.body.classList.remove('safelight');
  setTop();
  const ld = S.loading;
  let title = t('connect.title'), lede = t('connect.lede'), below = '';
  if (!S.env.python) {
    title = t('connect.setupTitle');
    lede = '';
    below = `<div class="warn-box">${t('connect.noPython')}</div>`;
  } else if (ld) {
    title = t('connect.reading');
    lede = esc(srcLabel(ld));
    if (ld.kind === 'camera') below = `<div class="connect-sync">${syncLine()}</div>`;
  }
  const comp = S.sources.computer;
  const btns = S.env.python && !ld ? `<div class="connect-btns">
      <button class="big-btn" data-act="pick-folder">${ico('folder')}${t('src.pickFolder')}</button>
      <button class="big-btn" data-act="open-computer">${t('src.computerTitle')}${comp && comp.rolls ? `<span class="count">· ${comp.rolls}</span>` : ''}</button>
    </div>` : '';
  const last = lastRoll();
  app.innerHTML = `<section class="screen connect">
    <div class="center">
      ${ld ? CAMERA.replace('class="camera"', 'class="camera in"') : CAMERA}
      <h1>${title}</h1>
      ${lede ? `<p class="lede">${lede}</p>` : ''}
      ${below}${btns}
    </div>
    <footer class="connect-foot">
      <span>${last ? esc(t('connect.last', { nn: last.nn, film: S.films[last.film] ? likeFilm(S.films[last.film]) : last.name || last.film, date: dayText(last.loaded) })) : ''}</span>
      <span class="lamp-on"><i></i>${ld ? t('connect.lampReading') : t('connect.lamp')}</span>
    </footer></section>`;
  bindCommon();
}

// ------------------------------------------------------------------ choosing the source

function sourceScreen() {
  S.screen = 'source';
  document.body.classList.remove('safelight');
  setTop();
  const s = S.sources, open = srcKey(S.src), ld = S.loading && srcKey(S.loading);
  const items = [];
  // every card, each with its rolls; the cameras on a cable; the rolls on the computer; a folder of one's choice
  for (const c of s.cards) {
    const src = cardSrc(c);
    const isOpen = srcKey(src) === open;
    const todo = isOpen && S.data ? rolls().reduce((a, r) => a + undeveloped(r).length, 0) : null;
    items.push({ src, icon: 'card', title: srcLabel(src),
      sub: [tilde(c.path), c.rolls != null ? tn('n.roll', c.rolls) : '', c.photos ? tn('src.photos', c.photos) : '', todo != null ? tn('src.todo', todo) : '',
        c.free != null ? t('free', { size: bytes(c.free) }) : ''] });
  }
  for (const c of s.cameras) {
    // mounted: false: the system sees the camera, the desktop has not opened it yet (opening it does)
    items.push({ src: camSrc(c), icon: 'camera', title: srcLabel(camSrc(c)),
      sub: ['USB', c.mounted === false ? t('src.cameraNotOpen') : c.rolls != null ? tn('n.roll', c.rolls) : '', c.photos ? tn('src.photos', c.photos) : '', t('src.cameraRo')] });
  }
  const comp = { kind: 'computer' };
  items.push({ src: comp, icon: 'computer', title: t('src.computerTitle'),
    sub: [tilde(S.settings.out), s.computer ? tn('n.roll', s.computer.rolls) : s.full ? t('src.computerNone') : '', t('src.noCard')] });
  S.srcItems = items;
  const row = (it, i) => {
    const k = srcKey(it.src), isOpen = k === open, reading = k === ld;
    const right = reading ? `<span class="src-right muted">${t('src.willOpen')}</span>` : isOpen ? `<span class="pill-on">${t('src.openNow')}</span>` : '';
    return `<button class="src-item ${isOpen ? 'on' : ''}" data-act="open-src" data-i="${i}" ${S.busy || (ld && !reading) ? 'disabled' : ''}>
      <span class="src-ic">${SRC_ICON[it.icon]}</span>
      <span class="src-txt"><b>${esc(it.title)}</b><span class="mono">${esc(it.sub.filter(Boolean).join(' · '))}</span>
        ${reading ? (it.src.kind === 'camera' ? syncLine() : `<span class="bar"><i></i></span><span class="mono">${t('src.reading')}</span>`) : ''}</span>${right}</button>`;
  };
  app.innerHTML = `<section class="screen source"><div class="src-col">
    <h1>${t('src.title')}</h1>
    <p class="lede">${S.data ? t('src.lede') : t('src.ledeFirst')}</p>
    ${S.busy ? `<div class="note">${ico('info')}<span>${S.busy === 'develop' ? t('busy.sourceDev') : t('busy.sourceCopy')}</span></div>` : ''}
    ${s.cards.length || s.cameras.length ? '' : `<div class="src-none">${t('src.none')}</div>`}
    ${items.map(row).join('')}
    <button class="src-item dashed" data-act="pick-folder" ${S.busy || ld ? 'disabled' : ''}>
      <span class="src-ic">${SRC_ICON.folder}</span>
      <span class="src-txt"><b>${t('src.pickFolder')}</b><span>${t('src.pickFolderSub')}</span></span></button>
    ${has('cameraDiag') ? `<button class="link diag" data-act="cam-diag">${t('src.diag')}</button>` : ''}
  </div></section>`;
  bindCommon();
}
// back to the source open, as it was: nothing is read again
function leaveSource() {
  if (S.screen !== 'source' || !S.data || S.loading) return;
  enlargerScreen();
}

async function cameraDiag() {
  const res = await window.dr.cameraDiag().catch((e) => ({ lines: [{ code: '', ok: false, text: String(e) }] }));
  // each line: what was looked at (its code in the page's words, else its English text), how it went, and what
  // the system said, as it said it
  const lines = (res.lines || []).map((l) => (typeof l === 'string' ? { ok: null, text: l } : l));
  // a line naming a device ("USB camera (PTP): Canon EOS M ...") keeps the name after its colon
  const word = (l) => {
    const k = 'diag.' + l.code, txt = String(l.text || ''), i = txt.indexOf(': ');
    return l.code && t(k) !== k ? t(k, { name: i >= 0 ? txt.slice(i + 2) : '' }) : txt;
  };
  const m = modal(`<div class="dlg-head"><div><h2>${t('diag.title')}</h2></div><button class="x" data-x aria-label="${t('close')}">${ico('x')}</button></div>
    <p class="muted">${t('diag.lede')}</p>
    <ul class="diag-lines">${lines.map((l) => `<li class="${l.ok === true ? 'ok' : l.ok === false ? 'bad' : ''}"><i aria-hidden="true">${l.ok === true ? '✓' : l.ok === false ? '✕' : '·'}</i>
      <div><span>${esc(word(l))}</span>${l.detail ? `<pre>${esc(l.detail)}</pre>` : ''}</div></li>`).join('') || `<li>${t('diag.nothing')}</li>`}</ul>
    <div class="dlg-foot"><button class="btn ghost" data-x>${t('close')}</button></div>`, 'diag-dlg');
  return m;
}

// ------------------------------------------------------------------ the enlarger

function enlargerScreen() {
  if (!S.data) { connectScreen(); return; }
  S.screen = 'enlarger';
  document.body.classList.remove('safelight');
  pickCur();
  setTop();
  rememberRoll(curRoll());
  app.innerHTML = `<section class="screen enl">
    <nav class="rolls-nav" id="nav" aria-label="${t('nav.label')}"></nav>
    <div class="enl-main" id="main"></div>
    <aside class="paper" id="paper" aria-label="${t('paper.label')}"></aside>
  </section>`;
  drawNav();
  drawMain();
  drawPaper();
  bindCommon();
  requestPreviews();
}

function shownRolls() {
  const where = S.where;
  const atWhere = (r) => where === 'all' || (where === 'card' ? r.on_card : (!r.on_card || r.kept_roll));
  return rolls().filter((r) => atWhere(r) && (S.filter === 'all'
    || (S.filter === 'todo' ? undeveloped(r).length > 0 : (r.rawless || (usable(r).length && !undeveloped(r).length)))));
}
const seg = (act, opts, cur, cls = '') => `<div class="seg ${cls}" role="group">${opts.map(([v, l, title]) =>
  `<button data-act="${act}" data-v="${v}" aria-pressed="${v === cur}" class="${v === cur ? 'on' : ''}" ${title ? `title="${esc(title)}"` : ''}>${l}</button>`).join('')}</div>`;

// the rolls, each beside its box standing up, with a box for the whole roll
function drawNav() {
  const el = $('#nav');
  if (!el) return;
  const all = rolls(), shown = shownRolls();
  const both = S.src && S.src.kind === 'card' && all.some((r) => !r.on_card || r.kept_roll);
  const list = $('.nav-list', el), scroll = list ? list.scrollTop : 0;
  const empty = !all.length ? `<div class="nav-empty">${t('empty.noRolls')}</div>`
    : !shown.length ? `<div class="nav-empty"><b>${S.filter === 'todo' ? t('empty.allDone') : t('empty.none')}</b>${t('empty.seeAll')}</div>` : '';
  el.innerHTML = `<div class="nav-head"><span class="kicker">${t('nav.rolls', { n: all.length })}</span>
      <span class="links"><button class="link" data-act="select-all">${t('selectAll')}</button><button class="link" data-act="select-none">${t('selectNone')}</button></span></div>
    ${both ? seg('where', [['card', t('where.card')], ['pc', t('where.pc')], ['all', t('all')]], S.where) : ''}
    ${seg('filter', [['todo', t('filter.todo')], ['all', t('all')], ['dev', t('filter.dev')]], S.filter)}
    <div class="nav-list">${shown.map(rollRow).join('')}${empty}${unrolledRows()}</div>`;
  $('.nav-list', el).scrollTop = scroll;
}

function rollStatus(r) {
  const parts = [];
  if (r.manual) parts.push(t('st.manual'));
  if (r.rawless) parts.push(...(r.k > 1 ? [t('st.version', { k: r.k })] : []), t('st.rawless'));
  else {
    const u = usable(r).length, d = usable(r).filter((f) => f.developed).length;
    if (r.on_card && r.rewound) parts.push(t('st.rewound'));
    if (d && d === u) parts.push(t('st.developed'));
    else if (d) parts.push(tn('st.nDeveloped', d));
  }
  if (S.filmOf[rid(r)] && rollFilm(r)) parts.push(likeFilm(rollFilm(r), rollFilm(r).name));
  if (canDevelop(r) && byFrame(r)) parts.push(t('look.byFrame')); else if (rollOnPaper(r)) parts.push(rollOnPaper(r));
  let html = parts.length ? `<span class="st">${esc(parts.join(' · '))}</span>` : '';
  if (!origFilm(r) && !S.filmOf[rid(r)] && !r.rawless) html += `<span class="st red">${t('st.unknownFilm')}</span>`;
  // still in the camera: one click rewinds it, as the camera would
  if (r.on_card && !r.manual && !r.rewound && !r.broken && !readonly()) html += `<button class="act-chip" data-act="rewind-roll" title="${t('st.rewindTitle')}">${t('st.inCamera')}</button>`;
  else if (r.on_card && !r.manual && !r.rewound && !r.broken) html += `<span class="st">${t('st.inCameraRo')}</span>`;
  return html;
}

function rollRow(r) {
  const cur = rid(r) === S.cur;
  if (r.broken) {
    return `<div class="roll-row broken ${cur ? 'cur' : ''}" data-roll="${esc(rid(r))}" data-act="cur-roll" role="button" tabindex="0">
      ${spine(null)}<span class="row-txt"><b>${t('broken.name')}</b><span class="no">${nn3(r.number)}</span><span class="st">${t('broken.short')}</span></span></div>`;
  }
  const f = origFilm(r), st = rollCheck(r);
  const label = [rollName(r.number), rollLike(r), t('meta.frames', { n: r.frames.length, m: r.exposures })].join(', ');
  return `<div class="roll-row ${cur ? 'cur' : ''}" data-roll="${esc(rid(r))}" data-act="cur-roll" role="button" tabindex="0" aria-current="${cur}" aria-label="${esc(label)}">
    ${spine(f)}
    <span class="row-txt">${f && !f.custom ? LIKE() : ''}<b>${esc(rollFilmName(r))}</b>
      <span class="no">${nn3(r.number)} · ${esc(day(r.loaded))}</span>
      <span class="fr">${t('meta.frames', { n: r.frames.length, m: r.exposures })}</span>
      ${rollStatus(r)}</span>
    <button class="tick ${st}" role="checkbox" aria-checked="${st === 'on' ? 'true' : st === 'part' ? 'mixed' : 'false'}" data-act="toggle-roll"
      ${st === 'dis' ? 'disabled' : ''} title="${t('wholeRoll')}" aria-label="${t('wholeRoll')}"><i></i></button>
  </div>`;
}

// photos with no roll log (cameras of other makes): loaded as a roll by hand
function unrolledRows() {
  const u = (S.data && S.data.unrolled) || [];
  if (!u.length || !has('loadRoll')) return '';
  return `<div class="kicker nav-sub">${t('unrolled.title')}</div>` + u.map((x, i) => `<button class="unrolled" data-act="load-roll" data-i="${i}">
    <b>${esc(base(x.dir))}</b><small>${tn('n.file', x.files.length)} · ${t('unrolled.load')}</small></button>`).join('');
}

// the middle: the roll's line, the easel with the frame as it will come out on paper, the frames of the roll
function drawMain() {
  const el = $('#main');
  if (!el) return;
  const r = curRoll();
  if (!r) {
    el.innerHTML = `<div class="main-empty"><h2>${rolls().length ? t('empty.pick') : t('empty.noRollsTitle')}</h2><p>${rolls().length ? '' : t('empty.noRolls')}</p></div>`;
    return;
  }
  const strip = $('#strip', el), sl = strip ? strip.scrollLeft : 0;
  el.innerHTML = `<div class="roll-head">${rollHead(r)}</div>
    <div class="easel-wrap" id="easel-wrap">${easel(r)}</div>
    ${r.broken ? '' : `<div class="strip-head" id="strip-head">${stripHead(r)}</div>
    <div class="strip" id="strip" style="--tw:${THUMB_SIZES[S.thumbSize][1]}px">${r.frames.map((fr) => stripFrame(r, fr)).join('')}</div>`}`;
  const st = $('#strip', el);
  if (st) st.scrollLeft = sl;
}

function rollHead(r) {
  const f = origFilm(r), dev = rollFilm(r);
  const line = [rollName(r.number), rollLike(r), day(r.loaded)].filter(Boolean).join(' · ');
  const u = usable(r).length, n = r.frames.length;
  const prints = r.frames.filter((x) => x.developed).length, kept = r.frames.filter((x) => x.kept).length;
  const places = [];
  const place = (text, title) => `<span title="${esc(title || '')}">${esc(text)}</span>`;
  if (r.on_card && !r.manual) {
    if (readonly()) places.push(place(t('place.camera')));
    else places.push(place(S.gone ? t('place.gone') : t('place.card'), S.gone ? t('card.gone') : t('place.cardTitle')));
  }
  if (r.rawless) places.push(place(t('place.rawless'), t('place.rawlessTitle')));
  else if (!r.broken) {
    places.push(place(prints ? (prints >= u ? t('place.dev') : tn('place.nDev', prints)) : t('place.undev'),
      prints ? t('place.devTitle', { photos: tn('n.devPhoto', prints), dir: printsDir(r) }) : ''));
    if (kept || r.on_card) places.push(place(kept >= n ? t('place.raw') : t('place.rawPart', { k: kept, n }), t('place.rawTitle', { k: kept, n, dir: r.dir })));
  }
  if (r.manual) places.push(place(t('place.manual')));
  const as = [S.filmOf[rid(r)] && dev ? likeFilm(dev, dev.name) : '', rollOnPaper(r)].filter(Boolean);
  const devAs = as.length ? ` <span class="as">→ ${esc(as.join(' '))}</span>` : '';
  const btns = [];
  if (keepable(r)) btns.push(`<button class="hbtn" data-act="keep-roll" title="${t('keep.title')}">${t('head.keep')}</button>`);
  if (prints) btns.push(`<button class="hbtn" data-act="open-folder" title="${esc(printsDir(r))}">${t('openFolder')}</button>`);
  if (r.manual && has('unloadRoll')) btns.push(`<button class="hbtn" data-act="unload" title="${t('menu.unloadSub')}">${t('menu.unload')}</button>`);
  else if (!readonly() && (r.on_card || prints || kept)) btns.push(`<button class="hbtn" data-act="delete" title="${esc(deleteTitle(r))}">${t('head.delete')}</button>`);
  btns.push(`<button class="hbtn more" data-act="roll-more" aria-haspopup="menu" aria-label="${t('head.more')}" title="${t('head.more')}">⋯</button>`);
  return `<div class="head-txt"><div class="l1">${esc(line)}${devAs}</div><div class="l2">${places.join('<i>·</i>')}</div></div>
    <div class="head-btns">${btns.join('')}</div>`;
}
const keepable = (r) => r.on_card && !r.manual && !r.broken && !r.rawless && !readonly() && usable(r).some((f) => !f.kept);
function deleteTitle(r) {
  if (r.on_card) return r.rewound || r.broken ? t('trash.card') : t('trash.inCamera');
  return t('trash.computer');
}

const THUMB_SIZES = { s: ['size.s', 84], m: ['size.m', 114], l: ['size.l', 156] };   // the word's key, the width
S.thumbSize = THUMB_SIZES[localStorage.getItem('thumbSize')] ? localStorage.getItem('thumbSize') : 'm';

function easel(r) {
  if (r.broken) {
    const m = /after (\d+) of (\d+)/.exec(r.note || '');
    return `<div class="easel-note"><h2>${t('broken.name')}</h2><p>${t('broken.text', { had: m ? t('broken.had', { a: m[1], b: m[2] }) : '' })}</p></div>`;
  }
  const fr = focusFrame(r);
  if (!fr) return `<div class="easel-note"><p>${viewable(r).length ? t('easel.pick') : t('easel.noFrames')}</p></div>`;
  const f = rollFilm(r);
  let img, waiting = false;
  if (r.rawless) img = `<img src="${pic(fr.jpg)}" data-print="${esc(fr.jpg)}" alt="">`;
  else if (!f) img = thumbImg(fr.cr2);
  else {
    const k = pvKeyOf(r, fr, easelLook(r, fr)), u = S.pv[k];
    waiting = !u;
    if (u && !lookUi.hover) S.pvLast[fr.cr2] = u;
    // until the print comes: the last print of this frame, else its thumbnail, dimmed under a spinner
    img = `<img data-pv="${esc(k)}" data-thumb="${esc(fr.cr2)}" src="${u || S.pvLast[fr.cr2] || S.thumbs[fr.cr2] || ''}" alt="">`;
  }
  wantSize(r, fr);
  const opens = viewOf(r, fr);
  return `<div class="easel"><div class="ruler" aria-hidden="true"></div>
    <div class="sheet ${waiting ? 'waiting' : ''}" ${opens ? `data-act="view" role="button" tabindex="0" title="${t('easel.openTitle')}" aria-label="${t('easel.openLabel', { no: fr.no })}"` : ''}>${img}<i class="pv-spin"></i>${opens ? `<span class="sign">${ico('search')}</span>` : ''}</div>
    <div class="easel-cap">${esc(easelCap(r, fr))}</div></div>`;
}

// the caption under the frame: its number, the frame's format (without the film border) and the file's size as it
// will come out with the paper's size and border (print_format.js); a print without its RAW, its JPEG's own. Only the
// number until the size is known.
S.frameSize = {};                       // cr2 -> [w, h, border] from the core (gui_api.py serve: size), null: unknown
S.jpgSize = {};                         // a print's JPEG -> [w, h], as the easel loaded it
const sizeAsked = new Set();
function easelCap(r, fr) {
  const dec = LANG === 'bg' ? ',' : '.';
  const label = r.rawless ? printLabel(S.jpgSize[fr.jpg], {}, dec) : printLabel(S.frameSize[fr.cr2], S.settings, dec);
  if (!label) return t('frame.no', { no: fr.no });
  const p = { no: fr.no, ...label };
  return r.rawless ? t('easel.capPrint', p) : rollFilm(r) ? t('easel.cap', p) : t('easel.capCamera', p);
}
function wantSize(r, fr) {
  if (r.rawless || fr.state !== 'ok' || !fr.cr2 || fr.cr2 in S.frameSize || sizeAsked.has(fr.cr2)) return;
  sizeAsked.add(fr.cr2);
  window.dr.frameSize([fr.cr2]);
}
function drawEaselCap() {
  const r = curRoll(), el = $('.easel-cap'), fr = r && focusFrame(r);
  if (el && fr) el.textContent = easelCap(r, fr);
}
window.dr.onFrameSize((d) => {
  S.frameSize[d.cr2] = d.frame || null;
  sizeAsked.delete(d.cr2);
  drawEaselCap();
});
// a picture on the easel once it has loaded (load does not bubble: caught on the way down): its shape, for the sign in
// its corner; and of a print without its RAW its size
document.addEventListener('load', (e) => {
  const im = e.target;
  if (!(im instanceof HTMLImageElement) || !im.naturalWidth) return;
  const sheet = im.closest('.easel .sheet');
  if (sheet) sheet.style.setProperty('--r', im.naturalWidth / im.naturalHeight);
  if (!im.dataset.print) return;
  S.jpgSize[im.dataset.print] = [im.naturalWidth, im.naturalHeight];
  drawEaselCap();
}, true);

function stripHead(r) {
  const s = selOf(r), n = usable(r).length;
  const can = canDevelop(r);
  return `<span class="kicker">${can ? t('strip.chosen', { k: s.size, n }) : r.rawless ? t('strip.rawless') : t('strip.frames')}</span>
    ${can ? `<span class="links"><button class="link" data-act="sel-frames" data-v="all">${t('all')}</button><button class="link" data-act="sel-frames" data-v="new">${t('sel.new')}</button><button class="link" data-act="sel-frames" data-v="none">${t('sel.none')}</button></span>` : '<span></span>'}
    ${seg('thumb-size', Object.entries(THUMB_SIZES).map(([k, [w]]) => [k, t(w)]), S.thumbSize, 'small sizes')}`;
}

function stripFrame(r, fr) {
  const can = canDevelop(r);
  if (fr.state !== 'ok' && !(r.rawless && fr.developed)) {
    const why = fr.state === 'jpeg' ? t('frame.jpeg') : t('frame.noRaw');
    return `<div class="sf na" title="${esc(why)}"><span class="img"><span class="state">${fr.state === 'jpeg' ? t('frame.jpegShort') : t('frame.noRawShort')}</span></span>
      <span class="cap"><span>${fr.no}</span></span></div>`;
  }
  const on = selOf(r).has(fr.name), focus = isFocus(r, fr.name);
  const own = frameEv(r, fr.name);
  const time = (String(fr.when || '').split(' ')[1] || '').slice(0, 5);
  const shot = [t('frame.no', { no: fr.no }), fr.fstop && 'f/' + fr.fstop, fr.shutter, fr.iso && 'ISO ' + fr.iso, time].filter(Boolean).join(' · ');
  let img;
  if (r.rawless) img = thumbImg(fr.jpg);
  else if (can && showPv(r, fr) && S.pv[pvKeyOf(r, fr)]) img = `<img src="${S.pv[pvKeyOf(r, fr)]}" data-pv="${esc(pvKeyOf(r, fr))}" alt="">`;
  else if (can && (frameEv(r, fr.name) || hasLook(r, fr) || pvAgain.has(pvKeyOf(r, fr)))) img = `<img data-pv="${esc(pvKeyOf(r, fr))}" data-thumb="${esc(fr.cr2)}" src="${S.pvLast[fr.cr2] || S.thumbs[fr.cr2] || ''}" alt="">`;
  else img = thumbImg(fr.cr2);
  return `<div class="sf ${on ? 'on' : ''} ${focus ? 'focus' : ''} ${fr.developed ? 'dev' : ''} ${can && looks(r).group.has(fr.name) ? 'grouped' : ''}" data-act="focus-frame" data-name="${esc(fr.name)}" title="${esc(shot)}"
    role="button" tabindex="${focus ? 0 : -1}" aria-current="${focus}" aria-label="${esc(can ? frameSaid(r, fr) : t('frame.no', { no: fr.no }))}">
    <span class="img">${img}
      ${can ? `<button class="tick-hit" data-act="toggle-frame" role="checkbox" aria-checked="${on}" title="${on ? t('frame.unselect') : t('frame.select')}" aria-label="${on ? t('frame.unselect') : t('frame.select')}"><span class="tick ${on ? 'on' : ''}"><i></i></span></button>` : ''}
      ${fr.developed ? `<span class="state">${t('frame.devShort')}</span>` : ''}</span>
    <span class="cap"><span>${fr.no}</span><span>${r.rawless ? '' : evText(own)}</span></span></div>`;
}

// the frame on the easel moves without drawing the roll again: the two frames it leaves and enters, the easel
// and the timer
function setFocus(f, scroll = false) {
  const old = S.focus;
  S.focus = f;
  const r = curRoll();
  if (!r) return;
  const had = document.activeElement && document.activeElement.classList.contains('sf');
  for (const name of [old && old.name, f && f.name]) {
    if (!name) continue;
    const el = $$('#strip .sf[data-name]').find((x) => x.dataset.name === name), fr = r.frames.find((x) => x.name === name);
    if (el && fr) el.outerHTML = stripFrame(r, fr);
  }
  const ew = $('#easel-wrap');
  if (ew) ew.innerHTML = easel(r);
  drawTimer();
  const now = f && (scroll || had) && $$('#strip .sf[data-name]').find((x) => x.dataset.name === f.name);
  if (now && had) now.focus({ preventScroll: true });
  if (now && scroll) now.scrollIntoView({ block: 'nearest', inline: 'nearest' });
  requestPreviews();
}

function setCur(n) {   // n: the roll's key (rid)
  if (S.cur === n) return;
  const was = curRoll();
  const follow = followsCur();
  S.cur = n;
  S.ui = {};
  lookUi.open = lookUi.hover = null;
  if (was) looks(was).group.clear();
  ensureFocus();
  if (follow) {                  // one roll chosen or none: the roll now in the enlarger is the one chosen
    autoSelection();
    for (const x of [was, curRoll()]) if (x) redrawChoice(x);
  }
  for (const el of $$('.roll-row')) {
    const on = el.dataset.roll === n;
    el.classList.toggle('cur', on);
    el.setAttribute('aria-current', on);
  }
  drawMain();
  drawPaper();
  rememberRoll(curRoll());
  requestPreviews();
  const row = [...$$('.roll-row')].find((el) => el.dataset.roll === n);
  if (row) row.scrollIntoView({ block: 'nearest' });
}

// after the roll's choice changed: its row, its line of frames, the paper's button
function redrawChoice(r) {
  const row = [...$$('.roll-row')].find((el) => el.dataset.roll === rid(r));
  if (row) row.outerHTML = rollRow(r);
  if (rid(r) === S.cur) {
    const strip = $('#strip');
    if (strip) {
      const sl = strip.scrollLeft, had = document.activeElement.closest('#strip .sf'), tick = document.activeElement !== had;
      strip.innerHTML = r.frames.map((fr) => stripFrame(r, fr)).join('');
      strip.scrollLeft = sl;
      const now = had && $$('.sf[data-name]', strip).find((x) => x.dataset.name === had.dataset.name);      // the focus stays on its frame
      if (now) ((tick && $('.tick-hit', now)) || now).focus({ preventScroll: true });
    }
    const sh = $('#strip-head');
    if (sh) sh.innerHTML = stripHead(r);
  }
  drawExpose();
}

// the frame's own exposure, d stops more; what is chosen stays as it is
function nudgeEv(r, name, d) {
  if (!canDevelop(r)) { toast(r.rawless ? t('rawlessToast') : t('unknownFilmToast')); return; }
  setFrameEv(r, name, snap(frameEv(r, name) + d));
  afterEv(r, [name]);
}
function afterEv(r, names) {
  for (const name of names) {
    const el = $$('#strip .sf[data-name]').find((x) => x.dataset.name === name), fr = r.frames.find((x) => x.name === name);
    if (el && fr) el.outerHTML = stripFrame(r, fr);
  }
  const ew = $('#easel-wrap');
  if (ew) ew.innerHTML = easel(r);
  drawTimer();
  requestPreviews();
}

// ------------------------------------------------------------------ the timer: the spring darkroom timer

// its dial, its numbers turned to the centre, is wound to the time and turns back under the fixed pointer at the top
const DIAL_MARKS = (() => {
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
  return ticks + nums;
})();
function dialHTML(id, label, { run = false, center = '' } = {}) {
  return `<div class="dial" id="${id}" role="img" aria-label="${esc(center ? t('timer.aria', { s: center }) : label)}">
    <svg viewBox="0 0 200 200"><circle cx="100" cy="100" r="93" class="rim"/><circle cx="100" cy="100" r="78" class="face"/><path class="win"/></svg>
    <div class="dial-scale"><svg viewBox="0 0 200 200">${DIAL_MARKS}</svg></div>
    <svg viewBox="0 0 200 200">
      <circle cx="100" cy="100" r="78" class="edge"/>
      <circle cx="100" cy="100" r="47" class="inner"/>
      ${run ? '<circle cx="100" cy="100" r="47" class="run" pathLength="100" stroke-dasharray="0 100" transform="rotate(-90 100 100)"/>' : ''}
      ${center ? `<text x="100" y="101" text-anchor="middle" class="c">${center}</text>` : ''}
      <text x="100" y="${center ? 117 : 103}" text-anchor="middle" class="l">${label}</text>
      <path d="M93.5 9 L106.5 9 L100 19.5 Z" class="mark"/>
    </svg></div>`;
}
function setDial(el, secs) {
  const span = Math.min(359.5, Math.max(0, secs) * 6);
  el.querySelector('.dial-scale').style.transform = `rotate(${(-span).toFixed(3)}deg)`;
  const r = 85.5, rad = (span * Math.PI) / 180;
  el.querySelector('.win').setAttribute('d', span < 0.5 ? '' : `M${100 - Math.sin(rad) * r} ${100 - Math.cos(rad) * r} A${r} ${r} 0 ${span > 180 ? 1 : 0} 1 100 ${100 - r}`);
}
// a new time winds the dial to it, a short deliberate turn
function windDial(el, target) {
  cancelAnimationFrame(windDial.raf);
  const from = S.dialSecs == null ? target : S.dialSecs, t0 = performance.now(), dur = 420;
  const step = (now) => {
    const k = Math.min(1, (now - t0) / dur), e = 1 - (1 - k) ** 3;
    S.dialSecs = from + (target - from) * e;
    setDial(el, S.dialSecs);
    if (k < 1) windDial.raf = requestAnimationFrame(step);
  };
  setDial(el, from);
  windDial.raf = requestAnimationFrame(step);
}

// ------------------------------------------------------------------ the paper: the timer, the film, the paper, the button

const SPEEDS = ['light', 'medium', 'fast'];
// frames at a time for each speed: from the main process (cores and free memory), else a fair guess from the cores
function jobsFor(speed) {
  if (S.speedInfo && S.speedInfo[speed]) return S.speedInfo[speed];
  const cores = navigator.hardwareConcurrency || 4;
  return { light: 1, medium: Math.max(1, Math.min(3, Math.floor(cores / 2))), fast: Math.max(2, Math.min(6, cores - 1)) }[speed] || 3;
}

// under the pace: how many frames at once, and from what (the main process counts the cores and the free memory)
function speedHint(speed) {
  const n = jobsFor(speed), i = S.speedInfo;
  if (!i || !i.cores) return tn('paper.speedHintGuess', n);
  return i.memory ? tn('paper.speedHint', n, { cores: i.cores, mem: num(i.memory / 1e9, 0) }) : tn('paper.speedHintCores', n, { cores: i.cores });
}

function drawPaper() {
  const el = $('#paper');
  if (!el) return;
  const r = curRoll(), st = S.settings;
  const scroll = el.scrollTop;
  const can = canDevelop(r);
  const speed = SPEEDS.includes(st.speed) ? st.speed : 'medium';
  const extra = (k, label, title) => `<button class="xbox ${st[k] ? 'on' : ''}" role="checkbox" aria-checked="${!!st[k]}" data-act="extra" data-k="${k}" title="${esc(title)}"><span class="tick ${st[k] ? 'on' : ''}"><i></i></span>${label}</button>`;
  const evBtns = (act) => [-0.5, -1 / 3, 1 / 3, 0.5].map((d) => `<button data-act="${act}" data-d="${d}" ${can ? '' : 'disabled'}>${evText(d)}</button>`).join('');
  el.innerHTML = `<div class="timer" id="timer"></div>
    <div class="looks" id="looks"></div>
    <div class="facts">
      <div class="fact"><span>${t('paper.rollEv')}</span><span><span class="mono">${r ? evText(rollEv(r)) : '—'}</span>${can ? ` · <button class="link" data-act="roll-ev-open" aria-expanded="${!!S.ui.rollEv}">${t('change')}</button>` : ''}</span></div>
      ${S.ui.rollEv && can ? `<div class="sub-row"><div class="ev-btns small">${evBtns('roll-ev')}</div><button class="link" data-act="roll-ev-reset">±0</button></div><small class="hint">${t('paper.rollEvHint')}</small>` : ''}
      <div class="fact"><span>${t('paper.quality')}</span><span><span class="mono" id="q-val">${st.quality}</span> · <button class="link" data-act="quality-open" aria-expanded="${!!S.ui.quality}">${t('change')}</button></span></div>
      ${S.ui.quality ? `<div class="sub-row"><input type="range" min="70" max="100" step="1" value="${st.quality}" data-set="quality" aria-label="${t('paper.quality')}"></div><small class="hint">${t('paper.qualityHint')}</small>` : ''}
      <div class="fact"><span class="nowrap">${t('photosGoTo')}</span><button class="link mono path" data-act="pick-out" title="${esc(st.out)}${S.data && S.data.free != null ? ' · ' + t('free', { size: bytes(S.data.free) }) : ''}">${esc(tilde(st.out))}</button></div>
    </div>
    <fieldset><legend class="kicker">${t('paper.size')}</legend><div class="choice c2">
      <button data-act="half" data-v="0" class="${st.half ? '' : 'on'}" aria-pressed="${!st.half}" title="${t('paper.fullTitle')}">${t('paper.full')}</button>
      <button data-act="half" data-v="1" class="${st.half ? 'on' : ''}" aria-pressed="${!!st.half}" title="${t('paper.halfTitle')}">${t('paper.half')}</button></div></fieldset>
    <fieldset><legend class="kicker">${t('paper.speed', { n: jobsFor(speed) })}</legend><div class="choice c3">
      ${SPEEDS.map((s) => `<button data-act="speed" data-v="${s}" class="${s === speed ? 'on' : ''}" aria-pressed="${s === speed}" title="${esc(tn('paper.speedTitle', jobsFor(s)))}">${t('speed.' + s)}</button>`).join('')}</div>
      <small class="hint">${esc(speedHint(speed))}</small></fieldset>
    <fieldset><legend class="kicker">${t('paper.extras')}</legend><div class="extras">
      ${extra('dust', t('paper.dust'), t('paper.dustSub'))}${extra('border', t('paper.border'), t('paper.borderSub'))}
      ${extra('date', t('paper.date'), t('paper.dateSub'))}${extra('contactSheet', t('paper.sheet'), t('paper.sheetSub'))}</div></fieldset>
    <div id="expose-wrap"></div>`;
  drawTimer();
  drawExpose();
  el.scrollTop = scroll;
}

function drawTimer() {
  drawLooks();                           // with the frame the timer is for
  const el = $('#timer');
  if (!el) return;
  const r = curRoll(), fr = r && focusFrame(r), can = canDevelop(r);
  const own = fr ? frameEv(r, fr.name) : 0, rev = r ? rollEv(r) : 0;
  const secs = secsAt(rev + own);
  el.innerHTML = `<div class="timer-head"><span>${fr ? t('timer.head', { no: fr.no }) : t('timer.headNone')}</span>
      <button class="ev-now" data-act="ev-reset" ${own && can ? '' : 'disabled'} title="${t('timer.reset')}">EV ${evText(own)}</button></div>
    ${dialHTML('enl-dial', t('dial.seconds'), { center: num(secs, 1) })}
    <div class="timer-txt">${can && fr ? `${t('timer.txt', { roll: num(secsAt(rev), 1), ev: evText(own) })} · <span class="nowrap">${t('timer.brighter')}</span> · <span class="nowrap">${t('timer.darker')}</span>` : r && r.rawless ? t('timer.rawless') : t('timer.none')}</div>
    <div class="ev-btns">${[-0.5, -1 / 3, 1 / 3, 0.5].map((d) => `<button data-act="ev" data-d="${d}" ${can && fr ? '' : 'disabled'} aria-label="${t(d > 0 ? 'timer.stepUp' : 'timer.stepDown', { d: evText(d) })}" title="${t(d > 0 ? 'timer.stepUp' : 'timer.stepDown', { d: evText(d) })}">${evText(d)}</button>`).join('')}</div>`;
  windDial($('#enl-dial', el), secs);
}

// frames chosen that are developed as this film already: a new version of them, or in place of the old prints
function againChoice(c) {
  const list = c.rolls.map((r) => [r, toDevelop(r)]).filter(([, frames]) => frames.some((f) => f.mine));
  if (!list.length) { S.again = 'new'; return ''; }
  // each filter and paper has its own folder, and a new version of its own
  const [r, frames] = list[0], tags = new Map();
  for (const f of frames) { const tag = filmTag(rollFilm(r), frameLook(r, f.name)); tags.set(tag, [...(tags.get(tag) || []), f.name]); }
  const dirs = [...tags].map(([tag, names]) => base(Object.values(planPrints(base(r.dir), tag, r.prints, names, 'new'))[0]));
  const hint = S.again === 'replace' ? t('again.replaceHint') : list.length > 1 ? t('again.newHintMany') : dirs.length > 1 ? tn('again.newHintDirs', dirs.length) : t('again.newHint', { dir: dirs[0] });
  return `<fieldset class="again"><legend class="kicker">${t('again.title')}</legend><div class="choice c2">
      ${['new', 'replace'].map((v) => `<button data-act="again" data-v="${v}" class="${S.again === v ? 'on' : ''}" aria-pressed="${S.again === v}">${t('again.' + v)}</button>`).join('')}</div>
      <small class="hint">${esc(hint)}</small></fieldset>`;
}

function drawExpose() {
  const el = $('#expose-wrap');
  if (!el) return;
  const c = chosen();
  const title = c.photos ? (c.todo === c.photos ? tn('expose.title', c.todo, { rolls: tn('n.roll', c.rolls.length) }) : t('expose.titleDone', { n: c.todo, m: c.photos - c.todo, rolls: tn('n.roll', c.rolls.length) })) : t('expose.none');
  el.innerHTML = `${againChoice(c)}<button class="expose" data-act="expose" ${c.todo ? '' : 'disabled'} title="${esc(title)}">${c.todo ? tn('expose.n', c.todo) : t('expose.pick')}</button>
    ${c.rolls.length > 1 ? `<small class="expose-sub">${esc(tn('expose.fromRolls', c.rolls.length))}</small>` : ''}`;
}

// ------------------------------------------------------------------ another film for the roll

// after another film, filter or paper was chosen for the roll: its prints as that one, and the frames chosen
function afterDevAs(r) {
  showPrints(r);
  // frames chosen to be developed for the first time are done with when this film (on this paper) has them already
  if (!S.redo.has(rid(r))) S.sel[rid(r)] = new Set([...selOf(r)].filter((n) => undeveloped(r).some((f) => f.name === n)));
  // with nothing chosen: the frames developed as another film and not as this one; of a roll never developed (one
  // of an unknown film that gets a film), all of them
  if (!selOf(r).size && canDevelop(r)) {
    const left = undeveloped(r), before = left.filter((f) => printed(r, f.name));
    S.sel[rid(r)] = new Set((printCount(r) ? before : left).map((f) => f.name));
  }
  syncRedo(r);
}

// the stock films in their tabs, and the profiles of one's own in theirs ("Own"), with "New profile…"; start: the film
// or profile to have picked (back from the profile editor)
function filmPicker(r, { pick: start = null } = {}) {
  const orig = r.film, origF = S.films[orig];
  let pick = start && S.films[start] ? start : rollFilmKey(r);
  let tab = isCustom(pick) && start ? 'own' : 'all', q = '';
  const CATS = ['all', 'own', 'neg', 'slide', 'bw', 'cine'];
  const canOwn = has('saveProfile');
  const match = (f) => {
    if (!q) return true;
    const hay = (f.custom ? [f.name, t('prof.maker'), filmTitle(f.baseFilm), f.baseFilm.iso, f.profile.lut ? 'lut ' + f.profile.lut.name : '']
      : [f.name, f.brand, brandName(f.brand), f.iso, f.process, f.key, kindWord(f)]).join(' ').toLowerCase();
    return q.toLowerCase().split(/\s+/).filter(Boolean).every((w) => hay.includes(w));
  };
  const n = toDevelop(r).length || selOf(r).size;
  const m = modal(`<div class="dlg-head"><div><div class="kicker">${esc(t('film.kicker', { roll: rollName(r.number), frames: tn('n.frame', n) }))}</div>
      <h1>${t('film.title')}</h1></div><button class="x" data-x aria-label="${t('close')}">${ico('x')}</button></div>
    <div class="note">${ico('info')}<p>${origF ? t('film.warn', { film: `<b>${esc(filmTitle(origF))}</b>` }) : t('film.warnUnknown', { film: `<b>${esc(orig)}</b>` })}</p></div>
    <label class="search">${ico('search')}<input type="text" id="film-q" placeholder="${esc(tn('film.search', S.filmList.length))}" aria-label="${t('film.searchLabel')}"></label>
    <div class="film-tabs" id="film-tabs"></div>
    <div class="film-grid" id="film-grid"></div>
    <div class="dlg-foot split" id="film-foot"></div>`, 'film-dlg');
  const root = m.root;
  function draw(grid = true) {
    const list = S.filmList.filter(match), own = ownFilms().filter(match);
    const count = (c) => (c === 'all' ? list.length + own.length : c === 'own' ? own.length : list.filter((f) => filmCat(f) === c).length);
    $('#film-tabs', root).innerHTML = CATS.filter((c) => c !== 'own' || canOwn || own.length).map((c) =>
      `<button data-tab="${c}" class="${c === tab ? 'on' : ''}" aria-pressed="${c === tab}">${t('film.tab.' + c)} <span>${count(c)}</span></button>`).join('');
    if (grid) {
      // the roll's own film first, the rest in the order of films.json; the profiles of one's own before them
      const stock = list.filter((f) => tab === 'all' || filmCat(f) === tab).sort((a, b) => (b.key === orig) - (a.key === orig))
        .map((f) => filmBox(f, { on: f.key === pick, tag: f.key === orig ? t('film.inCamera') : '' })).join('');
      const on = S.films[pick] && S.films[pick].custom ? S.films[pick].baseKey : S.films[pick] ? pick : orig;
      const fresh = canOwn && !q ? `<button class="fbox fnew" data-new><span class="fnew-plus" aria-hidden="true">+</span>
          <b>${t('prof.new')}</b><small>${S.films[on] ? esc(t('prof.on', { film: likeFilm(S.films[on]) })) : ''}</small></button>` : '';
      const mine = own.map((f) => filmBox(f, { on: f.key === pick })).join('') + fresh;
      const html = tab === 'own' ? mine
        : tab === 'all' && mine ? `<div class="film-sec">${t('film.tab.own')}</div>${mine}<div class="film-sec">${t('film.stock')}</div>${stock}`
          : stock;
      $('#film-grid', root).innerHTML = html || `<p class="muted">${t('film.noMatch')}</p>`;
    }
    const pf = S.films[pick];
    const left = [origF && rollFilmKey(r) !== orig ? `<button class="btn ghost" data-revert>${esc(t('film.revert', { film: likeFilm(origF, origF.name) }))}</button>` : '',
      pf && pf.custom && canOwn ? `<button class="btn ghost" data-edit>${esc(t('prof.editThis', { name: pf.name }))}</button>` : ''].join('');
    $('#film-foot', root).innerHTML = `<span class="row-start">${left}</span>
      <button class="btn" data-apply ${pf ? '' : 'disabled'}>${pf ? esc(t(pf.custom ? 'film.applyOwn' : 'film.apply', { film: pf.name })) : t('film.choose')}</button>`;
  }
  draw();
  const apply = (key) => {
    if (key === orig) delete S.filmOf[rid(r)]; else S.filmOf[rid(r)] = key;
    afterDevAs(r);
    m.close();
    enlargerScreen();
  };
  // the profile editor takes the dialog's place and comes back here, with the profile made or changed picked
  const back = (key) => filmPicker(r, { pick: key || pick });
  const input = $('#film-q', root);
  input.addEventListener('input', () => { q = input.value.trim(); draw(); });
  setTimeout(() => input.focus(), 30);
  root.addEventListener('click', (e) => {
    const tb = e.target.closest('[data-tab]');
    if (tb) { tab = tb.dataset.tab; draw(); return; }
    if (e.target.closest('[data-new]')) {
      const f = S.films[pick];
      profileDlg(null, { base: f && f.custom ? f.baseKey : f ? pick : orig, back, frame: { r } });
      return;
    }
    const fb = e.target.closest('[data-film]');
    if (fb) {
      pick = fb.dataset.film;
      for (const b of $$('.fbox[data-film]', root)) { b.classList.toggle('on', b.dataset.film === pick); b.setAttribute('aria-pressed', b.dataset.film === pick); }
      draw(false);
      if (e.detail === 2) apply(pick);
      return;
    }
    if (e.target.closest('[data-edit]') && S.films[pick] && S.films[pick].custom) profileDlg(S.films[pick].profile, { back, frame: { r } });
    else if (e.target.closest('[data-revert]')) apply(orig);
    else if (e.target.closest('[data-apply]') && S.films[pick]) apply(pick);
  });
}

// ------------------------------------------------------------------ own profiles: made, changed and taken away

const LUT_INPUTS = ['logc3', 'slog3', 'slog3sg3', 'cineon', 'rec709', 'srgb', 'linear'];
// the scales of the base film's grain, halation and softness, as the core takes them (darkroom.PROFILE_LIMITS)
const SCALES = [['grainSize', 0.25, 4], ['grainAmount', 0, 4], ['halation', 0, 4], ['softness', 0, 4]];
const KELVIN = [2000, 12000];
// a short name for a profile being tried, so its previews are kept apart from the others'
const hashText = (str) => { let h = 5381; for (let i = 0; i < str.length; i++) h = ((h * 33) ^ str.charCodeAt(i)) >>> 0; return h.toString(16); };
const times = (v) => '×' + num(v, 2);
// what a profile changes, in short: "grain ×1.50 · halation ×0.50 · 3200 K"
function profChanges(p) {
  const out = SCALES.filter(([k]) => p[k] != null && +p[k] !== 1).map(([k]) => t('prof.ch.' + k, { x: times(p[k]) }));
  if (p.kelvin) out.push(`${p.kelvin} K`);
  if (p.noGrain) out.push(t('prof.ch.noGrain'));
  return out;
}
function profError(res) {
  const k = 'prof.err.' + (res && res.error);
  return res && t(k) !== k ? t(k) : lutError(res);
}

// the editor of a profile (p) or a new one (on base): its name, base, box, .cube and the scales, with its box and a
// frame (the one on the easel, else the first of frame.r) as they come out. back(key): what to open after it (the
// film picker, with the profile picked), else the settings.
function profileDlg(p, { base: onBase = null, back = null, frame = null } = {}) {
  if (!S.filmList.length) { toast(t('prof.needFilms')); return; }
  const stock = (k) => (S.films[k] && !S.films[k].custom ? k : null);
  const d = {
    id: p ? p.id : null, name: p ? p.name : '', base: (p && stock(p.base)) || stock(onBase) || S.filmList[0].key,
    iso: p && p.iso ? p.iso : null, colors: p && p.colors ? { ...p.colors } : null, kelvin: p && p.kelvin ? p.kelvin : null,
    noGrain: !!(p && p.noGrain), lut: p && p.lut ? p.lut : null, lutFile: null, lutInput: p && p.lut ? p.lut.input : 'logc3', dropLut: false,
  };
  for (const [k] of SCALES) d[k] = p && p[k] != null ? +p[k] : 1;
  let sure = false;
  const parent = () => (back ? back(null) : settingsDlg());
  // the frame to see it on: the one on the easel, else the roll's first that can be developed
  const fr0 = (() => {
    const r = (frame && frame.r) || curRoll();
    if (!r || !canDevelop(r)) return null;
    const f = focusFrame(r);
    const fr = f && f.state === 'ok' ? f : usable(r)[0];
    return fr ? { r, fr } : null;
  })();
  const hasLut = () => !!(d.lutFile || (d.lut && !d.dropLut));
  const lutName = () => (d.lutFile ? base(d.lutFile) : d.lut && !d.dropLut ? d.lut.name + '.cube' : '');
  const draftFilm = () => profileFilm({ ...d, id: d.id || 'new', name: d.name.trim() || t('prof.unnamed'), lut: hasLut() ? { name: lutName() } : null });
  const payload = () => ({
    ...(d.id ? { id: d.id } : {}), name: d.name.trim(), base: d.base, iso: d.iso, colors: d.colors, kelvin: d.kelvin, noGrain: d.noGrain,
    ...Object.fromEntries(SCALES.map(([k]) => [k, d[k]])),
    ...(d.lutFile ? { lutFile: d.lutFile, lutInput: d.lutInput } : d.lut && !d.dropLut ? { lutInput: d.lutInput } : {}),
    ...(d.dropLut && d.lut && !d.lutFile ? { dropLut: true } : {}),
  });
  const cats = ['neg', 'slide', 'bw', 'cine'];
  const baseOpts = () => cats.map((c) => `<optgroup label="${esc(t('film.tab.' + c))}">${S.filmList.filter((f) => filmCat(f) === c)
    .map((f) => `<option value="${esc(f.key)}" ${f.key === d.base ? 'selected' : ''}>${esc(filmTitle(f))}</option>`).join('')}</optgroup>`).join('');
  const colorsNow = () => { const [bg, ink, band, bandInk] = lookOf(draftFilm()); return { bg, ink, band, bandInk }; };
  const slider = (k, lo, hi) => `<div class="prof-slider"><label for="pf-${k}">${t('prof.' + k)}</label>
    <input type="range" id="pf-${k}" data-k="${k}" min="${lo}" max="${hi}" step="0.05" value="${d[k]}"><output id="pf-${k}-v">${times(d[k])}</output></div>`;
  const baseKelvin = () => S.films[d.base].kelvin || 5500;
  const lutPart = () => `<div class="prof-lut"><span class="mono">${hasLut() ? esc(lutName()) : `<span class="muted">${t('prof.noLut')}</span>`}</span>
      <span class="row-end"><button class="btn ghost small" data-p="lut-pick">${hasLut() ? t('prof.lutOther') : t('prof.lutPick')}</button>
      ${hasLut() ? `<button class="btn ghost small" data-p="lut-drop">${t('prof.lutDrop')}</button>` : ''}</span></div>
    ${hasLut() ? `<label class="field"><span>${t('lut.input')}</span><select id="pf-input">${LUT_INPUTS.map((k) => `<option value="${k}" ${k === d.lutInput ? 'selected' : ''}>${esc(t('lut.in.' + k))}</option>`).join('')}</select></label>` : ''}`;
  const body = () => {
    const c = colorsNow();
    return `<div class="dlg-head"><div><div class="kicker">${t('prof.kicker')}</div><h1>${p ? t('prof.editTitle') : t('prof.newTitle')}</h1></div>
      <button class="x" data-x aria-label="${t('close')}">${ico('x')}</button></div>
    <div class="prof-cols"><div class="prof-form">
      <label class="field"><span>${t('prof.name')}</span><input type="text" id="pf-name" maxlength="60" value="${esc(d.name)}" placeholder="${esc(t('prof.namePh'))}"></label>
      <div class="prof-pair">
        <label class="field grow"><span>${t('prof.base')}</span><select id="pf-base">${baseOpts()}</select></label>
        <label class="field iso" title="${esc(t('prof.isoNote'))}"><span>${t('prof.iso')}</span><input type="number" id="pf-iso" min="1" max="100000" step="1" value="${d.iso || ''}" placeholder="${S.films[d.base].iso}"></label>
      </div>
      <div class="field"><span>${t('prof.colors')}</span><div class="prof-colors">
        ${['bg', 'ink', 'band', 'bandInk'].map((k) => `<label class="swatch"><input type="color" data-c="${k}" value="${esc(c[k])}"><small>${t('prof.c.' + k)}</small></label>`).join('')}
        ${d.colors ? `<button class="link" data-p="colors-base">${t('prof.colorsBase')}</button>` : ''}</div></div>
      <div class="field"><span>${t('prof.lut')}</span><div id="pf-lut" class="prof-lut-wrap">${lutPart()}</div><small class="muted">${t('prof.lutNote')}</small></div>
      <div class="field"><span>${t('prof.scales')}</span>${SCALES.map(([k, lo, hi]) => slider(k, lo, hi)).join('')}</div>
      <div class="prof-slider"><label for="pf-kelvin">${t('prof.kelvin')}</label>
        <input type="range" id="pf-kelvin" min="${KELVIN[0]}" max="${KELVIN[1]}" step="100" value="${d.kelvin || baseKelvin()}" ${d.kelvin ? '' : 'disabled'}>
        <output id="pf-kelvin-v">${d.kelvin ? `${d.kelvin} K` : t('prof.asBase')}</output></div>
      <div class="row-between start"><span class="small muted">${t('prof.kelvinBase')}</span>
        <button class="switch ${d.kelvin ? '' : 'on'}" role="switch" aria-checked="${!d.kelvin}" data-p="kelvin-base" aria-label="${esc(t('prof.kelvinBaseShort'))}"><i></i></button></div>
      <div class="row-between"><span class="small">${t('prof.noGrain')}</span>
        <button class="switch ${d.noGrain ? 'on' : ''}" role="switch" aria-checked="${d.noGrain}" data-p="no-grain" aria-label="${esc(t('prof.noGrain'))}"><i></i></button></div>
    </div><div class="prof-look">
      <div class="kicker">${t('prof.box')}</div><div id="pf-box">${filmBox(draftFilm(), { still: true })}</div>
      <div class="kicker">${fr0 ? esc(t('prof.frame', { no: fr0.fr.no, nn: nn3(fr0.r.number) })) : t('prof.frameNone')}</div>
      <div id="pf-frame" class="prof-frame">${fr0 ? '' : `<p class="small muted">${t('prof.noFrame')}</p>`}</div>
    </div></div>
    <div class="dlg-foot split"><span class="row-start">${p ? `<button class="btn ghost danger" data-p="remove">${sure ? esc(t('prof.removeSure', { name: p.name })) : t('prof.removeProfile')}</button>` : ''}</span>
      <span class="row-end"><button class="btn ghost" data-x>${t('cancel')}</button><button class="btn" data-p="save">${t('prof.save')}</button></span></div>`;
  };
  const m = modal(body(), 'prof-dlg');
  const root = m.root, dlg = $('.dlg', root);
  const redraw = () => { const sc = dlg.scrollTop; dlg.innerHTML = body(); dlg.scrollTop = sc; look(); };
  // the box and the frame as the profile is now; the frame a moment after the last change
  let pvT = null;
  function look() {
    const bx = $('#pf-box', root);
    if (bx) bx.innerHTML = filmBox(draftFilm(), { still: true });
    clearTimeout(pvT);
    if (!fr0) return;
    pvT = setTimeout(() => {
      const el = $('#pf-frame', root);
      if (!el) return;
      const pl = payload(), key = 'draft:' + hashText(JSON.stringify(pl)) + pvDated();
      const ev = totalEv(fr0.r, fr0.fr.name), k = pvKey(fr0.fr.cr2, ev, key);
      const last = S.pvLast[fr0.fr.cr2] || S.thumbs[fr0.fr.cr2] || '';
      el.innerHTML = `<div class="sheet ${S.pv[k] ? '' : 'waiting'}"><img data-pv="${esc(k)}" src="${S.pv[k] || last}" alt=""><i class="pv-spin"></i></div>`;
      if (!S.pv[k]) window.dr.preview([{ files: [fr0.fr.cr2], film: d.base, key, ev, profile: pl, filmWb: !!fr0.r.manual, date: pvDay(fr0.fr) }]);
    }, 450);
  }
  look();
  root.addEventListener('input', (e) => {
    const el = e.target;
    if (el.id === 'pf-name') d.name = el.value;
    else if (el.id === 'pf-iso') { const v = Math.round(+el.value); d.iso = v >= 1 && v <= 1e5 ? v : null; }
    else if (el.dataset.c) { d.colors = { ...colorsNow(), [el.dataset.c]: el.value.toUpperCase() }; }
    else if (el.dataset.k) { d[el.dataset.k] = Math.round(+el.value * 100) / 100; const o = $(`#pf-${el.dataset.k}-v`, root); if (o) o.textContent = times(d[el.dataset.k]); }
    else if (el.id === 'pf-kelvin') { d.kelvin = +el.value; $('#pf-kelvin-v', root).textContent = `${d.kelvin} K`; }
    else return;
    look();
  });
  root.addEventListener('change', (e) => {
    const el = e.target;
    if (el.id === 'pf-base') { d.base = el.value; redraw(); }
    else if (el.id === 'pf-input') { d.lutInput = el.value; look(); }
    else if (el.dataset.c) redraw();          // the link back to the base's colours
  });
  root.addEventListener('click', async (e) => {
    if (e.target === root || e.target.closest('[data-x]')) { parent(); return; }     // the dialog closed itself (modal)
    const b = e.target.closest('[data-p]');
    if (!b || b.disabled) return;
    const a = b.dataset.p;
    if (a === 'colors-base') { d.colors = null; redraw(); }
    else if (a === 'kelvin-base') { d.kelvin = d.kelvin ? null : baseKelvin(); redraw(); }
    else if (a === 'no-grain') { d.noGrain = !d.noGrain; redraw(); }
    else if (a === 'lut-pick') {
      const file = await window.dr.pickFile(t('lut.pick'), [{ name: 'Cube LUT', extensions: ['cube'] }]);
      if (file) { d.lutFile = file; d.dropLut = false; redraw(); }
    } else if (a === 'lut-drop') { d.lutFile = null; d.dropLut = true; redraw(); }
    else if (a === 'remove') {
      if (!sure) { sure = true; redraw(); return; }
      b.disabled = true;
      const res = await window.dr.removeProfile(p.id).catch((err) => ({ error: String(err) }));
      if (!res || res.error) { toast(t('prof.rmFailed'), 5000); b.disabled = false; return; }
      afterProfiles(res.profiles);
      toast(t('prof.removed', { name: p.name }));
      m.close();
      if (back) back(null); else settingsDlg();
    } else if (a === 'save') {
      if (!d.name.trim()) { toast(t('prof.err.no_name')); $('#pf-name', root).focus(); return; }
      b.disabled = true;
      const res = await window.dr.saveProfile(payload()).catch((err) => ({ error: String(err) }));
      if (!res || res.error) { toast(t('prof.failed', { why: profError(res) }), 8000); b.disabled = false; return; }
      afterProfiles(res.profiles);
      toast(t('prof.saved', { name: res.profile.name }));
      m.close();
      if (back) back(CUSTOM + res.profile.id); else settingsDlg();
    }
  });
  setTimeout(() => { const n = $('#pf-name', root); if (n && !d.name) n.focus(); }, 30);
}

// the profiles kept now (main.js answers with them): the films, the rolls set to one and the screen follow
function afterProfiles(list) {
  if (Array.isArray(list)) S.settings.profiles = list;
  syncProfiles();
  if (S.screen === 'enlarger' && S.data) enlargerScreen();
}

// ------------------------------------------------------------------ menus

function closeMenu() { const m = $('#ctx'); if (m) m.remove(); }
// items: [title, sub, action, { off, danger }]; a disabled one says why in its second line
function showMenu(items, x, y, { alignRight = false } = {}) {
  closeMenu();
  if (!items.length) return;
  const m = document.createElement('div');
  m.id = 'ctx';
  m.className = 'ctx';
  m.setAttribute('role', 'menu');
  m.innerHTML = items.map(([title, sub, , o = {}], i) => `<button role="menuitem" data-i="${i}" class="${o.danger ? 'danger' : ''}" ${o.off ? 'aria-disabled="true"' : ''}>
    <b>${esc(title)}</b>${sub ? `<small>${esc(sub)}</small>` : ''}</button>`).join('');
  document.body.appendChild(m);
  m.style.left = Math.max(8, Math.min(alignRight ? x - m.offsetWidth : x, innerWidth - m.offsetWidth - 8)) + 'px';
  m.style.top = Math.max(8, Math.min(y, innerHeight - m.offsetHeight - 8)) + 'px';
  m.onclick = (ev) => {
    const b = ev.target.closest('[data-i]');
    if (!b || b.getAttribute('aria-disabled') === 'true') return;
    closeMenu();
    items[+b.dataset.i][2]();
  };
  const first = m.querySelector('button:not([aria-disabled])');
  if (first) first.focus({ preventScroll: true });
}

// putting the card's last roll back in the camera: rewound early, or finished by frames the camera counted
// that are not there (shots it didn't take for the roll, such as a test with the roll still in); '' when it can
function reopenWhy(r) {
  if (!r.on_card || r.broken || !S.data || S.data.source !== 'card' || readonly()) return t('reopen.whyCard');
  const last = Math.max(...rolls().filter((x) => x.on_card).map((x) => x.number));
  if (r.number !== last) return t('reopen.notLast');
  const real = r.frames.filter((f) => f.state !== 'missing').length;
  if (real >= r.exposures) return t('reopen.full');
  if (!(r.rewound || r.frames.length >= r.exposures)) return t('reopen.open');
  return '';
}

function rollMenu(r) {
  const items = [];
  const ro = readonly();
  const u = usable(r), kept = u.filter((f) => f.kept).length;
  const prints = r.frames.filter((f) => f.developed).length, done = u.filter((f) => f.developed);
  const card = r.on_card && !r.manual;
  if (card && !r.broken && !r.rawless && !ro) {
    const left = u.length - kept;
    items.push([t('menu.keepRaw'), left ? t('menu.keepRawSub', { files: tn('n.file', left), size: bytes(r.bytes * left / Math.max(1, u.length)) }) : t('menu.keepRawAll'), () => keepRoll(r), { off: !left }]);
  }
  items.push([t('openFolder'), prints ? `${tilde(printsDir(r))} · ${tn('n.devPhoto', prints)}` : t('menu.noPrints'), () => window.dr.openPath(printsDir(r)), { off: !prints }]);
  if (!r.broken && !r.rawless) {
    const f = rollFilm(r);
    items.push([t('menu.film'), t('menu.filmSub', { film: f ? likeFilm(f, f.name) : r.film }), () => filmPicker(r), { off: !u.length }]);
    items.push([t('developAgain'), done.length ? t('menu.againSub') : t('menu.noPrints'), () => redo(r, done.map((x) => x.name)), { off: !done.length || !rollFilm(r) }]);
  }
  if (card) {
    items.push([t('rewindRoll'), ro ? t('menu.roCamera') : r.rewound || r.broken ? t('menu.rewound') : t('menu.rewindSub'), () => rewindModal(r), { off: ro || r.rewound || r.broken }]);
    const why = reopenWhy(r);
    items.push([t('reopen.menu'), why || t('menu.reopenSub'), () => reopenModal(r), { off: !!why }]);
  }
  if (r.manual && has('unloadRoll')) items.push([t('menu.unload'), t('menu.unloadSub'), () => unloadRoll(r)]);
  if (!ro) items.push([t('menu.deletePc'), prints || kept ? t('menu.deletePcSub') : t('menu.deletePcNone'), () => computerDeleteModal(r), { off: !(prints || kept), danger: true }]);
  if (card) {
    items.push([t('deleteFromCard') + '…', ro ? t('menu.roCamera') : r.rewound || r.broken ? t('menu.deleteCardSub') : t('menu.inCamera'), () => deleteModal(r),
      { off: ro || !(r.rewound || r.broken), danger: true }]);
  }
  return items;
}

function frameMenu(r, fr) {
  const items = [], from = document.activeElement;      // before the menu takes it
  if (canDevelop(r) && fr.state === 'ok') {
    const on = selOf(r).has(fr.name);
    items.push([on ? t('frame.unselect') : t('frame.select'), '', () => toggleFrame(r, fr.name)]);
    if (fr.developed) items.push([t('developAgain'), t('menu.againFrameSub'), () => redo(r, [fr.name])]);
    if (frameEv(r, fr.name)) items.push([t('menu.evReset'), t('menu.evResetSub', { ev: evText(frameEv(r, fr.name)) }), () => { setFrameEv(r, fr.name, 0); afterEv(r, [fr.name]); }]);
  }
  if (viewOf(r, fr) === 'preview') items.push([t('menu.openPreview'), viewAs(r, fr), () => pictureView(r, fr, from)]);
  if (fr.developed) {
    items.push([t('menu.openPhoto'), base(fr.jpg), () => window.dr.openPath(fr.jpg)]);
    items.push([t('menu.showPhoto'), t('menu.showPhotoSub'), () => window.dr.showItem(fr.jpg)]);
  }
  return items;
}

function redo(r, names) {
  S.redo.add(rid(r));
  const s = selOf(r);
  for (const n of names) s.add(n);
  redrawChoice(r);
}

function toggleFrame(r, name) {
  if (!canDevelop(r)) { toast(r.rawless ? t('rawlessToast') : t('unknownFilmToast')); return; }
  const s = selOf(r);
  // a developed frame can be chosen as well: it is developed again (e.g. with another exposure) and replaced
  if (s.has(name)) s.delete(name); else s.add(name);
  syncRedo(r);
  redrawChoice(r);
}

function contextMenu(e) {
  const rowEl = e.target.closest('.roll-row');
  const sfEl = e.target.closest('.sf[data-name]');
  const sheet = e.target.closest('.easel .sheet');
  let r = null, items = [];
  if (rowEl) { r = rollById(rowEl.dataset.roll); if (r) items = rollMenu(r); }
  else if (sfEl || sheet) {
    r = curRoll();
    const name = sfEl ? sfEl.dataset.name : S.focus && S.focus.name;
    const fr = r && r.frames.find((x) => x.name === name);
    if (fr) items = frameMenu(r, fr);
  }
  if (!items.length) return;
  e.preventDefault();
  showMenu(items, e.clientX, e.clientY);
}

let menuShut = false;                   // the click under way closed a menu: on the easel's picture it does only that
document.addEventListener('mousedown', (e) => {
  menuShut = !!$('#ctx');
  if (!e.target.closest('#ctx') && !e.target.closest('[data-act="roll-more"]')) closeMenu();
  // the easel's picture has the focus from Tab alone: pressed with the mouse it is as any place on the page that is no
  // button, nothing has the focus after it, so Space goes on choosing the frame
  if (e.target.closest('.easel .sheet')) { e.preventDefault(); document.activeElement.blur(); }
});
window.addEventListener('blur', closeMenu);
document.addEventListener('scroll', (e) => { if (!(e.target.closest && e.target.closest('#ctx'))) closeMenu(); }, true);

// ------------------------------------------------------------------ dialogs

function modal(inner, cls = '', { alert = false } = {}) {
  closeMenu();
  const root = $('#modal-root');
  root.innerHTML = `<div class="overlay"><section class="dlg ${cls}" role="${alert ? 'alertdialog' : 'dialog'}" aria-modal="true">${inner}</section></div>`;
  const ov = $('.overlay', root);
  const close = () => { if (root.contains(ov)) root.innerHTML = ''; };
  ov.addEventListener('click', (e) => { if (e.target === ov || e.target.closest('[data-x]')) close(); });
  return { root: ov, close };
}
const dlgFoot = (go, cls = '') => `<div class="dlg-foot"><button class="btn ghost" data-x>${t('cancel')}</button><button class="btn ${cls}" data-go>${go}</button></div>`;
// a dialog's main button: once, then the dialog closes and runs fn
function onGo(m, fn) {
  m.root.addEventListener('click', async (e) => {
    const go = e.target.closest('[data-go]');
    if (!go || go.disabled) return;
    go.disabled = true;
    await fn();
  });
}

// the RAWs of a roll copied to the computer without developing it again
async function keepRoll(r) {
  if (S.busy) { toast(t('busy.copy')); return; }
  const nn = nn3(r.number);
  S.busy = 'copy';
  toast(t('keep.copying', { nn }), 60000);
  const res = await window.dr.keepRolls(S.data.card, S.settings.out, [r.number]);
  S.busy = null;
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
  const nn = nn3(r.number);
  const kept = r.frames.filter((f) => f.kept).length, prints = printCount(r);
  const fromKept = !r.on_card;
  // of a roll with only its prints, one version: the others stay
  const one = r.rawless && r.beside;
  let what = kept ? 'raw' : 'all';
  const choice = (k, title, sub, off) => `<label class="choice-row ${off ? 'off' : ''}"><input type="radio" name="what" value="${k}" ${k === what ? 'checked' : ''} ${off ? 'disabled' : ''}>
    <span><b>${title}</b><small>${sub}</small></span></label>`;
  const m = modal(`<h2>${t('cdel.title', { nn })}</h2>
    <p class="muted">${t('cdel.in', { dir: esc(tilde(r.dir)) })}</p>
    ${choice('raw', t('cdel.raw'), kept ? t('cdel.rawSub', { files: tn('n.rawFile', kept) }) + (fromKept ? t('cdel.rawSubKept') : '') : t('cdel.noRaw'), !kept)}
    ${choice('all', one ? t('cdel.version') : t('wholeRoll'), t(one ? 'cdel.versionSub' : 'cdel.allSub', { photos: tn('n.photo', prints), copies: kept ? t('cdel.and', { copies: tn('n.rawCopy', kept) }) : '' }), false)}
    <p class="small muted">${t('cdel.total')}</p>
    ${dlgFoot(t('cdel.go'), 'danger')}`, 'del-dlg', { alert: true });
  m.root.addEventListener('change', (e) => { if (e.target.name === 'what') what = e.target.value; });
  onGo(m, async () => {
    // the prints right in the roll's folder go one by one: the other versions' folders are beside them
    const res = await window.dr.trashRoll(r.dir, S.settings.out, one && !r.k ? 'prints' : what);
    m.close();
    if (res.error === 'busy') toast(t('busy.copy'));
    else if (res.error) toast(t('cdel.failed', { nn }), 5000);
    else toast(t(what === 'raw' ? 'cdel.rawDone' : one ? 'cdel.versionDone' : 'cdel.allDone', { nn }), 5000);
    await rescan();
  });
}

// rewinding from here: what the camera's "Rewind roll" does, written to the card for it
async function rewindModal(r) {
  if (readonly()) { toast(t('menu.roCamera')); return; }
  const card = S.data.card, nn = nn3(r.number);
  const dry = await window.dr.rewindRoll(card, r.number, true);
  if (dry.error === 'busy') { toast(t('busy.write')); return; }
  if (dry.error) { toast(dry.error === 'already' ? t('rewind.already') : t('card.unreadable')); return; }
  const left = dry.exposures - dry.shot;
  const m = modal(`<h2>${t('rewind.title', { nn })}</h2>
    <p class="muted">${t('rewind.text')}</p>
    <ul class="kv">
      <li><span>${t('rewind.shot')}</span><span class="mono">${t('nOfM', { n: dry.shot, m: dry.exposures })}</span></li>
      <li><span>${t('rewind.logLine')}</span><span class="mono">${esc(base(dry.log))}</span></li>
      ${dry.cfg ? `<li><span>${t('rewind.noRoll')}</span><span class="mono">ML/SETTINGS/${esc(base(dry.cfg))}</span></li>` : ''}
    </ul>
    ${left > 0 ? `<div class="note warn">${ico('warn')}<p>${tn('rewind.lost', left)}</p></div>` : ''}
    <p class="small muted">${t('rewind.final')}</p>
    ${dlgFoot(t('rewindRoll'))}`, 'del-dlg', { alert: true });
  onGo(m, async () => {
    const res = await window.dr.rewindRoll(card, r.number, false);
    m.close();
    if (res.error === 'busy') toast(t('busy.write'));
    else if (!res.rewound) toast(t('rewind.failed', { nn, why: res.error === 'log_failed' ? t('rewind.logFailed') : '' }), 6000);
    else toast(t('rewind.done', { nn }), 4000);
    await rescan();
  });
}

async function reopenModal(r) {
  const card = S.data.card, nn = nn3(r.number);
  const dry = await window.dr.reopenRoll(card, r.number, S.settings.out, true);
  if (dry.error === 'busy') { toast(t('busy.write')); return; }
  if (dry.error) {
    toast({ not_last: t('reopen.notLast'), full: t('reopen.full'), open: t('reopen.open'), no_cfg: t('reopen.noCfg') }[dry.error] || t('card.unreadable'), 5000);
    return;
  }
  const left = dry.exposures - dry.shot;
  const gone = dry.removed.length;
  const span = gone ? tn('reopen.span', gone, { a: dry.shot + 1, b: dry.shot + gone }) : '';
  const m = modal(`<h2>${t('reopen.title', { nn })}</h2>
    <p class="muted">${t('reopen.text', { from: dry.shot + 1, left: tn('n.frame', left) })}</p>
    <ul class="kv">
      <li><span>${t('rewind.shot')}</span><span class="mono">${t('nOfM', { n: dry.shot, m: dry.exposures })}${dry.shot_now !== dry.shot ? t('reopen.shotNow', { n: dry.shot_now }) : ''}</span></li>
      ${gone ? `<li><span>${t('reopen.removed', { span })}</span><span class="mono">${t('reopen.notOnCard')}</span></li>` : ''}
      ${dry.was_rewound ? `<li><span>${t('reopen.removeRewound')}</span><span class="mono">${esc(base(dry.log))}</span></li>` : ''}
      <li><span>${t('reopen.loaded')}</span><span class="mono">ML/SETTINGS/${esc(base(dry.cfg))}</span></li>
    </ul>
    ${gone ? `<div class="note warn">${ico('warn')}<p>${tn('reopen.warn', gone, { span: span[0].toUpperCase() + span.slice(1) })}</p></div>` : ''}
    <p class="small muted">${t('reopen.final')}</p>
    ${dlgFoot(t('reopen.go'))}`, 'del-dlg', { alert: true });
  onGo(m, async () => {
    const res = await window.dr.reopenRoll(card, r.number, S.settings.out, false);
    m.close();
    if (res.error === 'busy') toast(t('busy.write'));
    else if (!res.reopened) toast(t('reopen.failed', { nn, why: res.error === 'cfg_failed' ? t('reopen.cfgFailed') : '' }), 6000);
    else toast(t('reopen.done', { nn, from: res.shot + 1 }), 5000);
    await rescan();
  });
}

// deleting a roll from the card: only one the camera is done with (rewound, or broken: its log lost the header).
// A roll still in the camera keeps growing its log; deleting it would leave a broken one.
async function deleteModal(r) {
  if (readonly()) { toast(t('menu.roCamera')); return; }
  if (!(r.rewound || r.broken)) { toast(t('inCamera')); return; }
  const card = S.data.card, nn = nn3(r.number);
  const dry = await window.dr.deleteRolls(card, [r.number], true, S.settings.out);
  if (dry.error === 'busy') { toast(t('busy.delete')); return; }
  const p = dry.rolls && dry.rolls[0];
  if (!p || p.error) { toast(p && p.error === 'in_camera' ? t('inCamera') : t('card.unreadable')); return; }
  if (!p.files.length) { toast(t('del.nothing')); return; }
  // the card's paths as the system writes them: with / or, on Windows, with a backslash
  const logs = p.files.filter((f) => /[\\/]ROLL_\d{3}\.TXT$/i.test(f)).map(base);
  const decs = [...new Set(p.files.filter((f) => /[\\/](jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)\d{4}([a-z]|\s[^\\/]*)?[\\/][^\\/]+\.jpe?g$/i.test(f)).map((f) => f.split(/[\\/]/).slice(-2)[0]))];
  const rows = [];
  if (p.raw) rows.push(`<li><span>${tn('n.rawFile', p.raw)}${p.kept ? `<small>${t('del.kept', { k: p.kept === p.raw ? t('del.allKept') : p.kept })}</small>` : ''}</span><span class="mono">${kb(p.raw_bytes)}</span></li>`);
  if (p.jpegs) rows.push(`<li><span>${tn('n.jpeg', p.jpegs)}</span><span class="mono">RAW+JPEG</span></li>`);
  if (p.prints) rows.push(`<li><span>${tn('n.cameraPrint', p.prints)}</span><span class="mono">${esc(decs.join(', '))}</span></li>`);
  rows.push(`<li><span>${t('del.log', { n: logs.length > 1 ? 2 : 1 })}</span><span class="mono">${esc(logs.join(', ') || '—')}</span></li>`);
  const u = p.undeveloped;
  const m = modal(`<h2>${t('del.title', { nn })}</h2>
    <p class="muted">${r.broken ? t('del.brokenIntro') : t('del.intro')}</p>
    <ul class="kv">${rows.join('')}</ul>
    ${u ? `<div class="note warn">${ico('warn')}<p>${tn('del.warn', u)}</p></div>
      <label class="check-row"><input type="checkbox" data-ok><span class="tick"><i></i></span>${tn('del.understand', u)}</label>` : ''}
    <p class="small muted">${t('del.total', { files: tn('n.file', p.files.length), size: kb(p.bytes) })}</p>
    ${dlgFoot(t('deleteFromCard'), 'danger')}`, 'del-dlg', { alert: true });
  const go = $('[data-go]', m.root), ok = $('[data-ok]', m.root);
  if (ok) {
    go.disabled = true;
    ok.addEventListener('change', () => { go.disabled = !ok.checked; ok.closest('.check-row').classList.toggle('on', ok.checked); });
  }
  onGo(m, async () => {
    const res = await window.dr.deleteRolls(card, [r.number], false, S.settings.out);
    m.close();
    const d = res.rolls && res.rolls[0];
    if (res.error === 'busy') toast(t('busy.delete'));
    else if (!res.deleted || !d) toast(t('del.notDeleted'));
    else if (d.error) toast(t('del.partial', { nn, left: tn('del.left', (d.failed || []).length) }), 6000);
    else toast(t('del.done', { nn, size: kb(d.bytes) }), 5000);
    delete S.sel[rid(r)];
    await rescan();
  });
}

// photos of another make, with no roll log: a film and up to 36 of them make a roll, kept until it is developed
function loadRollDlg(i) {
  const u = S.data.unrolled[i];
  if (!u) return;
  let film = S.filmList[0] ? S.filmList[0].key : '';
  const picked = new Set(u.files.slice(0, 36));
  const cats = ['neg', 'slide', 'bw', 'cine'];
  const opts = cats.map((c) => `<optgroup label="${esc(t('film.tab.' + c))}">${S.filmList.filter((f) => filmCat(f) === c).map((f) => `<option value="${esc(f.key)}">${esc(filmTitle(f))}</option>`).join('')}</optgroup>`).join('');
  const m = modal(`<div class="dlg-head"><div><div class="kicker">${esc(tilde(u.dir))}</div><h2>${t('unrolled.dlgTitle')}</h2></div><button class="x" data-x aria-label="${t('close')}">${ico('x')}</button></div>
    <p class="muted">${t('unrolled.lede')}</p>
    <label class="field"><span>${t('unrolled.film')}</span><select id="ur-film">${opts}</select></label>
    <div class="kicker" id="ur-count"></div>
    <div class="ur-files">${u.files.map((f, k) => `<label class="ur-file"><input type="checkbox" data-k="${k}" ${picked.has(f) ? 'checked' : ''}><span>${esc(f.name || base(f.path))}</span><small class="mono">${esc(String(f.mtime || '').slice(0, 16))}</small></label>`).join('')}</div>
    ${dlgFoot(t('unrolled.go'))}`, 'ur-dlg');
  const count = () => {
    $('#ur-count', m.root).textContent = t('unrolled.count', { k: picked.size, n: u.files.length });
    $('[data-go]', m.root).disabled = !picked.size || !film;
  };
  count();
  $('#ur-film', m.root).addEventListener('change', (e) => { film = e.target.value; count(); });
  m.root.addEventListener('change', (e) => {
    const k = e.target.dataset && e.target.dataset.k;
    if (k == null) return;
    const f = u.files[+k];
    if (e.target.checked) {
      if (picked.size >= 36) { e.target.checked = false; toast(t('unrolled.max')); return; }
      picked.add(f);
    } else picked.delete(f);
    count();
  });
  onGo(m, async () => {
    const res = await window.dr.loadRoll(srcArg(), { film, files: u.files.filter((f) => picked.has(f)).map((f) => f.path) }).catch((e) => ({ error: String(e) }));
    m.close();
    if (!res || res.error) {
    // sources.py load_roll's errors in the page's words; another one as it came
    const k = 'unrolled.err.' + (res && res.error);
    toast(t('unrolled.failed', { why: t(k) !== k ? t(k, { max: res.max || 36 }) : lastLine(res && (res.detail || res.error)) }), 6000);
    return;
  }
    toast(t('unrolled.done', { nn: nn3(res.number ?? '') }), 4000);
    await rescan();
    if (res.dir && rollById(res.dir)) setCur(res.dir);
  });
}
async function unloadRoll(r) {
  const res = await window.dr.unloadRoll(srcArg(), r.number).catch((e) => ({ error: String(e) }));
  if (res && res.error) { toast(t('unrolled.unloadFailed'), 5000); return; }
  toast(t('unrolled.unloaded', { nn: nn3(r.number) }), 4000);
  await rescan();
}

// ------------------------------------------------------------------ settings: the whole window's

function settingsDlg() {
  const st = S.settings;
  // read again at every redraw: the choice changes while the dialog is open, and "System" speaks the new language
  const langNow = () => st.language || 'system';
  const langs = () => [['system', t('settings.system')], ['bg', LANG_NAMES.bg], ['en', LANG_NAMES.en]];
  let sure = null;      // the profile whose "Remove" was pressed once: a second press takes it away
  const sw = (k, on, label) => `<button class="switch ${on ? 'on' : ''}" role="switch" aria-checked="${on}" data-s="${k}" aria-label="${esc(label)}"><i></i></button>`;
  const sec = (title, body) => `<section class="set-sec"><div class="kicker">${title}</div>${body}</section>`;
  // the profiles of one's own: each with its box, its base and what it changes; made, changed and taken away here
  function profSec() {
    if (!has('saveProfile')) return '';
    const rows = profilesList().map((p) => {
      const b = S.films[p.base];
      const bits = [t('prof.on', { film: b ? likeFilm(b) : p.base }), ...(p.lut ? [`LUT ${p.lut.name} · ${t('lut.in.' + p.lut.input)}`] : []), ...profChanges(p)];
      return `<div class="lut-row prof-row">${lidMini(S.films[CUSTOM + p.id])}<div class="grow"><b>${esc(p.name)}</b><small class="muted">${esc(bits.join(' · '))}</small></div>
        <button class="btn ghost small" data-s="prof-edit" data-id="${esc(p.id)}" ${S.filmList.length ? '' : 'disabled'}>${t('prof.edit')}</button>
        <button class="btn ghost small" data-s="prof-rm" data-id="${esc(p.id)}">${sure === p.id ? t('prof.removeYes') : t('prof.remove')}</button></div>`;
    }).join('');
    return sec(t('prof.title'), `<p class="small muted">${t('prof.lede')}</p>${rows}
      <div><button class="btn ghost small" data-s="prof-new" ${S.filmList.length ? '' : 'disabled'}>${t('prof.new')}</button></div>
      ${S.filmList.length ? '' : `<small class="muted">${t('prof.needFilms')}</small>`}`);
  }
  function verSec() {
    const u = S.update;
    let box = '';
    if (has('checkUpdate')) {
      // the steps of an update: found, getting it, checking its sum, in place (restart); or why it cannot be had here
      if (u && (u.progress != null || u.verifying)) {
        box = `<div class="upd-box"><div><b>${u.verifying ? t('upd.verifying') : t('upd.getting', { v: esc(u.latest || '') })}</b><span class="bar"><i style="width:${Math.round((u.progress || 1) * 100)}%"></i></span></div></div>`;
      } else if (u && u.ready) {
        box = `<div class="upd-box"><div><b>${t('upd.ready', { v: esc(u.latest || '') })}</b></div>${has('restartUpdate') ? `<button class="btn small" data-s="upd-restart">${t('upd.restart')}</button>` : ''}</div>`;
      } else if (u && u.available) {
        const can = u.canApply !== false && has('applyUpdate');
        box = `<div class="upd-box"><div><b>${t('upd.available', { v: `<span class="mono">${esc(u.latest)}</span>` })}</b>
          ${u.notes ? `<button class="link" data-s="upd-notes">${t('upd.notes')}</button>` : ''}
          ${!can && u.reason ? `<small class="muted">${esc(updReason(u.reason))}</small>` : ''}</div>
          ${can ? `<button class="btn small" data-s="upd-apply">${t('upd.apply')}</button>` : ''}</div>
          ${S.ui.notes && u.notes ? `<div class="upd-notes">${esc(u.notes)}</div>` : ''}`;
      } else {
        const msg = u && u.checking ? t('upd.checking') : u && u.error ? updError(u.error) : u ? t('upd.none') : '';
        box = `<div class="row-between"><span class="small muted">${esc(msg)}</span><button class="btn ghost small" data-s="upd-check" ${u && u.checking ? 'disabled' : ''}>${t('upd.check')}</button></div>`;
      }
      box += `<div class="row-between"><span class="small">${t('upd.auto')}</span>${sw('updates', st.updates !== false, t('upd.auto'))}</div>`;
    }
    return sec(t('settings.version'), `<div>Enlarger <span class="mono">${esc(S.env.version || '')}</span>${S.env.source ? ` <span class="muted">(${t('version.source')})</span>` : ''}${S.data && S.data.mfilm_version ? ` · ${t('settings.films')} <span class="mono">${esc(S.data.mfilm_version)}</span>` : ''}</div>${box}`);
  }
  const body = () => `<div class="dlg-head"><h1>${t('settings.title')}</h1><button class="x" data-x aria-label="${t('close')}">${ico('x')}</button></div>
    <div class="set-cols"><div class="set-col">
      ${sec(t('settings.raw'), `<div class="row-between start"><div><b>${t('settings.keepRaw')}</b><p class="small muted">${t('settings.keepRawSub')}</p></div>${sw('keepRaw', !!st.keepRaw, t('settings.keepRaw'))}</div>`)}
      ${sec(t('settings.noCard'), `<p class="small muted">${t('settings.noCardSub')}</p><div><button class="btn ghost small" data-s="computer" ${S.busy ? 'disabled' : ''}>${t('settings.openComputer')}</button></div>`)}
      ${sec(t('settings.out'), `<div class="row-between"><span class="mono path" title="${esc(st.out)}">${esc(tilde(st.out))}</span><button class="btn ghost small" data-s="out">${t('settings.change')}</button></div>`)}
    </div><div class="set-col">
      ${profSec()}
      ${verSec()}
      ${sec(t('settings.language'), `<div class="seg wide" role="group">${langs().map(([k, name]) => `<button data-s="lang:${k}" class="${k === langNow() ? 'on' : ''}" aria-pressed="${k === langNow()}" ${k === 'system' ? '' : `lang="${k}"`}>${name}</button>`).join('')}</div>`)}
      ${sec(t('settings.names'), `<p class="small muted">${t('settings.namesSub')}</p>`)}
    </div></div>`;
  const m = modal(body(), 'set-dlg');
  const dlg = $('.dlg', m.root);
  const redraw = () => { const sc = dlg.scrollTop; dlg.innerHTML = body(); dlg.scrollTop = sc; };
  settingsDlg.redraw = () => { if (document.body.contains(dlg)) redraw(); };
  m.root.addEventListener('click', async (e) => {
    const b = e.target.closest('[data-s]');
    if (!b || b.disabled) return;
    const d = b.dataset.s;
    if (d === 'keepRaw' || d === 'updates') {
      st[d] = d === 'updates' ? st.updates === false : !st[d];
      await saveSettings();
      redraw();
    } else if (d === 'out') { if (await pickOut()) redraw(); }
    else if (d === 'computer') { m.close(); openSrc({ kind: 'computer' }); }
    else if (d.startsWith('lang:')) {
      st.language = d.slice(5);
      await saveSettings();
      applyLang();
      redrawScreen();
      redraw();
    } else if (d === 'prof-new') { m.close(); profileDlg(null, { base: curRoll() ? rollFilmKey(curRoll()) : null }); }
    else if (d === 'prof-edit') { const p = profileById(b.dataset.id); if (p) { m.close(); profileDlg(p); } }
    else if (d === 'prof-rm') {
      const id = b.dataset.id, p = profileById(id);
      if (sure !== id) { sure = id; redraw(); return; }
      const res = await window.dr.removeProfile(id).catch((err) => ({ error: String(err) }));
      sure = null;
      if (!res || res.error) { toast(t('prof.rmFailed'), 5000); redraw(); return; }
      afterProfiles(res.profiles);
      if (p) toast(t('prof.removed', { name: p.name }));
      redraw();
    } else if (d === 'upd-check') { await checkUpdate(true); redraw(); }
    else if (d === 'upd-notes') { S.ui.notes = !S.ui.notes; redraw(); }
    else if (d === 'upd-apply') {
      S.update = { ...S.update, progress: 0 };
      redraw();
      const res = await window.dr.applyUpdate().catch((err) => ({ error: String(err) }));
      if (!res || res.error) { S.update = { ...S.update, progress: null, verifying: false }; toast(t('upd.failed', { why: updError(res && res.error) }), 8000); }
      else S.update = { ...S.update, progress: null, verifying: false, ready: true, latest: res.version || S.update.latest };
      settingsDlg.redraw();
    } else if (d === 'upd-restart') {
      const res = await window.dr.restartUpdate().catch((err) => ({ error: String(err) }));
      if (res && res.error) toast(res.error === 'busy' ? t('busy.copy') : t('upd.restartFailed'), 6000);
    }
  });
}

// a new version: told by the main process when the window opens (onUpdate 'available'), and asked from the settings
const updError = (code) => { const k = 'upd.err.' + code; return code && t(k) !== k ? t(k) : t('upd.err.failed'); };
const updReason = (code) => { const k = 'upd.why.' + code; return t(k) !== k ? t(k) : ''; };
function lutError(res) {
  if (!res) return '';
  const k = 'lut.err.' + res.error;
  const w = t(k) !== k ? t(k) : lastLine(res.detail || res.error);
  return res.line != null ? `${w} ${t('lut.line', { line: res.line })}` : w;
}
async function checkUpdate(byHand) {
  if (!has('checkUpdate')) return;
  S.update = { ...(S.update || {}), checking: true };
  const res = await window.dr.checkUpdate().catch((e) => ({ error: String(e) }));
  S.update = res && !res.error ? { ...res, checking: false } : { ...(res || {}), error: (res && res.error) || 'failed', available: false, checking: false };
  if (byHand && S.update.error) toast(updError(S.update.error));
  if (S.update.available) setTop();
}
function onUpdateEvent(d) {
  if (!d) return;
  const u = S.update || {};
  if (d.event === 'available') S.update = { ...d, checking: false };
  else if (d.event === 'start') S.update = { ...u, latest: d.version || u.latest, progress: 0 };
  else if (d.event === 'progress') S.update = { ...u, progress: d.total ? Math.min(1, (d.received || 0) / d.total) : u.progress || 0 };
  else if (d.event === 'verifying') S.update = { ...u, verifying: true };
  else if (d.event === 'ready') { S.update = { ...u, progress: null, verifying: false, ready: true, latest: d.version || u.latest }; toast(t('upd.ready', { v: d.version || '' }), 8000); }
  if (d.event === 'available' || d.event === 'ready') setTop();
  if (settingsDlg.redraw) settingsDlg.redraw();
}

// the language the page speaks: the one chosen in the settings, or the computer's (main.js systemLanguage)
function applyLang() {
  const l = S.settings && S.settings.language;
  setLang(l === 'en' || l === 'bg' ? l : S.env.systemLanguage);
}

// the screen now shown, drawn again in the language just chosen
function redrawScreen() {
  if (S.screen === 'connect') connectScreen();
  else if (S.screen === 'source') sourceScreen();
  else if (S.screen === 'enlarger' && S.data) enlargerScreen();
  else if (S.screen === 'darkroom' && S.dev) darkroomScreen();
  else if (S.screen === 'lit' && S.dev) litScreen();
}

async function pickOut() {
  const p = await window.dr.pickFolder(t('pick.out'), S.settings.out);
  if (!p) return false;
  S.settings.out = p;
  await saveSettings();
  if (S.data && S.src && S.src.kind !== 'computer') {
    const res = await window.dr.scan(S.data.card, p);
    if (!res.error) setData(res, false);
  } else if (S.src && S.src.kind === 'computer') { await rescan(); return true; }
  if (S.screen === 'enlarger') enlargerScreen();
  return true;
}

// ------------------------------------------------------------------ the darkroom

function startDeveloping() {
  const c = chosen();
  const st = S.settings;
  // a main process with speedInfo() takes the film, the roll's ev and the speed; before it the roll's ev is added
  // to each frame's here, and the speed goes as the number of frames at a time
  const newApi = has('speedInfo');
  const jobs = c.rolls.map((r) => {
    const rev = rollEv(r), frameEvs = {};
    for (const n of selOf(r)) {
      const v = round2(frameEv(r, n) + (newApi ? 0 : rev));
      if (v) frameEvs[n] = v;
    }
    // roll: the number develop.py takes; id: the roll's key here; dir: its folder, which picks it out from another
    // roll of the same number (develop.py --roll-dir)
    const j = { roll: r.number, id: rid(r), frameEv: frameEvs, only: [...selOf(r)], dir: r.dir, force: S.redo.has(rid(r)), replace: S.again === 'replace', src: r.src, expect: toDevelop(r) };
    // film: what develop.py is told, only when it is not the roll's own film on its usual paper; frameLook: the frames with
    // a filter or a paper of their own, those not developed now too (the contact sheet is of them all); as, paper: the page's
    const look = frameLook(r), own = ownLooks(r);
    j.as = rollFilmKey(r);
    j.paper = own.length ? '' : look.paper;
    if (S.filmOf[rid(r)] || devKey('', look)) j.film = devKey(S.filmOf[rid(r)] || '', look);
    if (own.length) j.frameLook = Object.fromEntries(own.map((f) => [f.name, frameLook(r, f.name)]));
    if (newApi && rev) j.ev = round2(rev);
    return j;
  }).filter((j) => j.expect.length);
  if (!jobs.length) { toast(t('dev.nothing')); return; }
  for (const j of jobs) if (j.force) { S.redo.delete(j.id); S.sel[j.id] = new Set(); }
  const again = S.again;
  S.again = 'new';                          // replacing is chosen anew each time
  const speed = SPEEDS.includes(st.speed) ? st.speed : 'medium';
  const settings = { ...st, speed, jobs: jobsFor(speed), contactSheet: !!st.contactSheet };
  S.dev = {
    jobs, again, k: 0, total: jobs.reduce((a, j) => a + j.expect.length, 0), started: {}, runs: {}, sheets: {}, sheetErrors: [], half: !!st.half,
    done: [], failed: 0, t0: Date.now(), tFrame: Date.now(), secs: [], finished: false, stopped: false, errors: [], jobsN: settings.jobs,
  };
  S.busy = 'develop';
  lookUi.open = lookUi.hover = null;
  stopPreviews();                           // the CPUs are develop.py's now
  darkroomScreen();
  window.dr.develop({ card: S.data.card, out: st.out, jobs, settings });
}

// the key of the roll an event of develop.py is about: its run's (k; one roll a run), by the number only from a main
// process that does not say the run
function jobId(D, e) {
  const j = (e.k != null && D.jobs[e.k]) || D.jobs.find((x) => x.roll === e.roll);
  return j ? j.id : `#${e.roll}`;
}

window.dr.onDev((e) => {
  const D = S.dev;
  if (!D) return;
  // the contact sheet: { event: 'contact', roll, ok, path | error } for a roll, and all of them at the end
  if (e.event === 'contact') {
    if (e.ok && e.path) D.sheets[jobId(D, e)] = e.path;
    else D.sheetErrors.push(e.error || '');
    return;
  }
  for (const c of (e.event === 'all-done' && e.contact_sheets) || []) if (c && c.path) D.sheets[jobId(D, c)] = c.path;
  if (e.event === 'roll') { D.k = e.k; }
  else if (e.event === 'stopping' || e.event === 'finishing') {
    // main.js says which stop it began; develop.py ("finishing") that it starts no other frame
    const how = e.event === 'finishing' ? 'finish' : e.stop;
    if (how === 'now' || !D.stopping) D.stopping = how;
    if (S.screen === 'darkroom') drawStop();
    return;
  }
  else if (e.event === 'start') {
    D.runs[e.k] = (e.frames || []).map((f) => f.cr2);
    // what develop.py found to do replaces what was expected for this roll
    if (e.total != null) D.total += e.total - D.jobs[e.k].expect.length;
    if (e.frames) D.jobs[e.k].expect = e.frames;
    if (e.jobs) D.jobsN = e.jobs;
    D.tFrame = Date.now();
  } else if (e.event === 'frame') {
    D.done.push({ ...e, id: jobId(D, e) });
    if (!e.ok) D.failed++;
    if (e.secs) D.secs.push(e.secs);
    D.tFrame = Date.now();
    if (e.ok) {
      window.dr.thumbs([e.jpg], 900);
      // developed with its correction: the correction is done with, and so is its tick (a developed frame stays
      // chosen only when picked again: then it is redone)
      const r = rollById(jobId(D, e));
      const nm = base(e.jpg).replace(/\.jpg$/i, '');
      if (r) { setFrameEv(r, nm, 0); selOf(r).delete(nm); }
    }
  } else if (e.event === 'error') {
    // a .cube the core cannot use: said in the page's words; anything else as it came
    const text = e.code === 'lut_invalid' ? t('dev.lutInvalid', { file: base(e.file), why: lutError(e) })
      : e.code === 'profile_gone' ? t('dev.profileGone', { nn: nn3(e.roll) }) : e.text;
    D.errors.push(text);
    toast(t('dev.error', { text }), 6000);
  } else if (e.event === 'all-done') {
    D.finished = true;
    D.stopped = e.stopped ? e.stop || 'now' : false;   // 'finish': after the frames in the tray; 'now'
    D.t1 = Date.now();
    S.busy = null;
    setTimeout(litScreen, e.stopped ? 200 : 1200);
    return;
  }
  if (S.screen === 'darkroom') updateDarkroom();
});

function darkroomScreen() {
  S.screen = 'darkroom';
  document.body.classList.add('safelight');
  setTop();
  const D = S.dev;
  app.innerHTML = `<section class="screen dark">
    <div class="specks"></div>
    <div class="line-wrap" aria-label="${t('dev.lineLabel')}"><div class="clothes" id="clothes"></div></div>
    <div class="dark-mid">
      <div class="tray"><div class="liquid"></div><div id="print"></div><div class="label">${t('dev.tray')}</div></div>
      <div class="dark-side">
        <div class="kicker" id="d-roll"></div>
        <h1 id="d-film"></h1>
        <div class="sub" id="d-what"></div>
        <div class="sub small" id="d-sub"></div>
        ${dialHTML('d-dial', t('dial.seconds'), { run: true })}
        <h2 id="d-phase">${stopPhase(D)}</h2>
        <div class="dark-stats">
          <div><b id="d-done">0/0</b><span>${t('dev.done')}</span></div>
          <div><b id="d-left">–</b><span>${t('dev.left')}</span></div>
          <div><b id="d-jobs">${D.jobsN}</b><span>${t('dev.jobs')}</span></div>
        </div>
        <button class="btn stop" id="d-stop"></button>
      </div>
    </div>
  </section>`;
  // the first press stops after the frames in the tray, the second at once
  $('#d-stop').addEventListener('click', async () => {
    const now = D.stopping === 'finish';
    D.stopping = now ? 'now' : 'finish';
    drawStop();
    await window.dr.stop(now);
  });
  drawStop();
  D.shown = null; D.drawn = {}; D.nowKey = null; D.shownDone = null;
  cancelAnimationFrame(D.raf);
  D.raf = requestAnimationFrame(tick);
  updateDarkroom();
}

// "Stop after this frame", then "Stop now"; the phase says which stop is on its way
const stopPhase = (D) => (D.stopping === 'now' ? t('dev.stopping') : D.stopping === 'finish' ? t('dev.finishing') : t('dev.phase'));
function drawStop() {
  const D = S.dev, b = $('#d-stop'), h = $('#d-phase');
  if (!D || !b) return;
  b.textContent = D.stopping ? t('dev.stopNow') : t('dev.stopAfter');
  b.title = D.stopping ? t('dev.stopNowHint') : t('dev.stopAfterHint');
  b.disabled = D.stopping === 'now' || D.finished;
  if (h) h.textContent = stopPhase(D);
}

// " on Ektalure" after the film of a job printed on another paper than the usual one
const jobPaper = (j) => { const p = j.paper && S.papers.find((x) => x.key === j.paper); return p ? ' ' + t('st.onPaper', { paper: p.name }) : ''; };

function pending() {
  const D = S.dev;
  const doneSet = new Set(D.done.map((d) => d.cr2));
  const run = D.runs[D.k] || D.jobs[D.k].expect.map((f) => f.cr2);
  return run.filter((p) => !doneSet.has(p));
}

function updateDarkroom() {
  const D = S.dev;
  const j = D.jobs[D.k];
  const r = rollById(j.id);
  const f = S.films[j.as || (r && r.film)];
  const doneHere = D.done.filter((d) => d.id === j.id).length;
  const inRoll = (D.runs[D.k] || j.expect).length;
  $('#d-roll').textContent = [rollName(j.roll), r ? day(r.loaded) : ''].filter(Boolean).join(' · ');
  $('#d-film').innerHTML = `${f && !f.custom ? LIKE() : ''}${esc(filmTitle(f) + jobPaper(j))}`;
  $('#d-sub').textContent = D.jobs.length > 1 ? t('dev.subRolls', { a: Math.min(doneHere + 1, inRoll), b: inRoll, c: D.k + 1, d: D.jobs.length }) : t('dev.sub', { a: Math.min(doneHere + 1, inRoll), b: inRoll });
  $('#d-done').textContent = `${D.done.length}/${D.total}`;
  $('#d-jobs').textContent = D.jobsN;

  const pend = pending();
  // develop.py names a frame by its path on the card; the roll's frames may be read from the kept copy
  const byPath = Object.fromEntries((r ? r.frames : []).flatMap((fr) => [[fr.cr2, fr], [fr.card || fr.cr2, fr]]));
  const now = pend.slice(0, D.jobsN);
  D.now = now;
  const no = (p) => String((byPath[p] || {}).no || '?');
  // only what changed is drawn again: a whole new screen per event restarts every animation on it
  const nowKey = now.join('|');
  if (D.nowKey !== nowKey) {
    D.nowKey = nowKey;
    $('#d-what').textContent = now.length ? tn('dev.what', now.length, { list: now.map(no).join(', ') }) : t('dev.drying');
  }

  // the line: a peg for every print, filled as they come
  const cl = $('#clothes');
  while (cl.children.length > D.total) cl.lastElementChild.remove();
  while (cl.children.length < D.total) cl.insertAdjacentHTML('beforeend', `<div class="print-slot"><i class="peg"></i><div class="p"></div><span class="n">${cl.children.length + 1}</span></div>`);
  D.done.forEach((d, i) => {
    const el = cl.children[i];
    if (!el || el.dataset.key === d.jpg) return;
    el.outerHTML = `<div class="print-slot done ${d.ok ? '' : 'fail'}" data-key="${esc(d.jpg)}"><i class="peg"></i><div class="p">${d.ok ? thumbImg(d.jpg) : ''}</div><span class="n">${d.no}</span></div>`;
  });
  if (D.shownDone !== D.done.length) {
    D.shownDone = D.done.length;
    const lastDone = cl.children[Math.max(0, D.done.length - 1)];
    if (lastDone) lastDone.scrollIntoView({ inline: 'center', block: 'nearest', behavior: 'smooth' });
  }

  const last = [...D.done].reverse().find((d) => d.ok);
  // the tray: the frames in the developer as paper prints, the newest on top, each coming up as it develops;
  // with none in it (between rolls) the last print, finished
  const pr = $('#print');
  D.inAt = D.inAt || {};
  const inTray = now.length ? now : (last ? [last.jpg] : []);
  for (const el of [...pr.children]) if (!inTray.includes(el.dataset.key)) el.remove();
  inTray.forEach((p, i) => {
    let el = [...pr.children].find((c) => c.dataset.key === p);
    if (!el) {
      if (now.length && !D.inAt[p]) D.inAt[p] = Date.now();
      pr.insertAdjacentHTML('beforeend', `<div class="print" data-key="${esc(p)}"><div class="pic">${thumbImg((byPath[p] || {}).cr2 || p)}</div></div>`);
      el = pr.lastElementChild;
      if (now.length) comeUp(el, D.inAt[p]);
      else el.style.setProperty('--p', 1);
    }
    el.dataset.pos = inTray.length - 1 - i;   // 0: on top
    el.style.zIndex = i + 1;
  });
  pr.dataset.n = inTray.length;
  const run = $('#d-dial .run');
  if (run) run.setAttribute('stroke-dasharray', `${D.total ? ((D.done.length / D.total) * 100).toFixed(2) : 0} 100`);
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
function tick(now) {
  const D = S.dev;
  if (!D || S.screen !== 'darkroom') return;
  D.raf = requestAnimationFrame(tick);
  const dt = Math.min(0.1, Math.max(0, (now - (D.tPrev || now)) / 1000));
  D.tPrev = now;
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
  // the scale is a layer of its own, turned by the compositor; only the window over it is drawn again
  if (Math.abs(D.shown - (D.drawn.secs ?? -1)) > 0.002) {
    D.drawn.secs = D.shown;
    setDial($('#d-dial'), D.shown);
  }
  const left = D.total - D.done.length;
  const jobs = D.jobsN;
  // before the first print the clock runs down the first batch, but never below the batches still to start
  const est = Math.max((Math.ceil(left / jobs) - 1) * avg, (left / jobs) * avg - (D.secs.length ? 0 : (Date.now() - D.tFrame) / 1000));
  const txt = left ? '~' + clock(est) : '0:00';
  if (D.drawn.left !== txt) { D.drawn.left = txt; $('#d-left').textContent = txt; }
}

// ------------------------------------------------------------------ the lamp on

function litScreen() {
  S.screen = 'lit';
  document.body.classList.remove('safelight');
  setTop();
  const D = S.dev;
  const ok = D.done.filter((d) => d.ok).sort((a, b) => a.roll - b.roll || a.no - b.no);
  const bad = D.done.filter((d) => !d.ok);
  const byRoll = [];
  for (const j of D.jobs) {
    const prints = ok.filter((d) => d.id === j.id);
    if (prints.length) byRoll.push({ j, prints });
  }
  // the folder the roll's prints went to, or the roll's when they are in several (replaced where each was)
  const where = (b) => { const dirs = new Set(b.prints.map((d) => dirOf(d.jpg))); return dirs.size === 1 ? [...dirs][0] : b.j.dir; };
  let cur = 0;
  const secs = ((D.t1 || Date.now()) - D.t0) / 1000;
  // each print's size as develop.py made it (its frame event), in pixels
  const size = (d) => (d.w && d.h ? `${d.w} × ${d.h}` : '');
  // the next new roll (none of its frames developed: a roll developed before had its frames left out on purpose),
  // other than the ones just developed
  const doneRolls = new Set(D.jobs.map((j) => j.id));
  const next = rolls().find((r) => !doneRolls.has(rid(r)) && canDevelop(r) && untouched(r) && undeveloped(r).length);
  function draw() {
    const b = byRoll[cur];
    const r = b && rollById(b.j.id), f = b && S.films[b.j.as || (r && r.film)];
    const main = b ? `<div class="kicker">${esc([rollName(b.j.roll), f ? likeFilm(f) + jobPaper(b.j) : ''].filter(Boolean).join(' · '))}</div>
        <h1>${esc(tn('lit.title', b.prints.length, { time: duration(secs) }))}</h1>
        ${byRoll.length > 1 ? `<div class="tabs">${byRoll.map((x, i) => `<button data-tab="${i}" class="${i === cur ? 'on' : ''}">${esc(rollName(x.j.roll))}</button>`).join('')}</div>` : ''}
        <div class="lit-line"><div class="lit-rope"></div><div class="lit-prints">${b.prints.map((d, i) => `<figure class="lprint" style="--r:${[-2, 1.5, -1, 2, -1.5][i % 5]}deg" data-jpg="${esc(d.jpg)}" title="${t('lit.openPrint')}">
          <i class="peg"></i>${thumbImg(d.jpg)}<figcaption>${esc([base(d.jpg), size(d)].filter(Boolean).join(' · '))}</figcaption></figure>`).join('')}</div></div>`
      : `<div class="kicker">${D.stopped ? t('lit.stopped') : t('lit.nothing')}</div><h1>${D.stopped ? t('lit.stoppedEarly') : t('lit.noNew')}</h1>${D.stopped ? '' : `<p class="muted">${t('lit.already')}</p>`}`;
    const fails = bad.length ? `<div class="lit-fail">${ico('alert')}<span>${esc(tn('lit.failed', bad.length, { list: bad.map((d) => d.no).join(', ') }))}${D.errors.length ? ` <span class="mono small">${esc(lastLine(D.errors[D.errors.length - 1]))}</span>` : ''}</span>
      <button class="btn ghost small" data-retry>${t('lit.retry')}</button></div>` : '';
    const stopNote = D.stopped && b && D.total > D.done.length ? `<div class="lit-fail soft">${ico('info')}<span>${esc(tn(D.stopped === 'finish' ? 'lit.finishedNote' : 'lit.stoppedNote', D.total - D.done.length))}</span></div>` : '';
    const sheetPath = b && D.sheets[b.j.id];
    const aside = b ? `<div class="contact">
        <div class="contact-hdr">${esc(t('lit.sheet', { nn: nn3(b.j.roll), film: (f ? likeFilm(f, f.name) + jobPaper(b.j) : '').toUpperCase(), k: b.prints.length, m: r ? r.exposures : '?', date: r ? day(r.loaded, { year: true }) : '' }))}</div>
        <div class="contact-grid">${b.prints.map((d) => `<img src="${S.thumbs[d.jpg] || ''}" data-thumb="${esc(d.jpg)}" data-jpg="${esc(d.jpg)}" alt="" title="${esc(base(d.jpg))}">`).join('')}</div>
        <div class="small muted">${sheetPath ? t('lit.sheetSaved') : D.contactAsked ? (D.sheetErrors.length ? t('lit.sheetFailed') : D.stopped ? t('lit.sheetLater') : t('lit.sheetNotSaved')) : t('lit.sheetOff')}</div></div>
      <div class="lit-where">${t('lit.where')}<br><span class="mono">${esc(tilde(where(b)))}</span></div>
      <button class="btn ghost wide" data-open="${esc(where(b))}">${t('openFolder')}</button>
      ${sheetPath ? `<button class="btn ghost wide" data-open="${esc(sheetPath)}">${t('lit.openSheet')}</button>` : ''}` : '';
    app.innerHTML = `<section class="screen lit">
      <main class="lit-main">${main}<div class="lit-bottom">${stopNote}${fails}</div></main>
      <aside class="lit-side">${aside}
        <button class="btn primary wide" id="more">${next ? esc(t('lit.next', { nn: nn3(next.number), film: origFilm(next) ? likeFilm(origFilm(next), origFilm(next).name) : next.film })) : t('lit.more')}</button></aside>
    </section>`;
  }
  D.contactAsked = !!S.settings.contactSheet;
  draw();
  app.querySelector('.lit').parentElement.onclick = async (e) => {
    const o = e.target.closest('[data-open]');
    if (o) return window.dr.openPath(o.dataset.open);
    const im = e.target.closest('[data-jpg]');
    if (im) return window.dr.openPath(im.dataset.jpg);
    const tb = e.target.closest('[data-tab]');
    if (tb) { cur = +tb.dataset.tab; draw(); return; }
    if (e.target.closest('[data-retry]')) {
      // the frames that failed, chosen again and developed
      await rescan();
      S.sel = {};
      for (const d of bad) {
        const r = rollById(d.id);
        const fr = r && r.frames.find((x) => x.cr2 === d.cr2 || x.card === d.cr2 || (d.jpg && x.jpg === d.jpg));
        if (fr) selOf(r).add(fr.name);
      }
      // developed again, as they were asked: a new version goes on into the folder just made
      for (const r of rolls()) syncRedo(r);
      S.again = D.again;
      S.dev = null;
      startDeveloping();
      return;
    }
    if (e.target.closest('#more')) {
      S.dev = null;
      await rescan();
      if (next && rollById(rid(next))) { S.cur = null; S.cur = rid(next); S.focus = null; ensureFocus(); if (followsCur()) autoSelection(); }
      enlargerScreen();
    }
  };
}

// ------------------------------------------------------------------ the picture on the easel, over the whole window
//
// One click on it (or Enter) opens it large inside Enlarger: its print when it has one as the film and on the paper
// chosen and at its exposure (viewOf), else its preview. What the easel shows stands there at once. A print's place is
// taken by the file itself, decoded off the page's thread, so it is sharp at any zoom; a preview is made again, large
// (gui_api.PREVIEW_LARGE_W). A print can be opened from there in the system's own program.

const VIEW_ZOOM = 3, VIEW_MAX = 10;      // a double click, and the most the wheel gives: as on the phone (print_viewer.dart)

// what a frame opens as: 'print', 'preview', or '' when it has neither (a film this version does not know). A print does
// not say its exposure. A correction of the frame's own is used up as it is developed, so one there now came after the
// print; the whole roll's stays after developing and says nothing
function viewOf(r, fr) {
  if (!r.rawless && rollFilm(r) && fr.state === 'ok' && (frameEv(r, fr.name) || !(r.prints ? fr.mine : fr.developed))) return 'preview';
  return fr.developed ? 'print' : '';
}
// the film and the paper it is shown as; a roll with only its prints says only its film
function viewAs(r, fr) {
  if (r.rawless) return rollLike(r);
  const p = paperOf(r, fr.name);
  return [likeFilm(rollFilm(r)), p ? t('st.onPaper', { paper: p.name }) : ''].filter(Boolean).join(' ');
}
const viewOpen = () => !!$('#modal-root .view');
let viewFrom = null;                    // what had the focus before it opened, and has it again after: closeView

function pictureView(r, fr, from = document.activeElement) {
  viewFrom = from;
  const print = viewOf(r, fr) === 'print', can = canDevelop(r);
  const look = frameLook(r, fr.name), small = can ? pvKeyOf(r, fr) : '', big = print ? '' : `${pvName(r, look)}#large`, bigKey = big && pvKey(fr.cr2, totalEv(r, fr.name), big);
  const size = r.rawless ? S.jpgSize[fr.jpg] : S.frameSize[fr.cr2], thumb = imgPath(r, fr);
  const title = [t(print ? 'view.print' : 'view.preview'), viewAs(r, fr)].filter(Boolean).join(' · ');
  const m = modal(`<div class="dlg-head"><div><div class="kicker">${esc([rollName(r.number), t('frame.no', { no: fr.no })].join(' · '))}</div><h2>${esc(title)}</h2></div>
      <div class="view-side">${S.pv[bigKey] ? '' : `<span class="view-wait" role="status"><i class="pv-spin"></i>${t(print ? 'view.waitPrint' : 'view.wait')}</span>`}
        ${print ? `<button class="btn ghost small" data-outside title="${esc(base(fr.jpg))}">${t('view.outside')}</button>` : ''}
        <button class="x" data-x aria-label="${t('close')}" title="${t('close')}">${ico('x')}</button></div></div>
    <div class="view-stage"><div class="view-ground" data-x></div>
      <div class="view-pic ${print || S.pv[small] || S.pv[bigKey] ? '' : 'waiting'}" style="--r:${size ? size[0] / size[1] : 1.5}">
        <img class="small" data-pv="${esc(small)}" data-thumb="${esc(thumb)}" src="${S.pv[small] || S.pvLast[fr.cr2] || S.thumbs[thumb] || ''}" alt="" draggable="false">
        <img class="big" data-pv="${esc(bigKey)}" ${S.pv[bigKey] ? `src="${S.pv[bigKey]}"` : ''} alt="" draggable="false"><i class="pv-spin"></i></div></div>`, 'view');
  const dlg = $('.dlg', m.root), stage = $('.view-stage', dlg), box = $('.view-pic', dlg), smallIm = $('.small', dlg), bigIm = $('.big', dlg);
  onlyFirstClick();
  dlg.setAttribute('aria-label', title);
  dlg.tabIndex = -1;
  dlg.focus({ preventScroll: true });

  // z: how many times the size that fits; x, y: how far its middle is from the stage's
  let z = 1, x = 0, y = 0;
  const place = (ease = false) => {
    const over = (a, b) => Math.max(0, (a * z - b) / 2), ox = over(box.offsetWidth, stage.clientWidth), oy = over(box.offsetHeight, stage.clientHeight);
    x = Math.max(-ox, Math.min(ox, x));
    y = Math.max(-oy, Math.min(oy, y));
    box.classList.toggle('ease', ease);
    box.classList.toggle('zoomed', z > 1.01);
    box.style.transform = z > 1.001 ? `translate(${x}px, ${y}px) scale(${z})` : '';
  };
  const zoomTo = (to, e, ease) => {        // the point under the pointer stays under it
    const s = stage.getBoundingClientRect(), px = e.clientX - s.left - s.width / 2, py = e.clientY - s.top - s.height / 2, k = to / z;
    x = px - (px - x) * k;
    y = py - (py - y) * k;
    z = to;
    place(ease);
  };
  stage.addEventListener('wheel', (e) => {
    e.preventDefault();
    zoomTo(Math.max(1, Math.min(VIEW_MAX, z * 1.2 ** (-e.deltaY / 100))), e, false);
  }, { passive: false });
  box.ondblclick = (e) => zoomTo(z > 1.01 ? 1 : VIEW_ZOOM, e, true);
  box.onpointerdown = (e) => {
    if (e.button || z <= 1.01) return;
    const from = [e.clientX - x, e.clientY - y];
    box.setPointerCapture(e.pointerId);    // let go over the ground it does not close
    box.classList.add('held');
    box.onpointermove = (v) => { x = v.clientX - from[0]; y = v.clientY - from[1]; place(); };
    box.onpointerup = box.onpointercancel = () => { box.onpointermove = null; box.classList.remove('held'); };
  };
  new ResizeObserver(() => { if (stage.isConnected) place(); }).observe(stage);

  // the shape is the frame's; a print has its film border as well
  const shape = (im) => { box.style.setProperty('--r', im.naturalWidth / im.naturalHeight); place(); };
  const waited = () => { const w = $('.view-wait', dlg); if (w) w.remove(); };
  const sharp = () => { dlg.classList.add('sharp'); waited(); };
  if (!size) smallIm.onload = () => { if (!dlg.classList.contains('sharp')) shape(smallIm); };
  if (print) {
    // the time: a print developed again in its place is another picture under the same name
    bigIm.src = `${pic(fr.jpg)}?${Date.now()}`;
    bigIm.decode().then(() => { shape(bigIm); sharp(); }, () => { waited(); if (dlg.isConnected) toast(t('view.noPrint'), 6000); });
  } else {
    bigIm.onload = sharp;
    pvOnlyShown.add(bigKey);
    const g = pvGroup(r, fr, look);
    const ask = [...(S.pv[small] ? [] : [g]), ...(S.pv[bigKey] ? [] : [{ ...g, key: big, large: true }])];
    clearTimeout(pvTimer);
    if (ask.length) Promise.resolve(window.dr.preview(ask)).then(waited, waited);
  }

  m.root.addEventListener('click', (e) => {
    if (e.target.closest('[data-outside]')) window.dr.openPath(fr.jpg);
    else if (e.target.closest('[data-x]')) { onlyFirstClick(); closeView(); }
  });
  m.root.addEventListener('keydown', (e) => {      // Tab stays among its buttons: the window under it is not seen
    if (e.key !== 'Tab') return;
    const bs = $$('button', dlg), i = bs.indexOf(document.activeElement);
    bs[(i + (e.shiftKey ? -1 : 1) + bs.length) % bs.length].focus();
    e.preventDefault();
  });
}

function closeView() {
  $('#modal-root').innerHTML = '';
  requestPreviews();
  // the easel may have been drawn again meanwhile
  const el = viewFrom.matches('.easel .sheet') ? $('.easel .sheet[data-act="view"]') : viewFrom;
  if (el) el.focus({ preventScroll: true });
}

// the click that opened or closed the picture may be the first of a double click, made by habit: the rest of it does
// nothing to what is under the pointer now. The next click by itself ends this
function onlyFirstClick() {
  const each = (f) => ['click', 'dblclick'].forEach((k) => window[f](k, stop, true));
  const stop = (e) => { if (e.detail > 1) e.stopPropagation(); else each('removeEventListener'); };
  each('addEventListener');
}

// ------------------------------------------------------------------ the clicks

function bindCommon() {
  app.oncontextmenu = contextMenu;
  app.oninput = (e) => {
    const k = e.target.dataset && e.target.dataset.set;
    if (k !== 'quality') return;
    S.settings.quality = +e.target.value;
    const v = $('#q-val');
    if (v) v.textContent = S.settings.quality;
    clearTimeout(app.qT);
    app.qT = setTimeout(saveSettings, 300);
  };
  app.onkeydown = (e) => {
    // the rows of rolls are buttons for the keyboard as well
    if ((e.key === 'Enter' || e.key === ' ') && e.target.classList && e.target.classList.contains('roll-row')) {
      e.preventDefault();
      setCur(e.target.dataset.roll);
    }
    // and so is the picture on the easel (a key held down does not open it again as it closes)
    if ((e.key === 'Enter' || e.key === ' ') && e.target.dataset && e.target.dataset.act === 'view') {
      e.preventDefault();
      if (!e.repeat) pictureView(curRoll(), focusFrame(curRoll()));
    }
  };
  app.onclick = async (e) => {
    const b = e.target.closest('[data-act]');
    if (!b || b.disabled) return;
    const act = b.dataset.act;
    const r = curRoll();
    switch (act) {
      case 'pick-folder': {
        if (S.busy) { toast(t('busy.source')); break; }
        const p = await window.dr.pickFolder(t('pick.source'), S.src && S.src.path ? S.src.path : '/media');
        if (p) openSrc({ kind: 'folder', path: p });
        break;
      }
      case 'open-computer': openSrc({ kind: 'computer' }); break;
      case 'open-src': {
        const it = S.srcItems && S.srcItems[+b.dataset.i];
        if (it) openSrc(it.src);
        break;
      }
      case 'cam-diag': cameraDiag(); break;
      case 'filter': S.filter = b.dataset.v; drawNav(); break;
      case 'where': S.where = b.dataset.v; drawNav(); break;
      case 'select-all':
        for (const x of rolls()) if (canDevelop(x)) S.sel[rid(x)] = new Set((S.redo.has(rid(x)) ? usable(x) : undeveloped(x)).map((f) => f.name));
        drawNav(); drawMain(); drawExpose();
        break;
      case 'select-none':
        S.sel = {}; S.redo = new Set();
        drawNav(); drawMain(); drawExpose();
        break;
      case 'cur-roll': {
        if (e.target.closest('.tick, .act-chip')) break;
        setCur(b.dataset.roll);
        break;
      }
      case 'toggle-roll': {
        const x = rollById(b.closest('.roll-row').dataset.roll);
        if (!x) break;
        const s = selOf(x);
        if (S.redo.has(rid(x)) && s.size) { S.redo.delete(rid(x)); S.sel[rid(x)] = new Set(); redrawChoice(x); break; }
        S.sel[rid(x)] = s.size === usable(x).length ? new Set() : new Set(usable(x).map((f) => f.name));
        syncRedo(x);
        redrawChoice(x);
        break;
      }
      case 'rewind-roll': {
        const x = rollById(b.closest('.roll-row').dataset.roll);
        if (x) rewindModal(x);
        break;
      }
      case 'load-roll': loadRollDlg(+b.dataset.i); break;
      case 'focus-frame':
        if (e.target.closest('.tick-hit')) break;
        if (r && !pickFrame(r, b.dataset.name, e)) setFocus({ roll: rid(r), name: b.dataset.name });
        break;
      case 'view': if (r && focusFrame(r) && !menuShut) pictureView(r, focusFrame(r)); break;
      case 'toggle-frame': if (r) toggleFrame(r, b.closest('.sf').dataset.name); break;
      case 'sel-frames': {
        if (!r) break;
        const v = b.dataset.v;
        S.sel[rid(r)] = new Set(v === 'none' ? [] : (v === 'new' ? undeveloped(r) : usable(r)).map((f) => f.name));
        syncRedo(r);
        redrawChoice(r);
        break;
      }
      case 'thumb-size':
        S.thumbSize = b.dataset.v;
        localStorage.setItem('thumbSize', S.thumbSize);
        drawMain();
        break;
      case 'again': S.again = b.dataset.v; drawExpose(); break;
      case 'ev': if (r && S.focus) nudgeEv(r, S.focus.name, +b.dataset.d); break;
      case 'ev-reset': if (r && S.focus) { setFrameEv(r, S.focus.name, 0); afterEv(r, [S.focus.name]); } break;
      case 'roll-ev-open': S.ui.rollEv = !S.ui.rollEv; drawPaper(); break;
      case 'quality-open': S.ui.quality = !S.ui.quality; drawPaper(); break;
      case 'roll-ev': case 'roll-ev-reset': {
        if (!canDevelop(r)) break;
        const v = act === 'roll-ev-reset' ? 0 : snap(rollEv(r) + +b.dataset.d);
        if (v) S.rollEv[rid(r)] = v; else delete S.rollEv[rid(r)];
        drawPaper();
        afterEv(r, r.frames.filter((f) => frameEv(r, f.name)).map((f) => f.name));
        break;
      }
      case 'film': if (r) filmPicker(r); break;
      case 'look-mode': case 'look-open': case 'look-opt': case 'look-all': case 'look-undo': lookAction(act, b.dataset.v); break;
      case 'pick-out': pickOut(); break;
      case 'half': S.settings.half = b.dataset.v === '1'; saveSettings(); drawPaper(); drawEaselCap(); break;
      case 'speed': S.settings.speed = b.dataset.v; saveSettings(); drawPaper(); break;
      case 'extra': {
        const k = b.dataset.k, dated = k === 'date' && canDevelop(r), seen = dated ? framesInView(r, 'img[data-pv]') : [];
        S.settings[k] = !S.settings[k];
        saveSettings();
        drawPaper();
        drawEaselCap();
        if (dated) {                                             // the previews with the date, or without it
          pvAgain = new Set(seen.map((f) => pvKeyOf(r, f)));
          afterEv(r, r.frames.map((f) => f.name));
        }
        break;
      }
      case 'expose': startDeveloping(); break;
      case 'keep-roll': if (r) keepRoll(r); break;
      case 'open-folder': if (r) window.dr.openPath(printsDir(r)); break;
      case 'unload': if (r) unloadRoll(r); break;
      case 'delete':
        if (!r) break;
        if (r.on_card) deleteModal(r); else computerDeleteModal(r);
        break;
      case 'roll-more': {
        if (!r) break;
        if ($('#ctx')) { closeMenu(); break; }
        const box = b.getBoundingClientRect();
        showMenu(rollMenu(r), box.right, box.bottom + 6, { alignRight: true });
        break;
      }
    }
  };
}

// the keyboard: ←/→ the frames of the roll, ↑/↓ the rolls, + and − the frame's exposure, 0 back to none, Space
// chooses the frame (on the picture with the focus it opens it large, as Enter does); Esc closes what is open, and
// leaves the source chooser for the source open. The filters' and the papers' keys come before these (looks_ui.js)
document.addEventListener('keydown', (e) => {
  if (e.key === 'Escape') {
    if ($('#ctx')) { closeMenu(); return; }
    if (viewOpen()) { closeView(); return; }
    if ($('#modal-root').innerHTML) { $('#modal-root').innerHTML = ''; requestPreviews(); return; }
    if (S.screen === 'source') { leaveSource(); return; }
  }
  if ($('#ctx')) {
    if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
      const bs = $$('#ctx button:not([aria-disabled])'), i = bs.indexOf(document.activeElement);
      const n = bs[(i + (e.key === 'ArrowDown' ? 1 : -1) + bs.length) % bs.length];
      if (n) n.focus();
      e.preventDefault();
    }
    return;
  }
  if (S.screen !== 'enlarger' || $('#modal-root').innerHTML || e.ctrlKey || e.altKey || e.metaKey) return;
  if (e.target.closest && e.target.closest('input, textarea, select')) return;
  const r = curRoll();
  if (!r) return;
  if (e.key === 'ArrowUp' || e.key === 'ArrowDown') {
    const list = shownRolls(), i = list.findIndex((x) => rid(x) === rid(r));
    const n = list[i + (e.key === 'ArrowUp' ? -1 : 1)];
    if (n) setCur(rid(n));
  } else if (!S.focus) return;
  else if (e.key === 'ArrowLeft' || e.key === 'ArrowRight') {
    const u = viewable(r), i = u.findIndex((f) => f.name === S.focus.name);
    const n = u[i + (e.key === 'ArrowLeft' ? -1 : 1)];
    if (n) setFocus({ roll: rid(r), name: n.name }, true);
  } else if (e.key === '+' || e.key === '=' || e.code === 'NumpadAdd') nudgeEv(r, S.focus.name, 1 / 3);
  else if (e.key === '-' || e.key === '−' || e.code === 'NumpadSubtract') nudgeEv(r, S.focus.name, -1 / 3);
  else if (e.key === '0' || e.code === 'Numpad0') { if (canDevelop(r)) { setFrameEv(r, S.focus.name, 0); afterEv(r, [S.focus.name]); } }
  else if (e.key === ' ') {
    if (e.target.closest && e.target.closest('button, [role="button"]:not(.sf)')) return;
    toggleFrame(r, S.focus.name);
  } else return;
  e.preventDefault();
});

(async function init() {
  S.env = await window.dr.env();
  S.settings = S.env.settings;
  if (!SPEEDS.includes(S.settings.speed)) S.settings.speed = 'medium';
  S.looks = readLooks(localStorage.getItem('looks'));
  applyLang();
  connectScreen();
  if (has('speedInfo')) window.dr.speedInfo().then((x) => { if (!x || x.error) return; S.speedInfo = x; if (S.screen === 'enlarger') drawPaper(); }).catch(() => {});
  if (has('onUpdate')) window.dr.onUpdate(onUpdateEvent);
  if (has('onCameraSync')) window.dr.onCameraSync(onCameraSync);
  // the main process checks when the window opens and says so (onUpdate 'available'); before it, the page asks
  if (!has('onUpdate') && S.settings.updates !== false) checkUpdate(false);
  if (S.env.card) openSrc({ kind: 'folder', path: S.env.card });
  startPolling();
})();
