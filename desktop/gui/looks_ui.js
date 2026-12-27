// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The choice of a filter and a paper (looks.js) in the right column, in the order they work: the filter, the film, the
// paper, one low row each; over them the switch "Whole roll | Frame by frame" and whom the choice is for. The filter and
// the paper have a list that drops under their row: what the pointer is over shows on the easel at once, without being
// chosen. This is the only place with filters: elsewhere a frame is only shown through its own.
//
// Loaded before app.js, whose S, rolls and previews it uses once the window is drawn.
'use strict';

const lookUi = {
  open: null,                // the list that is down: { field: 'filter' | 'paper', frame: the one on the easel, back: what Esc returns }
  hover: null,               // { value } of the list's line under the pointer
  at: '',                    // where the pointer was last
};

// ------------------------------------------------------------------ the filters and their sleeves

// the sleeve's cardboard and its ink, by the filter's key; S.filters (core/data/filters.json) says which there are
const FILTER_COLORS = {
  8: ['#E5BE22', '#17100F'], 15: ['#DD9A14', '#17100F'], 21: ['#DA6C18', '#17100F'], 25: ['#AC2A22', '#FBF4EA'],
  11: ['#93AC2E', '#17100F'], 58: ['#1D6540', '#FBF4EA'], 47: ['#2B4C9C', '#FBF4EA'], collodion: ['#58536C', '#FBF4EA'],
};
const NO_FILTER_COLORS = ['#E4DED2', '#17100F'];
const filterBy = (key) => S.filters.find((f) => f.key === key) || null;
// a filter is called by its colour and number; one without a number is a process of its own: "like wet collodion"
const isGlass = (f) => /^\d+$/.test(f.key);
// the word in the page's language; in English it is the data's own
const filterWord = (f) => { const k = 'filter.name.' + f.key; return t(k) === k ? f.name : t(k); };
const filterName = (key) => { const f = filterBy(key); return !f ? t('filter.none') : isGlass(f) ? `${filterWord(f)} ${key}` : t('filter.like', { name: filterWord(f) }); };
const filterSaid = (key) => { const f = filterBy(key); return f && isGlass(f) ? t('filter.full', { name: filterWord(f) }) : filterName(key); };
const filterSays = (key) => { const k = 'filter.says.' + (key || 'none'); return t(k) === k ? '' : t(k); };

// the sleeve of a filter, of the family of the film's box and the paper's package: cardboard in the filter's colour, the
// gelatin sheet (for the collodion a glass plate) standing out of its top, and in a round window the frame, img, through it.
// '': an empty sleeve. small: in a row, where the small print would not be read and the number and the window grow
function filterBox(key, img, { small = false } = {}) {
  const f = filterBy(key), glass = f && isGlass(f), [c, ink] = (f && FILTER_COLORS[key]) || NO_FILTER_COLORS;
  const words = (f ? filterWord(f) : t('filter.none')).toUpperCase().split(' ');
  const name = glass ? words.join(' ') : words[0], big = glass ? key : words.slice(1).join(' ');
  const size = (text, most, w) => Math.min(most, 84 / (Math.max(1, text.length) * w)).toFixed(1);
  return `<span class="flt ${small ? 'small' : ''} ${f ? glass ? '' : 'plate' : 'empty'}" style="--fc:${c};--fi:${ink};--l1:${size(name, 13, .52)}cqw;--no:${size(big, 25, .54)}cqw;--row:${size(big, 36, .6)}cqw" aria-hidden="true">
    ${f ? '<span class="gel"></span>' : ''}<span class="face">${f ? '<span class="notch"></span>' : ''}<span class="mk">${f ? esc(t(glass ? 'filter.sleeve' : 'like.above')) : ''}</span>
    ${f && f.factor > 1 ? `<span class="chip">${num(f.factor, f.factor % 1 ? 1 : 0)}×</span>` : ''}<span class="l1">${esc(name)}</span><span class="no">${esc(big)}</span>
    <span class="win">${img}<i></i></span><span class="band">${esc(t('filter.forBw'))}</span></span><span class="edge"></span></span>`;
}

// ------------------------------------------------------------------ whom the choice is for, and what it is

const focusName = (r) => (focusFrame(r) || usable(r)[0] || {}).name;
const frameNo = (r, name) => (r.frames.find((f) => f.name === name) || {}).no;
// the lines of the list, in their order; '' is no filter, and the film's usual paper
const lookValues = (r, field) => (field === 'filter' ? ['', ...filtersFor(rollFilm(r)).map((f) => f.key)] : papersFor(rollFilm(r)).map(otherPaper));
// the choice now on the frames it is for; null when theirs differ
function lookNow(r, field) {
  const c = looks(r), names = c.mode === 'roll' ? [focusName(r)] : lookTargets(c, focusName(r));
  const all = new Set(names.map((n) => frameLook(r, n)[field]));
  return all.size === 1 ? [...all][0] : null;
}
// "One choice for all 13 frames", "Frame 4 only", "For 3 selected frames"
function lookScope(r) {
  const c = looks(r);
  if (c.mode === 'roll') return tn('look.all', usable(r).length);
  return c.group.size ? tn('look.group', c.group.size) : t('look.one', { no: frameNo(r, focusName(r)) });
}
const sayLook = (text) => { $('#live').textContent = text; };
const paperNamed = (r, key) => (papersFor(rollFilm(r)).find((p) => otherPaper(p) === key) || {}).name || '';

// ------------------------------------------------------------------ a choice made

// how the roll is now, for going back: its choice and its ticks
const looksAsNow = (r) => { const c = looks(r); return { roll: { ...c.roll }, own: { ...c.own }, sel: new Set(selOf(r)) }; };

// change() the roll's choice, then all that hangs on it: the prints there are, the ticks, what is shown. ticks: the
// frames ticked before, when the change is a return
function changeLooks(r, change, ticks = null) {
  const c = looks(r), names = usable(r).map((f) => f.name), key = (n) => devKey('', frameLook(r, n));
  const before = names.map(key);
  change(c);
  c.at = Date.now();
  lookUi.hover = null;
  const changed = names.filter((n, i) => key(n) !== before[i]);
  if (changed.length) {
    afterLooks(r, changed, ticks);
    c.out = undeveloped(r).map((f) => f.name).filter((n) => !selOf(r).has(n));      // for the next opening (autoSelection)
  }
  saveLooks();
  redrawChoice(r);
  const head = $('.roll-head');
  if (head) head.innerHTML = rollHead(r);
  easelThrough(r);
  drawLooks();
}
function afterLooks(r, changed, ticks) {
  if (!ticks && changed.length === usable(r).length) { afterDevAs(r); return; }
  showPrints(r);
  const s = selOf(r);
  for (const fr of usable(r).filter((f) => changed.includes(f.name))) {
    // a frame with no print of its new look is to be developed; one that has it is done with
    if (ticks ? ticks.has(fr.name) : !fr.developed) s.add(fr.name);
    else if (ticks || !S.redo.has(rid(r))) s.delete(fr.name);
  }
  syncRedo(r);
}
function chooseLook(r, field, value) {
  const names = lookTargets(looks(r), focusName(r));
  changeLooks(r, (c) => setLook(c, field, value, names));
  sayLook(`${lookScope(r)}: ${field === 'filter' ? filterSaid(value) : `${t('like.above')} ${paperNamed(r, value)}`}`);
}

// ------------------------------------------------------------------ the easel and the previews

// what the easel shows the frame through: its own look, or with the line the pointer is over
const easelLook = (r, fr) => (lookUi.open && lookUi.hover ? lookFor(r, { ...frameLook(r, fr.name), [lookUi.open.field]: lookUi.hover.value }) : frameLook(r, fr.name));
// the picture on the easel through its look now, in the same place: the one before stays until the new one is there
function easelThrough(r) {
  const fr = focusFrame(r), sheet = $('.easel .sheet'), img = sheet && $('img[data-pv]', sheet);
  if (!fr || !img) return;
  const k = pvKeyOf(r, fr, easelLook(r, fr)), u = S.pv[k];
  img.dataset.pv = k;
  if (u) img.src = u;
  if (u && !lookUi.hover) S.pvLast[fr.cr2] = u;
  sheet.classList.toggle('waiting', !u);
  requestPreviews(u ? undefined : 0);
}
function hoverLook(value) {
  const r = curRoll(), was = lookUi.hover && lookUi.hover.value;
  if (!r || was === value) return;
  lookUi.hover = value === null ? null : { value };
  easelThrough(r);
}
// with a list down, the previews made before they are asked for: [frame, look], the frame on the easel through every line,
// the nearest first; frame by frame the frames beside it too, as they are and one line on
function looksAhead(r) {
  const o = lookUi.open, fr = focusFrame(r);
  if (!o || !fr) return [];
  const all = lookValues(r, o.field);
  const near = (f, most) => {
    const l = frameLook(r, f.name), i = all.indexOf(l[o.field]);
    return all.map((v, j) => [Math.abs(j - i) - (j > i ? 0.5 : 0), v]).filter(([d]) => d <= most).sort((a, b) => a[0] - b[0])
      .map(([, v]) => [f, lookFor(r, { ...l, [o.field]: v })]);
  };
  const u = usable(r), i = u.indexOf(fr), beside = looks(r).mode === 'frame' && S.src.kind !== 'camera' ? [u[i + 1], u[i - 1]].filter(Boolean) : [];
  return [...near(fr, Infinity), ...beside.flatMap((f) => near(f, 1))];
}

// ------------------------------------------------------------------ the rows

const LOOK_KEYS = { filter: 'F', paper: 'P' };
const lookRow = (field, thumb, over, name, open) => `<button class="pp-card look-row" data-act="look-open" data-v="${field}" aria-haspopup="listbox" aria-expanded="${open}" aria-keyshortcuts="${LOOK_KEYS[field]}" title="${esc(`${t('look.' + field)} · ${LOOK_KEYS[field]}`)}">
  <span class="look-thumb">${thumb}</span><span>${over}<b>${esc(name)}</b></span><span class="look-chev" aria-hidden="true">▾</span></button>`;
const filmRow = (r, film, whole) => `<button class="pp-card look-row look-film" data-act="film"><span class="look-thumb"><span class="look-flap" aria-hidden="true">${film ? filmBox(film, { still: true }) : ''}</span></span>
  <span><small>${t('paper.film')}</small><b>${esc(film ? likeFilm(film, film.name) : r.film)}</b>${whole ? `<small class="look-whole">${t('look.wholeRoll')}</small>` : ''}</span><span class="link">${t('change')}</span></button>`;
// the list under a row; the sentence is under the line in use alone. now: null when the frames differ
function lookList(r, field, now) {
  const look = frameLook(r, focusName(r)), papers = papersFor(rollFilm(r));
  const line = (v, i) => {
    const on = v === now, p = papers[i];
    const [name, says, thumb] = field === 'paper' ? [p.name, paperSays(p), paperBox(p, lookPic(r, { ...look, paper: v }))]
      : [filterName(v), filterSays(v), filterBox(v, lookPic(r, { ...look, filter: v }), { small: true })];
    return `<button class="look-opt" role="option" aria-selected="${on}" tabindex="${on || (now === null && !i) ? 0 : -1}" data-act="look-opt" data-v="${esc(v)}">
      <span class="look-thumb">${thumb}</span><span class="nm"><b>${esc(name)}</b>${on && says ? `<small>${esc(says)}</small>` : ''}</span><span class="ok" aria-hidden="true">${on ? '✓' : ''}</span></button>`;
  };
  return `<div class="look-list" role="listbox" data-field="${field}" aria-label="${t('look.' + field)}">${lookValues(r, field).map(line).join('')}</div>`;
}

// the switch, whom the choice is for and the three rows. A film that takes no filter has no row for it; a slide no paper
// either, so nothing to switch; a roll with only its prints has none of them
function drawLooks() {
  const el = $('#looks');
  if (!el) return;
  const r = curRoll(), film = r && rollFilm(r), can = canDevelop(r) && !!paperKind(film), filters = can && filtersFor(film).length > 0;
  if (lookUi.open && (!can || (lookUi.open.field === 'filter' && !filters))) lookUi.open = null;
  if (!can) { el.innerHTML = !r || r.broken || r.rawless ? '' : filmRow(r, film, false); return; }
  const c = looks(r), focus = focusName(r), look = frameLook(r, focus), each = c.mode === 'frame', open = lookUi.open && lookUi.open.field;
  // the list stays down as the frames go by; Esc then returns the frame it is on now
  if (open && lookUi.open.frame !== focus) lookUi.open = { field: open, frame: focus, back: looksAsNow(r) };
  const old = $('.look-list', el), at = old && old.dataset.field === open ? old.scrollTop : 0;
  const had = el.contains(document.activeElement) ? document.activeElement.dataset : null;
  const drop = (field, thumb, over, name) => {
    const now = lookNow(r, field);
    return `<div class="look-dd">${lookRow(field, thumb, now === null ? `<small>${t('look.' + field)}</small>` : over, now === null ? t('look.differ') : name, open === field)}${open === field ? lookList(r, field, now) : ''}</div>`;
  };
  const p = paperOf(r, focus), scope = lookScope(r), what = t(filters ? 'look.both' : 'look.paper');
  const half = (v, l) => `<button role="radio" aria-checked="${v === c.mode}" tabindex="${v === c.mode ? 0 : -1}" data-act="look-mode" data-v="${v}"><span class="dot" aria-hidden="true"></span>${l}</button>`;
  el.innerHTML = `<div class="look-switch" role="radiogroup" aria-label="${what}">${half('roll', t('look.roll'))}${half('frame', t('look.frame'))}</div>
    <div class="look-scope">${esc(each ? `${what}: ${scope[0].toLowerCase()}${scope.slice(1)}` : scope)}</div>
    ${filters ? drop('filter', filterBox(look.filter, lookPic(r, look), { small: true }), `<small>${t('look.filter')}</small>`, filterName(look.filter)) : ''}
    ${filmRow(r, film, each)}
    ${p ? drop('paper', paperBox(p, lookPic(r, look)), LIKE(), p.name) : ''}
    ${c.undo ? `<div class="look-under"><span>${tn('look.applied', usable(r).length)}</span><button class="link" data-act="look-undo">${t('look.undo')}</button></div>`
    : each && !c.group.size ? `<div class="look-under"><button class="link" data-act="look-all" ${Object.keys(c.own).length ? '' : 'disabled'}>${t('look.apply')}</button></div>` : ''}
    ${looksKept(c) ? `<div class="look-kept">${tn('look.kept', looksKept(c))}</div>` : ''}`;
  const list = $('.look-list', el);
  if (list) {
    // down to the window's end, with room for a few lines at least
    const panel = $('#paper'), room = () => innerHeight - list.getBoundingClientRect().top - 17;
    if (room() < 280) panel.scrollTop += 280 - room();
    list.style.maxHeight = `${Math.max(180, room())}px`;
    list.scrollTop = at;
  }
  if (had && had.act) refocus(el, had);
}
// the block was drawn again with the focus in it: on the line or the half of the switch now in use, on the button that took
// another's place, or on the same one
function refocus(el, { act, v }) {
  const to = { 'look-opt': '.look-opt[tabindex="0"]', 'look-mode': '[role="radio"][tabindex="0"]', 'look-all': '[data-act="look-undo"]', 'look-undo': '[data-act="look-all"]' }[act]
    || `[data-act="${act}"]${v ? `[data-v="${v}"]` : ''}`;
  const b = $(to, el);
  if (!b) return;
  b.focus({ preventScroll: true });
  if (act === 'look-opt') b.scrollIntoView({ block: 'nearest' });
}

// ------------------------------------------------------------------ the list down and away

function openLooks(field) {
  const r = curRoll();
  if (lookUi.open && lookUi.open.field === field) { closeLooks(); return; }
  if (!r || !canDevelop(r) || !focusName(r) || !(field === 'filter' ? filtersFor(rollFilm(r)) : papersFor(rollFilm(r))).length) return;
  lookUi.open = { field, frame: focusName(r), back: looksAsNow(r) };
  lookUi.hover = null;
  drawLooks();
  refocus($('#looks'), { act: 'look-opt' });
  requestPreviews(0);
}
// back: the choice as it was when the list came to this frame; focus: onto its row again (not after a click elsewhere)
function closeLooks({ back = false, focus = true } = {}) {
  const r = curRoll(), o = lookUi.open;
  if (!o || !r) return;
  lookUi.open = lookUi.hover = null;
  if (S.screen !== 'enlarger') { stopPreviews(); return; }       // the click that put it away left the enlarger
  if (back) changeLooks(r, (c) => Object.assign(c, { roll: o.back.roll, own: o.back.own }), o.back.sel);
  else { drawLooks(); easelThrough(r); }
  if (focus) refocus($('#looks'), { act: 'look-open', v: o.field });
}

// the clicks (app.js, app.onclick)
function lookAction(act, v) {
  const r = curRoll(), c = r && looks(r);
  if (!r || !canDevelop(r)) return;
  if (act === 'look-open') openLooks(v);
  else if (act === 'look-opt' && lookUi.open) {
    chooseLook(r, lookUi.open.field, v);
    // frame by frame the list stays for the next frame; for the whole roll the choice is made
    if (c.mode === 'frame') lookUi.open.back = looksAsNow(r); else closeLooks();
  } else if (act === 'look-mode' && v !== c.mode) {
    lookUi.open = null;
    changeLooks(r, () => { c.mode = v; c.group.clear(); c.undo = null; });
    sayLook(lookScope(r));
  } else if (act === 'look-all') {
    const { sel } = looksAsNow(r);
    changeLooks(r, () => { applyLook(c, focusName(r)); c.undo.sel = sel; });
    sayLook(tn('look.applied', usable(r).length));
  } else if (act === 'look-undo' && c.undo) {
    changeLooks(r, () => undoLook(c), c.undo.sel);
    sayLook(t('look.undone'));
  }
}

// ------------------------------------------------------------------ frames changed together

const canGroup = (r) => !!r && canDevelop(r) && !!paperKind(rollFilm(r)) && looks(r).mode === 'frame';
function setGroup(r, names, focus) {
  looks(r).group = new Set(names.length > 1 ? names : []);
  setFocus({ roll: rid(r), name: focus }, true);
  redrawChoice(r);
}
// the frames from one to another, as they stand on the roll
function framesBetween(r, a, b) {
  const u = usable(r).map((f) => f.name), [i, j] = [u.indexOf(a), u.indexOf(b)].sort((x, y) => x - y);
  return u.slice(Math.max(0, i), j + 1);
}
// a click on a frame: with Shift the frames up to it, with Ctrl this one more or less; without, the group is let go.
// false: an ordinary click with nothing to let go
function pickFrame(r, name, e) {
  if (!canGroup(r)) return false;
  const { group } = looks(r), from = focusName(r), had = group.size ? [...group] : [from];
  if (e.shiftKey) setGroup(r, [...new Set([...had, ...framesBetween(r, from, name)])], name);
  else if (e.ctrlKey || e.metaKey) {
    const now = had.includes(name) ? had.filter((n) => n !== name) : [...had, name];
    setGroup(r, now, now.includes(name) || !now.length ? name : now.includes(from) ? from : now[0]);
  } else if (group.size) setGroup(r, [], name);
  else return false;
  return true;
}
// what a screen reader says of a frame of the strip: its number, then its filter and its paper
function frameSaid(r, fr) {
  const l = frameLook(r, fr.name);
  return [t('frame.no', { no: fr.no }), l.filter && filterSaid(l.filter), l.paper && t('st.onPaper', { paper: paperNamed(r, l.paper) }),
    looks(r).group.has(fr.name) && t('look.inGroup')].filter(Boolean).join(', ');
}

// ------------------------------------------------------------------ the pointer and the keys

// only when it has moved: the list drawn again under a pointer at rest is not pointed at
document.addEventListener('mousemove', (e) => {
  const at = `${e.clientX},${e.clientY}`;
  if (!lookUi.open || at === lookUi.at) return;
  lookUi.at = at;
  const o = e.target.closest && e.target.closest('.look-opt');
  hoverLook(o ? o.dataset.v : null);
});
document.documentElement.addEventListener('mouseleave', () => { if (lookUi.open) hoverLook(null); });
// a click anywhere else puts the list away (once the click has done its own); on the strip it goes to another frame
document.addEventListener('click', (e) => {
  if (lookUi.open && !e.target.closest('.look-dd, .look-switch, .look-under, #strip')) setTimeout(() => closeLooks({ focus: false }));
}, true);
// more frames of a long strip come into view: their prints too
document.addEventListener('scroll', (e) => { if (e.target.id === 'strip' && canDevelop(curRoll())) requestPreviews(); }, true);

// before the window's own keys (app.js). F and P put down the filters' and the papers' list. With a list down ↑ and ↓
// choose, ← and → go to the next frame, Enter and Space put it away, Esc returns the frame it is on. Frame by frame
// Shift + ← and → choose several frames, and Esc lets them go
document.addEventListener('keydown', (e) => {
  if (S.screen !== 'enlarger' || $('#modal-root').innerHTML || $('#ctx') || e.ctrlKey || e.metaKey || e.altKey) return;
  const r = curRoll();
  if (!canDevelop(r) || !paperKind(rollFilm(r)) || !e.target.closest || e.target.closest('input, textarea, select')) return;
  const eat = () => { e.preventDefault(); e.stopImmediatePropagation(); };
  const c = looks(r), side = { ArrowLeft: -1, ArrowRight: 1 }[e.key], step = { ArrowUp: -1, ArrowDown: 1 }[e.key], list = lookUi.open;
  if (e.target.closest('.look-switch') && (side || step)) {
    eat();
    lookAction('look-mode', c.mode === 'roll' ? 'frame' : 'roll');
  } else if (list && step) {
    eat();
    const all = lookValues(r, list.field), now = lookNow(r, list.field), v = all[Math.max(0, Math.min(all.length - 1, all.indexOf(now) + step))];
    if (v !== now) chooseLook(r, list.field, v);
  } else if (side && (list || c.group.size || (e.shiftKey && canGroup(r)))) {
    if (!list && !e.shiftKey) { setGroup(r, [], focusName(r)); return; }      // then the window's own key
    eat();
    const u = usable(r), n = u[u.findIndex((f) => f.name === focusName(r)) + side];
    if (n) setGroup(r, list ? [] : [...(c.group.size ? c.group : [focusName(r)]), n.name], n.name);
  } else if (list && (e.key === 'Enter' || e.key === ' ')) { eat(); closeLooks(); }
  else if (list && e.key === 'Escape') { eat(); closeLooks({ back: true }); }
  else if (list && e.key === 'Tab') closeLooks();
  else if (e.code === 'KeyF' || e.code === 'KeyP') { eat(); openLooks(e.code === 'KeyF' ? 'filter' : 'paper'); }
  else if (e.key === 'Escape' && c.group.size) { eat(); setGroup(r, [], focusName(r)); }
  else if (e.key === 'Enter' && e.target.classList.contains('sf')) {
    eat();
    e.target.dispatchEvent(new MouseEvent('click', { bubbles: true, shiftKey: e.shiftKey }));
  }
}, true);
