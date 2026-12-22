window.FF = window.FF || {};

FF.visit = (function () {
  'use strict';

  const U = FF.util;
  const V3 = FF.view3d;

  const ROOM = { x0: -5.4, x1: 5.4, z0: -6.4, z1: 3.4, ceil: 3.05 };
  const COUNTER = { x0: -2.9, x1: 2.9, y0: 0, y1: 1.02, z0: -2.02, z1: 0.3 };
  const TOP = COUNTER.y1 + 0.01;

  // the grill in the far half of the counter: tap it and a patty goes on
  const GRILL = { x0: -2.6, x1: -0.75, z0: -1.82, z1: -1.28, y0: 1.02, y1: 1.1 };
  const SLOT_X = [-2.36, -1.86, -1.36, -0.98];
  const SLOT_Z = -1.55;

  // the ready tray: finished burgers wait here, one tap on a customer hands one over
  const TRAY = { x0: -1.55, x1: 1.05, z0: -0.9, z1: -0.12 };
  const READY_X = [-1.24, -0.7, -0.16, 0.38];
  const READY_Z = -0.52;

  // dressing on the front worktop, either side of the tray
  const NAPKINS = { x0: -2.85, x1: -2.3, z0: -0.88, z1: -0.14 };
  const SAUCE = { x0: -2.2, x1: -1.66, z0: -0.88, z1: -0.14 };
  const BAGS = { x0: 1.2, x1: 2.06, z0: -0.86, z1: -0.16 };

  const REGISTER = { x0: 2.26, x1: 2.82, y0: 1.02, y1: 1.3, z0: -0.78, z1: -0.2 };
  const QUEUE_Z = -2.3;
  const SLOTS = [-2.45, -1.5, -0.55, 0.4, 1.35, 2.3];
  const DOOR = { x: 3.9, z: -5.5 };

  const COOK_BASE = 1.8;
  const GRILL_SLOTS = 4;
  const MAX_READY = 4;
  const MAX_CUSTOMERS = 3;
  const TIP_BASE = 0.9;
  const COMBO_STEP = 0.15;

  const SHIRTS = ['#E8845F', '#7FA8E0', '#E9C94E', '#8FCF92', '#D48FC7', '#F09A4B', '#6FC5C9', '#C8A0E0'];
  const SKINS = ['#F6CFA9', '#E5B287', '#C98E62', '#9C6C46', '#7E5335', '#FBDDBE', '#D8A87C'];
  const HAIRS = ['#3E2A20', '#5B3A28', '#8A5A32', '#C89A55', '#2E2A28', '#A44A2A', '#E3C690', '#6B4A3A'];
  const PANTS = ['#44506A', '#6B5D52', '#3F4E5E', '#7C6A5A', '#5A4A62'];

  let scene = null;
  let ctx = null;
  let cam = null;
  let w = 0;
  let h = 0;

  function active() { return !!scene; }

  function enter(state, shop, map) {
    scene = {
      shopId: shop.id,
      price: shop.price,
      boards: FF.shops.boardItems(shop, state.rep),
      cookTime: COOK_BASE * (1 - 0.07 * (shop.grill || 0)),
      t: 0,
      spawn: 0.8,
      customers: [],
      slots: blankSlots(),
      ready: 0,
      combo: 0,
      served: 0,
      takings: 0,
      doorGlow: 0,
      effects: []
    };

    shop.visiting = true;
    shop.service = null;

    while (shop.queue.length) {
      FF.customers.release(shop.queue.pop(), state, map, 'happy');
    }

    state.mode = 'visit';
    FF.audio.init();
    FF.audio.chime();
  }

  function blankSlots() {
    const out = [];
    for (let i = 0; i < GRILL_SLOTS; i++) out.push({ state: 'empty', t: 0 });
    return out;
  }

  function exit(state) {
    if (!scene) return;
    const shop = FF.shops.shopById(state, scene.shopId);
    if (shop) shop.visiting = false;
    state.mode = 'town';
    scene = null;
    FF.renderer.resize();
  }

  function stats() {
    if (!scene) return { served: 0, takings: 0, ready: 0, cap: MAX_READY };
    return { served: scene.served, takings: scene.takings, ready: scene.ready, cap: MAX_READY };
  }

  function spawnCustomer() {
    if (scene.customers.length >= MAX_CUSTOMERS) return;

    const used = {};
    for (let i = 0; i < scene.customers.length; i++) used[scene.customers[i].slot] = true;

    let slot = -1;
    for (let i = 0; i < SLOTS.length; i++) {
      if (!used[i]) { slot = i; break; }
    }
    if (slot < 0) return;

    scene.customers.push({
      slot: slot,
      x: DOOR.x,
      z: DOOR.z,
      fromX: DOOR.x,
      fromZ: DOOR.z,
      toX: SLOTS[slot],
      toZ: QUEUE_Z,
      walk: 0,
      walkDur: 1.4 + Math.random() * 0.5,
      state: 'walk',
      patience: 22,
      maxPatience: 22,
      phase: Math.random() * Math.PI * 2,
      shirt: U.pick(SHIRTS),
      skin: U.pick(SKINS),
      hair: U.pick(HAIRS),
      hairStyle: U.randInt(0, 2),
      pants: U.pick(PANTS),
      bubble: null,
      screen: null
    });

    scene.doorGlow = 1;
    FF.audio.chime();
  }

  function update(state, dt) {
    if (!scene) return;
    if (dt <= 0) return;

    scene.t += dt;
    if (scene.doorGlow > 0) scene.doorGlow = Math.max(0, scene.doorGlow - dt * 1.4);

    scene.spawn -= dt;
    if (scene.spawn <= 0) {
      scene.spawn = 2.1 + Math.random() * 0.8;
      spawnCustomer();
    }

    // patties cook themselves, then slide onto the tray as soon as there is room
    for (let i = 0; i < scene.slots.length; i++) {
      const s = scene.slots[i];
      if (s.state !== 'cooking') continue;
      s.t += dt;
      if (s.t >= scene.cookTime) {
        s.state = 'done';
        s.t = scene.cookTime;
        FF.audio.ding();
      }
    }
    settle();

    for (let i = scene.customers.length - 1; i >= 0; i--) {
      const c = scene.customers[i];

      if (c.state === 'walk' || c.state === 'leave') {
        c.walk += dt / c.walkDur;
        const k = Math.min(1, c.walk);
        const e = c.state === 'leave' ? k * k : 1 - Math.pow(1 - k, 2);
        c.x = U.lerp(c.fromX, c.toX, e);
        c.z = U.lerp(c.fromZ, c.toZ, e);

        if (k >= 1) {
          if (c.state === 'walk') c.state = 'wait';
          else scene.customers.splice(i, 1);
        }
        continue;
      }

      c.patience -= dt;
      if (c.patience <= 0) {
        leave(c, 'angry');
        state.stats.walkoffs += 1;
        FF.economy.addRep(state, -FF.economy.repLoss(state.rep));
        FF.audio.sad();
        breakCombo();
      }
    }

    for (let i = scene.effects.length - 1; i >= 0; i--) {
      const e = scene.effects[i];
      e.t += dt;
      if (e.t >= e.life) scene.effects.splice(i, 1);
    }
  }

  // finished patties hop off the grill onto the tray, one per free slot
  function settle() {
    for (let i = 0; i < scene.slots.length; i++) {
      const s = scene.slots[i];
      if (s.state !== 'done') continue;
      if (scene.ready >= MAX_READY) return;
      scene.ready += 1;
      s.state = 'empty';
      s.t = 0;
      FF.audio.plate();
    }
  }

  function breakCombo() {
    if (scene.combo >= 3) FF.visitToast('Combo broken at ' + scene.combo + '.');
    scene.combo = 0;
  }

  function leave(c, mood) {
    c.fromX = c.x;
    c.fromZ = c.z;
    c.toX = DOOR.x;
    c.toZ = DOOR.z;
    c.walk = 0;
    c.walkDur = 1.5 + Math.random() * 0.5;
    c.state = 'leave';
    c.bubble = mood;
  }

  // ------------------------------------------------------------ serving

  function serve(state, c) {
    if (scene.ready <= 0) {
      FF.visitToast('No burger ready — tap the grill.');
      FF.audio.error();
      return false;
    }

    scene.ready -= 1;

    const shop = FF.shops.shopById(state, scene.shopId);
    const order = shop ? FF.shops.sale(shop, state.rep) : { ticket: 4.5, cost: 1.2 };
    const frac = Math.max(0, c.patience / c.maxPatience);
    const tipMul = (state.power && state.power.tips > 0) ? 2 : 1;
    const comboBonus = Math.min(2.4, scene.combo * COMBO_STEP);
    const total = order.ticket + (TIP_BASE * frac + comboBonus) * tipMul;

    scene.served += 1;
    scene.takings += total;
    scene.combo += 1;

    if (shop) {
      shop.takings += total;
      shop.served += 1;
      shop.servedToday += 1;
      shop.takingsToday = (shop.takingsToday || 0) + total;
    }

    state.stats.served += 1;
    FF.economy.sale(state, total, order.cost);
    FF.economy.addRep(state, FF.economy.repGain(state.rep) * 1.15);
    FF.audio.cash();

    if (c.screen) {
      scene.effects.push({
        x: c.screen.x,
        y: c.screen.y - c.screen.h * 0.5,
        text: '+' + U.money(total),
        t: 0,
        life: 1.5
      });
    }

    leave(c, 'happy');
    return true;
  }

  function tapCustomer(state, c) {
    if (c.state === 'walk') {
      FF.visitToast('Let them reach the counter first.');
      return;
    }
    if (c.state !== 'wait') return;
    serve(state, c);
  }

  // a tap on the tray hands a burger to whoever has waited longest
  function serveNext(state) {
    let best = null;
    for (let i = 0; i < scene.customers.length; i++) {
      const c = scene.customers[i];
      if (c.state !== 'wait') continue;
      if (!best || c.patience < best.patience) best = c;
    }

    if (best) {
      serve(state, best);
      return;
    }

    if (scene.ready <= 0) FF.visitToast('Tap the grill to cook a burger.');
    else FF.visitToast('Nobody is waiting yet.');
    FF.audio.click();
  }

  // ------------------------------------------------------------ the grill

  function tapGrill() {
    for (let i = 0; i < scene.slots.length; i++) {
      if (scene.slots[i].state === 'empty') {
        scene.slots[i].state = 'cooking';
        scene.slots[i].t = 0;
        FF.audio.sizzle();
        return;
      }
    }

    if (scene.ready >= MAX_READY) FF.visitToast('The tray is full — tap a customer to hand a burger over.');
    else FF.visitToast('Four patties at a time — wait for one to finish.');
    FF.audio.click();
  }

  // ------------------------------------------------------------ picking

  function quadPts(st, y) {
    return [
      [st.x0, y, st.z0], [st.x1, y, st.z0],
      [st.x1, y, st.z1], [st.x0, y, st.z1]
    ];
  }

  function hit(bounds, sx, sy, pad) {
    if (!bounds) return false;
    const p = pad === undefined ? 12 : pad;
    return sx >= bounds.x0 - p && sx <= bounds.x1 + p && sy >= bounds.y0 - p && sy <= bounds.y1 + p;
  }

  function click(state, sx, sy) {
    if (!scene) return;

    // the counter comes first: it is drawn in front of the queue
    const grill = V3.bounds3d(cam, quadPts({
      x0: GRILL.x0 - 0.16, x1: GRILL.x1 + 0.16,
      z0: GRILL.z0 - 0.14, z1: GRILL.z1 + 0.18
    }, GRILL.y1 + 0.02));
    if (hit(grill, sx, sy, 8)) {
      tapGrill();
      return;
    }

    if (hit(V3.bounds3d(cam, quadPts(TRAY, TOP + 0.002)), sx, sy, 10)) {
      serveNext(state);
      return;
    }

    // then the people standing behind it, by their visible head and shoulders
    for (let i = 0; i < scene.customers.length; i++) {
      const c = scene.customers[i];
      const r = c.screen;
      if (!r) continue;
      const halfW = r.w * 0.5;
      if (sx >= r.x - halfW && sx <= r.x + halfW && sy >= r.y - r.h * 0.98 && sy <= r.y - r.h * 0.56) {
        tapCustomer(state, c);
        return;
      }
    }
  }

  // -------------------------------------------------------------- render

  function render(state, t) {
    if (!scene) return;

    ctx = FF.renderer.context();
    if (!ctx) return;

    const size = FF.renderer.size();
    w = size.w;
    h = size.h;

    cam = V3.makeCamera([0, 2.4, 3.6], [0, 0.58, -2.1], 78, w, h);

    const dpr = FF.renderer.viewportDpr();
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    ctx.clearRect(0, 0, w, h);

    drawRoom(t);
    // the cook and the cashier work at the back of the counter, behind the queue
    drawStaff(t);
    drawCustomers(t);
    drawCounter(t);
    drawHint();
    drawGrillOverlay();
    drawEffects();
  }

  function quad(a, b, c, d, fill) {
    V3.fill3d(ctx, cam, [a, b, c, d], fill);
  }

  function drawRoom(t) {
    const sky = ctx.createLinearGradient(0, 0, 0, h);
    sky.addColorStop(0, '#F6C02B');
    sky.addColorStop(0.5, '#F7D98F');
    sky.addColorStop(1, '#F1E4C8');
    ctx.fillStyle = sky;
    ctx.fillRect(0, 0, w, h);

    quad([ROOM.x0, ROOM.ceil, ROOM.z0], [ROOM.x1, ROOM.ceil, ROOM.z0],
      [ROOM.x1, ROOM.ceil, ROOM.z1], [ROOM.x0, ROOM.ceil, ROOM.z1], '#F2B01B');

    quad([ROOM.x0, 0, ROOM.z0], [ROOM.x1, 0, ROOM.z0],
      [ROOM.x1, ROOM.ceil, ROOM.z0], [ROOM.x0, ROOM.ceil, ROOM.z0], '#5FB2AE');
    quad([ROOM.x0, 0, ROOM.z0 + 0.01], [ROOM.x1, 0, ROOM.z0 + 0.01],
      [ROOM.x1, 1.24, ROOM.z0 + 0.01], [ROOM.x0, 1.24, ROOM.z0 + 0.01], '#EDE6D6');
    quad([ROOM.x0, 1.24, ROOM.z0 + 0.02], [ROOM.x1, 1.24, ROOM.z0 + 0.02],
      [ROOM.x1, 1.34, ROOM.z0 + 0.02], [ROOM.x0, 1.34, ROOM.z0 + 0.02], '#F2B01B');

    poster(-4.1, -3.0);
    poster(2.9, 3.9);

    drawBoards();

    drawTable(-4.2);
    drawTable(-2.2);
    drawTable(2.2);
    drawTable(4.2);

    quad([ROOM.x0, 0, ROOM.z0 + 0.03], [ROOM.x1, 0, ROOM.z0 + 0.03],
      [ROOM.x1, 0, COUNTER.z0], [ROOM.x0, 0, COUNTER.z0], '#E7DED0');

    quad([ROOM.x0, 0, ROOM.z0], [ROOM.x0, 0, ROOM.z1],
      [ROOM.x0, ROOM.ceil, ROOM.z1], [ROOM.x0, ROOM.ceil, ROOM.z0], '#E9E2D2');
    quad([ROOM.x1, 0, ROOM.z1], [ROOM.x1, 0, ROOM.z0],
      [ROOM.x1, ROOM.ceil, ROOM.z0], [ROOM.x1, ROOM.ceil, ROOM.z1], '#EFE8D8');

    if (scene.doorGlow > 0) {
      quad([3.2, 0, ROOM.z0 + 0.05], [4.9, 0, ROOM.z0 + 0.05],
        [4.9, 2.4, ROOM.z0 + 0.05], [3.2, 2.4, ROOM.z0 + 0.05],
        'rgba(255, 236, 190, ' + (scene.doorGlow * 0.5).toFixed(3) + ')');
    }
  }

  function poster(x0, x1) {
    quad([x0, 1.55, ROOM.z0 + 0.04], [x1, 1.55, ROOM.z0 + 0.04],
      [x1, 2.28, ROOM.z0 + 0.04], [x0, 2.28, ROOM.z0 + 0.04], '#FFF9EC');
    quad([x0 + 0.09, 1.62, ROOM.z0 + 0.05], [x1 - 0.09, 1.62, ROOM.z0 + 0.05],
      [x1 - 0.09, 2.21, ROOM.z0 + 0.05], [x0 + 0.09, 2.21, ROOM.z0 + 0.05], '#F4B92A');

    const p = V3.project(cam, [(x0 + x1) / 2, 1.92, ROOM.z0 + 0.07]);
    if (!p) return;
    const s = p.s;
    ctx.fillStyle = '#C2412F';
    ctx.beginPath();
    ctx.ellipse(p.x, p.y - 0.05 * s, 0.18 * s, 0.09 * s, 0, Math.PI, 0);
    ctx.fill();
    ctx.fillStyle = '#7CBA61';
    ctx.fillRect(p.x - 0.18 * s, p.y - 0.02 * s, 0.36 * s, 0.04 * s);
    ctx.fillStyle = '#9A5A33';
    ctx.fillRect(p.x - 0.16 * s, p.y + 0.03 * s, 0.32 * s, 0.05 * s);
  }

  function drawTable(x) {
    const p = V3.project(cam, [x, 0.62, -6.1]);
    if (!p) return;
    const s = p.s;

    ctx.fillStyle = 'rgba(50, 35, 20, 0.14)';
    ctx.beginPath();
    ctx.ellipse(p.x, p.y + 0.12 * s, 0.5 * s, 0.14 * s, 0, 0, Math.PI * 2);
    ctx.fill();

    ctx.fillStyle = '#8A9099';
    ctx.fillRect(p.x - 0.05 * s, p.y - 0.02 * s, 0.1 * s, 0.22 * s);

    ctx.fillStyle = '#FBF7EE';
    ctx.beginPath();
    ctx.ellipse(p.x, p.y, 0.46 * s, 0.24 * s, 0, 0, Math.PI * 2);
    ctx.fill();
    ctx.fillStyle = '#F2B01B';
    ctx.beginPath();
    ctx.ellipse(p.x, p.y - 0.02 * s, 0.4 * s, 0.2 * s, 0, 0, Math.PI * 2);
    ctx.fill();
  }

  function drawBoards() {
    const boards = scene.boards || [];
    const n = boards.length;
    const startX = -(n - 1) * 0.85;

    for (let i = 0; i < n; i++) {
      const b = boards[i];
      const x = startX + i * 1.7;
      const main = i === 0;
      const z = ROOM.z0 + 0.05;
      const y0 = 2.05, y1 = 2.52;

      quad([x - 0.66, y0, z], [x + 0.66, y0, z], [x + 0.66, y1, z], [x - 0.66, y1, z], '#22303A');
      quad([x - 0.62, y0 + 0.04, z + 0.01], [x + 0.62, y0 + 0.04, z + 0.01],
        [x + 0.62, y1 - 0.04, z + 0.01], [x - 0.62, y1 - 0.04, z + 0.01],
        main ? '#FCF8F0' : '#F2EDE2');
      quad([x - 0.62, y1 - 0.2, z + 0.02], [x + 0.62, y1 - 0.2, z + 0.02],
        [x + 0.62, y1 - 0.04, z + 0.02], [x - 0.62, y1 - 0.04, z + 0.02],
        main ? '#F2B01B' : '#DDD6C7');

      V3.text3d(ctx, cam, [x, y1 - 0.12, z + 0.04], b.title,
        main ? '#4A3208' : '#5B5548', 0.1, 'center', 'middle', 900);
      V3.text3d(ctx, cam, [x, y0 + 0.17, z + 0.04], U.money(b.value),
        main ? '#C8322A' : '#6B6456', 0.15, 'center', 'middle', 900);
    }
  }

  function drawCounter() {
    V3.box3d(ctx, cam, COUNTER, {
      top: '#FDFAF2',
      front: '#F8F1E1',
      side: '#F2EAD8',
      back: '#EEE6D4',
      bottom: '#E2D9C8'
    });

    // ketchup stripe across the front edge
    quad([COUNTER.x0 + 0.1, 0.5, COUNTER.z1 + 0.006], [COUNTER.x1 - 0.1, 0.5, COUNTER.z1 + 0.006],
      [COUNTER.x1 - 0.1, 0.76, COUNTER.z1 + 0.006], [COUNTER.x0 + 0.1, 0.76, COUNTER.z1 + 0.006], '#D2352A');
    quad([COUNTER.x0 + 0.1, 0.46, COUNTER.z1 + 0.007], [COUNTER.x1 - 0.1, 0.46, COUNTER.z1 + 0.007],
      [COUNTER.x1 - 0.1, 0.5, COUNTER.z1 + 0.007], [COUNTER.x0 + 0.1, 0.5, COUNTER.z1 + 0.007], '#F4A9A0');

    const top = quadPts(COUNTER, TOP);
    quad(top[0], top[1], top[2], top[3], '#FFFCF4');

    drawSplash();

    drawGrill();
    drawTray();
    drawNapkins();
    drawSauce();
    drawBags();
    drawRegister();
  }

  function drawSplash() {
    const z = COUNTER.z0 + 0.03;
    quad([COUNTER.x0, TOP, z], [COUNTER.x1, TOP, z],
      [COUNTER.x1, TOP + 0.07, z], [COUNTER.x0, TOP + 0.07, z], '#E6DCCA');
    quad([COUNTER.x0, TOP + 0.07, z + 0.01], [COUNTER.x1, TOP + 0.07, z + 0.01],
      [COUNTER.x1, TOP + 0.11, z + 0.01], [COUNTER.x0, TOP + 0.11, z + 0.01], '#F2B01B');
  }

  function drawGrill() {
    V3.box3d(ctx, cam, GRILL, {
      top: '#3C3835',
      front: '#332F2C',
      side: '#443F3A',
      bottom: '#26221F'
    });

    const gt = quadPts(GRILL, GRILL.y1 + 0.004);
    quad(gt[0], gt[1], gt[2], gt[3], '#2A2522');

    for (let i = 0; i < 9; i++) {
      const bx = GRILL.x0 + 0.12 + i * 0.25;
      quad([bx, GRILL.y1 + 0.006, GRILL.z0 + 0.06], [bx + 0.06, GRILL.y1 + 0.006, GRILL.z0 + 0.06],
        [bx + 0.06, GRILL.y1 + 0.006, GRILL.z1 - 0.06], [bx, GRILL.y1 + 0.006, GRILL.z1 - 0.06], '#4A443F');
    }

    let cooking = false;
    for (let i = 0; i < GRILL_SLOTS; i++) {
      if (scene.slots[i].state === 'cooking') cooking = true;
    }
    if (cooking) {
      const glow = 0.14 + 0.1 * Math.sin(scene.t * 14);
      const gg = quadPts(GRILL, GRILL.y1 + 0.007);
      quad(gg[0], gg[1], gg[2], gg[3], 'rgba(255, 110, 45, ' + glow.toFixed(3) + ')');
    }

    for (let i = 0; i < GRILL_SLOTS; i++) {
      const s = scene.slots[i];
      if (s.state === 'empty') {
        disc(SLOT_X[i], SLOT_Z, 0.1, GRILL.y1 + 0.008, 'rgba(255, 255, 255, 0.06)');
        continue;
      }

      const k = s.state === 'cooking' ? Math.min(1, s.t / scene.cookTime) : 1;
      const r = Math.round(U.lerp(198, 148, k));
      const g2 = Math.round(U.lerp(112, 86, k));
      const b = Math.round(U.lerp(104, 60, k));
      const colour = 'rgb(' + r + ',' + g2 + ',' + b + ')';

      const col = V3.project(cam, [SLOT_X[i], GRILL.y1 + 0.011, SLOT_Z]);
      if (!col) continue;

      ctx.fillStyle = 'rgba(20, 14, 10, 0.35)';
      ctx.beginPath();
      ctx.ellipse(col.x, col.y + 0.018 * col.s, 0.098 * col.s, 0.05 * col.s, 0, 0, Math.PI * 2);
      ctx.fill();

      ctx.fillStyle = colour;
      ctx.beginPath();
      ctx.ellipse(col.x, col.y, 0.092 * col.s, 0.052 * col.s, 0, 0, Math.PI * 2);
      ctx.fill();

      ctx.fillStyle = 'rgba(255, 255, 255, 0.16)';
      ctx.beginPath();
      ctx.ellipse(col.x - 0.02 * col.s, col.y - 0.012 * col.s, 0.05 * col.s, 0.024 * col.s, 0, 0, Math.PI * 2);
      ctx.fill();

      if (s.state === 'cooking') {
        for (let n = 0; n < 2; n++) {
          const up = ((scene.t * 0.7 + n * 0.4 + i * 0.13) % 1);
          ctx.globalAlpha = (1 - up) * 0.32;
          ctx.fillStyle = '#FFFDF7';
          ctx.beginPath();
          ctx.arc(col.x + Math.sin(scene.t * 2 + n) * 0.02 * col.s,
            col.y - up * 0.22 * col.s, (0.02 + up * 0.05) * col.s, 0, Math.PI * 2);
          ctx.fill();
        }
        ctx.globalAlpha = 1;
      }
    }
  }

  function drawTray() {
    const outer = quadPts(TRAY, TOP);
    quad(outer[0], outer[1], outer[2], outer[3], '#CBC1AE');

    const inner = {
      x0: TRAY.x0 + 0.07, x1: TRAY.x1 - 0.07,
      z0: TRAY.z0 + 0.09, z1: TRAY.z1 - 0.09
    };
    const ip = quadPts(inner, TOP + 0.002);
    quad(ip[0], ip[1], ip[2], ip[3], '#F2ECDE');

    for (let i = 0; i < MAX_READY; i++) {
      const c = V3.project(cam, [READY_X[i], TOP + 0.004, READY_Z]);
      if (!c) continue;

      if (i >= scene.ready) {
        ctx.strokeStyle = 'rgba(186, 172, 146, 0.6)';
        ctx.lineWidth = Math.max(1, 0.006 * c.s);
        ctx.setLineDash([0.035 * c.s, 0.03 * c.s]);
        ctx.beginPath();
        ctx.ellipse(c.x, c.y, 0.14 * c.s, 0.068 * c.s, 0, 0, Math.PI * 2);
        ctx.stroke();
        ctx.setLineDash([]);
        continue;
      }

      drawBurger(c, c.s);
    }

    V3.text3d(ctx, cam, [(TRAY.x0 + TRAY.x1) / 2, TOP, TRAY.z1 + 0.06],
      'READY', 'rgba(74, 58, 44, 0.58)', 0.07, 'center', 'top', 900);
  }

  function drawBurger(c, s) {
    ctx.fillStyle = 'rgba(28, 20, 14, 0.12)';
    ctx.beginPath();
    ctx.ellipse(c.x, c.y + 0.012 * s, 0.15 * s, 0.072 * s, 0, 0, Math.PI * 2);
    ctx.fill();

    ctx.fillStyle = '#FFFFFF';
    ctx.beginPath();
    ctx.ellipse(c.x, c.y, 0.15 * s, 0.072 * s, 0, 0, Math.PI * 2);
    ctx.fill();
    ctx.strokeStyle = 'rgba(184, 170, 144, 0.85)';
    ctx.lineWidth = Math.max(1, 0.006 * s);
    ctx.beginPath();
    ctx.ellipse(c.x, c.y, 0.15 * s, 0.072 * s, 0, 0, Math.PI * 2);
    ctx.stroke();

    ctx.fillStyle = '#E4AC58';
    ctx.beginPath();
    ctx.ellipse(c.x, c.y - 0.006 * s, 0.092 * s, 0.042 * s, 0, 0, Math.PI * 2);
    ctx.fill();

    ctx.fillStyle = '#96552F';
    ctx.beginPath();
    ctx.ellipse(c.x, c.y - 0.018 * s, 0.085 * s, 0.039 * s, 0, 0, Math.PI * 2);
    ctx.fill();

    ctx.fillStyle = '#F4C446';
    ctx.beginPath();
    ctx.ellipse(c.x, c.y - 0.028 * s, 0.088 * s, 0.04 * s, 0, 0, Math.PI * 2);
    ctx.fill();

    ctx.fillStyle = '#F3C778';
    ctx.beginPath();
    ctx.ellipse(c.x, c.y - 0.044 * s, 0.09 * s, 0.042 * s, 0, 0, Math.PI * 2);
    ctx.fill();

    ctx.fillStyle = 'rgba(255, 255, 255, 0.8)';
    for (let i = 0; i < 3; i++) {
      ctx.beginPath();
      ctx.ellipse(c.x + (i - 1) * 0.03 * s, c.y - (0.05 + (i % 2) * 0.008) * s,
        0.006 * s, 0.004 * s, 0, 0, Math.PI * 2);
      ctx.fill();
    }
  }

  function drawNapkins() {
    V3.box3d(ctx, cam, {
      x0: NAPKINS.x0, x1: NAPKINS.x1, y0: TOP - 0.17, y1: TOP,
      z0: NAPKINS.z0, z1: NAPKINS.z1
    }, {
      top: '#DED3BE',
      front: '#ECE3D1',
      side: '#D9CDB5',
      bottom: '#C9BDA4'
    });

    const c = V3.project(cam, [(NAPKINS.x0 + NAPKINS.x1) / 2, TOP + 0.004, (NAPKINS.z0 + NAPKINS.z1) / 2]);
    if (!c) return;
    const s = c.s;

    for (let i = 0; i < 3; i++) {
      ctx.fillStyle = i === 2 ? '#FFFFFF' : '#F1EBDE';
      U.roundRect(ctx, c.x - 0.15 * s + (2 - i) * 0.007 * s, c.y - 0.1 * s + (2 - i) * 0.011 * s,
        0.3 * s, 0.19 * s, 0.026 * s);
      ctx.fill();
    }

    ctx.fillStyle = 'rgba(210, 53, 42, 0.5)';
    ctx.fillRect(c.x - 0.15 * s, c.y + 0.02 * s, 0.3 * s, 0.015 * s);
  }

  function drawSauce() {
    const mid = (SAUCE.x0 + SAUCE.x1) / 2;
    const bottles = [
      { x: mid - 0.17, body: '#D2352A', cap: '#B22C22' },
      { x: mid + 0.17, body: '#E8B62B', cap: '#C99A1E' }
    ];

    for (let i = 0; i < bottles.length; i++) {
      const p = V3.project(cam, [bottles[i].x, TOP, -0.5]);
      if (!p) continue;
      const s = p.s;

      ctx.fillStyle = 'rgba(44, 30, 16, 0.14)';
      ctx.beginPath();
      ctx.ellipse(p.x, p.y, 0.05 * s, 0.022 * s, 0, 0, Math.PI * 2);
      ctx.fill();

      ctx.fillStyle = bottles[i].body;
      U.roundRect(ctx, p.x - 0.038 * s, p.y - 0.19 * s, 0.076 * s, 0.19 * s, 0.028 * s);
      ctx.fill();

      ctx.fillStyle = 'rgba(255, 252, 244, 0.92)';
      U.roundRect(ctx, p.x - 0.038 * s, p.y - 0.12 * s, 0.076 * s, 0.05 * s, 0.008 * s);
      ctx.fill();

      ctx.fillStyle = bottles[i].cap;
      U.roundRect(ctx, p.x - 0.026 * s, p.y - 0.235 * s, 0.052 * s, 0.05 * s, 0.012 * s);
      ctx.fill();
    }
  }

  function drawBags() {
    const mid = (BAGS.x0 + BAGS.x1) / 2;
    const bags = [
      { x: mid - 0.21, z: -0.46, h: 0.52, w: 0.34, lean: -0.04 },
      { x: mid + 0.21, z: -0.36, h: 0.44, w: 0.3, lean: 0.04 }
    ];

    for (let i = 0; i < bags.length; i++) {
      const b = bags[i];
      const p = V3.project(cam, [b.x, TOP, b.z]);
      if (!p) continue;

      const s = p.s;
      const bw = b.w * s;
      const bh = b.h * s;
      const lean = b.lean * s;

      ctx.fillStyle = 'rgba(44, 30, 16, 0.14)';
      ctx.beginPath();
      ctx.ellipse(p.x, p.y, bw * 0.46, bh * 0.05, 0, 0, Math.PI * 2);
      ctx.fill();

      ctx.fillStyle = '#E8D0A6';
      ctx.beginPath();
      ctx.moveTo(p.x + lean - bw * 0.5, p.y - bh);
      ctx.lineTo(p.x + lean + bw * 0.5, p.y - bh);
      ctx.lineTo(p.x + bw * 0.4, p.y);
      ctx.lineTo(p.x - bw * 0.4, p.y);
      ctx.closePath();
      ctx.fill();

      ctx.fillStyle = '#D3B689';
      ctx.fillRect(p.x + lean - bw * 0.5, p.y - bh, bw, bh * 0.12);

      ctx.strokeStyle = 'rgba(196, 168, 122, 0.95)';
      ctx.lineWidth = Math.max(1.2, bh * 0.022);
      ctx.beginPath();
      ctx.arc(p.x + lean, p.y - bh, bw * 0.2, Math.PI * 1.08, Math.PI * 1.92);
      ctx.stroke();
    }
  }

  function drawRegister() {
    V3.box3d(ctx, cam, REGISTER, {
      top: '#3B4650',
      front: '#2F3A44',
      side: '#39434D',
      bottom: '#262F37'
    });
    quad([REGISTER.x0 + 0.05, 1.2, REGISTER.z1 + 0.003], [REGISTER.x1 - 0.05, 1.2, REGISTER.z1 + 0.003],
      [REGISTER.x1 - 0.05, 1.3, REGISTER.z1 + 0.003], [REGISTER.x0 + 0.05, 1.3, REGISTER.z1 + 0.003], '#8CDF9A');
  }

  function disc(x, z, r, y, fill) {
    const p = V3.project(cam, [x, y, z]);
    if (!p) return;
    ctx.fillStyle = fill;
    ctx.beginPath();
    ctx.ellipse(p.x, p.y, r * p.s, r * p.s * 0.55, 0, 0, Math.PI * 2);
    ctx.fill();
  }

  // a soft dashed ring around the grill while there is nothing to serve and nothing cooking
  function drawHint() {
    if (scene.ready > 0) return;
    for (let i = 0; i < GRILL_SLOTS; i++) {
      if (scene.slots[i].state !== 'empty') return;
    }

    const pts = quadPts({
      x0: GRILL.x0 - 0.12, x1: GRILL.x1 + 0.12,
      z0: GRILL.z0 - 0.12, z1: GRILL.z1 + 0.14
    }, GRILL.y1 + 0.02);

    ctx.globalAlpha = 0.35 + 0.3 * Math.sin(scene.t * 3.4);
    ctx.setLineDash([7, 5]);
    V3.outline3d(ctx, cam, pts, '#FFD85E', 3);
    ctx.setLineDash([]);
    ctx.globalAlpha = 1;
  }

  // screen-space progress bars over the slots that are cooking
  function drawGrillOverlay() {
    for (let i = 0; i < GRILL_SLOTS; i++) {
      const s = scene.slots[i];
      const p = V3.project(cam, [SLOT_X[i], GRILL.y1 + 0.02, SLOT_Z]);
      if (!p) continue;

      if (s.state === 'empty') {
        ctx.globalAlpha = 0.5;
        ctx.fillStyle = '#FFF3DD';
        ctx.font = '900 ' + Math.round(Math.max(11, 0.075 * p.s)) + 'px ui-rounded, system-ui, sans-serif';
        ctx.textAlign = 'center';
        ctx.textBaseline = 'middle';
        ctx.fillText('+', p.x, p.y - 0.02 * p.s);
        ctx.globalAlpha = 1;
        continue;
      }

      if (s.state !== 'cooking') continue;

      const k = Math.min(1, s.t / scene.cookTime);
      const bw = 0.3 * p.s;
      const bh = Math.max(5, 0.034 * p.s);
      const bx = p.x - bw / 2;
      const by = p.y - 0.075 * p.s;

      ctx.fillStyle = 'rgba(30, 22, 16, 0.55)';
      U.roundRect(ctx, bx, by, bw, bh, bh * 0.5);
      ctx.fill();

      ctx.fillStyle = k > 0.72 ? '#6FC56B' : '#F2B01B';
      U.roundRect(ctx, bx + 1, by + 1, Math.max(2, (bw - 2) * k), bh - 2, (bh - 2) * 0.5);
      ctx.fill();
    }
  }

  function drawStaff(t) {
    let busy = false;
    for (let i = 0; i < GRILL_SLOTS; i++) {
      if (scene.slots[i].state !== 'empty') busy = true;
    }
    drawWorker(-1.05, -2.95, t, 'cook', busy);
    drawWorker(2.52, -2.95, t, 'cashier', false);
  }

  function drawWorker(x, z, t, role, busy) {
    const p = V3.project(cam, [x, 0, z]);
    if (!p) return;

    const H = 1.78 * p.s;
    const W = H * 0.3;
    const cx = p.x;
    const bob = Math.sin(t * (role === 'cook' ? 9 : 5) + (role === 'cook' ? 0 : 2)) * H * 0.006;
    const y = p.y + bob;

    ctx.fillStyle = 'rgba(52, 34, 20, 0.14)';
    ctx.beginPath();
    ctx.ellipse(cx, p.y, W * 0.5, H * 0.022, 0, 0, Math.PI * 2);
    ctx.fill();

    // legs behind the counter
    ctx.strokeStyle = '#3F3A44';
    ctx.lineWidth = H * 0.034;
    ctx.lineCap = 'round';
    ctx.beginPath();
    ctx.moveTo(cx - W * 0.16, y - H * 0.32);
    ctx.lineTo(cx - W * 0.16, y);
    ctx.stroke();
    ctx.beginPath();
    ctx.moveTo(cx + W * 0.16, y - H * 0.32);
    ctx.lineTo(cx + W * 0.16, y);
    ctx.stroke();

    // white jacket with a ketchup-red apron and buttons
    ctx.fillStyle = '#FCFAF4';
    U.roundRect(ctx, cx - W * 0.5, y - H * 0.7, W, H * 0.42, W * 0.28);
    ctx.fill();

    ctx.fillStyle = '#D2352A';
    ctx.beginPath();
    ctx.moveTo(cx - W * 0.22, y - H * 0.69);
    ctx.lineTo(cx + W * 0.22, y - H * 0.69);
    ctx.lineTo(cx + W * 0.12, y - H * 0.58);
    ctx.lineTo(cx - W * 0.12, y - H * 0.58);
    ctx.closePath();
    ctx.fill();

    ctx.fillStyle = '#D2352A';
    for (let i = 0; i < 3; i++) {
      ctx.beginPath();
      ctx.arc(cx, y - H * 0.56 - i * H * 0.05, H * 0.011, 0, Math.PI * 2);
      ctx.fill();
    }

    // arms: the cook works the grill, the cashier taps the till
    const swing = Math.sin(t * (role === 'cook' ? 6 : 3.2)) * H * 0.03;
    ctx.strokeStyle = '#FCFAF4';
    ctx.lineWidth = H * 0.038;
    ctx.beginPath();
    ctx.moveTo(cx - W * 0.44, y - H * 0.64);
    ctx.lineTo(cx - W * 0.56, y - H * 0.42 + swing);
    ctx.stroke();
    ctx.beginPath();
    ctx.moveTo(cx + W * 0.44, y - H * 0.64);
    ctx.lineTo(cx + W * 0.56, y - H * 0.42 - swing);
    ctx.stroke();

    const skin = role === 'cook' ? '#F0C39C' : '#E2AC82';
    ctx.fillStyle = skin;
    ctx.beginPath();
    ctx.arc(cx - W * 0.56, y - H * 0.4 + swing, H * 0.024, 0, Math.PI * 2);
    ctx.fill();
    ctx.beginPath();
    ctx.arc(cx + W * 0.56, y - H * 0.4 - swing, H * 0.024, 0, Math.PI * 2);
    ctx.fill();

    ctx.fillStyle = skin;
    ctx.fillRect(cx - H * 0.022, y - H * 0.75, H * 0.044, H * 0.05);

    const hy = y - H * 0.83;
    const hr = H * 0.078;

    ctx.fillStyle = skin;
    ctx.beginPath();
    ctx.ellipse(cx, hy, hr, hr * 1.04, 0, 0, Math.PI * 2);
    ctx.fill();

    if (role === 'cook') {
      // chef toque
      ctx.fillStyle = '#FFFFFF';
      ctx.beginPath();
      ctx.ellipse(cx - hr * 0.5, hy - hr * 1.25, hr * 0.55, hr * 0.6, 0, 0, Math.PI * 2);
      ctx.fill();
      ctx.beginPath();
      ctx.ellipse(cx + hr * 0.5, hy - hr * 1.25, hr * 0.55, hr * 0.6, 0, 0, Math.PI * 2);
      ctx.fill();
      ctx.beginPath();
      ctx.ellipse(cx, hy - hr * 1.55, hr * 0.62, hr * 0.62, 0, 0, Math.PI * 2);
      ctx.fill();
      ctx.fillStyle = '#EFE9DA';
      U.roundRect(ctx, cx - hr * 0.92, hy - hr * 1.05, hr * 1.84, hr * 0.4, hr * 0.16);
      ctx.fill();
      ctx.fillStyle = '#5B3A28';
      ctx.beginPath();
      ctx.ellipse(cx, hy - hr * 0.42, hr * 0.98, hr * 0.44, 0, Math.PI, 0);
      ctx.fill();
    } else {
      ctx.fillStyle = '#3E2A20';
      ctx.beginPath();
      ctx.ellipse(cx, hy - hr * 0.2, hr * 1.06, hr * 0.9, 0, Math.PI, 0);
      ctx.fill();
      ctx.fillStyle = '#D2352A';
      ctx.fillRect(cx - hr * 1.02, hy - hr * 0.34, hr * 2.04, hr * 0.26);
    }

    // grinning face
    ctx.strokeStyle = 'rgba(60, 40, 28, 0.8)';
    ctx.lineWidth = Math.max(1, hr * 0.08);
    ctx.beginPath();
    ctx.moveTo(cx - hr * 0.46, hy - hr * 0.26);
    ctx.lineTo(cx - hr * 0.16, hy - hr * 0.32);
    ctx.stroke();
    ctx.beginPath();
    ctx.moveTo(cx + hr * 0.16, hy - hr * 0.32);
    ctx.lineTo(cx + hr * 0.46, hy - hr * 0.26);
    ctx.stroke();

    eye(cx - hr * 0.3, hy - hr * 0.02, hr);
    eye(cx + hr * 0.3, hy - hr * 0.02, hr);

    ctx.strokeStyle = '#8E4A3E';
    ctx.lineWidth = Math.max(1, hr * 0.11);
    ctx.beginPath();
    if (busy) ctx.arc(cx, hy + hr * 0.28, hr * 0.26, 0.15 * Math.PI, 0.85 * Math.PI);
    else {
      ctx.moveTo(cx - hr * 0.16, hy + hr * 0.36);
      ctx.lineTo(cx + hr * 0.16, hy + hr * 0.36);
    }
    ctx.stroke();
  }

  function drawCustomers(t) {
    const list = scene.customers.slice().sort(function (a, b) { return b.z - a.z; });
    for (let i = 0; i < list.length; i++) drawCustomer(list[i], t);
  }

  function drawCustomer(c, t) {
    const p = V3.project(cam, [c.x, 0, c.z]);
    if (!p) return;

    const H = 1.78 * p.s;
    const W = H * 0.3;
    const x = p.x;
    const moving = c.state === 'walk' || c.state === 'leave';
    const bob = Math.sin(t * 8 + c.phase) * (moving ? H * 0.012 : H * 0.004);
    const feetY = p.y;
    const y = feetY + bob;

    c.screen = { x: x, y: y, w: W * 1.8, h: H };

    ctx.fillStyle = 'rgba(52, 34, 20, 0.16)';
    ctx.beginPath();
    ctx.ellipse(x, feetY, W * 0.5, H * 0.024, 0, 0, Math.PI * 2);
    ctx.fill();

    const swing = moving ? Math.sin(t * 9 + c.phase) * H * 0.024 : 0;

    ctx.strokeStyle = c.pants;
    ctx.lineWidth = H * 0.034;
    ctx.lineCap = 'round';
    ctx.beginPath();
    ctx.moveTo(x - W * 0.2, y - H * 0.32);
    ctx.lineTo(x - W * 0.2 + swing, y);
    ctx.stroke();
    ctx.beginPath();
    ctx.moveTo(x + W * 0.2, y - H * 0.32);
    ctx.lineTo(x + W * 0.2 - swing, y);
    ctx.stroke();

    ctx.fillStyle = c.shirt;
    U.roundRect(ctx, x - W * 0.5, y - H * 0.7, W, H * 0.42, W * 0.3);
    ctx.fill();

    ctx.fillStyle = 'rgba(255, 253, 246, 0.85)';
    ctx.beginPath();
    ctx.moveTo(x - W * 0.2, y - H * 0.68);
    ctx.lineTo(x + W * 0.2, y - H * 0.68);
    ctx.lineTo(x + W * 0.1, y - H * 0.6);
    ctx.lineTo(x - W * 0.1, y - H * 0.6);
    ctx.closePath();
    ctx.fill();

    const arm = moving ? Math.sin(t * 9 + c.phase) * H * 0.012 : 0;

    ctx.strokeStyle = c.shirt;
    ctx.lineWidth = H * 0.04;
    ctx.beginPath();
    ctx.moveTo(x - W * 0.46, y - H * 0.64);
    ctx.lineTo(x - W * 0.54, y - H * 0.4 + arm);
    ctx.stroke();
    ctx.beginPath();
    ctx.moveTo(x + W * 0.46, y - H * 0.64);
    ctx.lineTo(x + W * 0.54, y - H * 0.4 - arm);
    ctx.stroke();

    ctx.fillStyle = c.skin;
    ctx.beginPath();
    ctx.arc(x - W * 0.54, y - H * 0.38 + arm, H * 0.024, 0, Math.PI * 2);
    ctx.fill();
    ctx.beginPath();
    ctx.arc(x + W * 0.54, y - H * 0.38 - arm, H * 0.024, 0, Math.PI * 2);
    ctx.fill();

    ctx.fillStyle = c.skin;
    ctx.fillRect(x - H * 0.024, y - H * 0.75, H * 0.048, H * 0.055);

    const hy = y - H * 0.83;
    const hr = H * 0.078;

    ctx.fillStyle = c.skin;
    ctx.beginPath();
    ctx.ellipse(x - hr * 0.98, hy + hr * 0.08, hr * 0.2, hr * 0.26, 0, 0, Math.PI * 2);
    ctx.fill();
    ctx.beginPath();
    ctx.ellipse(x + hr * 0.98, hy + hr * 0.08, hr * 0.2, hr * 0.26, 0, 0, Math.PI * 2);
    ctx.fill();

    ctx.fillStyle = c.hair;
    if (c.hairStyle === 1) {
      ctx.beginPath();
      ctx.ellipse(x, hy + hr * 0.1, hr * 1.16, hr * 1.2, 0, 0, Math.PI * 2);
      ctx.fill();
    } else if (c.hairStyle === 2) {
      ctx.beginPath();
      ctx.arc(x, hy - hr * 0.8, hr * 0.42, 0, Math.PI * 2);
      ctx.fill();
      ctx.beginPath();
      ctx.ellipse(x, hy - hr * 0.18, hr * 1.02, hr * 0.86, 0, Math.PI, 0);
      ctx.fill();
    } else {
      ctx.beginPath();
      ctx.ellipse(x, hy - hr * 0.18, hr * 1.08, hr * 0.92, 0, Math.PI, 0);
      ctx.fill();
    }

    ctx.fillStyle = c.skin;
    ctx.beginPath();
    ctx.ellipse(x, hy, hr, hr * 1.04, 0, 0, Math.PI * 2);
    ctx.fill();

    ctx.fillStyle = c.hair;
    ctx.beginPath();
    ctx.ellipse(x, hy - hr * 0.34, hr * 0.98, hr * 0.58, 0, Math.PI, 0);
    ctx.fill();

    ctx.strokeStyle = 'rgba(60, 40, 28, 0.85)';
    ctx.lineWidth = Math.max(1, hr * 0.09);
    ctx.beginPath();
    ctx.moveTo(x - hr * 0.48, hy - hr * 0.3);
    ctx.lineTo(x - hr * 0.16, hy - hr * 0.36);
    ctx.stroke();
    ctx.beginPath();
    ctx.moveTo(x + hr * 0.16, hy - hr * 0.36);
    ctx.lineTo(x + hr * 0.48, hy - hr * 0.3);
    ctx.stroke();

    eye(x - hr * 0.32, hy - hr * 0.02, hr);
    eye(x + hr * 0.32, hy - hr * 0.02, hr);

    ctx.strokeStyle = 'rgba(150, 100, 70, 0.7)';
    ctx.lineWidth = Math.max(1, hr * 0.08);
    ctx.beginPath();
    ctx.arc(x, hy + hr * 0.14, hr * 0.13, Math.PI * 1.15, Math.PI * 1.85);
    ctx.stroke();

    ctx.strokeStyle = '#8E4A3E';
    ctx.lineWidth = Math.max(1, hr * 0.11);
    ctx.beginPath();
    if (c.bubble === 'happy') {
      ctx.arc(x, hy + hr * 0.3, hr * 0.28, 0.15 * Math.PI, 0.85 * Math.PI);
    } else if (c.bubble === 'angry') {
      ctx.arc(x, hy + hr * 0.62, hr * 0.26, 1.15 * Math.PI, 1.85 * Math.PI);
    } else {
      ctx.moveTo(x - hr * 0.18, hy + hr * 0.38);
      ctx.lineTo(x + hr * 0.18, hy + hr * 0.38);
    }
    ctx.stroke();

    ctx.fillStyle = 'rgba(230, 120, 105, 0.26)';
    ctx.beginPath();
    ctx.ellipse(x - hr * 0.64, hy + hr * 0.2, hr * 0.2, hr * 0.13, 0, 0, Math.PI * 2);
    ctx.fill();
    ctx.beginPath();
    ctx.ellipse(x + hr * 0.64, hy + hr * 0.2, hr * 0.2, hr * 0.13, 0, 0, Math.PI * 2);
    ctx.fill();

    if (c.state === 'wait') {
      bubbleOrder(x + hr * 1.85, hy - hr * 0.8, hr * 1.5, c.patience / c.maxPatience);
    } else if (c.bubble === 'happy') {
      bubbleMood(x, hy - hr * 2.0, hr * 1.5, 'happy');
    } else if (c.bubble === 'angry') {
      bubbleMood(x, hy - hr * 2.0, hr * 1.5, 'angry');
    }
  }

  function eye(cx, cy, hr) {
    const r = hr * 0.24;
    ctx.fillStyle = '#FFFDF8';
    ctx.beginPath();
    ctx.ellipse(cx, cy, r, r * 1.08, 0, 0, Math.PI * 2);
    ctx.fill();

    ctx.fillStyle = '#4A3828';
    ctx.beginPath();
    ctx.arc(cx + r * 0.1, cy + r * 0.1, r * 0.62, 0, Math.PI * 2);
    ctx.fill();

    ctx.fillStyle = '#2A1E16';
    ctx.beginPath();
    ctx.arc(cx + r * 0.1, cy + r * 0.1, r * 0.34, 0, Math.PI * 2);
    ctx.fill();

    ctx.fillStyle = '#FFFFFF';
    ctx.beginPath();
    ctx.arc(cx + r * 0.34, cy - r * 0.2, r * 0.24, 0, Math.PI * 2);
    ctx.fill();
  }

  function bubbleOrder(x, y, size, frac) {
    const bw = size * 2.2;
    const bh = size * 1.1;

    ctx.fillStyle = '#FFFDF6';
    U.roundRect(ctx, x - bw / 2, y - bh / 2, bw, bh, bh * 0.32);
    ctx.fill();
    ctx.beginPath();
    ctx.moveTo(x - bw * 0.3, y + bh * 0.4);
    ctx.lineTo(x - bw * 0.1, y + bh * 0.4);
    ctx.lineTo(x - bw * 0.38, y + bh * 0.76);
    ctx.closePath();
    ctx.fill();

    // one burger, no choices to make
    ctx.fillStyle = '#F0BE4E';
    ctx.beginPath();
    ctx.ellipse(x - bw * 0.3, y - bh * 0.02, bw * 0.13, bh * 0.1, 0, 0, Math.PI * 2);
    ctx.fill();
    ctx.fillStyle = '#9A5A33';
    ctx.fillRect(x - bw * 0.42, y + bh * 0.06, bw * 0.24, bh * 0.07);
    ctx.fillStyle = '#E9B45A';
    U.roundRect(ctx, x - bw * 0.43, y + bh * 0.14, bw * 0.26, bh * 0.09, bh * 0.04);
    ctx.fill();

    ctx.fillStyle = '#EFE4CE';
    U.roundRect(ctx, x - bw * 0.04, y - bh * 0.2, bw * 0.36, bh * 0.14, bh * 0.07);
    ctx.fill();
    ctx.fillStyle = frac > 0.55 ? '#5FAF5A' : frac > 0.25 ? '#F2B01B' : '#D2352A';
    U.roundRect(ctx, x - bw * 0.03, y - bh * 0.19, Math.max(2, bw * 0.34 * Math.max(0, frac)), bh * 0.12, bh * 0.06);
    ctx.fill();
  }

  function bubbleMood(x, y, size, kind) {
    const r = size * 0.62;
    ctx.fillStyle = '#FFFDF6';
    U.roundRect(ctx, x - r, y - r * 0.72, r * 2, r * 1.44, r * 0.6);
    ctx.fill();
    ctx.beginPath();
    ctx.moveTo(x - r * 0.24, y + r * 0.66);
    ctx.lineTo(x + r * 0.24, y + r * 0.66);
    ctx.lineTo(x, y + r * 1.05);
    ctx.closePath();
    ctx.fill();

    if (kind === 'angry') {
      ctx.fillStyle = '#D2352A';
      U.roundRect(ctx, x - r * 0.16, y - r * 0.44, r * 0.32, r * 0.52, r * 0.14);
      ctx.fill();
      ctx.beginPath();
      ctx.arc(x, y + r * 0.28, r * 0.16, 0, Math.PI * 2);
      ctx.fill();
    } else {
      ctx.fillStyle = '#E4584B';
      ctx.beginPath();
      ctx.moveTo(x, y + r * 0.42);
      ctx.bezierCurveTo(x - r * 0.85, y - r * 0.1, x - r * 0.38, y - r * 0.78, x, y - r * 0.22);
      ctx.bezierCurveTo(x + r * 0.38, y - r * 0.78, x + r * 0.85, y - r * 0.1, x, y + r * 0.42);
      ctx.fill();
    }
  }

  function drawEffects() {
    for (let i = 0; i < scene.effects.length; i++) {
      const e = scene.effects[i];
      const k = e.t / e.life;
      ctx.globalAlpha = k < 0.6 ? 1 : 1 - (k - 0.6) / 0.4;
      ctx.textAlign = 'center';
      ctx.textBaseline = 'middle';
      ctx.font = '900 ' + Math.round((e.warm ? 18 : 26) * Math.min(1.5, h / 700)) + 'px ui-rounded, system-ui, sans-serif';
      ctx.lineWidth = 5;
      ctx.strokeStyle = 'rgba(255, 249, 233, 0.92)';
      ctx.strokeText(e.text, e.x, e.y - k * (e.warm ? 30 : 64));
      ctx.fillStyle = e.warm ? '#C8322A' : '#2F7A3E';
      ctx.fillText(e.text, e.x, e.y - k * (e.warm ? 30 : 64));
      ctx.globalAlpha = 1;
    }
  }

  return {
    active: active,
    enter: enter,
    exit: exit,
    update: update,
    click: click,
    render: render,
    stats: stats,
    combo: function () { return scene ? scene.combo : 0; },
    debug: function () { return scene; }
  };
})();
