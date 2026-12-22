window.FF = window.FF || {};

FF.renderer = (function () {
  'use strict';

  const U = FF.util;
  const BASE_TILE = 46;

  const C = {
    bg: '#FBEED4',
    water: '#7FD2DE',
    waterDeep: '#5EBFCD',
    foam: '#C2ECF1',
    sand: '#F3DDB0',
    sandDot: '#E3C792',
    prom: '#EACBA3',
    promLine: '#D3B086',
    road: '#918F9B',
    roadDash: '#F6F2E8',
    roadCurb: '#C6BFB2',
    pave: '#EFE6D6',
    paveLine: '#DCD0BB',
    grass: '#9CCB7B',
    grass2: '#95C573',
    grassTuft: '#86B968',
    park: '#8AC76D',
    tree: '#5AA356',
    treeDark: '#478C48',
    treeLight: '#7BC172',
    plaza: '#F6E6CB',
    plazaAlt: '#F0DCBD',
    plot: '#FBF1DE',
    plotLine: '#C8B18E',
    plotLocked: '#D8C9B0',
    ink: '#4A342A'
  };

  let canvas = null;
  let ctx = null;
  let dpr = 1;
  let cw = 0;
  let ch = 0;
  const fogLabels = [];

  function init(cv) {
    canvas = cv;
    ctx = cv.getContext('2d');
    resize();
    window.addEventListener('resize', resize);
  }

  function resize() {
    if (!canvas) return;
    dpr = Math.min(2, window.devicePixelRatio || 1);
    cw = canvas.clientWidth || window.innerWidth;
    ch = canvas.clientHeight || window.innerHeight;
    canvas.width = Math.max(1, Math.round(cw * dpr));
    canvas.height = Math.max(1, Math.round(ch * dpr));
  }

  function tileSize(cam) {
    return BASE_TILE * cam.zoom;
  }

  function screenToWorld(cam, clientX, clientY) {
    const rect = canvas.getBoundingClientRect();
    const s = tileSize(cam);
    return {
      x: cam.x + (clientX - rect.left - rect.width / 2) / s,
      y: cam.y + (clientY - rect.top - rect.height / 2) / s
    };
  }

  function worldToScreen(cam, wx, wy) {
    const rect = canvas.getBoundingClientRect();
    const s = tileSize(cam);
    return {
      x: rect.left + rect.width / 2 + (wx - cam.x) * s,
      y: rect.top + rect.height / 2 + (wy - cam.y) * s
    };
  }

  function draw(state, map, walkers, t) {
    if (!ctx) return;

    const cam = state.cam;
    const s = tileSize(cam);

    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    ctx.fillStyle = C.bg;
    ctx.fillRect(0, 0, cw, ch);

    ctx.save();
    ctx.translate(cw / 2, ch / 2);
    ctx.scale(s, s);
    ctx.translate(-cam.x, -cam.y);

    const halfW = cw / 2 / s + 2;
    const halfH = ch / 2 / s + 2;
    const x0 = Math.max(0, Math.floor(cam.x - halfW));
    const x1 = Math.min(map.W - 1, Math.ceil(cam.x + halfW));
    const y0 = Math.max(0, Math.floor(cam.y - halfH));
    const y1 = Math.min(map.H - 1, Math.ceil(cam.y + halfH));

    for (let y = y0; y <= y1; y++) {
      for (let x = x0; x <= x1; x++) drawTile(map, x, y, t, state);
    }

    for (let i = 0; i < map.decor.length; i++) {
      const d = map.decor[i];
      if (d.x < x0 - 2 || d.x > x1 + 3 || d.y < y0 - 2 || d.y > y1 + 3) continue;
      drawDeco(d, t);
    }

    for (let i = 0; i < map.buildings.length; i++) {
      const b = map.buildings[i];
      if (b.x + b.w < x0 || b.x > x1 + 2 || b.y + b.h < y0 || b.y > y1 + 2) continue;
      drawBuilding(b);
    }

    if (state.tutorialStep === 0) {
      const pulse = 0.5 + 0.5 * Math.sin(t * 3.2);
      for (let i = 0; i < map.plots.length; i++) {
        const p = map.plots[i];
        if (p.x < x0 - 1 || p.x > x1 + 1 || p.y < y0 - 1 || p.y > y1 + 1) continue;
        const tile = FF.map.tileAt(map, p.x, p.y);
        if (!tile || !tile.plot || tile.plot.shopId) continue;
        if (!FF.map.isUnlocked(map, p.x, p.y)) continue;
        ctx.strokeStyle = 'rgba(245, 183, 27, ' + (0.4 + pulse * 0.5).toFixed(3) + ')';
        ctx.lineWidth = 0.09;
        U.roundRect(ctx, p.x + 0.05, p.y + 0.05, 0.9, 0.9, 0.16);
        ctx.stroke();
      }
    }

    for (let i = 0; i < state.shops.length; i++) {
      const shop = state.shops[i];
      if (shop.x < x0 - 2 || shop.x > x1 + 3 || shop.y < y0 - 3 || shop.y > y1 + 2) continue;
      drawShop(shop, t);
    }

    const sorted = walkers.slice().sort(function (a, b) { return a.y - b.y; });
    for (let i = 0; i < sorted.length; i++) {
      const w = sorted[i];
      if (w.x < x0 - 2 || w.x > x1 + 3 || w.y < y0 - 3 || w.y > y1 + 2) continue;
      drawWalker(w, t);
    }

    for (let i = 0; i < state.effects.length; i++) {
      const e = state.effects[i];
      if (e.kind !== 'ring') continue;
      const k = e.t / e.life;
      ctx.strokeStyle = 'rgba(245, 183, 27, ' + (1 - k).toFixed(3) + ')';
      ctx.lineWidth = 0.07;
      ctx.beginPath();
      ctx.arc(e.x, e.y, 0.2 + k * 0.7, 0, Math.PI * 2);
      ctx.stroke();
    }

    drawFog(map);
    drawHover(state, map);

    ctx.restore();

    drawFogLabels(cam);
    drawEffects(state, cam);
  }

  function drawTile(map, x, y, t, state) {
    const tile = map.tiles[y * map.W + x];
    switch (tile.t) {
      case 'water': {
        ctx.fillStyle = C.water;
        ctx.fillRect(x, y, 1, 1);
        const wave = 0.52 + 0.16 * Math.sin(t * 1.1 + x * 0.8 + y * 0.35);
        ctx.globalAlpha = 0.4;
        ctx.fillStyle = C.waterDeep;
        ctx.fillRect(x, y + wave - 0.05, 1, 0.1);
        ctx.globalAlpha = 1;
        if (y === 2) {
          ctx.fillStyle = C.foam;
          ctx.fillRect(x, y + 0.8, 1, 0.2);
          ctx.globalAlpha = 0.7;
          const wob = 0.04 * Math.sin(t * 1.5 + x);
          ctx.fillRect(x, y + 0.68 - wob, 1, 0.06);
          ctx.globalAlpha = 1;
        }
        break;
      }
      case 'sand': {
        ctx.fillStyle = C.sand;
        ctx.fillRect(x, y, 1, 1);
        ctx.globalAlpha = 0.45;
        ctx.fillStyle = C.sandDot;
        for (let i = 0; i < 3; i++) {
          const hx = U.hash(x * 5 + i, y * 7 + 2);
          const hy = U.hash(x * 7 + 3, y * 5 + i);
          ctx.beginPath();
          ctx.arc(x + hx, y + hy, 0.045, 0, Math.PI * 2);
          ctx.fill();
        }
        ctx.globalAlpha = 1;
        break;
      }
      case 'prom': {
        ctx.fillStyle = C.prom;
        ctx.fillRect(x, y, 1, 1);
        ctx.fillStyle = C.promLine;
        ctx.globalAlpha = 0.6;
        ctx.fillRect(x, y, 1, 0.035);
        if (y % 2 === 0) ctx.fillRect(x + 0.5, y, 0.03, 1);
        if (y === 5) {
          ctx.globalAlpha = 0.75;
          ctx.fillRect(x, y + 0.02, 1, 0.05);
        }
        ctx.globalAlpha = 1;
        break;
      }
      case 'road': {
        ctx.fillStyle = C.road;
        ctx.fillRect(x, y, 1, 1);
        const l = isRoad(map, x - 1, y);
        const r = isRoad(map, x + 1, y);
        const u = isRoad(map, x, y - 1);
        const d = isRoad(map, x, y + 1);

        ctx.fillStyle = C.roadDash;
        if (l && r && !u && d) {
          ctx.fillRect(x + 0.12, y + 0.955, 0.38, 0.05);
          ctx.fillRect(x + 0.62, y + 0.955, 0.38, 0.05);
        } else if (u && d && !l && r) {
          ctx.fillRect(x + 0.955, y + 0.12, 0.05, 0.38);
          ctx.fillRect(x + 0.955, y + 0.62, 0.05, 0.38);
        }

        ctx.fillStyle = C.roadCurb;
        ctx.globalAlpha = 0.45;
        if (l && !isRoad(map, x - 1, y - 1) && tileAt(map, x - 1, y - 1) === 'pave') ctx.fillRect(x, y, 0.06, 1);
        if (!u && tileAt(map, x, y - 1) === 'pave') ctx.fillRect(x, y, 1, 0.05);
        if (!d && tileAt(map, x, y + 1) === 'pave') ctx.fillRect(x, y + 0.95, 1, 0.05);
        ctx.globalAlpha = 1;
        break;
      }
      case 'pave': {
        ctx.fillStyle = C.pave;
        ctx.fillRect(x, y, 1, 1);
        ctx.globalAlpha = 0.55;
        ctx.fillStyle = C.paveLine;
        ctx.fillRect(x + 0.5, y, 0.03, 1);
        ctx.fillRect(x, y + 0.5, 1, 0.03);
        ctx.globalAlpha = 1;
        break;
      }
      case 'grass': {
        ctx.fillStyle = C.grass;
        ctx.fillRect(x, y, 1, 1);
        const h = U.hash(x, y);
        if (h > 0.7) {
          ctx.globalAlpha = 0.5;
          ctx.fillStyle = C.grass2;
          ctx.beginPath();
          ctx.arc(x + 0.3 + h * 0.4, y + 0.35 + h * 0.3, 0.13, 0, Math.PI * 2);
          ctx.fill();
          ctx.globalAlpha = 1;
        }
        if (h > 0.9) {
          ctx.fillStyle = C.grassTuft;
          ctx.fillRect(x + 0.22, y + 0.62, 0.05, 0.13);
          ctx.fillRect(x + 0.31, y + 0.58, 0.05, 0.17);
          ctx.fillRect(x + 0.4, y + 0.63, 0.05, 0.12);
        }
        break;
      }
      case 'park': {
        ctx.fillStyle = C.park;
        ctx.fillRect(x, y, 1, 1);
        const h = U.hash(x * 3 + 1, y * 5 + 2);
        if (h > 0.45) drawTree(x + 0.34 + h * 0.3, y + 0.46 + (1 - h) * 0.22, 0.19 + h * 0.08);
        if (h < 0.2) {
          ctx.fillStyle = 'rgba(255, 250, 232, 0.55)';
          ctx.beginPath();
          ctx.arc(x + 0.5, y + 0.5, 0.16, 0, Math.PI * 2);
          ctx.fill();
        }
        break;
      }
      case 'plaza': {
        ctx.fillStyle = (x + y) % 2 === 0 ? C.plaza : C.plazaAlt;
        ctx.fillRect(x, y, 1, 1);
        ctx.globalAlpha = 0.5;
        ctx.strokeStyle = '#E6D2AF';
        ctx.lineWidth = 0.03;
        ctx.strokeRect(x + 0.16, y + 0.16, 0.68, 0.68);
        ctx.globalAlpha = 1;
        break;
      }
      case 'plot': {
        ctx.fillStyle = C.plot;
        ctx.fillRect(x, y, 1, 1);
        const placed = !!(tile.plot && tile.plot.shopId);
        const unlocked = FF.map.isUnlocked(map, x, y);
        ctx.save();
        ctx.setLineDash([0.1, 0.08]);
        ctx.strokeStyle = placed ? 'rgba(180,150,110,0.5)' : (unlocked ? C.plotLine : C.plotLocked);
        ctx.lineWidth = 0.05;
        U.roundRect(ctx, x + 0.13, y + 0.13, 0.74, 0.74, 0.13);
        ctx.stroke();
        ctx.restore();
        if (!placed) {
          ctx.strokeStyle = unlocked ? 'rgba(200, 155, 95, 0.85)' : 'rgba(180, 165, 140, 0.5)';
          ctx.lineWidth = 0.055;
          ctx.lineCap = 'round';
          ctx.beginPath();
          ctx.moveTo(x + 0.4, y + 0.5);
          ctx.lineTo(x + 0.6, y + 0.5);
          ctx.moveTo(x + 0.5, y + 0.4);
          ctx.lineTo(x + 0.5, y + 0.6);
          ctx.stroke();
        }
        break;
      }
      case 'building': {
        ctx.fillStyle = C.grass;
        ctx.fillRect(x, y, 1, 1);
        break;
      }
      default: {
        ctx.fillStyle = C.grass;
        ctx.fillRect(x, y, 1, 1);
      }
    }
  }

  function tileAt(map, x, y) {
    if (x < 0 || y < 0 || x >= map.W || y >= map.H) return null;
    return map.tiles[y * map.W + x].t;
  }

  function isRoad(map, x, y) {
    return tileAt(map, x, y) === 'road';
  }

  function drawTree(cx, cy, r) {
    ctx.fillStyle = C.treeDark;
    ctx.beginPath();
    ctx.ellipse(cx + 0.05, cy + 0.13, r, r * 0.62, 0, 0, Math.PI * 2);
    ctx.fill();
    ctx.fillStyle = C.tree;
    ctx.beginPath();
    ctx.arc(cx, cy, r, 0, Math.PI * 2);
    ctx.fill();
    ctx.fillStyle = C.treeLight;
    ctx.beginPath();
    ctx.arc(cx - r * 0.28, cy - r * 0.26, r * 0.55, 0, Math.PI * 2);
    ctx.fill();
  }

  function drawDeco(d, t) {
    switch (d.type) {
      case 'tree':
        drawTree(d.x, d.y, 0.24);
        break;
      case 'bench': {
        ctx.fillStyle = 'rgba(96, 62, 34, 0.16)';
        ctx.fillRect(d.x - 0.18, d.y + 0.08, 0.4, 0.07);
        ctx.fillStyle = '#B98453';
        U.roundRect(ctx, d.x - 0.18, d.y - 0.1, 0.36, 0.16, 0.05);
        ctx.fill();
        break;
      }
      case 'lamp': {
        ctx.fillStyle = 'rgba(96, 62, 34, 0.15)';
        ctx.beginPath();
        ctx.ellipse(d.x, d.y + 0.1, 0.09, 0.04, 0, 0, Math.PI * 2);
        ctx.fill();
        ctx.fillStyle = '#5A4A3C';
        ctx.fillRect(d.x - 0.025, d.y - 0.22, 0.05, 0.32);
        ctx.fillStyle = '#F7CE62';
        ctx.beginPath();
        ctx.arc(d.x, d.y - 0.24, 0.075, 0, Math.PI * 2);
        ctx.fill();
        break;
      }
      case 'fountain': {
        ctx.fillStyle = '#D9E7E4';
        ctx.beginPath();
        ctx.arc(d.x, d.y, 0.38, 0, Math.PI * 2);
        ctx.fill();
        ctx.fillStyle = '#A7D8DF';
        ctx.beginPath();
        ctx.arc(d.x, d.y, 0.28, 0, Math.PI * 2);
        ctx.fill();
        ctx.fillStyle = 'rgba(255,255,255,0.85)';
        for (let i = 0; i < 4; i++) {
          const k = (t * 0.9 + i * 0.25) % 1;
          ctx.globalAlpha = 1 - k;
          ctx.beginPath();
          ctx.arc(d.x + Math.sin(t * 2 + i * 1.6) * 0.05, d.y - k * 0.24, 0.04, 0, Math.PI * 2);
          ctx.fill();
        }
        ctx.globalAlpha = 1;
        break;
      }
      default:
        break;
    }
  }

  function drawBuilding(b) {
    const pad = 0.08;
    ctx.fillStyle = 'rgba(96, 62, 34, 0.17)';
    U.roundRect(ctx, b.x + pad + 0.1, b.y + pad + 0.13, b.w - pad * 2, b.h - pad * 2, 0.24);
    ctx.fill();

    const pal = b.style === 'office'
      ? { body: '#EFE3CE', roof: '#C9B79B', ridge: '#AF9C7F' }
      : b.style === 'cafe'
        ? { body: '#FDF0D8', roof: '#F2BE45', ridge: '#D6A025' }
        : { body: '#FAEBD7', roof: '#E6A172', ridge: '#C4824F' };

    ctx.fillStyle = pal.body;
    U.roundRect(ctx, b.x + pad, b.y + pad, b.w - pad * 2, b.h - pad * 2, 0.2);
    ctx.fill();

    ctx.fillStyle = pal.roof;
    U.roundRect(ctx, b.x + pad + 0.13, b.y + pad + 0.13, b.w - pad * 2 - 0.26, b.h - pad * 2 - 0.26, 0.17);
    ctx.fill();

    ctx.strokeStyle = pal.ridge;
    ctx.globalAlpha = 0.55;
    ctx.lineWidth = 0.05;
    ctx.beginPath();
    ctx.moveTo(b.x + pad + 0.3, b.y + b.h / 2);
    ctx.lineTo(b.x + b.w - pad - 0.3, b.y + b.h / 2);
    ctx.stroke();
    ctx.globalAlpha = 1;

    ctx.fillStyle = pal.ridge;
    ctx.globalAlpha = 0.75;
    ctx.fillRect(b.x + b.w - pad - 0.62, b.y + pad + 0.32, 0.2, 0.2);
    ctx.globalAlpha = 1;
  }

  function drawBurger(cx, cy, s) {
    ctx.fillStyle = '#F0BE4E';
    ctx.beginPath();
    ctx.ellipse(cx, cy - s * 0.24, s, s * 0.42, 0, Math.PI, 0);
    ctx.fill();
    ctx.fillStyle = '#7CBA61';
    ctx.fillRect(cx - s, cy - s * 0.08, s * 2, s * 0.16);
    ctx.fillStyle = '#9A5A33';
    ctx.fillRect(cx - s * 0.9, cy + s * 0.1, s * 1.8, s * 0.2);
    ctx.fillStyle = '#E9B45A';
    U.roundRect(ctx, cx - s * 0.95, cy + s * 0.32, s * 1.9, s * 0.28, s * 0.13);
    ctx.fill();
  }

  const SHOP_PAL = {
    stand: { body: '#FFF4E0', roof: '#F5B71B', trim: '#D98F00', ink: '#513400' },
    diner: { body: '#FCF4E6', roof: '#3E9C9A', trim: '#2C7C7A', ink: '#0E4B4A' },
    drivethru: { body: '#F4F2EC', roof: '#5C7FC4', trim: '#3F5F9C', ink: '#22345C' },
    foodcourt: { body: '#FDF3E5', roof: '#E2684B', trim: '#BF4A31', ink: '#5E2114' },
    flagship: { body: '#FBF7ED', roof: '#C0322B', trim: '#E3B33F', ink: '#4B0F0B' }
  };

  function drawShop(shop, t) {
    const x = shop.x;
    const y = shop.y;
    const type = FF.shops.TYPES[shop.type] ? shop.type : 'stand';
    const pal = SHOP_PAL[type];

    ctx.fillStyle = 'rgba(96, 62, 34, 0.2)';
    U.roundRect(ctx, x + 0.12, y + 0.16, 0.85, 0.84, 0.2);
    ctx.fill();

    if (type !== 'stand') {
      if (type === 'diner') drawDiner(x, y, pal);
      else if (type === 'drivethru') drawDriveThru(x, y, pal);
      else if (type === 'foodcourt') drawFoodCourt(x, y, pal);
      else drawFlagship(x, y, pal);
      drawShopBadges(shop, x, y, t);
      return;
    }

    ctx.fillStyle = '#FFF4E0';
    U.roundRect(ctx, x + 0.06, y + 0.06, 0.88, 0.87, 0.18);
    ctx.fill();

    ctx.fillStyle = '#F5B71B';
    U.roundRect(ctx, x + 0.12, y + 0.12, 0.76, 0.5, 0.13);
    ctx.fill();

    ctx.fillStyle = '#FFF6E2';
    for (let i = 0; i < 4; i++) {
      const ax = x + 0.14 + (0.68 / 4) * i;
      ctx.beginPath();
      ctx.arc(ax + 0.085, y + 0.585, 0.085, 0, Math.PI);
      ctx.fill();
    }

    drawBurger(x + 0.5, y + 0.32, 0.15);

    ctx.fillStyle = '#FBF7EE';
    U.roundRect(ctx, x + 0.16, y + 0.64, 0.68, 0.22, 0.08);
    ctx.fill();

    ctx.fillStyle = '#D2352A';
    U.roundRect(ctx, x + 0.2, y + 0.7, 0.6, 0.065, 0.03);
    ctx.fill();

    ctx.fillStyle = '#FBF7EE';
    U.roundRect(ctx, x + 0.14, y + 0.17, 0.2, 0.16, 0.03);
    ctx.fill();
    ctx.fillStyle = '#D2352A';
    ctx.fillRect(x + 0.165, y + 0.27, 0.15, 0.03);

    drawShopBadges(shop, x, y, t);
  }

  // the service steam and the little signs that say why a shop is stuck
  function drawShopBadges(shop, x, y, t) {
    if (shop.service) {
      ctx.fillStyle = 'rgba(255, 255, 255, 0.7)';
      for (let i = 0; i < 3; i++) {
        const life = (t * 1.2 + i * 0.33) % 1;
        ctx.globalAlpha = 1 - life;
        ctx.beginPath();
        ctx.arc(x + 0.73 + Math.sin(t * 3 + i) * 0.04, y + 0.5 - life * 0.34, 0.045 + life * 0.035, 0, Math.PI * 2);
        ctx.fill();
      }
      ctx.globalAlpha = 1;
    }

    if (shop.open && !shop.visiting && !FF.shops.canServe(shop)) {
      ctx.fillStyle = 'rgba(74, 58, 44, 0.72)';
      U.roundRect(ctx, x + 0.25, y - 0.35, 0.5, 0.23, 0.09);
      ctx.fill();
      ctx.strokeStyle = '#FFF3DD';
      ctx.lineWidth = 0.05;
      ctx.lineCap = 'round';
      ctx.beginPath();
      ctx.moveTo(x + 0.39, y - 0.29);
      ctx.lineTo(x + 0.47, y - 0.21);
      ctx.moveTo(x + 0.47, y - 0.29);
      ctx.lineTo(x + 0.39, y - 0.21);
      ctx.stroke();
    }

    if (!shop.open) {
      ctx.fillStyle = 'rgba(74, 58, 44, 0.9)';
      U.roundRect(ctx, x + 0.27, y - 0.35, 0.46, 0.23, 0.09);
      ctx.fill();
      ctx.fillStyle = '#FFF3DD';
      U.roundRect(ctx, x + 0.31, y - 0.28, 0.38, 0.09, 0.04);
      ctx.fill();
    } else if (shop.queue.length >= FF.shops.maxQueue(shop)) {
      ctx.fillStyle = '#D2352A';
      U.roundRect(ctx, x + 0.3, y - 0.35, 0.4, 0.23, 0.09);
      ctx.fill();
      ctx.fillStyle = '#FFF3DD';
      ctx.fillRect(x + 0.47, y - 0.31, 0.06, 0.1);
      ctx.beginPath();
      ctx.arc(x + 0.5, y - 0.17, 0.033, 0, Math.PI * 2);
      ctx.fill();
    }
  }

  function drawDiner(x, y, pal) {
    ctx.fillStyle = pal.body;
    U.roundRect(ctx, x + 0.06, y + 0.06, 0.88, 0.86, 0.18);
    ctx.fill();

    ctx.fillStyle = pal.roof;
    U.roundRect(ctx, x + 0.11, y + 0.11, 0.78, 0.4, 0.12);
    ctx.fill();

    ctx.fillStyle = '#FFF9EA';
    for (let i = 0; i < 3; i++) {
      U.roundRect(ctx, x + 0.17 + i * 0.24, y + 0.17, 0.19, 0.19, 0.05);
      ctx.fill();
    }

    ctx.fillStyle = pal.trim;
    U.roundRect(ctx, x + 0.15, y + 0.56, 0.7, 0.11, 0.04);
    ctx.fill();
    ctx.fillStyle = '#FFF3DC';
    for (let i = 0; i < 5; i++) {
      ctx.fillRect(x + 0.2 + i * 0.14, y + 0.565, 0.06, 0.1);
    }

    ctx.fillStyle = '#C8BAA6';
    U.roundRect(ctx, x + 0.34, y + 0.72, 0.2, 0.2, 0.05);
    ctx.fill();
  }

  function drawDriveThru(x, y, pal) {
    // the lane along the bottom of the tile
    ctx.fillStyle = '#DCD7CD';
    U.roundRect(ctx, x + 0.06, y + 0.6, 0.88, 0.33, 0.12);
    ctx.fill();
    ctx.save();
    ctx.setLineDash([0.06, 0.07]);
    ctx.strokeStyle = '#FFF6E2';
    ctx.lineWidth = 0.035;
    ctx.beginPath();
    ctx.moveTo(x + 0.14, y + 0.77);
    ctx.lineTo(x + 0.86, y + 0.77);
    ctx.stroke();
    ctx.restore();

    // the kiosk
    ctx.fillStyle = pal.body;
    U.roundRect(ctx, x + 0.08, y + 0.1, 0.84, 0.5, 0.16);
    ctx.fill();
    ctx.fillStyle = pal.roof;
    U.roundRect(ctx, x + 0.11, y + 0.13, 0.78, 0.22, 0.1);
    ctx.fill();

    // the order window
    ctx.fillStyle = '#C3E4E9';
    U.roundRect(ctx, x + 0.62, y + 0.38, 0.22, 0.14, 0.05);
    ctx.fill();

    // the menu board
    ctx.fillStyle = '#2E3A48';
    U.roundRect(ctx, x + 0.16, y + 0.37, 0.2, 0.26, 0.04);
    ctx.fill();
    ctx.fillStyle = '#F7CE62';
    for (let i = 0; i < 3; i++) ctx.fillRect(x + 0.19, y + 0.41 + i * 0.06, 0.14, 0.02);

    // a car waiting at the window
    drawCar(x + 0.45, y + 0.79);
  }

  function drawCar(cx, cy) {
    ctx.fillStyle = 'rgba(74, 52, 42, 0.18)';
    ctx.beginPath();
    ctx.ellipse(cx, cy + 0.08, 0.16, 0.045, 0, 0, Math.PI * 2);
    ctx.fill();
    ctx.fillStyle = '#E0644F';
    U.roundRect(ctx, cx - 0.15, cy - 0.06, 0.3, 0.15, 0.05);
    ctx.fill();
    ctx.fillStyle = '#FFF3DC';
    U.roundRect(ctx, cx - 0.08, cy - 0.09, 0.16, 0.08, 0.03);
    ctx.fill();
  }

  function drawFoodCourt(x, y, pal) {
    ctx.fillStyle = pal.body;
    U.roundRect(ctx, x + 0.06, y + 0.06, 0.88, 0.58, 0.16);
    ctx.fill();

    ctx.fillStyle = pal.roof;
    U.roundRect(ctx, x + 0.1, y + 0.1, 0.8, 0.2, 0.08);
    ctx.fill();
    ctx.fillStyle = '#FFF3DC';
    for (let i = 0; i < 4; i++) ctx.fillRect(x + 0.16 + i * 0.2, y + 0.1, 0.1, 0.2);

    ctx.fillStyle = '#FBF4E6';
    U.roundRect(ctx, x + 0.12, y + 0.34, 0.76, 0.24, 0.06);
    ctx.fill();
    ctx.fillStyle = '#2E3A48';
    for (let i = 0; i < 3; i++) {
      U.roundRect(ctx, x + 0.17 + i * 0.24, y + 0.37, 0.18, 0.15, 0.03);
      ctx.fill();
    }
    ctx.fillStyle = '#F0BE4E';
    for (let i = 0; i < 3; i++) ctx.fillRect(x + 0.2 + i * 0.24, y + 0.47, 0.12, 0.02);

    // tables out on the pavement
    drawTable(x + 0.28, y + 0.8);
    drawTable(x + 0.72, y + 0.79);
  }

  function drawTable(cx, cy) {
    ctx.fillStyle = 'rgba(74, 52, 42, 0.16)';
    ctx.beginPath();
    ctx.ellipse(cx, cy + 0.05, 0.13, 0.045, 0, 0, Math.PI * 2);
    ctx.fill();
    ctx.fillStyle = '#F3E3C8';
    ctx.beginPath();
    ctx.arc(cx, cy - 0.01, 0.1, 0, Math.PI * 2);
    ctx.fill();
    ctx.fillStyle = '#E0CBA6';
    ctx.beginPath();
    ctx.arc(cx, cy - 0.01, 0.05, 0, Math.PI * 2);
    ctx.fill();
  }

  function drawFlagship(x, y, pal) {
    ctx.fillStyle = pal.body;
    U.roundRect(ctx, x + 0.09, y - 0.03, 0.82, 0.96, 0.16);
    ctx.fill();

    ctx.fillStyle = pal.roof;
    U.roundRect(ctx, x + 0.09, y - 0.03, 0.82, 0.22, 0.11);
    ctx.fill();
    ctx.fillStyle = pal.trim;
    ctx.fillRect(x + 0.09, y + 0.17, 0.82, 0.03);

    ctx.fillStyle = '#FFF6E2';
    U.roundRect(ctx, x + 0.17, y + 0.03, 0.66, 0.11, 0.04);
    ctx.fill();
    ctx.fillStyle = pal.ink;
    for (let i = 0; i < 3; i++) {
      U.roundRect(ctx, x + 0.24 + i * 0.2, y + 0.065, 0.12, 0.04, 0.02);
      ctx.fill();
    }

    ctx.fillStyle = '#CFE7EE';
    for (let i = 0; i < 3; i++) {
      U.roundRect(ctx, x + 0.18 + i * 0.23, y + 0.26, 0.16, 0.14, 0.04);
      ctx.fill();
    }

    ctx.fillStyle = '#FFF6E2';
    U.roundRect(ctx, x + 0.17, y + 0.52, 0.28, 0.22, 0.05);
    ctx.fill();
    ctx.fillStyle = '#8B5A3C';
    U.roundRect(ctx, x + 0.56, y + 0.5, 0.2, 0.26, 0.05);
    ctx.fill();

    ctx.fillStyle = pal.trim;
    U.roundRect(ctx, x + 0.14, y + 0.44, 0.72, 0.06, 0.03);
    ctx.fill();
  }

  function drawWalker(w, t) {
    const bob = Math.sin(t * 7 + w.phase) * (w.moving ? 0.016 : 0.004);
    const x = w.x;
    const y = w.y + bob;

    ctx.fillStyle = 'rgba(90, 58, 32, 0.18)';
    ctx.beginPath();
    ctx.ellipse(x, w.y + 0.09, 0.13, 0.055, 0, 0, Math.PI * 2);
    ctx.fill();

    const swing = w.moving ? Math.sin(t * 10 + w.phase) * 0.055 : 0;
    ctx.strokeStyle = w.colors.pants;
    ctx.lineWidth = 0.055;
    ctx.lineCap = 'round';
    ctx.beginPath();
    ctx.moveTo(x - 0.045, y - 0.06);
    ctx.lineTo(x - 0.045 + swing, y + 0.07);
    ctx.stroke();
    ctx.beginPath();
    ctx.moveTo(x + 0.045, y - 0.06);
    ctx.lineTo(x + 0.045 - swing, y + 0.07);
    ctx.stroke();

    ctx.fillStyle = w.colors.shirt;
    U.roundRect(ctx, x - 0.105, y - 0.27, 0.21, 0.24, 0.09);
    ctx.fill();

    ctx.fillStyle = w.colors.skin;
    ctx.beginPath();
    ctx.arc(x, y - 0.325, 0.095, 0, Math.PI * 2);
    ctx.fill();

    ctx.fillStyle = w.colors.hair;
    ctx.beginPath();
    ctx.arc(x, y - 0.345, 0.095, Math.PI * 0.98, Math.PI * 2.02);
    ctx.fill();

    if (w.bubble) drawBubble(x, y - 0.56, w.bubble.kind);
  }

  function drawBubble(x, y, kind) {
    ctx.fillStyle = '#FFFDF6';
    U.roundRect(ctx, x - 0.17, y - 0.15, 0.34, 0.27, 0.1);
    ctx.fill();
    ctx.beginPath();
    ctx.moveTo(x - 0.05, y + 0.11);
    ctx.lineTo(x + 0.05, y + 0.11);
    ctx.lineTo(x, y + 0.2);
    ctx.closePath();
    ctx.fill();

    if (kind === 'angry') {
      ctx.fillStyle = '#D2352A';
      U.roundRect(ctx, x - 0.045, y - 0.11, 0.09, 0.14, 0.04);
      ctx.fill();
      ctx.beginPath();
      ctx.arc(x, y + 0.075, 0.043, 0, Math.PI * 2);
      ctx.fill();
    } else {
      ctx.fillStyle = '#E4584B';
      ctx.beginPath();
      ctx.moveTo(x, y + 0.085);
      ctx.bezierCurveTo(x - 0.17, y - 0.03, x - 0.07, y - 0.15, x, y - 0.06);
      ctx.bezierCurveTo(x + 0.07, y - 0.15, x + 0.17, y - 0.03, x, y + 0.085);
      ctx.fill();
    }
  }

  function drawFog(map) {
    fogLabels.length = 0;
    for (let i = 0; i < map.districts.length; i++) {
      const d = map.districts[i];
      if (d.unlocked) continue;

      let big = null, bigArea = 0;
      for (let j = 0; j < d.rects.length; j++) {
        const r = d.rects[j];
        const rw = r[2] - r[0] + 1;
        const rh = r[3] - r[1] + 1;
        ctx.fillStyle = 'rgba(252, 240, 220, 0.6)';
        ctx.fillRect(r[0], r[1], rw, rh);
        ctx.save();
        ctx.setLineDash([0.42, 0.34]);
        ctx.strokeStyle = 'rgba(176, 139, 98, 0.45)';
        ctx.lineWidth = 0.05;
        ctx.strokeRect(r[0] + 0.32, r[1] + 0.32, rw - 0.64, rh - 0.64);
        ctx.restore();
        if (rw * rh > bigArea) { bigArea = rw * rh; big = r; }
      }

      if (!big) continue;
      const rw = big[2] - big[0] + 1;
      const rh = big[3] - big[1] + 1;
      const cx = big[0] + rw / 2;
      const cy = big[1] + rh / 2;

      if (rw >= 6 && rh >= 5) {
        drawPadlock(cx, cy - (rh >= 6 ? 0.7 : 0), 0.62);
      }

      if (rh < 6) continue;
      fogLabels.push({ x: cx, y: cy + rh * 0.18, name: d.name, rep: d.rep });
    }
  }

  // the district names on the locked haze, drawn in screen space so the text
  // keeps a steady size at every zoom
  function drawFogLabels(cam) {
    if (!fogLabels.length) return;
    const s = tileSize(cam);
    const z = Math.min(1.4, Math.max(0.8, cam.zoom));
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';

    for (let i = 0; i < fogLabels.length; i++) {
      const l = fogLabels[i];
      const sx = cw / 2 + (l.x - cam.x) * s;
      const sy = ch / 2 + (l.y - cam.y) * s;
      if (sx < -220 || sx > cw + 220 || sy < -120 || sy > ch + 120) continue;

      ctx.fillStyle = 'rgba(120, 90, 60, 0.66)';
      ctx.font = '900 ' + Math.round(14 * z) + 'px ui-rounded, system-ui, sans-serif';
      ctx.fillText(l.name.toUpperCase(), sx, sy);
      ctx.fillStyle = 'rgba(120, 90, 60, 0.5)';
      ctx.font = '800 ' + Math.round(11 * z) + 'px ui-rounded, system-ui, sans-serif';
      ctx.fillText('Reputation ' + l.rep + ' to open', sx, sy + Math.round(15 * z));
    }
  }

  function drawPadlock(cx, cy, s) {
    ctx.strokeStyle = 'rgba(96, 66, 40, 0.32)';
    ctx.lineWidth = s * 0.17;
    ctx.lineCap = 'round';
    ctx.beginPath();
    ctx.arc(cx, cy - s * 0.22, s * 0.28, Math.PI, 0);
    ctx.stroke();
    ctx.fillStyle = 'rgba(96, 66, 40, 0.32)';
    U.roundRect(ctx, cx - s * 0.48, cy - s * 0.12, s * 0.96, s * 0.72, s * 0.18);
    ctx.fill();
    ctx.fillStyle = 'rgba(255, 246, 226, 0.85)';
    ctx.beginPath();
    ctx.arc(cx, cy + s * 0.2, s * 0.09, 0, Math.PI * 2);
    ctx.fill();
  }

  function drawHover(state, map) {
    const h = state.hover;
    if (!h) return;
    const tile = FF.map.tileAt(map, h.x, h.y);
    if (!tile) return;
    let ok = false;
    if (tile.t === 'plot' && FF.map.isUnlocked(map, h.x, h.y)) {
      ok = !(tile.plot && tile.plot.shopId);
    }
    ctx.strokeStyle = ok ? '#D2352A' : 'rgba(120, 95, 70, 0.45)';
    ctx.lineWidth = 0.06;
    U.roundRect(ctx, h.x + 0.03, h.y + 0.03, 0.94, 0.94, 0.12);
    ctx.stroke();
  }

  function drawEffects(state, cam) {
    const s = tileSize(cam);
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);

    for (let i = 0; i < state.effects.length; i++) {
      const e = state.effects[i];
      if (e.kind === 'ring') continue;
      const k = e.t / e.life;
      const sx = cw / 2 + (e.x - cam.x) * s;
      const sy = ch / 2 + (e.y - cam.y) * s;
      const z = Math.min(1.5, cam.zoom);

      if (e.kind === 'cash') {
        const alpha = k < 0.65 ? 1 : 1 - (k - 0.65) / 0.35;
        ctx.globalAlpha = Math.max(0, alpha);
        ctx.textAlign = 'center';
        ctx.textBaseline = 'middle';
        ctx.font = '900 ' + Math.round(16 * z) + 'px ui-rounded, system-ui, sans-serif';
        ctx.lineWidth = 4;
        ctx.strokeStyle = 'rgba(255, 249, 233, 0.9)';
        ctx.strokeText(e.text, sx, sy - 12 - k * 36);
        ctx.fillStyle = '#2F7A3E';
        ctx.fillText(e.text, sx, sy - 12 - k * 36);
        ctx.globalAlpha = 1;
      } else if (e.kind === 'msg') {
        const alpha = k < 0.7 ? 1 : 1 - (k - 0.7) / 0.3;
        ctx.globalAlpha = Math.max(0, alpha);
        ctx.textAlign = 'center';
        ctx.textBaseline = 'middle';
        ctx.font = '900 ' + Math.round(13 * z) + 'px ui-rounded, system-ui, sans-serif';
        ctx.strokeStyle = 'rgba(255, 249, 233, 0.85)';
        ctx.lineWidth = 3;
        ctx.strokeText(e.text, sx, sy - 10 - k * 20);
        ctx.fillStyle = '#D2352A';
        ctx.fillText(e.text, sx, sy - 10 - k * 20);
        ctx.globalAlpha = 1;
      }
    }
  }

  return {
    init: init,
    resize: resize,
    tileSize: tileSize,
    screenToWorld: screenToWorld,
    worldToScreen: worldToScreen,
    draw: draw,
    drawInterior: drawInterior,
    context: function () { return ctx; },
    size: function () { return { w: cw, h: ch }; },
    viewportDpr: function () { return dpr; },
    BASE_TILE: BASE_TILE
  };

  function drawInterior(cv, shop, rep) {
    const ictx = cv.getContext('2d');
    const W = cv.width;
    const H = cv.height;
    const open = shop.open !== false;
    const boards = FF.shops.boardItems(shop, rep);
    ictx.setTransform(1, 0, 0, 1, 0, 0);
    ictx.clearRect(0, 0, W, H);

    const cg = ictx.createLinearGradient(0, 0, 0, 74);
    cg.addColorStop(0, '#F8C33A');
    cg.addColorStop(1, '#EDA912');
    ictx.fillStyle = cg;
    ictx.fillRect(0, 0, W, 74);
    ictx.fillStyle = 'rgba(90, 60, 20, 0.08)';
    ictx.fillRect(0, 66, W, 8);

    ictx.fillStyle = '#F6F1E6';
    ictx.fillRect(0, 74, W, H - 74);
    ictx.strokeStyle = '#E7E0D1';
    ictx.lineWidth = 1;
    for (let x = 0; x < W; x += 34) {
      ictx.beginPath();
      ictx.moveTo(x, 74);
      ictx.lineTo(x, H);
      ictx.stroke();
    }
    for (let y = 74; y < H; y += 30) {
      ictx.beginPath();
      ictx.moveTo(0, y);
      ictx.lineTo(W, y);
      ictx.stroke();
    }

    for (let i = 0; i < 3; i++) {
      const b = boards[i] || { title: 'MORE SOON', value: null };
      const main = i === 0;
      const bx = 14 + i * 214;
      const by = 84;
      const bw = 200;
      const bh = 82;

      ictx.fillStyle = '#1F2C36';
      ictx.beginPath();
      ictx.rect(bx - 4, by - 4, bw + 8, bh + 8);
      ictx.fill();

      ictx.fillStyle = '#FBF8F1';
      ictx.fillRect(bx, by, bw, bh);

      ictx.fillStyle = '#2C3A44';
      ictx.fillRect(bx, by, bw, 24);

      ictx.fillStyle = '#FFF6E2';
      ictx.font = '800 12px ui-rounded, system-ui, sans-serif';
      ictx.textAlign = 'center';
      ictx.textBaseline = 'middle';
      ictx.fillText(b.title, bx + bw / 2, by + 12.5);

      ictx.fillStyle = main ? '#C8322A' : '#5B5B63';
      ictx.font = '900 24px ui-rounded, system-ui, sans-serif';
      ictx.fillText(b.value === null ? '—' : '$' + b.value.toFixed(2), bx + bw / 2, by + 48);

      ictx.fillStyle = '#E7E0D1';
      ictx.fillRect(bx + 34, by + 66, bw - 68, 6);
      if (main) {
        ictx.fillStyle = '#F0BE4E';
        ictx.fillRect(bx + 34, by + 66, (bw - 68) * 0.6, 6);
      }
    }

    ictx.fillStyle = '#FCFAF4';
    ictx.fillRect(0, H - 62, W, 62);
    ictx.fillStyle = '#D2352A';
    ictx.fillRect(0, H - 62, W, 17);
    ictx.fillStyle = '#F4B3AC';
    ictx.fillRect(0, H - 62, W, 3);

    drawRegister(ictx, 150, H - 58);
    drawRegister(ictx, 330, H - 58);

    ictx.fillStyle = '#E8E2D6';
    U.roundRect(ictx, W - 118, H - 138, 52, 78, 10);
    ictx.fill();
    ictx.fillStyle = '#C9C2B4';
    U.roundRect(ictx, W - 112, H - 132, 40, 30, 7);
    ictx.fill();
    ictx.fillStyle = '#F0BE4E';
    U.roundRect(ictx, W - 110, H - 126, 36, 18, 6);
    ictx.fill();

    drawPerson(ictx, 62, H - 66, '#E08A4A', '#F1C6A0', '#4A3527');
    drawPerson(ictx, 262, H - 68, '#D2352A', '#E6B48A', '#2F2620');
    drawPerson(ictx, 560, H - 66, '#6E90C9', '#F3C7A0', '#3E2A20');

    if (!open) {
      ictx.fillStyle = 'rgba(40, 30, 20, 0.45)';
      ictx.fillRect(0, 0, W, H);
      ictx.fillStyle = '#FFF6E2';
      ictx.font = '900 30px ui-rounded, system-ui, sans-serif';
      ictx.textAlign = 'center';
      ictx.textBaseline = 'middle';
      ictx.fillText('CLOSED', W / 2, H / 2);
    }
  }

  function drawRegister(c, x, y) {
    c.fillStyle = '#2F3A44';
    U.roundRect(c, x - 16, y - 26, 32, 22, 4);
    c.fill();
    c.fillStyle = '#8CDF9A';
    c.fillRect(x - 11, y - 22, 22, 8);
    c.fillStyle = '#3B4650';
    U.roundRect(c, x - 20, y - 6, 40, 8, 4);
    c.fill();
  }

  function drawPerson(c, x, y, shirt, skin, hair) {
    c.fillStyle = 'rgba(80, 55, 35, 0.16)';
    c.beginPath();
    c.ellipse(x, y + 34, 20, 8, 0, 0, Math.PI * 2);
    c.fill();

    c.fillStyle = shirt;
    U.roundRect(c, x - 17, y - 6, 34, 40, 12);
    c.fill();

    c.fillStyle = skin;
    c.beginPath();
    c.arc(x, y - 22, 15, 0, Math.PI * 2);
    c.fill();

    c.fillStyle = hair;
    c.beginPath();
    c.arc(x, y - 25, 15, Math.PI * 0.98, Math.PI * 2.02);
    c.fill();
  }
})();
