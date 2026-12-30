// TwinDesk — Copyright (C) 2026 inukaasith. GPL-3.0, see LICENSE.
// Talk in Share screen (shared/voice-words.js): a phone's recording becomes words through FluidVoice on this
// computer. Only a phone that may control it, one recording at a time, and nothing is offered when it can't be done.
'use strict';

const assert = require('assert');
const http = require('http');
const { EventEmitter } = require('events');
const P = require('../protocol.js');
const { VoiceWords } = require('../voice-words.js');

const T = P.T;
const m4a = Buffer.concat([Buffer.from([0, 0, 0, 24]), Buffer.from('ftypM4A '), Buffer.alloc(40)]).toString('base64');

const adts = Buffer.concat([Buffer.from([0xff, 0xf1, 0x60, 0x40]), Buffer.alloc(40)]).toString('base64');

const wait = async (ok) => { for (let i = 0; i < 200 && !ok(); i++) await new Promise((r) => setTimeout(r, 5)); assert.ok(ok(), 'timed out'); };

function link(os = 'android') {
  const sent = [];
  const l = Object.assign(new EventEmitter(), { current: { os }, sendToClient: (m) => sent.push(m), sent });
  l.say = (t, m) => l.emit(`t:${t}`, { t, ...m });
  return l;
}

(async () => {
  const got = [];
  let reply = { status: 200, body: JSON.stringify({ text: '  open\nSafari \u202e please ' }) }, hold = null;
  const fluid = http.createServer((req, res) => {
    const parts = [];
    req.on('data', (c) => parts.push(c));
    req.on('end', () => {
      got.push({ method: req.method, url: req.url, origin: req.headers.origin, body: JSON.parse(Buffer.concat(parts).toString()) });
      const end = () => { res.writeHead(reply.status); res.end(reply.body); };
      if (hold) hold(end); else end();
    });
  });
  await new Promise((r) => fluid.listen(0, '127.0.0.1', r));
  const port = fluid.address().port;

  let may = true, there = port;
  const phone = link();
  new VoiceWords({ link: phone, allowed: () => may, port: () => there });

  const ask = async () => { const n = phone.sent.length; phone.say(T.VOICE_ASK); await wait(() => phone.sent.length > n); return phone.sent[n]; };
  const hear = async (q, audio = m4a) => { const n = phone.sent.length; phone.say(T.VOICE_HEAR, { q, audio }); await wait(() => phone.sent.length > n); return phone.sent[n]; };

  // There, and this phone may control the computer: Talk is offered. Nothing is sent to FluidVoice to find out.
  assert.deepStrictEqual(await ask(), { t: T.VOICE_STATE, ready: true, live: true });
  assert.strictEqual(got.length, 0);

  // The words come back as one plain line: no newline (nothing presses Enter), no direction overrides.
  assert.deepStrictEqual(await hear(1), { t: T.VOICE_WORDS, q: 1, text: 'open Safari please' });
  assert.deepStrictEqual(got[0], { method: 'POST', url: '/v1/transcribe', origin: undefined, body: { audioBase64: m4a, filename: 'voice.m4a' } });

  // Not allowed to control it: no Talk, and a recording sent anyway goes nowhere.
  may = false;
  assert.deepStrictEqual(await ask(), { t: T.VOICE_STATE, ready: false, live: true });
  assert.deepStrictEqual(await hear(2), { t: T.VOICE_WORDS, q: 2, e: 'not allowed' });
  assert.strictEqual(got.length, 1);
  may = true;

  // Too large, or not a recording: refused before FluidVoice hears of it.
  assert.strictEqual((await hear(3, m4a + 'A'.repeat(240000))).e, 'bad');
  assert.strictEqual((await hear(4, Buffer.from('not a recording at all').toString('base64'))).e, 'bad');
  assert.strictEqual((await hear(5, 7)).e, 'bad');
  assert.strictEqual(got.length, 1);

  // One at a time, across every phone.
  let release;
  hold = (end) => { release = end; };
  const other = link();
  new VoiceWords({ link: other, allowed: () => true, port: () => there });
  const n = phone.sent.length;
  phone.say(T.VOICE_HEAR, { q: 6, audio: m4a });
  await wait(() => release);
  // A live look is skipped while one is in hand. A final one waits its turn: it is never refused.
  other.say(T.VOICE_HEAR, { q: 7, audio: adts, live: true });
  await wait(() => other.sent.length === 1);
  assert.deepStrictEqual(other.sent[0], { t: T.VOICE_WORDS, q: 7, e: 'busy' });
  other.say(T.VOICE_HEAR, { q: 70, audio: adts });
  await new Promise((r) => setTimeout(r, 30));
  assert.strictEqual(got.length, 2, 'still one at a time');
  assert.strictEqual(other.sent.length, 1);
  hold = null;
  release();
  await wait(() => phone.sent.length > n && other.sent.length === 2);
  assert.strictEqual(phone.sent[n].text, 'open Safari please');
  assert.deepStrictEqual(other.sent[1], { t: T.VOICE_WORDS, q: 70, text: 'open Safari please' });

  // What is there so far of an ADTS recording is heard too, under its own name and the same limit.
  assert.strictEqual((await hear(71, adts)).text, 'open Safari please');
  assert.deepStrictEqual(got[got.length - 1].body, { audioBase64: adts, filename: 'voice.aac' });
  assert.strictEqual((await hear(72, adts + 'A'.repeat(240000))).e, 'bad');
  got.pop();

  // Control taken away, or another device in that place, while it listened: the words are not handed over.
  hold = (end) => { may = false; end(); };
  assert.deepStrictEqual(await hear(8), { t: T.VOICE_WORDS, q: 8, e: 'not allowed' });
  may = true;
  hold = (end) => { phone.current = { os: 'android' }; end(); };
  const before = phone.sent.length;
  phone.say(T.VOICE_HEAR, { q: 9, audio: m4a });
  await wait(() => got.length === 5);
  await new Promise((r) => setTimeout(r, 60));
  assert.strictEqual(phone.sent.length, before, 'the device that came after hears nothing');
  hold = null;

  // FluidVoice answering wrongly, or not there.
  reply = { status: 500, body: '{}' };
  assert.strictEqual((await hear(10)).e, 'no voice');
  reply = { status: 200, body: 'x'.repeat(300 * 1024) };
  assert.strictEqual((await hear(11)).e, 'no voice');
  await new Promise((r) => fluid.close(r));
  assert.deepStrictEqual(await ask(), { t: T.VOICE_STATE, ready: false, live: true });
  assert.strictEqual((await hear(12)).e, 'no voice');

  // A computer on that session, or nobody, is never answered.
  const pc = link('win');
  new VoiceWords({ link: pc, allowed: () => true, port: () => there });
  pc.say(T.VOICE_ASK);
  pc.say(T.VOICE_HEAR, { q: 1, audio: m4a });
  await new Promise((r) => setTimeout(r, 30));
  assert.strictEqual(pc.sent.length, 0);

  // The default is FluidVoice's own port.
  assert.strictEqual(require('../voice-words.js').PORT, 47733);
  console.log('voice words: ok');
})().catch((e) => { console.error(e); process.exit(1); });
