// TwinDesk — Copyright (C) 2026 inukaasith. GPL-3.0, see LICENSE.
// Talk in the phone's Share screen: a recording made there becomes words through FluidVoice on this computer
// (github.com/altic-dev/FluidVoice, its Local API). None of its code is here. The phone types the words or
// hands them on itself, after showing them: nothing here presses a key.
//   phone → here  voice.ask                  here → phone  voice.state {ready}
//   phone → here  voice.hear {q, audio}      here → phone  voice.words {q, text} or {q, e: 'not allowed'|'busy'|'bad'|'no voice'}
// Only for a paired phone that may control this computer (allowed()), and one recording at a time.
'use strict';

const http = require('http');
const net = require('net');
const P = require('./protocol.js');

const T = P.T;
const PORT = 47733; // FluidVoice's own
const MAX_SOUND = 240000; // base64 characters: what one message from the phone holds
const MAX_REPLY = 256 * 1024;
const MAX_WORDS = 4000;

let busy = false; // one FluidVoice, whichever phone asks

// An m4a in base64, as TwinDesk records it.
const recording = (audio) => typeof audio === 'string' && audio.length > 0 && audio.length <= MAX_SOUND
  && /^[A-Za-z0-9+/]+={0,2}$/.test(audio) && Buffer.from(audio.slice(0, 16), 'base64').toString('latin1', 4, 8) === 'ftyp';

// One plain line. The two joiners stay: Malayalam and others need them.
const clean = (text) => text.replace(/(?![\u200c\u200d])[\p{Cc}\p{Cf}\p{Zl}\p{Zp}]/gu, ' ').replace(/\s+/g, ' ').trim().slice(0, MAX_WORDS);

// Is anything listening where FluidVoice does? Nothing is sent to find out.
const listening = (port) => new Promise((resolve) => {
  const socket = net.connect({ host: '127.0.0.1', port });
  const done = (yes) => { socket.destroy(); resolve(yes); };
  socket.setTimeout(1000, () => done(false));
  socket.on('connect', () => done(true));
  socket.on('error', () => done(false));
});

// The words, or a rejection: it isn't there, or its answer wasn't one.
function transcribe(audio, port, timeout) {
  return new Promise((resolve, reject) => {
    const data = Buffer.from(JSON.stringify({ audioBase64: audio, filename: 'voice.m4a' }));
    // No Origin header: FluidVoice refuses a request that has one.
    const req = http.request({ host: '127.0.0.1', port, method: 'POST', path: '/v1/transcribe', headers: { 'content-type': 'application/json', 'content-length': data.length }, agent: false }, (res) => {
      const parts = [];
      let size = 0;
      res.on('data', (c) => { size += c.length; if (size > MAX_REPLY) req.destroy(); else parts.push(c); });
      res.on('end', () => {
        let json = null;
        try { json = JSON.parse(Buffer.concat(parts).toString('utf8')); } catch { /* not JSON */ }
        if (res.statusCode !== 200 || !json || typeof json.text !== 'string') reject(new Error('bad reply'));
        else resolve(clean(json.text));
      });
      res.on('error', reject);
    });
    const timer = setTimeout(() => req.destroy(), timeout);
    req.on('error', reject);
    req.on('close', () => { clearTimeout(timer); reject(new Error('closed')); }); // ignored once settled
    req.end(data);
  });
}

class VoiceWords {
  // link: one phone's session (on('t:<type>'), current, sendToClient); allowed(): it may control this computer now.
  constructor({ link, allowed, port = () => PORT, timeout = 30000 }) {
    Object.assign(this, { link, allowed, port, timeout });
    const on = (t, fn) => link.on(`t:${t}`, (m) => link.current && P.isPhoneOs(link.current.os) && fn(m || {}));
    on(T.VOICE_ASK, () => this._ask());
    on(T.VOICE_HEAR, (m) => this._hear(m));
  }

  // Answers only the device that asked, if it is still the one there.
  _reply(to, m) { if (this.link.current === to) this.link.sendToClient(m); }

  async _ask() {
    const to = this.link.current;
    const ready = !!this.allowed() && await listening(this.port());
    this._reply(to, { t: T.VOICE_STATE, ready });
  }

  async _hear({ q, audio }) {
    if (typeof q !== 'number') return;
    const to = this.link.current;
    const say = (a) => this._reply(to, { t: T.VOICE_WORDS, q, ...a });
    if (!this.allowed()) return say({ e: 'not allowed' });
    if (!recording(audio)) return say({ e: 'bad' });
    if (busy) return say({ e: 'busy' });
    busy = true;
    try {
      const text = await transcribe(audio, this.port(), this.timeout);
      say(this.allowed() ? { text } : { e: 'not allowed' });
    } catch {
      say({ e: 'no voice' });
    } finally {
      busy = false;
    }
  }
}

module.exports = { VoiceWords, PORT };
