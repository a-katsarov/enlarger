// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The filter and the paper in the right column (gui/looks_ui.js): their lists, the switch between the whole roll and
// frame by frame, the keys, and what is asked of develop.py. The page itself in a browser without a window
// (fake_window.js), with real mouse and keyboard events; skipped where there is no Chrome.
//
//   node --test desktop/tests/
const test = require('node:test');
const assert = require('node:assert');
const { findChrome, openWindow } = require('./fake_window');

const only = { skip: findChrome() ? false : 'no Chrome or Chromium', timeout: 60000 };
const ROW = (f) => `[data-act="look-open"][data-v="${f}"]`, LINE = (v) => `.look-opt[data-v="${v}"]`, MODE = (v) => `[data-act="look-mode"][data-v="${v}"]`;
const AZO = 'kodak-azo', EKTALURE = 'kodak-ektalure';

// each test has a window of its own, on the third frame of the black-and-white roll: the first is developed without a
// filter, the second only through the red one
async function on(fn, o = {}) {
  const w = await openWindow(o);
  try {
    w.roll = async (no) => { await w.run(`(() => { const r = rolls().find((x) => x.number === ${no}); S.filter = 'all'; drawNav(); setCur(rid(r)); })()`); await w.still(); };
    w.still = () => w.until("!document.querySelector('.easel .waiting') && !T.busy");
    w.press = async (...css) => { for (const c of css) await w.click(await w.at(c)); };
    w.keys = async (...keys) => { for (const k of keys) await w.key(...(k === 'F' || k === 'P' ? [k.toLowerCase(), { code: `Key${k}` }] : [k])); };
    w.frame = async (no, init = '{}') => w.run(`document.querySelector('#strip .sf:nth-child(${no})').dispatchEvent(new MouseEvent('click', { bubbles: true, ...${init} }))`);
    // "filter:paper" of the frames, and what the easel shows
    w.looks = (...nos) => w.run(`[${nos}].map((n) => { const l = frameLook(curRoll(), 'BW_' + n); return l.filter + ':' + l.paper; })`);
    w.easel = async () => (await w.run("document.querySelector('.easel .sheet img').dataset.pv")).split('|')[0];
    w.focus = () => w.run('+S.focus.name.slice(3)');
    w.ticked = () => w.run('[...selOf(curRoll())].map((n) => +n.slice(3)).sort((a, b) => a - b)');
    w.said = () => w.text('#live');
    await w.roll(16);
    await w.frame(3);
    await w.still();
    await fn(w);
    assert.deepStrictEqual(w.errors, []);
  } finally { await w.close(); }
}
const all = (from, to) => Array.from({ length: to - from + 1 }, (_, i) => from + i);

test('the rows stand in the order they work, and nowhere else is a filter', only, () => on(async (w) => {
  assert.deepStrictEqual(await w.run("[...document.querySelectorAll('#looks > *')].map((e) => (e.querySelector('[data-act=look-open]') || e).dataset.v || e.dataset.act || e.className)"),
    ['look-switch', 'look-scope', 'filter', 'film', 'paper']);
  assert.strictEqual(await w.text('.look-scope'), 'One choice for all 13 frames');
  await w.press(ROW('filter'), LINE('25'));
  await w.still();
  assert.ok(!/filter|red|25/i.test(await w.text('.roll-head') + await w.text('.roll-row.cur') + await w.text('#strip') + await w.text('.easel-cap')));
  assert.strictEqual(await w.text(`${ROW('filter')} b`), 'red 25');
  assert.strictEqual(await w.run("document.querySelectorAll('.flt').length"), 1);
}));

test('the list drops under its row beside the picture; pointing shows a line without choosing it', only, () => on(async (w) => {
  await w.press(ROW('filter'));
  assert.deepStrictEqual(await w.run("[...document.querySelectorAll('.look-opt b')].map((b) => b.innerText)"), ['no filter', 'yellow 8', 'red 25', 'like wet collodion']);
  assert.strictEqual(await w.run("document.querySelectorAll('.look-opt small').length"), 1);
  assert.deepStrictEqual(await w.run("(() => { const l = document.querySelector('.look-list').getBoundingClientRect(), s = document.querySelector('.easel').getBoundingClientRect(); return [l.left >= s.right, l.bottom <= innerHeight]; })()"), [true, true]);
  await w.move(await w.at(LINE('25')));
  await w.until("document.querySelector('.easel .sheet img').src.length && document.querySelector('.easel .sheet img').dataset.pv.startsWith('hp5~25|')");
  assert.deepStrictEqual(await w.looks(3), [':']);
  await w.still();
  // every line was made when the list came down: nothing is asked for as the pointer goes over them
  await w.run('T.asked.length = 0');
  await w.move(await w.at(LINE('8')));
  assert.strictEqual(await w.easel(), 'hp5~8');
  assert.ok(!(await w.has('.easel .waiting')));
  await w.move([500, 300]);
  assert.strictEqual(await w.easel(), 'hp5');
  assert.deepStrictEqual(await w.run('T.asked'), []);
}));

test('the list away, what was being made for it stops', only, () => on(async (w) => {
  await w.run('T.slow = 150');
  await w.keys('F');
  await w.until("T.asked.some((a) => a.key === 'hp5~8')");
  await w.keys('Escape');
  await w.sleep(400);
  assert.ok(!(await w.run('T.busy')) && !(await w.run("T.asked.some((a) => a.key === 'hp5~collodion')")));
}));

test('for the whole roll a click chooses and puts the list away; a click elsewhere only puts it away', only, () => on(async (w) => {
  await w.press(ROW('filter'), LINE('8'));
  assert.deepStrictEqual(await w.looks(1, 13), ['8:', '8:']);
  assert.ok(!(await w.has('.look-list')));
  assert.strictEqual(await w.said(), 'One choice for all 13 frames: yellow filter');
  await w.press(ROW('paper'));
  await w.press('.strip-head .kicker');
  await w.until("!document.querySelector('.look-list')");
  await w.press(ROW('paper'), LINE(EKTALURE));
  assert.deepStrictEqual(await w.looks(5), [`8:${EKTALURE}`]);
  assert.strictEqual(await w.said(), 'One choice for all 13 frames: similar to Ektalure');
  assert.match(await w.text('.roll-head'), /ON PAPER LIKE EKTALURE/i);
}));

test('with the keys: up and down choose at once, Esc returns, Enter keeps', only, () => on(async (w) => {
  const ticked = await w.ticked();
  await w.keys('F', 'ArrowDown', 'ArrowDown');
  await w.still();
  assert.deepStrictEqual([await w.looks(3), await w.easel(), await w.has('.look-list')], [['25:'], 'hp5~25', true]);
  assert.strictEqual(await w.run('document.activeElement.dataset.v + document.activeElement.getAttribute("aria-selected")'), '25true');
  await w.keys('Escape');
  assert.deepStrictEqual([await w.looks(3), await w.has('.look-list'), await w.ticked()], [[':'], false, ticked]);
  assert.strictEqual(await w.run('document.activeElement.dataset.v'), 'filter');
  await w.keys('P', 'ArrowDown', 'Enter');
  assert.deepStrictEqual([await w.looks(3), await w.has('.look-list')], [[`:${EKTALURE}`], false]);
  await w.keys('F', 'ArrowDown', 'Tab');
  assert.deepStrictEqual([await w.looks(3), await w.has('.look-list')], [[`8:${EKTALURE}`], false]);
}));

test('five frames in a row: eleven keys, or ten clicks', only, () => on(async (w) => {
  await w.press(MODE('frame'));
  await w.frame(1);
  const keys = ['F', 'ArrowDown', ...Array(4).fill(['ArrowRight', 'ArrowDown']).flat(), 'Enter'];
  assert.strictEqual(keys.length, 11);
  await w.keys(...keys);
  assert.deepStrictEqual([await w.looks(1, 2, 3, 4, 5, 6), await w.has('.look-list')], [['8:', '8:', '8:', '8:', '8:', ':'], false]);
  await w.frame(1);
  await w.press(ROW('filter'));
  for (let i = 1; i <= 5; i++) { if (i > 1) await w.press(`#strip .sf:nth-child(${i}) .cap`); await w.press(LINE('25')); }
  assert.deepStrictEqual([await w.looks(1, 2, 3, 4, 5, 6), await w.has('.look-list'), await w.focus()], [['25:', '25:', '25:', '25:', '25:', ':'], true, 5]);
  // Esc returns only the frame the list is on
  await w.keys('ArrowRight', 'ArrowDown', 'ArrowDown', 'Escape');
  assert.deepStrictEqual([await w.looks(5, 6), await w.focus()], [['25:', ':'], 6]);
}));

test('frame by frame, the whole roll and back; one frame for all, and undone', only, () => on(async (w) => {
  await w.press(MODE('frame'));
  assert.strictEqual(await w.text('.look-scope'), 'Filter and paper: frame 3 only');
  assert.ok(await w.run("document.querySelector('[data-act=look-all]').disabled"));
  assert.match(await w.text('.look-film'), /for the whole roll/);
  await w.keys('F', 'ArrowDown', 'Enter', 'ArrowRight', 'P', 'ArrowDown', 'Enter');
  assert.deepStrictEqual(await w.looks(3, 4, 5), ['8:', `:${EKTALURE}`, ':']);
  assert.match(await w.text('.roll-row.cur'), /frame by frame/);
  assert.ok(!/EKTALURE/i.test(await w.text('.roll-head')));
  await w.press(MODE('roll'));
  assert.deepStrictEqual([await w.looks(3, 4), await w.text('.look-kept')], [[':', ':'], 'The frame-by-frame choice is kept (2 frames), but not used now.']);
  await w.press(MODE('frame'), '[data-act="look-all"]');
  assert.deepStrictEqual([await w.looks(3, 4, 13), await w.said()], [[`:${EKTALURE}`, `:${EKTALURE}`, `:${EKTALURE}`], 'Applied to all 13 frames']);
  await w.press('[data-act="look-undo"]');
  assert.deepStrictEqual(await w.looks(3, 4, 13), ['8:', `:${EKTALURE}`, ':']);
  assert.ok(await w.has('[data-act="look-all"]'));
  // the arrows of the switch itself, as of any choice of one
  await w.run("document.querySelector('.look-switch [tabindex=\"0\"]').focus()");
  await w.keys('ArrowLeft');
  assert.deepStrictEqual([await w.run('looks(curRoll()).mode'), await w.focus(), await w.run('document.activeElement.dataset.v')], ['roll', 4, 'roll']);
}));

test('frames chosen together with Shift and Ctrl, let go by a click, an arrow and Esc', only, () => on(async (w) => {
  const group = () => w.run('[...looks(curRoll()).group].map((n) => +n.slice(3)).sort((a, b) => a - b)');
  await w.frame(5, '{ shiftKey: true }');
  assert.deepStrictEqual([await group(), await w.focus()], [[], 5]);                 // for the whole roll there is nothing to group
  await w.press(MODE('frame'));
  await w.frame(8, '{ shiftKey: true }');
  await w.frame(11, '{ ctrlKey: true }');
  await w.frame(6, '{ ctrlKey: true }');
  assert.deepStrictEqual([await group(), await w.text('.look-scope')], [[5, 7, 8, 11], 'Filter and paper: for 4 selected frames']);
  await w.press(ROW('filter'), LINE('25'));
  assert.deepStrictEqual(await w.looks(5, 6, 7, 8, 11, 12), ['25:', ':', '25:', '25:', '25:', ':']);
  await w.keys('Enter', 'Escape');
  assert.deepStrictEqual(await group(), []);
  await w.frame(6);
  await w.key('ArrowRight', { modifiers: 8 });
  assert.deepStrictEqual([await group(), await w.text(`${ROW('filter')} b`)], [[6, 7], 'different']);
  await w.keys('ArrowRight');
  assert.deepStrictEqual([await group(), await w.focus()], [[], 8]);
  await w.frame(9, '{ ctrlKey: true }');
  await w.frame(12);
  assert.deepStrictEqual([await group(), await w.focus()], [[], 12]);
}));

test('the ticks: a frame of another look is to be developed, one with a print of it is not', only, () => on(async (w) => {
  assert.deepStrictEqual(await w.ticked(), all(2, 13));                             // 2 has a print, but only through red
  await w.press(MODE('frame'));
  await w.frame(1);
  await w.keys('F', 'ArrowDown');
  assert.deepStrictEqual(await w.ticked(), all(1, 13));
  await w.keys('ArrowUp');
  assert.deepStrictEqual(await w.ticked(), all(2, 13));
  await w.keys('ArrowRight', 'ArrowDown');
  assert.deepStrictEqual(await w.ticked(), all(2, 13));
  await w.keys('ArrowDown');                                                         // red: the print there is
  assert.deepStrictEqual([await w.looks(2), await w.ticked()], [['25:'], all(3, 13)]);
  await w.keys('ArrowUp', 'ArrowUp');                                                // and none without a filter
  assert.deepStrictEqual([await w.looks(2), await w.ticked()], [[':'], all(2, 13)]);
  await w.keys('ArrowDown', 'ArrowDown');
  assert.strictEqual(await w.run("curRoll().frames[1].jpg.split('/').slice(-2).join('/')"), '016-2026-12-01-hp5__f25/BW_2.jpg');
}));

test('what develop.py is told: the look of the roll, and of the frames that have another', only, () => on(async (w) => {
  const job = async () => { await w.press('.expose'); const j = (await w.run('T.developed')).jobs[0]; return { film: j.film, frameLook: j.frameLook, only: j.only.length, force: j.force }; };
  await w.press(ROW('filter'), LINE('collodion'), MODE('frame'));
  await w.frame(4);
  await w.keys('F', 'ArrowUp', 'Enter', 'P', 'ArrowDown', 'ArrowDown', 'Enter');
  await w.frame(13);
  await w.keys('F', 'ArrowUp', 'ArrowUp', 'ArrowUp', 'Enter');
  await w.frame(4);
  await w.run("document.querySelector('#strip .sf:nth-child(4) .tick-hit').click()");      // not to be developed, but on the contact sheet
  assert.deepStrictEqual(await job(), { film: '~collodion', frameLook: { BW_4: { filter: '25', paper: AZO }, BW_13: { filter: '', paper: '' } }, only: 11, force: false });
}));

test('a new version of frames in several folders says so', only, () => on(async (w) => {
  await w.press(MODE('frame'));
  await w.frame(2);
  await w.keys('F', 'ArrowDown', 'ArrowDown', 'Enter');
  await w.run("['BW_1', 'BW_2'].forEach((n) => toggleFrame(curRoll(), n))");
  assert.match(await w.text('.again'), /go to 2 folders, one for each filter and paper/);
  await w.run("toggleFrame(curRoll(), 'BW_1'); [...selOf(curRoll())].filter((n) => n !== 'BW_2').forEach((n) => toggleFrame(curRoll(), n))");
  assert.match(await w.text('.again'), /016-2026-12-01-hp5__f25-2/);
}));

test('the frames show through their own filter, and are read out with it', only, () => on(async (w) => {
  await w.press(MODE('frame'));
  await w.frame(5);
  await w.keys('F', 'ArrowDown', 'ArrowDown', 'Enter', 'P', 'ArrowDown', 'Enter');
  await w.still();
  const frame = (no) => w.run(`(() => { const e = document.querySelector('#strip .sf:nth-child(${no})'); return [(e.querySelector('img').dataset.pv || '').split('|')[0], e.getAttribute('aria-label'), e.tabIndex]; })()`);
  assert.deepStrictEqual(await frame(5), [`hp5~25@${EKTALURE}`, 'Frame 5, red filter, on paper like Ektalure', 0]);
  assert.deepStrictEqual(await frame(6), ['', 'Frame 6', -1]);
  // the whole roll's: those in view, not the ones out of it
  await w.press(MODE('roll'), ROW('filter'), LINE('8'));
  await w.until('S.pv[pvKeyOf(curRoll(), curRoll().frames[5])] && !T.busy');
  const made = await w.run("curRoll().frames.map((f) => !!S.pv[pvKeyOf(curRoll(), f)])");
  assert.deepStrictEqual([made[0], made[5], made[12]], [true, true, false]);
  await w.run("document.querySelector('#strip').scrollLeft = 9999");
  await w.until('S.pv[pvKeyOf(curRoll(), curRoll().frames[12])]');
}));

test('Space goes on choosing the frame after a click on it, and Enter on a frame puts it on the easel', only, () => on(async (w) => {
  await w.press('#strip .sf:nth-child(4) .cap');
  const was = await w.ticked();
  await w.keys(' ');
  assert.deepStrictEqual(await w.ticked(), was.filter((n) => n !== 4));
  await w.keys(' ', 'ArrowRight');
  assert.deepStrictEqual([await w.ticked(), await w.focus(), await w.run('document.activeElement.dataset.name')], [was, 5, 'BW_5']);
  await w.run("document.querySelector('#strip .sf:nth-child(7)').focus()");
  await w.keys('Enter');
  assert.strictEqual(await w.focus(), 7);
}));

test('a colour film has papers and no filter, a slide neither; the choice is there when the film is black and white again', only, () => on(async (w) => {
  await w.press(ROW('filter'), LINE('25'));
  await w.press(ROW('paper'), LINE(AZO));
  await w.run("(() => { const r = curRoll(); S.filmOf[rid(r)] = 'gold200'; afterDevAs(r); enlargerScreen(); })()");
  await w.still();
  assert.deepStrictEqual([await w.has(ROW('filter')), await w.has(ROW('paper')), await w.easel(), await w.looks(3)], [false, true, 'gold200', [':']]);
  await w.keys('F');
  assert.ok(!(await w.has('.look-list')));
  await w.press(MODE('frame'));
  assert.strictEqual(await w.text('.look-scope'), 'Paper: frame 3 only');
  await w.run("(() => { looks(curRoll()).own.BW_4 = { filter: '8' }; enlargerScreen(); })()");
  assert.ok(!/frame by frame/.test(await w.text('.roll-row.cur')));                  // a filter of its own that this film does not take
  await w.press(MODE('roll'));
  await w.run("(() => { const r = curRoll(); delete S.filmOf[rid(r)]; afterDevAs(r); enlargerScreen(); })()");
  await w.still();
  assert.deepStrictEqual(await w.looks(3), [`25:${AZO}`]);
  await w.roll(19);
  assert.deepStrictEqual(await w.run("[...document.querySelector('#looks').children].map((e) => e.dataset.act)"), ['film']);
  await w.roll(17);
  assert.strictEqual(await w.run("document.querySelector('#looks').innerHTML"), '');
}));

test('the choice is there when the window opens again', only, () => on(async (w) => {
  await w.press(MODE('frame'));
  await w.keys('F', 'ArrowDown', 'Enter');
  await w.send('Page.reload');
  await w.until("document.body && document.body.dataset.screen === 'enlarger' && S.data");
  await w.roll(16);
  await w.frame(3);
  assert.deepStrictEqual([await w.looks(3, 4), await w.run('looks(curRoll()).mode'), await w.text(`${ROW('filter')} b`)], [['8:', ':'], 'frame', 'yellow 8']);
}));

// the frames ticked for a choice kept from before are those ticked as it was made, not the whole roll
for (const [what, choose, ticked] of [
  ['the whole roll', async (w) => w.press(ROW('filter'), LINE('8')), all(2, 13)],
  ['the whole roll, through the filter one is developed with', async (w) => w.press(ROW('filter'), LINE('25')), all(3, 13)],
  ['a frame', async (w) => { await w.press(MODE('frame')); await w.frame(1); await w.press(ROW('filter'), LINE('8')); }, all(1, 13)],
]) {
  test(`opened again with a choice for ${what}: the same frames are ticked`, only, () => on(async (w) => {
    await choose(w);
    assert.deepStrictEqual(await w.ticked(), ticked);
    await w.send('Page.reload');
    await w.until("document.body && document.body.dataset.screen === 'enlarger' && S.data");
    await w.roll(16);
    assert.deepStrictEqual(await w.ticked(), ticked);
  }));
}

test('a roll developed whole, then through a filter: opened again it is ticked as then', only, () => on(async (w) => {
  // frames 1 to 4 developed without a filter, the rest left out on purpose
  const developed = "(() => { const r = curRoll(), v = r.prints.find((x) => x.tag === 'hp5'); v.names = ['BW_1', 'BW_2', 'BW_3', 'BW_4']; for (const f of r.frames) f.scan.developed = v.names.includes(f.name); showPrints(r); autoSelection(); })()";
  await w.run(developed);
  await w.run('S.sel = {}');
  await w.press(ROW('filter'), LINE('8'));
  assert.deepStrictEqual(await w.ticked(), all(1, 4));
  await w.run('autoSelection()');
  assert.deepStrictEqual(await w.ticked(), all(1, 4));
}));

test('a camera on a cable: through a filter only the frame on the easel is read', only, () => on(async (w) => {
  await w.run("S.src = { kind: 'camera', id: 'x', name: 'x' }; T.asked.length = 0; chooseLook(curRoll(), 'filter', '8')");
  await w.sleep(500);
  assert.deepStrictEqual(await w.run("[...new Set(T.asked.map((a) => a.file))]"), ['BW_3.CR2']);
  await w.keys('ArrowRight');
  await w.still();
  await w.sleep(300);
  assert.deepStrictEqual(await w.run("[...new Set(T.asked.map((a) => a.file))]"), ['BW_3.CR2', 'BW_4.CR2']);
}));

test('exposed with the list down: what was being made ahead stops', only, () => on(async (w) => {
  await w.run('T.slow = 150');
  await w.keys('F');
  await w.until("T.asked.some((a) => a.key === 'hp5~8')");
  await w.run("startDeveloping()");
  assert.strictEqual(await w.run('document.body.dataset.screen'), 'darkroom');
  await w.sleep(700);
  assert.ok(!(await w.run('T.busy')) && !(await w.run("T.asked.some((a) => a.key === 'hp5~collodion')")));
}));

test('an exposure given with the list down leaves it there; the film opens its window over it', only, () => on(async (w) => {
  await w.press(MODE('frame'));
  await w.keys('F', '+');
  await w.still();
  assert.deepStrictEqual([await w.has('.look-list'), await w.run('frameEv(curRoll(), S.focus.name) > 0'), await w.looks(3)], [true, true, [':']]);
  await w.keys('Escape');
  await w.press('.look-film');
  assert.ok(await w.has('.film-dlg'));
}));

for (const width of [1100, 1500]) {
  test(`in Bulgarian, ${width} wide`, only, () => on(async (w) => {
    await w.press(MODE('frame'), ROW('filter'), LINE('25'));
    assert.deepStrictEqual([await w.text('.look-scope'), await w.said(), await w.text(`${ROW('filter')} b`)], ['Филтър и хартия: само за кадър 3', 'Само за кадър 3: червен филтър', 'червен 25']);
    assert.strictEqual(await w.text(`${LINE('collodion')} b`), 'подобно на мокър колодий');
    // nothing of the column runs out of it or over the picture
    const out = await w.run(`(() => { const p = document.querySelector('#paper').getBoundingClientRect(), s = document.querySelector('.easel').getBoundingClientRect();
      return [...document.querySelectorAll('#looks *')].filter((e) => !e.closest('.look-thumb')).filter((e) => { const b = e.getBoundingClientRect(); return b.right > p.right || b.left < p.left || b.left < s.right || (e.matches('b, small, button, .look-scope') && e.scrollWidth > e.clientWidth + 1 && getComputedStyle(e).display !== 'inline'); }).map((e) => e.className + ' ' + e.innerText); })()`);
    assert.deepStrictEqual(out, []);
  }, { lang: 'bg', width }));
}
