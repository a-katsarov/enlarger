// SPDX-License-Identifier: GPL-3.0-or-later
// The numbers of a chart under the pointer: a hairline at the nearest row of the chart's own table, and that row in a
// small box. With the keyboard: Tab to the chart, then the arrows. Without JavaScript the chart and its table are there.
(() => {
  for (const fig of document.querySelectorAll('.chart')) {
    const area = fig.querySelector('.area'), rows = [...fig.querySelectorAll('.nums tbody tr')];
    if (!area || !rows.length) continue;
    const heads = [...fig.querySelectorAll('.nums thead th')], at = rows.map((r) => +r.dataset.x);
    const hair = document.createElement('i'), tip = document.createElement('div');
    hair.className = 'hair'; tip.className = 'tip'; hair.hidden = tip.hidden = true;
    area.append(hair, tip);
    let now = -1;
    const show = (i) => {
      now = i;
      const cells = [...rows[i].children];
      tip.replaceChildren(...cells.map((c, j) => {
        const p = document.createElement('p');
        if (!j) { p.className = 'of'; p.textContent = `${heads[0].textContent}: ${c.textContent}`; return p; }
        const k = document.createElement('i'), v = document.createElement('b'), n = document.createElement('span');
        k.className = heads[j].dataset.k || ''; v.textContent = c.textContent; n.textContent = heads[j].textContent;
        p.append(k, v, n);
        return p;
      }));
      hair.hidden = tip.hidden = false;
      hair.style.left = `${at[i]}%`;
      const w = area.clientWidth, x = at[i] / 100 * w, t = tip.offsetWidth;
      tip.style.left = `${Math.max(0, Math.min(w - t, x + 14 + t > w ? x - t - 14 : x + 14))}px`;
    };
    const hide = () => { hair.hidden = tip.hidden = true; };
    const near = (e) => {
      const b = area.getBoundingClientRect(), x = 100 * (e.clientX - b.left) / b.width;
      show(at.reduce((m, v, i) => (Math.abs(v - x) < Math.abs(at[m] - x) ? i : m), 0));
    };
    area.addEventListener('pointermove', near);
    area.addEventListener('pointerdown', near);
    area.addEventListener('pointerleave', (e) => { if (e.pointerType === 'mouse') hide(); });
    area.tabIndex = 0;
    area.addEventListener('focus', () => { if (area.matches(':focus-visible')) show(now < 0 ? 0 : now); });
    area.addEventListener('blur', hide);
    area.addEventListener('keydown', (e) => {
      const d = { ArrowLeft: -1, ArrowRight: 1 }[e.key];
      if (e.key === 'Escape') hide();
      if (!d) return;
      e.preventDefault();
      show(Math.max(0, Math.min(rows.length - 1, now + d)));
    });
  }
})();
