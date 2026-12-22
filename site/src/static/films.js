// SPDX-License-Identifier: GPL-3.0-or-later
// The film list: the filters, the search and the order. What is chosen is kept in the address, so that it can be
// shared: ?q=ilford&help=most&type=bw&tones=1&sort=need. Without JavaScript every film is simply shown.
(() => {
  const $ = (id) => document.getElementById(id);
  const all = (s) => [...document.querySelectorAll(s)];
  const q = $('q'), tones = $('tones'), sort = $('sort'), grid = document.querySelector('.films .film-grid');
  const boxes = all('.films .fbox');                       // in the order of the app
  const pills = { help: all('[data-need]'), type: all('[data-type]') };
  const value = { help: (b) => b.dataset.need, type: (b) => b.dataset.type };
  // who looks for the films that need scans the most must also find those without any
  const WANTED = { most: ['most', 'none'] };
  const has = { help: (b, v) => (WANTED[v] || [v]).includes(b.dataset.help), type: (b, v) => b.dataset.cat === v, tones: (b, v) => b.dataset.tones === v,
    q: (b, v) => v.toLowerCase().split(/\s+/).filter(Boolean).every((w) => b.dataset.w.includes(w)) };
  const EMPTY = { q: '', help: '', type: '', tones: '', sort: '' };
  const allowed = { help: pills.help.map(value.help), type: pills.type.map(value.type),
    tones: [...tones.options].map((o) => o.value), sort: [...sort.options].map((o) => o.value) };
  const state = { ...EMPTY };

  // a film without the number goes last, whichever way the list is sorted
  const by = (key, dir) => (a, b) => (a.dataset[key] === '') - (b.dataset[key] === '') || dir * (a.dataset[key] - b.dataset[key]);
  const order = { need: by('rank', 1), near: by('off', 1), far: by('off', -1),
    name: (a, b) => a.dataset.name.localeCompare(b.dataset.name, 'en', { numeric: true }) };

  const passes = (b, s) => Object.keys(has).every((k) => !s[k] || has[k](b, s[k]));
  // how many films a choice would show, with everything else as it is
  const count = (k, v) => boxes.filter((b) => passes(b, { ...state, [k]: v })).length;

  function show() {
    let n = 0;
    for (const b of boxes) { b.hidden = !passes(b, state); if (!b.hidden) n++; }
    for (const k of ['help', 'type']) for (const p of pills[k]) {
      const v = value[k](p), c = count(k, v);
      p.setAttribute('aria-pressed', String(v === state[k]));
      p.querySelector('.n').textContent = c;
      p.classList.toggle('zero', !c);
    }
    for (const o of tones.options) o.textContent = `${o.dataset.l} (${count('tones', o.value)})`;
    tones.value = state.tones;
    sort.value = state.sort;
    if (q.value !== state.q) q.value = state.q;
    $('count').textContent = n === boxes.length ? `${n} films` : `${n} of ${boxes.length} films`;
    $('none').hidden = n > 0;
    document.querySelector('.result [data-reset]').hidden = !Object.values(state).some(Boolean);
    const u = new URLSearchParams(Object.entries(state).filter(([, v]) => v)).toString();
    history.replaceState(null, '', location.pathname + (u ? '?' + u : '') + location.hash);
  }
  const arrange = () => grid.append(...(state.sort ? [...boxes].sort(order[state.sort]) : boxes));
  function set(k, v) { state[k] = v; if (k === 'sort') arrange(); show(); }

  for (const k of ['help', 'type']) for (const p of pills[k]) p.addEventListener('click', () => set(k, value[k](p)));
  q.addEventListener('input', () => set('q', q.value));
  tones.addEventListener('change', () => set('tones', tones.value));
  sort.addEventListener('change', () => set('sort', sort.value));
  for (const r of all('[data-reset]')) r.addEventListener('click', () => { Object.assign(state, EMPTY); arrange(); show(); q.focus({ preventScroll: true }); });

  const from = new URLSearchParams(location.search);
  state.q = from.get('q') || '';
  for (const k of Object.keys(allowed)) if (allowed[k].includes(from.get(k))) state[k] = from.get(k);
  arrange();
  show();
})();
