window.FF = window.FF || {};

FF.game = (function () {
  'use strict';

  const U = FF.util;
  const R = FF.renderer;

  const SAVE_KEY = 'fastfood-tycoon-save-v1';
  const TIME_RATE = 6;          // in-game minutes per real second at 1x
  const DAY_START = 6 * 60;
  const DAY_END = 24 * 60;
  const START_CLOCK = 7 * 60;
  const TUT_STEPS = 4;

  let state = null;
  let map = null;
  let ui = null;
  let last = 0;
  let autosave = 0;
  let hudTimer = 0;
  let started = false;
  let booted = false;

  const keys = {};

  function makeState() {
    return {
      cash: FF.economy.START_CASH,
      rep: FF.economy.START_REP,
      day: 1,
      clock: START_CLOCK,
      speed: 1,
      muted: false,
      t: 0,
      tutorialStep: 0,
      tutorialDismissed: false,
      panelOpened: false,
      stats: { served: 0, walkoffs: 0, revenue: 0 },
      mode: 'town',
      power: { traffic: 0, tips: 0, rails: 0 },
      shops: [],
      nextShopId: 1,
      effects: [],
      cam: { x: 8, y: 32.5, zoom: 1.15 },
      hover: null,
      selected: null,
      buildTarget: null
    };
  }

  function start() {
    if (started) return;
    started = true;

    map = FF.map.create();
    ui = FF.ui;
    R.init(document.getElementById('town'));

    state = load();
    if (!state) state = makeState();

    ui.init({
      setSpeed: setSpeed,
      toggleSound: toggleSound,
      newGame: newGame,
      dismissTutorial: dismissTutorial,
      closePanels: closePanels,
      priceDelta: priceDelta,
      itemPrice: itemPrice,
      itemToggle: itemToggle,
      toggleShop: toggleShop,
      build: buildAtTarget,
      visitShop: visitShop,
      exitVisit: exitVisit,
      hire: hire,
      fire: fireStaff,
      upgrade: upgradeGrill,
      power: buyPower,
      begin: beginGame,
      hasSave: hasSave,
      chainInfo: chainInfo,
      newGame: newGame
    });

    FF.audio.setMuted(state.muted);

    setupInput();
    clampCam();
    ui.tick(state, map);

    const search = (typeof location !== 'undefined' && location.search) || '';
    const skipStart = search.indexOf('demo=visit') >= 0 || search.indexOf('skipstart') >= 0;

    if (search.indexOf('demo=visit') >= 0 && !state.shops.length) {
      const demoShop = FF.shops.create(state, map, 1, 34, 'stand');
      if (demoShop) {
        state.tutorialStep = 3;
        ui.hideStart();
        FF.visit.enter(state, demoShop, map);
        ui.enterVisit(state, demoShop, map);
        document.body.classList.add('visiting');
      }
    }

    if (!skipStart) {
      state.speed = 0;
      return;
    }

    beginGame();
  }

  function beginGame() {
    if (booted) return;
    booted = true;
    ui.hideStart();
    state.speed = state.speed === 0 ? 1 : state.speed;
    clampCam();
    last = performance.now();
    requestAnimationFrame(frame);
  }

  function chainInfo() {
    if (!state) return null;
    return {
      cash: state.cash,
      day: state.day,
      rep: state.rep,
      shops: state.shops.length,
      served: state.stats.served
    };
  }

  function hasSave() {
    try {
      return !!localStorage.getItem(SAVE_KEY);
    } catch (e) {
      return false;
    }
  }

  // ---------------------------------------------------------------- clock

  function advanceClock(dtScaled) {
    state.clock += dtScaled * TIME_RATE;

    if (state.clock >= DAY_END) {
      state.clock = DAY_START + (state.clock - DAY_END);
      state.day += 1;
      let wages = 0;
      let rent = 0;
      for (let i = 0; i < state.shops.length; i++) {
        const shop = state.shops[i];
        shop.servedToday = 0;
        shop.takingsToday = 0;
        wages += FF.shops.wages(shop);
        rent += shop.rent || 0;
      }

      const owed = wages + rent;
      const paidWages = FF.economy.payWages(state, wages);
      const paidRent = FF.economy.payWages(state, rent);
      const short = (wages - paidWages) + (rent - paidRent);

      if (owed > 0) {
        let msg = 'Day ' + state.day + ' · ' + U.money0(wages) + ' wages';
        if (rent > 0) msg += ' · ' + U.money0(rent) + ' rent';
        if (short > 0.5) msg += ' · short ' + U.money0(short);
        ui.toast(msg);
      } else {
        ui.toast('Day ' + state.day + ' — the town is hungry again.');
      }
    }
  }

  // ---------------------------------------------------------------- town

  // reputation opens districts; announce each one the moment it opens
  function syncDistricts() {
    const fresh = FF.map.syncUnlocked(map, state.rep);
    if (!fresh.length) return;
    const d = fresh[0];
    ui.toast(d.name + ' unlocked — ' + d.crowd.toLowerCase() + ' are about.');
    FF.audio.happy();
    save();
  }

  // ---------------------------------------------------------------- actions

  function setSpeed(n) {
    state.speed = U.clamp(n, 0, 4);
    if (state.speed !== 0 && state.speed !== 1 && state.speed !== 2 && state.speed !== 4) {
      state.speed = 1;
    }
  }

  function toggleSound() {
    state.muted = !state.muted;
    FF.audio.setMuted(state.muted);
    if (!state.muted) FF.audio.click();
  }

  function dismissTutorial() {
    state.tutorialDismissed = true;
    ui.closePanels(state);
  }

  function closePanels() {
    if (state.mode === 'visit') { exitVisit(); return; }
    ui.closePanels(state);
  }

  function priceDelta(d) {
    itemPrice('burger', Math.sign(d));
  }

  function itemPrice(id, dir) {
    if (state.mode === 'visit' || state.selected == null) return;
    if (!dir) return;
    const shop = FF.shops.shopById(state, state.selected);
    if (!shop) return;
    if (!FF.shops.itemUnlocked(id, state.rep)) return;
    FF.shops.setItemPrice(shop, id, FF.shops.itemPrice(shop, id) + dir * FF.shops.ITEM_STEP);
    ui.updateShopPanel(state, shop, true);
    FF.audio.click();
    save();
  }

  function itemToggle(id) {
    if (state.mode === 'visit' || state.selected == null) return;
    const shop = FF.shops.shopById(state, state.selected);
    if (!shop) return;
    if (!FF.shops.itemUnlocked(id, state.rep)) return;
    const on = FF.shops.toggleItem(shop, id);
    ui.toast(FF.shops.itemName(id) + (on ? ' is on the board.' : ' is off the board.'));
    ui.updateShopPanel(state, shop, true);
    FF.audio.click();
    save();
  }

  function toggleShop() {
    if (state.mode === 'visit' || state.selected == null) return;
    const shop = FF.shops.shopById(state, state.selected);
    if (!shop) return;
    FF.shops.toggleOpen(state, shop);
    ui.updateShopPanel(state, shop, true);
    FF.audio.click();
    save();
  }

  function buildAtTarget(typeId) {
    const target = state.buildTarget;
    if (!target) return;

    const type = FF.shops.TYPES[typeId] || FF.shops.TYPES.stand;

    if (!FF.shops.typeUnlocked(type.id, state.rep)) {
      ui.toast(type.name + ' needs reputation ' + type.rep + '.');
      FF.audio.error();
      return;
    }

    const shop = FF.shops.create(state, map, target.x, target.y, type.id);

    if (shop === false) {
      ui.toast('Not enough cash — serve a few more customers.');
      FF.audio.error();
      return;
    }
    if (!shop) return;

    FF.audio.place();
    state.effects.push({
      kind: 'ring',
      x: target.x + 0.5,
      y: target.y + 0.5,
      t: 0,
      life: 0.65
    });
    ui.closePanels(state);
    selectShop(shop.id);
    save();
  }

  function staffRole(role) {
    if (state.selected == null) return null;
    return FF.shops.shopById(state, state.selected);
  }

  function hire(role) {
    const shop = staffRole(role);
    if (!shop) return;

    const res = FF.shops.hire(state, shop, role);
    if (res === 'cash') {
      ui.toast('Not enough cash for a ' + role + '.');
      FF.audio.error();
      return;
    }
    if (res === 'max') {
      ui.toast('That is as many ' + role + 's as this shop takes.');
      FF.audio.error();
      return;
    }

    FF.audio.click();
    ui.updateShopPanel(state, shop, true);
    save();
  }

  function fireStaff(role) {
    const shop = staffRole(role);
    if (!shop) return;
    const res = FF.shops.fire(shop, role);
    if (res === 'none') return;
    FF.audio.click();
    ui.updateShopPanel(state, shop, true);
    save();
  }

  function upgradeGrill() {
    const shop = staffRole('grill');
    if (!shop) return;

    const res = FF.shops.upgrade(state, shop);
    if (res === 'cash') {
      ui.toast('Not enough cash for the faster grill.');
      FF.audio.error();
      return;
    }
    if (res === 'max') {
      ui.toast('The grill is already as fast as it gets.');
      FF.audio.error();
      return;
    }

    FF.audio.place();
    ui.updateShopPanel(state, shop, true);
    save();
  }

  function buyPower(kind) {
    const def = FF.shops.POWERS[kind];
    if (!def) return;
    if (state.power[kind] > 0) {
      ui.toast(def.name + ' is running for another ' + Math.ceil(state.power[kind]) + 's.');
      return;
    }
    if (!FF.economy.spend(state, def.cost)) {
      ui.toast('Not enough cash for ' + def.name.toLowerCase() + '.');
      FF.audio.error();
      return;
    }
    state.power[kind] = def.dur;
    FF.audio.cash();
    ui.toast(def.name + ' — ' + def.dur + ' seconds.');
    ui.updateShopPanel(state, staffRole('power'), true);
    save();
  }

  function visitShop() {
    if (state.selected == null) return;
    const shop = FF.shops.shopById(state, state.selected);
    if (!shop) return;
    if (!shop.open) {
      ui.toast('Open the shop before you step behind the counter.');
      FF.audio.error();
      return;
    }
    FF.visit.enter(state, shop, map);
    ui.enterVisit(state, shop, map);
    document.body.classList.add('visiting');
    FF.audio.click();
    save();
  }

  function exitVisit() {
    if (state.mode !== 'visit') return;
    FF.visit.exit(state);
    ui.exitVisit(state);
    document.body.classList.remove('visiting');
    FF.audio.click();
    save();
  }

  function selectShop(id) {
    const shop = FF.shops.shopById(state, id);
    if (!shop) return;
    state.selected = id;
    state.buildTarget = null;
    state.panelOpened = true;
    ui.showShop(state, map, shop);
  }

  function newGame(quiet) {
    if (!quiet && !confirm('Start a new chain? Your current town will be lost.')) return;

    try { localStorage.removeItem(SAVE_KEY); } catch (e) { /* ignore */ }

    if (FF.visit.active()) {
      FF.visit.exit(state);
      ui.exitVisit(state);
    }

    state = makeState();
    map = FF.map.create();
    FF.customers.reset();
    FF.audio.setMuted(state.muted);
    ui.reset(state, map);
    R.resize();
    clampCam();
    save();
    if (!quiet) ui.toast('A fresh start — one stand, one town.');
  }

  // ---------------------------------------------------------------- input

  function setupInput() {
    const canvas = document.getElementById('town');
    const pointers = new Map();
    let down = false;
    let dragging = false;
    let moved = 0;
    let pinchDist = 0;
    let handledAt = -1e9;

    canvas.addEventListener('pointerdown', function (e) {
      FF.audio.init();
      if (e.pointerType === 'mouse' && e.button !== 0) return;

      try { canvas.setPointerCapture(e.pointerId); } catch (err) { /* ignore */ }
      pointers.set(e.pointerId, { x: e.clientX, y: e.clientY });

      if (pointers.size === 1) {
        down = true;
        dragging = false;
        moved = 0;
      } else if (pointers.size === 2) {
        const pts = Array.from(pointers.values());
        pinchDist = Math.hypot(pts[0].x - pts[1].x, pts[0].y - pts[1].y);
        dragging = true;
      }
    });

    canvas.addEventListener('pointermove', function (e) {
      const p = pointers.get(e.pointerId);

      if (!p) {
        if (e.pointerType === 'mouse') updateHover(e.clientX, e.clientY);
        return;
      }

      const dx = e.clientX - p.x;
      const dy = e.clientY - p.y;
      p.x = e.clientX;
      p.y = e.clientY;

      if (state.mode === 'visit') return;

      if (pointers.size === 1) {
        moved += Math.abs(dx) + Math.abs(dy);
        if (moved > 5) {
          dragging = true;
          const s = R.tileSize(state.cam);
          state.cam.x -= dx / s;
          state.cam.y -= dy / s;
          clampCam();
          updateHover(e.clientX, e.clientY);
        }
      } else if (pointers.size === 2) {
        const pts = Array.from(pointers.values());
        const d = Math.hypot(pts[0].x - pts[1].x, pts[0].y - pts[1].y);
        if (pinchDist > 0 && d > 0) {
          zoomAt((pts[0].x + pts[1].x) / 2, (pts[0].y + pts[1].y) / 2, d / pinchDist);
        }
        pinchDist = d;
      }
    });

    function endPointer(e) {
      pointers.delete(e.pointerId);

      if (pointers.size === 0) {
        if (down && !dragging) {
          clickAt(e.clientX, e.clientY);
          handledAt = performance.now();
        }
        down = false;
        dragging = false;
        pinchDist = 0;
      } else if (pointers.size === 1) {
        moved = 999;
        dragging = false;
        pinchDist = 0;
      }
    }

    canvas.addEventListener('pointerup', endPointer);
    canvas.addEventListener('pointercancel', endPointer);

    canvas.addEventListener('click', function (e) {
      if (performance.now() - handledAt < 700) return;
      FF.audio.init();
      clickAt(e.clientX, e.clientY);
    });

    canvas.addEventListener('wheel', function (e) {
      if (state.mode === 'visit') return;
      e.preventDefault();
      zoomAt(e.clientX, e.clientY, Math.exp(-e.deltaY * 0.0012));
    }, { passive: false });

    canvas.addEventListener('pointerleave', function () {
      state.hover = null;
    });

    window.addEventListener('keydown', function (e) {
      keys[e.key.toLowerCase()] = true;

      if (e.key === ' ') {
        e.preventDefault();
        setSpeed(state.speed === 0 ? 1 : 0);
      } else if (e.key === '1') {
        setSpeed(1);
      } else if (e.key === '2') {
        setSpeed(2);
      } else if (e.key === '4') {
        setSpeed(4);
      } else if (e.key === '0') {
        setSpeed(0);
      } else if (e.key === 'Escape') {
        if (state.mode === 'visit') exitVisit();
        else ui.closePanels(state);
      }
    });

    window.addEventListener('keyup', function (e) {
      keys[e.key.toLowerCase()] = false;
    });

    window.addEventListener('resize', function () {
      R.resize();
      clampCam();
    });
  }

  function updateHover(clientX, clientY) {
    const w = R.screenToWorld(state.cam, clientX, clientY);
    const x = Math.floor(w.x);
    const y = Math.floor(w.y);

    if (x < 0 || y < 0 || x >= map.W || y >= map.H) {
      state.hover = null;
      return;
    }
    state.hover = { x: x, y: y };
  }

  function zoomAt(clientX, clientY, factor) {
    const before = R.screenToWorld(state.cam, clientX, clientY);
    state.cam.zoom = U.clamp(state.cam.zoom * factor, 0.45, 2.6);
    const after = R.screenToWorld(state.cam, clientX, clientY);
    state.cam.x += before.x - after.x;
    state.cam.y += before.y - after.y;
    clampCam();
  }

  function clampCam() {
    const s = R.tileSize(state.cam);
    const halfW = window.innerWidth / 2 / s;
    const halfH = window.innerHeight / 2 / s;

    if (halfW * 2 < map.W) {
      state.cam.x = U.clamp(state.cam.x, halfW - 1, map.W - halfW + 1);
    } else {
      state.cam.x = map.W / 2;
    }

    if (halfH * 2 < map.H) {
      state.cam.y = U.clamp(state.cam.y, halfH - 1, map.H - halfH + 1);
    } else {
      state.cam.y = map.H / 2;
    }
  }

  function clickAt(clientX, clientY) {
    if (state.mode === 'visit') {
      FF.visit.click(state, clientX, clientY);
      return;
    }

    const w = R.screenToWorld(state.cam, clientX, clientY);
    const x = Math.floor(w.x);
    const y = Math.floor(w.y);

    if (x < 0 || y < 0 || x >= map.W || y >= map.H) {
      ui.closePanels(state);
      return;
    }

    const shop = FF.shops.shopAt(state, x, y);
    if (shop) {
      selectShop(shop.id);
      return;
    }

    const tile = FF.map.tileAt(map, x, y);
    if (tile && tile.t === 'plot' && tile.plot && !tile.plot.shopId && FF.map.isUnlocked(map, x, y)) {
      state.buildTarget = { x: x, y: y };
      state.selected = null;
      updateHover(clientX, clientY);
      ui.showBuild(state, map, x, y, clientX, clientY);
      FF.audio.click();
      return;
    }

    ui.closePanels(state);
  }

  function keyboardPan(dt) {
    if (state.mode === 'visit') return;
    let dx = 0, dy = 0;
    if (keys['arrowleft'] || keys['a']) dx += 1;
    if (keys['arrowright'] || keys['d']) dx -= 1;
    if (keys['arrowup'] || keys['w']) dy += 1;
    if (keys['arrowdown'] || keys['s']) dy -= 1;
    if (!dx && !dy) return;

    const speed = 13;
    state.cam.x += dx * speed * dt;
    state.cam.y += dy * speed * dt;
    clampCam();
  }

  // ---------------------------------------------------------------- loop

  function frame(now) {
    const dtReal = Math.min(0.05, (now - last) / 1000);
    last = now;
    state.t += dtReal;

    if (state.speed > 0) {
      const dt = dtReal * state.speed;
      advanceClock(dt);
      tickPower(dtReal * state.speed);
      FF.customers.update(state, map, dt);
      FF.shops.update(state, map, dt, FF.customers);
      syncDistricts();
    }

    updateEffects(dtReal);
    checkTutorial();

    if (state.mode === 'visit') {
      FF.visit.update(state, state.speed > 0 ? dtReal * state.speed : 0);
      FF.visit.render(state, state.t);
    } else {
      keyboardPan(dtReal);
      R.draw(state, map, FF.customers.list, state.t);
    }

    hudTimer += dtReal;
    if (hudTimer > 0.12) {
      hudTimer = 0;
      ui.tick(state, map);
    }

    autosave += dtReal;
    if (autosave > 4) {
      autosave = 0;
      save();
    }

    requestAnimationFrame(frame);
  }

  function tickPower(dt) {
    const p = state.power;
    let changed = false;
    if (p.traffic > 0) { p.traffic = Math.max(0, p.traffic - dt); changed = true; }
    if (p.tips > 0) { p.tips = Math.max(0, p.tips - dt); changed = true; }
    if (p.rails > 0) { p.rails = Math.max(0, p.rails - dt); changed = true; }
    if (changed) FF.shops.setRails(p.rails > 0);
  }

  function updateEffects(dt) {
    for (let i = state.effects.length - 1; i >= 0; i--) {
      const e = state.effects[i];
      e.t += dt;
      if (e.t >= e.life) state.effects.splice(i, 1);
    }
  }

  function checkTutorial() {
    if (state.tutorialDismissed) return;

    if (state.tutorialStep === 0 && state.shops.length >= 1) {
      state.tutorialStep = 1;
      save();
    } else if (state.tutorialStep === 1 && state.panelOpened) {
      state.tutorialStep = 2;
      save();
    } else if (state.tutorialStep === 2 && state.stats.served >= 1) {
      state.tutorialStep = 3;
      save();
    }
  }

  // ---------------------------------------------------------------- saving

  function save() {
    if (!state) return;
    try {
      const data = {
        v: 1,
        cash: state.cash,
        rep: state.rep,
        day: state.day,
        clock: state.clock,
        speed: state.speed,
        muted: state.muted,
        tutorialStep: state.tutorialStep,
        tutorialDismissed: state.tutorialDismissed,
        stats: state.stats,
        nextShopId: state.nextShopId,
        districts: FF.map.unlockedIds(map),
        shops: state.shops.map(function (s) {
          return {
            id: s.id,
            type: s.type,
            x: s.x,
            y: s.y,
            price: s.price,
            menu: s.menu ? JSON.parse(JSON.stringify(s.menu)) : null,
            open: s.open,
            takings: s.takings,
            takingsToday: s.takingsToday || 0,
            served: s.served,
            cooks: s.cooks,
            cashiers: s.cashiers,
            grill: s.grill
          };
        })
      };
      localStorage.setItem(SAVE_KEY, JSON.stringify(data));
    } catch (e) { /* saving is best effort */ }
  }

  function load() {
    let raw = null;
    try { raw = localStorage.getItem(SAVE_KEY); } catch (e) { raw = null; }
    if (!raw) return null;

    let data;
    try { data = JSON.parse(raw); } catch (e) { return null; }
    if (!data || data.v !== 1) return null;

    const st = makeState();
    st.cash = Number(data.cash);
    st.rep = U.clamp(Number(data.rep), 0, 100);
    st.day = Math.max(1, Number(data.day) || 1);
    st.clock = Number(data.clock) || START_CLOCK;
    st.speed = [0, 1, 2, 4].indexOf(Number(data.speed)) >= 0 ? Number(data.speed) : 1;
    st.muted = !!data.muted;
    st.tutorialStep = U.clamp(Number(data.tutorialStep) || 0, 0, TUT_STEPS - 1);
    st.tutorialDismissed = !!data.tutorialDismissed;
    st.nextShopId = Math.max(1, Number(data.nextShopId) || 1);

    // open the districts this chain has earned before its shops are restored
    FF.map.applyUnlocked(map, data.districts, st.rep);

    if (data.power) {
      st.power.traffic = Number(data.power.traffic) || 0;
      st.power.tips = Number(data.power.tips) || 0;
      st.power.rails = Number(data.power.rails) || 0;
    }

    if (data.stats) {
      st.stats.served = Number(data.stats.served) || 0;
      st.stats.walkoffs = Number(data.stats.walkoffs) || 0;
      st.stats.revenue = Number(data.stats.revenue) || 0;
    }

    if (Array.isArray(data.shops)) {
      for (let i = 0; i < data.shops.length; i++) {
        FF.shops.restore(st, map, data.shops[i]);
      }
    }

    if (!isFinite(st.cash)) st.cash = FF.economy.START_CASH;
    return st;
  }

  // ---------------------------------------------------------------- boot

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', start);
  } else {
    start();
  }

  return { start: start };
})();
