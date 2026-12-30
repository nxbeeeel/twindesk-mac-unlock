// TwinDesk — Copyright (C) 2026 inukaasith. GPL-3.0, see LICENSE.
// Talk's "Type it" (viewer.js): the words go as the viewer's own keys, a few at a time, and Enter is never pressed.
'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const source = fs.readFileSync(path.join(__dirname, '../../android/app/src/main/assets/web/viewer.js'), 'utf8');

function fixture() {
  const sent = [], timers = [];
  const nodes = { video: { style: {}, addEventListener() {} }, 'pointer-cue': { style: {} }, audio: {}, overlay: { classList: { toggle() {} } }, kbd: { addEventListener() {}, blur() {} } };
  const window = { innerWidth: 800, innerHeight: 600, devicePixelRatio: 1, addEventListener() {}, TD: { send: (j) => sent.push(JSON.parse(j)), ready() {}, playing() {}, videoState() {} } };
  const document = { getElementById: (n) => nodes[n], addEventListener() {}, documentElement: { addEventListener() {} }, body: { appendChild() {}, classList: { toggle() {} } },
    createElement: () => ({ style: {}, getContext: () => ({ setTransform() {}, clearRect() {} }) }) };
  vm.runInNewContext(source, { window, document, console: { log() {} }, performance: { now: () => 0 }, requestAnimationFrame: () => 1, cancelAnimationFrame() {},
    setTimeout: (fn) => { timers.push(fn); return timers.length; }, clearTimeout() {} });
  const drain = () => { let turns = 0; while (timers.length) { timers.shift()(); assert.ok(++turns < 10000); } };
  return { sent, drain, recv: (m) => window.tdRecv(m) };
}

const downs = (sent) => sent.filter((m) => m.t === 'in.kd').map((m) => m.code);

{
  const f = fixture();
  f.recv({ t: 'type', text: 'Ab 1!' });
  f.drain();
  assert.deepEqual(downs(f.sent), ['ShiftLeft', 'KeyA', 'KeyB', 'Space', 'Digit1', 'ShiftLeft', 'Digit1']);
  assert.equal(f.sent.filter((m) => m.t === 'in.ku').length, f.sent.filter((m) => m.t === 'in.kd').length, 'every key comes up');
}

// Never Enter, whatever the words hold. Curly quotes and dashes a transcript may use become the plain key.
{
  const f = fixture();
  f.recv({ t: 'type', text: 'a\nb\r\tc don\u2019t \u201cx\u201d\u2026' });
  f.drain();
  const codes = downs(f.sent).filter((c) => c !== 'ShiftLeft');
  assert.ok(!codes.includes('Enter') && !codes.includes('Tab'));
  assert.deepEqual(codes, ['KeyA', 'Space', 'KeyB', 'Space', 'KeyC', 'Space', 'KeyD', 'KeyO', 'KeyN', 'Quote', 'KeyT', 'Space', 'Quote', 'KeyX', 'Quote', 'Period', 'Period', 'Period']);
}

// A long sentence goes a few keys at a time, and all of it arrives.
{
  const f = fixture();
  f.recv({ t: 'type', text: 'a'.repeat(700) });
  assert.ok(f.sent.length < 200, 'not all at once');
  f.drain();
  assert.equal(downs(f.sent).length, 700);
}

// Two in a row don't mix.
{
  const f = fixture();
  f.recv({ t: 'type', text: 'a'.repeat(100) });
  f.recv({ t: 'type', text: 'b'.repeat(3) });
  f.drain();
  assert.equal(downs(f.sent).join(), [...Array(100).fill('KeyA'), 'KeyB', 'KeyB', 'KeyB'].join());
}
console.log('viewer talk: ok');
