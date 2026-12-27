// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov
//
// The picture on the easel, clicked, opens over the whole window (gui/app.js, pictureView): its print when it has one as
// the film and on the paper chosen, else its preview. The page itself in a browser without a window (fake_window.js),
// with real mouse and keyboard events; skipped where there is no Chrome.
//
//   node --test desktop/tests/
const test = require('node:test');
const assert = require('node:assert');
const { findChrome, openWindow } = require('./fake_window');

const SHEET = '.easel .sheet', PIC = '.view-pic';
const only = { skip: findChrome() ? false : 'no Chrome or Chromium', timeout: 60000 };

// each test has a window of its own, on the frame `name` of the roll `number`
async function at(name, number, fn, o) {
  const w = await openWindow(o);
  try {
    w.go = async (n, no) => {
      await w.run(`(() => { const r = rolls().find((x) => x.number === ${no}); S.filter = 'all'; drawNav(); setCur(rid(r)); setFocus({ roll: rid(r), name: '${n}' }); })()`);
      await w.until(`!document.querySelector('${SHEET}.waiting') && document.querySelector('${SHEET} img').naturalWidth`);
    };
    // another film or paper for the roll, as they are chosen
    w.choose = async (what, key) => {
      await w.run(what === 'film' ? `(() => { const r = curRoll(); S.filmOf[rid(r)] = '${key}'; afterDevAs(r); enlargerScreen(); })()` : `chooseLook(curRoll(), '${what}', '${key}')`);
      await w.until(`!document.querySelector('${SHEET}.waiting') && !T.busy`);           // and the others in view on the strip
    };
    w.title = () => w.text('.view h2');
    w.zoom = () => w.run(`document.querySelector('${PIC}').style.transform`);
    w.file = (css) => w.run(`decodeURIComponent(new URL(document.querySelector('${css}').src).pathname).split('/').pop()`);
    await w.go(name, number);
    await fn(w);
    assert.deepStrictEqual(w.errors, []);
  } finally { await w.close(); }
}
const opensPrint = async (w, file, title) => {
  await w.click(await w.at(SHEET));
  await w.until("document.querySelector('.view.sharp')");
  assert.strictEqual(await w.title(), title);
  assert.strictEqual(await w.file('.view .big'), file);
  assert.ok(!(await w.has('.view-wait')));
  assert.deepStrictEqual(await w.run('T.opened'), []);                       // inside Enlarger, not in another program
};
const opensPreview = async (w, title, asked) => {
  await w.run('T.asked.length = 0');
  await w.click(await w.at(SHEET));
  await w.until("document.querySelector('.view.sharp')");
  assert.strictEqual(await w.title(), title);
  assert.match(await w.file('.view .big'), /#large$/);
  assert.ok(!(await w.has('[data-outside]')) && !(await w.has('.view-wait')));
  assert.deepStrictEqual(await w.run('T.asked.map((a) => [a.film, a.large])'), [[asked, true]]);
  assert.deepStrictEqual(await w.run('T.opened'), []);
};

test('one click on a frame with a print opens the print; another program only by its button', only, () => at('IMG_A', 20, async (w) => {
  await opensPrint(w, 'IMG_A.jpg', 'Print · like Kodak Portra 400 on paper like Portra Endura');
  await w.click(await w.at('[data-outside]'));
  assert.deepStrictEqual(await w.run('T.opened.map((p) => p.split("/").pop())'), ['IMG_A.jpg']);
  assert.ok(await w.has('.view'));
}));

test('on another paper: the print made on it, and the preview while there is none', only, () => at('IMG_A', 20, async (w) => {
  await w.choose('paper', 'kodak-supra-endura');
  await opensPreview(w, 'Preview · like Kodak Portra 400 on paper like Supra Endura', 'portra400@kodak-supra-endura');
  await w.key('Escape');
  await w.go('IMG_B', 20);
  await opensPrint(w, 'IMG_B.jpg', 'Print · like Kodak Portra 400 on paper like Supra Endura');
}));

test('a print on another paper than the one chosen now is not taken for its own', only, () => at('IMG_B', 20, async (w) => {
  await opensPreview(w, 'Preview · like Kodak Portra 400 on paper like Portra Endura', 'portra400');
}));

test('as another film', only, () => at('IMG_A', 20, async (w) => {
  await w.choose('film', 'gold200');
  await opensPreview(w, 'Preview · like Kodak Gold 200 on paper like Portra Endura', 'gold200');
}));

test('a frame never developed, and a slide, which has no paper', only, () => at('UP_C', 20, async (w) => {
  await opensPreview(w, 'Preview · like Kodak Portra 400 on paper like Portra Endura', 'portra400');
  const r = await w.run(`(() => { const b = document.querySelector('${PIC}').getBoundingClientRect(); return b.width / b.height; })()`);
  assert.ok(Math.abs(r - 2 / 3) < 0.01, `upright: ${r}`);
  await w.key('Escape');
  await w.go('IMG_S', 19);
  await opensPreview(w, 'Preview · like Fujifilm Velvia 50', 'velvia50');
}));

test('a roll with only its prints', only, () => at('IMG_P', 17, async (w) => {
  await opensPrint(w, 'IMG_P.jpg', 'Print · like Kodak Portra 400');
  assert.ok(await w.has('[data-outside]'));
}));

// the easel shows the preview at the exposure chosen; a correction of the frame's own is used up when it is developed
test('developed, then given another exposure: the preview at it opens, and the menu still opens the print', only, () => at('IMG_A', 20, async (w) => {
  const portra = 'like Kodak Portra 400 on paper like Portra Endura', shown = (css) => w.run(`document.querySelector('${css}').dataset.pv`);
  await w.key('+');
  await w.until(`!document.querySelector('${SHEET}.waiting') && document.querySelector('${SHEET} img').dataset.pv.endsWith('|0.33')`);
  await opensPreview(w, `Preview · ${portra}`, 'portra400');
  assert.deepStrictEqual(await w.run('T.asked.map((a) => a.ev)'), [0.33]);
  assert.strictEqual(await shown('.view .small'), await shown(`${SHEET} img`));
  await w.key('Escape');
  const p = await w.at(SHEET), right = { button: 'right' };
  await w.down(p, right);
  await w.up(p, right);
  const items = await w.run("[...document.querySelectorAll('#ctx b')].map((b) => b.innerText)");
  assert.ok(items.includes('Open the preview') && items.includes('Open the print'), items.join());
  await w.run("[...document.querySelectorAll('#ctx button')].find((b) => b.innerText.startsWith('Open the print')).click()");
  assert.deepStrictEqual(await w.run('T.opened.splice(0).map((x) => x.split("/").pop())'), ['IMG_A.jpg']);
  await w.key('0');
  await opensPrint(w, 'IMG_A.jpg', `Print · ${portra}`);
  await w.key('Escape');
  // the whole roll's correction stays after developing, so it does not say that the print has another
  await w.run('(() => { const r = curRoll(); S.rollEv[rid(r)] = 1; enlargerScreen(); })()');
  await w.until(`!document.querySelector('${SHEET}.waiting')`);
  await opensPrint(w, 'IMG_A.jpg', `Print · ${portra}`);
}));

test('the date in the corner shows as soon as it is switched on, and large; off again nothing is made anew', only, () => at('UP_C', 20, async (w) => {
  const box = '#paper [data-k="date"]', shown = () => w.run(`document.querySelector('${SHEET} img').dataset.pv`);
  const come = () => w.until(`!document.querySelector('${SHEET}.waiting') && document.querySelector('${SHEET} img').src.includes('UP_C.CR2')`);
  const plain = await shown();
  await w.run('T.asked.length = 0');
  await w.run(`document.querySelector('${box}').click()`);
  assert.notStrictEqual(await shown(), plain);
  await come();
  assert.deepStrictEqual(await w.run('T.asked.map((a) => [a.film, a.date, a.file])'), [['portra400', '2026-12-01', 'UP_C.CR2']]);
  await w.click(await w.at(SHEET));
  await w.until("document.querySelector('.view.sharp')");
  assert.deepStrictEqual(await w.run('T.asked.slice(1).map((a) => [a.large, a.date])'), [[true, '2026-12-01']]);
  await w.key('Escape');
  await w.run(`document.querySelector('${box}').click()`);
  assert.strictEqual(await shown(), plain);
  await w.sleep(400);
  assert.strictEqual(await w.run('T.asked.length'), 2);
}));

test('the date switched: the prints in view on the strip are made with it too, not the whole roll', only, () => at('IMG_A', 20, async (w) => {
  const strip = () => w.run("[...document.querySelectorAll('#strip .sf[data-name]')].map((e) => [e.dataset.name, decodeURIComponent(e.querySelector('img').src).split('/').pop(), (e.querySelector('img').dataset.pv || '').includes('#date')])");
  await w.go('IMG_B', 20);
  await w.go('UP_C', 20);
  await w.run("(() => { const r = curRoll(); afterEv(r, r.frames.map((f) => f.name)); })()");
  assert.deepStrictEqual(await strip(), [['IMG_A', 'IMG_A.CR2', false], ['IMG_B', 'IMG_B.CR2', false], ['UP_C', 'UP_C.CR2', false], ['gone_D', 'gone_D.CR2-thumb', false]]);
  // the strip narrowed: IMG_A is scrolled out of it, gone_D was never looked at
  await w.run(`(() => {
    const s = document.querySelector('#strip'), box = (n) => s.querySelector('[data-name="' + n + '"]').getBoundingClientRect();
    s.style.alignSelf = 'flex-start';
    s.style.width = box('UP_C').right - box('IMG_B').left + 'px';
    s.scrollLeft += box('IMG_B').left - s.getBoundingClientRect().left;
  })()`);
  await w.run('T.asked.length = 0');
  await w.run("document.querySelector('#paper [data-k=\"date\"]').click()");
  await w.until("T.asked.length > 1 && document.querySelector('#strip [data-name=\"IMG_B\"] img').dataset.pv in S.pv");
  await w.sleep(400);
  assert.deepStrictEqual(await w.run('T.asked.map((a) => [a.file, a.date])'), [['UP_C.CR2', '2026-12-01'], ['IMG_B.CR2', '2026-12-01']]);
  assert.deepStrictEqual(await strip(), [['IMG_A', 'IMG_A.CR2-thumb', false], ['IMG_B', 'IMG_B.CR2', true], ['UP_C', 'UP_C.CR2', true], ['gone_D', 'gone_D.CR2-thumb', false]]);
}));

test('a film this version does not know and no print: nothing to open, and nothing says so', only, () => at('IMG_U', 18, async (w) => {
  assert.ok(!(await w.has(`${SHEET}[title], ${SHEET}[tabindex], ${SHEET} .sign`)));
  await w.click(await w.at(SHEET));
  await w.sleep(100);
  assert.ok(!(await w.has('.view')));
}));

test('the small preview at once, the large one in its place when it comes', only, () => at('UP_C', 20, async (w) => {
  await w.run("T.mode = 'wait'");
  await w.click(await w.at(SHEET));
  await w.until("document.querySelector('.view')");
  assert.ok(!(await w.has('.view-pic.waiting')) && !(await w.has('.view.sharp')));
  assert.strictEqual(await w.file('.view .small'), 'UP_C.CR2');
  assert.strictEqual(await w.text('.view-wait'), 'developing a finer preview…');
  // the window's own previews do not stop it
  await w.run("setFrameEv(curRoll(), 'IMG_B', 1); requestPreviews()");
  await w.sleep(400);
  assert.strictEqual(await w.run('T.asked.at(-1).large'), true);
  await w.run('T.go()');
  await w.until("document.querySelector('.view.sharp') && !document.querySelector('.view-wait')");
  // the easel keeps its own; what waited is asked for now; and the second time the large one is there at once
  await w.key('Escape');
  assert.strictEqual(await w.file(`${SHEET} img`), 'UP_C.CR2');
  await w.until("T.asked.at(-1).file === 'IMG_B.CR2'");
  await w.sleep(100);
  await w.run('T.asked.length = 0');
  await w.click(await w.at(SHEET));
  await w.until("document.querySelector('.view.sharp')");
  assert.deepStrictEqual(await w.run('T.asked'), []);
}));

test('the large preview does not come out: the small one stays, and a word why', only, () => at('UP_C', 20, async (w) => {
  await w.run("T.mode = 'fail'");
  await w.click(await w.at(SHEET));
  await w.until("document.querySelector('#toast:not(.hidden)')");
  assert.strictEqual(await w.text('#toast'), 'The finer preview did not come out. reading IMG: no such file');
  await w.until("!document.querySelector('.view-wait')");
  assert.ok(await w.has('.view') && !(await w.has('.view.sharp')) && !(await w.has('.view-pic.waiting')));
  assert.strictEqual(await w.file('.view .small'), 'UP_C.CR2');
}));

test('the print is gone from the disk: the preview stays, and a word', only, () => at('gone_D', 20, async (w) => {
  await w.click(await w.at(SHEET));
  await w.until("document.querySelector('#toast:not(.hidden)')");
  assert.strictEqual(await w.text('#toast'), 'The print did not open.');
  assert.ok(await w.has('.view') && !(await w.has('.view.sharp')) && !(await w.has('.view-wait')));
}));

test('a double click by habit opens it and does nothing more', only, () => at('UP_C', 20, async (w) => {
  // on the picture; beside an upright one, where the ground is; and where the button that closes it comes (the
  // easel over the whole window for this)
  for (const place of ['middle', 'beside', 'corner']) {
    if (place === 'corner') await w.run(`document.querySelector('${SHEET}').style.cssText += ';position: fixed; inset: 0; z-index: 40; aspect-ratio: auto'`);
    const p = place === 'middle' ? await w.at(SHEET) : place === 'beside' ? await w.at(SHEET, 0.08) : [1356, 28];
    await w.click(p, 2);
    await w.sleep(350);
    assert.ok(await w.has('.view'), `open after a double click: ${place}`);
    assert.strictEqual(await w.zoom(), '');
    await w.key('Escape');
    assert.ok(!(await w.has('.view')));
  }
}));

test('a double click on the ground closes it and does not press what is under it', only, () => at('UP_C', 20, async (w) => {
  const expose = await w.at('[data-act="expose"]'), beside = await w.at(SHEET, 0.08);
  for (const p of [expose, beside]) {
    await w.click(await w.at(SHEET));
    await w.until("document.querySelector('.view')");
    await w.click(p, 2);
    await w.sleep(150);
    assert.ok(!(await w.has('.view')), `closed at ${p}`);
    assert.strictEqual(await w.run('T.developed'), undefined);
  }
  // the next click by itself counts again
  await w.click(await w.at(SHEET));
  await w.until("document.querySelector('.view')");
}));

test('closed by Esc, its button and the ground, not by a click on the picture', only, () => at('IMG_A', 20, async (w) => {
  const open = async () => { await w.click(await w.at(SHEET)); await w.until("document.querySelector('.view.sharp')"); };
  await open();
  await w.click(await w.at(PIC));
  assert.ok(await w.has('.view'));
  await w.key('Escape');
  assert.ok(!(await w.has('.view')));
  await open();
  await w.click(await w.at('.view .x'));
  assert.ok(!(await w.has('.view')));
  await open();
  await w.click([20, 450]);
  assert.ok(!(await w.has('.view')));
}));

test('the wheel and a double click zoom, dragging moves, and let go over the ground it stays open', only, () => at('UP_C', 20, async (w) => {
  await w.click(await w.at(SHEET));
  await w.until("document.querySelector('.view.sharp')");
  const p = await w.at(PIC);
  await w.click(p, 2);
  assert.match(await w.zoom(), /scale\(3\)/);
  await w.click(p, 2);
  assert.strictEqual(await w.zoom(), '');
  await w.wheel(p, -200);
  await w.until(`document.querySelector('${PIC}').style.transform.includes('scale(1.44)')`);
  const was = await w.zoom();
  await w.down(p);
  await w.move([p[0], p[1] + 60], { button: 'left', buttons: 1 });
  await w.move([30, p[1] + 60], { button: 'left', buttons: 1 });
  await w.up([30, p[1] + 60]);
  assert.notStrictEqual(await w.zoom(), was);
  assert.ok(await w.has('.view'));
  await w.wheel(p, 2000);
  await w.until(`document.querySelector('${PIC}').style.transform === ''`);
}));

test('the keyboard: Enter and Space open it, Tab stays in it, Esc closes it and the picture has the focus again', only, () => at('IMG_A', 20, async (w) => {
  const focused = `document.activeElement === document.querySelector('${SHEET}')`;
  assert.deepStrictEqual(await w.run(`(() => { const s = document.querySelector('${SHEET}'); return [s.getAttribute('role'), s.tabIndex, s.getAttribute('aria-label'), s.title]; })()`),
    ['button', 0, 'Frame 1: open the photo full screen', 'Click to open the photo full screen']);
  for (let i = 0; i < 80 && !(await w.run(focused)); i++) await w.key('Tab');
  assert.ok(await w.run(focused), 'Tab reaches the picture');
  await w.until(`getComputedStyle(document.querySelector('${SHEET} .sign')).opacity === '1'`);
  const chosen = await w.run('[...selOf(curRoll())].join()');
  for (const key of ['Enter', ' ']) {
    await w.key(key);
    await w.until("document.querySelector('.view.sharp')");
    assert.strictEqual(await w.run("document.activeElement.getAttribute('role') + ' ' + document.activeElement.getAttribute('aria-label')"), 'dialog Print · like Kodak Portra 400 on paper like Portra Endura');
    await w.key(key, { autoRepeat: true });                                  // the key still held
    assert.ok(await w.has('.view'));
    for (const css of ['[data-outside]', '.x', '[data-outside]']) { await w.key('Tab'); assert.ok(await w.run(`document.activeElement.matches('.view ${css}')`), css); }
    await w.key('Escape');
    assert.ok(!(await w.has('.view')) && await w.run(focused));
  }
  assert.strictEqual(await w.run('[...selOf(curRoll())].join()'), chosen);    // Space on the picture does not choose the frame
}));

test('the mouse does not leave the picture with the keyboard: Space chooses the frame after it', only, () => at('IMG_A', 20, async (w) => {
  const chosen = () => w.run("selOf(curRoll()).has('IMG_A')"), focus = () => w.run("document.activeElement === document.body ? '' : document.activeElement.className || document.activeElement.tagName");
  const open = async () => { await w.click(await w.at(SHEET)); await w.until("document.querySelector('.view.sharp')"); };
  const spaceChooses = async (after) => {
    assert.strictEqual(await focus(), '', after);
    const was = await chosen();
    await w.key(' ');
    assert.ok(!(await w.has('.view')), after);
    assert.strictEqual(await chosen(), !was, after);
  };
  await open();
  await w.key('Escape');
  await spaceChooses('closed by Esc');
  await open();
  await w.click(await w.at('.view .x'));
  await spaceChooses('closed by its button');
  await open();
  await w.click([20, 450]);
  await spaceChooses('closed by the ground');
  // pressed and let go elsewhere, and the menu of the right button closed again
  await w.down(await w.at(SHEET));
  await w.up([700, 5]);
  await spaceChooses('pressed alone');
  await w.down(await w.at(SHEET), { button: 'right' });
  await w.up(await w.at(SHEET), { button: 'right' });
  await w.key('Escape');
  await spaceChooses('its menu');
  // the roll clicked before it, and the frames gone through with the arrows
  await w.click(await w.at('.roll-row.cur', 0.6, 0.3));
  await w.key('ArrowRight');
  await w.key('ArrowLeft');
  await open();
  await w.key('Escape');
  await spaceChooses('a roll clicked before');
  // the picture had it from the keyboard
  for (let i = 0; i < 80 && !(await w.run(`document.activeElement === document.querySelector('${SHEET}')`)); i++) await w.key('Tab');
  await open();
  await w.key('Escape');
  await spaceChooses('Tab before');
}));

test('its sign shows under the pointer, in the corner of the picture itself', only, () => at('UP_C', 20, async (w) => {
  const sign = `getComputedStyle(document.querySelector('${SHEET} .sign')).opacity`;
  await w.move([700, 5]);
  await w.sleep(250);
  assert.strictEqual(await w.run(sign), '0');
  await w.move(await w.at(SHEET));
  await w.until(`${sign} === '1'`);
  const [right, picture] = await w.run(`(() => { const b = document.querySelector('${SHEET}').getBoundingClientRect(), s = document.querySelector('${SHEET} .sign').getBoundingClientRect(); return [s.right, b.x + b.width / 2 + b.height / 3]; })()`);
  assert.ok(Math.abs(picture - 8 - right) < 1.5, `${right} of ${picture}`);
  assert.strictEqual(await w.run(`getComputedStyle(document.querySelector('${SHEET}')).cursor`), 'zoom-in');
}));

test('the right click keeps its menu, and the click that closes it opens nothing', only, () => at('UP_C', 20, async (w) => {
  const p = await w.at(SHEET, 0.5, 0.2), right = { button: 'right' };
  const menu = async () => { await w.down(p, right); await w.up(p, right); return w.run("[...document.querySelectorAll('#ctx b')].map((b) => b.innerText)"); };
  assert.ok((await menu()).includes('Open the preview'));
  await w.click(await w.at(SHEET, 0.1, 0.1));
  assert.ok(!(await w.has('#ctx')) && !(await w.has('.view')));
  await menu();
  await w.click(await w.at('#ctx button:nth-child(2)'));
  await w.until("document.querySelector('.view.sharp')");
  await w.key('Escape');
  await w.go('IMG_A', 20);
  const items = await menu();
  assert.ok(items.includes('Open the print') && !items.includes('Open the preview'));
  await w.run("[...document.querySelectorAll('#ctx button')].find((b) => b.innerText.startsWith('Open the print')).click()");
  assert.deepStrictEqual(await w.run('T.opened.map((x) => x.split("/").pop())'), ['IMG_A.jpg']);
}));

test('in Bulgarian', only, () => at('IMG_A', 20, async (w) => {
  assert.strictEqual(await w.run(`document.querySelector('${SHEET}').title`), 'Клик отваря снимката на цял екран');
  await opensPrint(w, 'IMG_A.jpg', 'Отпечатък · като Kodak Portra 400 на хартия като Portra Endura');
  assert.strictEqual(await w.text('[data-outside]'), 'Отвори във външна програма');
}, { lang: 'bg' }));
