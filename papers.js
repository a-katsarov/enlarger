// SPDX-License-Identifier: GPL-3.0-or-later
// The papers: the slanted cut between two prints of a photograph, and the choice of what the papers are compared with.
// Without JavaScript the cut stays in the middle and the papers are held against the digital picture.
(() => {
  const SLANT = 12;                                        // as in site.css: how far the cut leans to each side, in % of the width
  for (const w of document.querySelectorAll('.wipe')) {
    const range = w.querySelector('input');
    const set = (v) => { range.value = v; w.style.setProperty('--at', range.value); };
    const follow = (e) => {                                // the cut goes through the pointer, at its height too
      const b = w.getBoundingClientRect(), y = Math.min(1, Math.max(0, (e.clientY - b.top) / b.height));
      set(100 * (e.clientX - b.left) / b.width - SLANT + 2 * SLANT * y);
    };
    w.addEventListener('pointerdown', (e) => { if (e.button) return; w.setPointerCapture(e.pointerId); follow(e); });
    w.addEventListener('pointermove', (e) => { if (w.hasPointerCapture(e.pointerId)) follow(e); });
    range.addEventListener('input', () => set(range.value));
    set(range.value);
  }
  for (const sel of document.querySelectorAll('.against select')) {
    const sec = sel.closest('section'), R = JSON.parse(sec.querySelector('script[type="application/json"]').textContent);
    const draw = () => {
      const r = R[sel.value];
      for (const n of sec.querySelectorAll('.ref-name, .wipe .ref b')) n.textContent = r.name;
      for (const card of sec.querySelectorAll('.paper')) {
        card.classList.toggle('is-ref', card.id === sel.value);
        const lay = card.querySelector('.wipe .ref'), img = lay.querySelector('img'), strip = card.querySelectorAll('.strip')[1];
        const src = img.getAttribute('src').replace(/[^/]+$/, `${r.img}.webp`);
        if (img.getAttribute('src') !== src) img.src = src;
        img.alt = r.alt;
        lay.style.setProperty('--pw', r.white);
        card.querySelector('.plot .calm').setAttribute('points', r.line);
        card.querySelectorAll('.ref-n').forEach((td, i) => { td.textContent = r.num[i]; });
        strip.style.setProperty('--pw', r.white);
        [...strip.children].forEach((x, i) => { x.style.background = r.strip[i]; });
      }
    };
    sel.addEventListener('change', draw);
    draw();                                                // a browser may bring back an earlier choice
  }
})();
