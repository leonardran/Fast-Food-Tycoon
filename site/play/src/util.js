window.FF = window.FF || {};

FF.util = (function () {
  'use strict';

  function clamp(v, a, b) { return v < a ? a : (v > b ? b : v); }
  function lerp(a, b, t) { return a + (b - a) * t; }
  function rand(a, b) { return a + Math.random() * (b - a); }
  function randInt(a, b) { return Math.floor(a + Math.random() * (b - a + 1)); }
  function pick(arr) { return arr[Math.floor(Math.random() * arr.length)]; }

  function hash(x, y) {
    let h = (x | 0) * 374761393 + (y | 0) * 668265263;
    h = (h ^ (h >> 13)) * 1274126177;
    h = h ^ (h >> 16);
    return ((h >>> 0) % 100003) / 100003;
  }

  function commas(s) {
    return s.replace(/\B(?=(\d{3})+(?!\d))/g, ',');
  }

  function money(n) {
    const sign = n < 0 ? '-' : '';
    return sign + '$' + commas(Math.abs(n).toFixed(2));
  }

  function money0(n) {
    const sign = n < 0 ? '-' : '';
    return sign + '$' + commas(String(Math.round(Math.abs(n))));
  }

  function pad2(n) { return (n < 10 ? '0' : '') + Math.floor(n); }

  function clockText(minutes) {
    const m = ((minutes % 1440) + 1440) % 1440;
    return pad2(m / 60) + ':' + pad2(m % 60);
  }

  function roundRect(ctx, x, y, w, h, r) {
    const rr = Math.min(r, Math.abs(w) / 2, Math.abs(h) / 2);
    ctx.beginPath();
    ctx.moveTo(x + rr, y);
    ctx.arcTo(x + w, y, x + w, y + h, rr);
    ctx.arcTo(x + w, y + h, x, y + h, rr);
    ctx.arcTo(x, y + h, x, y, rr);
    ctx.arcTo(x, y, x + w, y, rr);
    ctx.closePath();
  }

  function dist(ax, ay, bx, by) {
    const dx = ax - bx, dy = ay - by;
    return Math.sqrt(dx * dx + dy * dy);
  }

  return {
    clamp: clamp,
    lerp: lerp,
    rand: rand,
    randInt: randInt,
    pick: pick,
    hash: hash,
    money: money,
    money0: money0,
    clockText: clockText,
    roundRect: roundRect,
    dist: dist
  };
})();
