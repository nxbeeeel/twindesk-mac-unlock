// TwinDesk — Copyright (C) 2026 inukaasith. GPL-3.0, see LICENSE.
// A plugin's page records sound (phone.uses "record"): the page's side of it, and that the apps agree on what may be named.
'use strict';

const assert = require('assert');
const fs = require('fs');
const path = require('path');
const vm = require('vm');
const M = require('../plugin-model.js');

const root = path.join(__dirname, '../..');
const read = (f) => fs.readFileSync(path.join(root, f), 'utf8');

function page(activation) {
  const sent = [];
  const window = { TDPlugin: { call: (i, op, a) => sent.push({ i, op, a: JSON.parse(a) }), ready() {} }, __tdLook: { os: 'android', can: ['record'] } };
  const navigator = activation === undefined ? {} : { userActivation: { isActive: activation } };
  vm.runInNewContext(read('android/app/src/main/assets/web/plugin-bridge.js'), { window, navigator, JSON, Promise, Map, Set, Object, Error, String });
  return { sent, phone: window.TwinDesk.phone, td: window.__td };
}

(async () => {
  const p = page(true);
  const sound = p.phone.record();
  assert.strictEqual(p.sent[0].op, '@record');
  const done = p.phone.stopRecord();
  assert.strictEqual(p.sent[1].op, '@recordstop');
  p.td(p.sent[1].i, '', true);
  p.td(p.sent[0].i, '', { audio: 'QUJD', type: 'audio/mp4' });
  await done;
  assert.deepStrictEqual(await sound, { audio: 'QUJD', type: 'audio/mp4' });

  // Live: given a function, the app is asked to hand over what there is so far, until the recording ends.
  const l = page(true), heard = [];
  const live = l.phone.record((s) => heard.push(s.audio));
  assert.deepStrictEqual(l.sent[0].a, { live: true });
  l.td(-4, '', { audio: 'QUI=', type: 'audio/aac' });
  l.td(l.sent[0].i, '', { audio: 'QUJD', type: 'audio/aac' });
  await live;
  l.td(-4, '', { audio: 'late', type: 'audio/aac' });
  assert.deepStrictEqual(heard, ['QUI=']);
  assert.match(read('android/app/src/main/java/com/twindesk/android/PluginPages.kt'), /js\(-4, ""/);

  // Only from a tap: a page can't start it by itself.
  const quiet = page(false);
  await assert.rejects(quiet.phone.record(), /tap/);
  assert.strictEqual(quiet.sent.length, 0, 'nothing was asked of the app');

  assert.ok(M.PHONE_USES.includes('record'));
  const android = read('android/app/src/main/java/com/twindesk/android/PluginPages.kt').match(/val USES = setOf\(([^)]*)\)/)[1];
  assert.deepStrictEqual(android.match(/\w+/g).sort(), [...M.PHONE_USES].sort());
  assert.match(read('web/plugins.js'), /'@record': 'record', '@recordstop': 'record'/);
  assert.match(read('docs/plugins.md'), /`record\(\)`/);
  console.log('plugin page record: ok');
})().catch((e) => { console.error(e); process.exit(1); });
