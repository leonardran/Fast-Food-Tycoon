window.FF = window.FF || {};

FF.audio = (function () {
  'use strict';

  let ctx = null;
  let muted = false;

  function ensure() {
    if (!ctx) {
      const AC = window.AudioContext || window.webkitAudioContext;
      if (!AC) return null;
      ctx = new AC();
    }
    if (ctx.state === 'suspended') ctx.resume();
    return ctx;
  }

  function ready() {
    return !!ctx;
  }

  function setMuted(v) {
    muted = !!v;
  }

  function isMuted() { return muted; }

  function tone(freq, toFreq, dur, type, gain, delay) {
    const ac = ensure();
    if (!ac || muted) return;
    const t0 = ac.currentTime + (delay || 0);
    const osc = ac.createOscillator();
    const g = ac.createGain();
    osc.type = type || 'triangle';
    osc.frequency.setValueAtTime(freq, t0);
    if (toFreq && toFreq !== freq) osc.frequency.exponentialRampToValueAtTime(Math.max(40, toFreq), t0 + dur);
    g.gain.setValueAtTime(0.0001, t0);
    g.gain.exponentialRampToValueAtTime(gain || 0.08, t0 + 0.012);
    g.gain.exponentialRampToValueAtTime(0.0001, t0 + dur);
    osc.connect(g);
    g.connect(ac.destination);
    osc.start(t0);
    osc.stop(t0 + dur + 0.02);
  }

  function noise(dur, gain, highpass) {
    const ac = ensure();
    if (!ac || muted) return;
    const len = Math.floor(ac.sampleRate * dur);
    const buf = ac.createBuffer(1, len, ac.sampleRate);
    const data = buf.getChannelData(0);
    for (let i = 0; i < len; i++) {
      data[i] = (Math.random() * 2 - 1) * (1 - i / len);
    }
    const src = ac.createBufferSource();
    src.buffer = buf;
    const filter = ac.createBiquadFilter();
    filter.type = 'lowpass';
    filter.frequency.value = highpass || 900;
    const g = ac.createGain();
    g.gain.value = gain || 0.05;
    src.connect(filter);
    filter.connect(g);
    g.connect(ac.destination);
    src.start();
  }

  function click() {
    tone(720, 420, 0.07, 'triangle', 0.07);
  }

  function place() {
    noise(0.16, 0.11, 700);
    tone(220, 140, 0.13, 'sine', 0.11);
  }

  function cash() {
    tone(880, 960, 0.09, 'sine', 0.06);
    tone(1320, 1400, 0.1, 'sine', 0.045, 0.06);
  }

  function happy() {
    tone(660, 880, 0.1, 'sine', 0.045);
    tone(990, 1180, 0.12, 'sine', 0.035, 0.08);
  }

  function sizzle() {
    noise(0.14, 0.07, 4200);
    noise(0.16, 0.05, 3000);
  }

  function chime() {
    tone(1180, 1320, 0.09, 'sine', 0.045);
    tone(1560, 1720, 0.12, 'sine', 0.03, 0.07);
  }

  function ding() {
    tone(1240, 1240, 0.09, 'sine', 0.05);
    tone(1860, 1860, 0.16, 'sine', 0.03, 0.04);
  }

  function perfect() {
    tone(880, 1180, 0.1, 'triangle', 0.06);
    tone(1320, 1760, 0.16, 'triangle', 0.045, 0.08);
  }

  function pickup() {
    tone(520, 300, 0.09, 'sine', 0.05);
  }

  function bin() {
    noise(0.2, 0.08, 500);
  }

  function plate() {
    tone(420, 620, 0.07, 'triangle', 0.05);
    noise(0.09, 0.04, 2400);
  }

  function sad() {
    tone(300, 180, 0.2, 'square', 0.045);
  }

  function error() {
    tone(260, 190, 0.15, 'sawtooth', 0.05);
  }

  return {
    ready: ready,
    init: ensure,
    setMuted: setMuted,
    isMuted: isMuted,
    click: click,
    place: place,
    cash: cash,
    sizzle: sizzle,
    chime: chime,
    ding: ding,
    perfect: perfect,
    pickup: pickup,
    bin: bin,
    plate: plate,
    happy: happy,
    sad: sad,
    error: error
  };
})();
