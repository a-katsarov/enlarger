// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// Every code the updater can give the window (gui/updates.js and gui/update_platforms.js: an error of check or
// apply, or the reason a new version is not installed from here) has its words in English and in Bulgarian
// (gui/i18n.js, upd.err.CODE and upd.why.CODE); the window would otherwise say only "Something went wrong".
//
//   node --test desktop/tests/
const test = require('node:test');
const assert = require('node:assert');
const fs = require('fs');
const path = require('path');
const vm = require('vm');

const GUI = path.join(__dirname, '..', 'gui');
const read = (f) => fs.readFileSync(path.join(GUI, f), 'utf8');

function i18n() {
  const ctx = vm.createContext({});
  vm.runInContext(`${read('i18n.js')}\n;globalThis.I18N = I18N;`, ctx);
  return ctx.I18N;
}

const all = (re, text) => [...text.matchAll(re)].map((m) => m[1]);

// the codes the source gives, as it writes them
function codes() {
  const src = read('updates.js') + '\n' + read('update_platforms.js');
  const errors = new Set([
    ...all(/codeError\('([a-z_]+)'/g, src),
    ...all(/\berror: '([a-z_]+)'/g, src),
    ...all(/\bwhy: '([a-z_]+)'/g, src),
    ...all(/\breason = '([a-z_]+)'/g, src),
    ...all(/\|\| '([a-z_]+)'/g, src),                                              // e.code || 'network'
    ...[...src.matchAll(/e\.code = ([^;]+);/g)].flatMap((m) => all(/'([a-z_]+)'/g, m[1])),
    // errorCode's own (the system's errors as ours): its lower-case words but typeof's
    ...all(/'([a-z_]+)'/g, src.slice(src.indexOf('function errorCode'), src.indexOf('function createUpdater')))
      .filter((w) => w !== 'string'),
  ]);
  const reasons = new Set([...all(/\bwhy: '([a-z_]+)'/g, src), ...all(/\breason = '([a-z_]+)'/g, src)]);
  // main.js's own, of update:restart
  const main = read('main.js');
  const restart = main.slice(main.indexOf("'update:restart'"), main.indexOf("'update:restart'") + 600);
  for (const c of all(/\berror: '([a-z_]+)'/g, restart)) errors.add(c);
  return { errors, reasons };
}

test('the updater\'s codes are found in its source', () => {
  const { errors, reasons } = codes();
  for (const c of ['network', 'no_release', 'rate_limited', 'http', 'not_writable', 'no_space', 'failed', 'busy',
    'no_update', 'bad_signature', 'version_mismatch', 'stalled', 'bad_package', 'not_installed', 'not_packaged']) {
    assert.ok(errors.has(c), c);
  }
  for (const c of ['not_installed', 'not_packaged', 'no_asset', 'no_key', 'no_signature', 'version_mismatch']) assert.ok(reasons.has(c), c);
});

test('every code the updater gives has its words in English and Bulgarian', () => {
  const I18N = i18n();
  const { errors, reasons } = codes();
  const missing = [];
  for (const lang of ['en', 'bg']) {
    for (const c of errors) if (!I18N[lang][`upd.err.${c}`]) missing.push(`${lang} upd.err.${c}`);
    for (const c of reasons) if (!I18N[lang][`upd.why.${c}`]) missing.push(`${lang} upd.why.${c}`);
  }
  assert.deepStrictEqual(missing, []);
});
