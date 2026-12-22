window.FF = window.FF || {};

FF.customers = (function () {
  'use strict';

  const U = FF.util;
  const MAP = FF.map;

  const list = [];
  let nextId = 1;
  let spawnTimer = 0.8;

  const SHIRTS = ['#E8845F', '#7FA8E0', '#E9C94E', '#8FCF92', '#D48FC7', '#F09A4B', '#6FC5C9', '#C8A0E0', '#E6D26F', '#B7B7C9', '#D9746A', '#79B99A'];
  const SKINS = ['#F3C7A0', '#E2AC82', '#C68A5E', '#9A6A45', '#7A4E33', '#FAD9B8', '#D9A97E'];
  const HAIRS = ['#3E2A20', '#5B3A28', '#8A5A32', '#C89A55', '#2E2A28', '#A44A2A', '#D9BE93'];
  const PANTS = ['#4A5568', '#6B5D52', '#3F4E5E', '#7C6A5A', '#5A4A62'];

  const SPEED = 1.35;
  const MAX_LIST = 130;

  function reset() {
    list.length = 0;
    spawnTimer = 0.8;
  }

  function findPath(map, sx, sy, gx, gy) {
    sx = Math.floor(sx); sy = Math.floor(sy);
    gx = Math.floor(gx); gy = Math.floor(gy);
    if (sx === gx && sy === gy) return [{ x: gx + 0.5, y: gy + 0.5 }];

    const W = map.W, H = map.H;
    const total = W * H;
    const prev = new Int32Array(total);
    for (let i = 0; i < total; i++) prev[i] = -1;

    const start = sy * W + sx;
    const goal = gy * W + gx;
    if (start < 0 || start >= total || goal < 0 || goal >= total) return null;
    if (!MAP.walkable(map, sx, sy) || !MAP.walkable(map, gx, gy)) return null;

    const queue = new Int32Array(total);
    let head = 0, tail = 0;
    queue[tail++] = start;
    prev[start] = -2;

    const DX = [1, -1, 0, 0];
    const DY = [0, 0, 1, -1];

    let found = false;
    while (head < tail) {
      const cur = queue[head++];
      if (cur === goal) { found = true; break; }
      const cx = cur % W;
      const cy = (cur / W) | 0;
      for (let n = 0; n < 4; n++) {
        const nx = cx + DX[n], ny = cy + DY[n];
        if (nx < 0 || ny < 0 || nx >= W || ny >= H) continue;
        const ni = ny * W + nx;
        if (prev[ni] !== -1) continue;
        if (!MAP.walkable(map, nx, ny)) continue;
        if (!MAP.isUnlocked(map, nx, ny)) continue;
        prev[ni] = cur;
        queue[tail++] = ni;
      }
    }

    if (!found) return null;

    const path = [];
    let cur = goal;
    while (cur !== -2) {
      const cx = cur % W;
      const cy = (cur / W) | 0;
      path.push({ x: cx + 0.5, y: cy + 0.5 });
      cur = prev[cur];
      if (cur === -2) break;
    }
    path.reverse();
    path.shift();
    return path;
  }

  function randomTarget(map) {
    const candidates = [];
    for (let y = 0; y < map.H; y++) {
      for (let x = 0; x < map.W; x++) {
        if (!MAP.walkable(map, x, y) || !MAP.isUnlocked(map, x, y)) continue;
        const h = U.hash(x * 13 + 7, y * 29 + 3);
        if (h > 0.78) candidates.push({ x: x, y: y });
      }
    }
    return candidates.length ? U.pick(candidates) : null;
  }

  function chooseShop(state, map, w) {
    let best = null, bestScore = -1;
    for (let i = 0; i < state.shops.length; i++) {
      const shop = state.shops[i];
      if (!shop.open || shop.visiting) continue;
      const a = FF.shops.appeal(shop);
      const d = U.dist(shop.x + 0.5, shop.y + 0.5, w.x, w.y);
      const traffic = FF.map.trafficAt(map, shop.x, shop.y);
      const score = (a * traffic) / (1 + d * 0.11) * (0.85 + Math.random() * 0.3);
      if (score > bestScore) { bestScore = score; best = shop; }
    }
    if (best && bestScore > 0.25 + Math.random() * 0.45) return best;
    return null;
  }

  // any pavement in a district the chain has opened
  function pickSpawn(map) {
    const open = [];
    for (let i = 0; i < map.spawns.length; i++) {
      const sp = map.spawns[i];
      if (!MAP.isUnlocked(map, sp.x, sp.y)) continue;
      open.push(sp);
    }
    return open.length ? U.pick(open) : null;
  }

  function spawn(state, map) {
    if (list.length >= MAX_LIST) return;

    const sp = pickSpawn(map);
    if (!sp) return;
    const w = {
      id: nextId++,
      x: sp.x + 0.5 + (Math.random() - 0.5) * 0.2,
      y: sp.y + 0.5 + (Math.random() - 0.5) * 0.2,
      state: 'walk',
      shopId: 0,
      path: null,
      pi: 0,
      speed: SPEED * (0.85 + Math.random() * 0.35),
      colors: {
        shirt: U.pick(SHIRTS),
        skin: U.pick(SKINS),
        hair: U.pick(HAIRS),
        pants: U.pick(PANTS)
      },
      phase: Math.random() * Math.PI * 2,
      bubble: null,
      bubbleT: 0,
      moving: false,
      strolls: 0,
      dead: false,
      deadTimer: 0,
      beingServed: false
    };

    const shop = chooseShop(state, map, w);
    if (shop) {
      const door = FF.shops.doorTile(shop);
      const path = findPath(map, w.x, w.y, door.x, door.y);
      if (path && path.length) {
        w.shopId = shop.id;
        w.path = path;
        w.pi = 0;
        list.push(w);
        return;
      }
    }

    // nobody to serve them: they take a stroll
    const target = randomTarget(map);
    if (target) {
      const path = findPath(map, w.x, w.y, target.x, target.y);
      if (path && path.length) {
        w.path = path;
        w.pi = 0;
        w.strolls = 0;
        list.push(w);
        return;
      }
    }

    // no path at all: they just walk away
    w.state = 'leaving';
    w.bubble = { kind: 'angry' };
    w.bubbleT = 1.2;
    w.path = [{ x: sp.x + 0.5, y: sp.y + 0.5 }];
    w.pi = 0;
    list.push(w);
  }

  function move(w, dt) {
    if (!w.path || w.pi >= w.path.length) { w.moving = false; return true; }

    let remaining = w.speed * dt;
    while (remaining > 0 && w.pi < w.path.length) {
      const p = w.path[w.pi];
      const dx = p.x - w.x, dy = p.y - w.y;
      const d = Math.sqrt(dx * dx + dy * dy);
      if (d < 0.0001) { w.pi++; continue; }
      if (d <= remaining) {
        w.x = p.x; w.y = p.y;
        w.pi++;
        remaining -= d;
      } else {
        w.x += (dx / d) * remaining;
        w.y += (dy / d) * remaining;
        remaining = 0;
      }
    }
    w.moving = true;
    return w.pi >= w.path.length;
  }

  function step(state, map, w, dt) {
    if (w.dead) return;

    if (w.bubbleT > 0) {
      w.bubbleT -= dt;
      if (w.bubbleT <= 0) w.bubble = null;
    }

    if (w.deadTimer > 0) {
      w.deadTimer -= dt;
      if (w.deadTimer <= 0) w.dead = true;
      return;
    }

    if (w.state === 'queue') {
      w.moving = false;
      return;
    }

    if (w.state === 'leaving') {
      if (move(w, dt)) {
        w.deadTimer = 0.4;
      }
      return;
    }

    if (!w.path || w.pi >= w.path.length) {
      arrive(state, map, w);
      return;
    }

    if (move(w, dt)) {
      arrive(state, map, w);
    }
  }

  function arrive(state, map, w) {
    if (w.strolls > 0 || w.shopId === 0) {
      if (!w.shopId && w.state === 'walk' && w.path) {
        // finished a stroll
        w.strolls++;
        if (w.strolls >= 3) {
          release(w, state, map, 'happy');
          return;
        }
        const target = randomTarget(map);
        if (target) {
          const path = findPath(map, w.x, w.y, target.x, target.y);
          if (path && path.length) {
            w.path = path;
            w.pi = 0;
            return;
          }
        }
        release(w, state, map, 'happy');
        return;
      }
    }

    const shop = FF.shops.shopById(state, w.shopId);
    if (!shop) {
      release(w, state, map, 'angry');
      return;
    }

    if (!shop.open) {
      release(w, state, map, 'angry');
      return;
    }

    if (shop.queue.length >= FF.shops.maxQueue(shop)) {
      state.stats.walkoffs += 1;
      FF.economy.addRep(state, -FF.economy.repLoss(state.rep));
      state.effects.push({
        kind: 'msg',
        x: shop.x + 0.5,
        y: shop.y - 0.4,
        text: 'full!',
        t: 0,
        life: 1.1
      });
      release(w, state, map, 'angry');
      return;
    }

    w.state = 'queue';
    w.beingServed = shop.queue.length === 0;
    w.x = shop.x + 0.5;
    w.y = shop.y + 0.5;
    shop.queue.push(w);
  }

  function release(w, state, map, mood) {
    w.state = 'leaving';
    w.beingServed = false;
    w.bubble = { kind: mood === 'happy' ? 'happy' : 'angry' };
    w.bubbleT = 1.6;

    if (mood === 'happy') {
      FF.audio.happy();
    } else {
      FF.audio.sad();
    }

    const shop = w.shopId ? FF.shops.shopById(state, w.shopId) : null;
    let sx = Math.floor(w.x);
    let sy = Math.floor(w.y);

    if (shop) {
      sx = shop.x + shop.door.dx;
      sy = shop.y + shop.door.dy;
    } else if (!MAP.walkable(map, sx, sy)) {
      const nbrs = [[0, 1], [1, 0], [-1, 0], [0, -1]];
      for (let i = 0; i < nbrs.length; i++) {
        if (MAP.walkable(map, sx + nbrs[i][0], sy + nbrs[i][1])) {
          sx += nbrs[i][0];
          sy += nbrs[i][1];
          break;
        }
      }
    }

    const sp = nearestSpawn(map, sx, sy);
    let path = null;
    if (sp) path = findPath(map, sx, sy, sp.x, sp.y);
    if (!path || !path.length) {
      w.path = [{ x: sx + 0.5, y: sy + 0.5 }];
      w.pi = 0;
      w.deadTimer = 1.0;
      return;
    }
    w.path = path;
    w.pi = 0;
  }

  function nearestSpawn(map, x, y) {
    let best = null, bd = Infinity;
    for (let i = 0; i < map.spawns.length; i++) {
      const s = map.spawns[i];
      if (!MAP.isUnlocked(map, s.x, s.y)) continue;
      const d = U.dist(x, y, s.x, s.y);
      if (d < bd) { bd = d; best = s; }
    }
    return best;
  }

  function positionQueues(state, dt) {
    const k = 1 - Math.exp(-14 * dt);
    for (let i = 0; i < state.shops.length; i++) {
      const shop = state.shops[i];
      for (let j = 0; j < shop.queue.length; j++) {
        const w = shop.queue[j];
        const p = FF.shops.queuePos(shop, j);
        w.x += (p.x - w.x) * k;
        w.y += (p.y - w.y) * k;
        w.beingServed = j === 0;
      }
    }
  }

  function update(state, map, dt) {
    if (state.speed > 0) {
      spawnTimer -= dt;
      if (spawnTimer <= 0) {
        const hour = state.clock / 60;
        const busy = hour > 6.5 && hour < 23.5;

        let base = busy ? 1.55 : 3.0;
        // lunch and dinner rush, and the weekend crowds
        if (hour >= 12 && hour < 14) base *= 0.72;
        if (hour >= 18 && hour < 20.5) base *= 0.68;
        if (state.day % 7 >= 5) base *= 0.85;

        // a bigger chain in a bigger town pulls more feet off the pavement
        const growth = 1 + 0.16 * Math.max(0, state.shops.length - 1) +
          0.12 * Math.max(0, FF.map.unlockedCount(map) - 1);
        base /= growth;

        if (state.power && state.power.traffic > 0) base /= 1.7;

        spawnTimer = base * (1 + Math.random() * 0.5);
        spawn(state, map);
      }
    }

    for (let i = 0; i < list.length; i++) step(state, map, list[i], dt);
    positionQueues(state, dt);

    for (let i = list.length - 1; i >= 0; i--) {
      if (list[i].dead) list.splice(i, 1);
    }
  }

  return {
    list: list,
    reset: reset,
    update: update,
    release: release,
    findPath: findPath
  };
})();
