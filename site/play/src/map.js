window.FF = window.FF || {};

FF.map = (function () {
  'use strict';

  const W = 40, H = 40;

  // The town. `rep` is the reputation that opens a district, `traffic` how much
  // of the town's foot traffic walks its pavements, `rent` what a plot there
  // costs each night and `crowd` who hangs about.
  const DISTRICTS = [
    { id: 'riverside', name: 'Riverside Corner', rep: 0, traffic: 1, rent: 6, crowd: 'Neighbours', rects: [[0, 31, 9, 39]] },
    { id: 'suburb', name: 'Maple Suburb', rep: 28, traffic: 1.15, rent: 12, crowd: 'Families', rects: [[0, 11, 18, 19]] },
    { id: 'beach', name: 'Sunny Promenade', rep: 38, traffic: 1.3, rent: 18, crowd: 'Beachgoers', rects: [[0, 8, 39, 10]] },
    { id: 'plaza', name: 'Market Plaza', rep: 48, traffic: 1.5, rent: 30, crowd: 'Shoppers', rects: [[19, 11, 29, 19]] },
    { id: 'eastend', name: 'East End', rep: 58, traffic: 1.25, rent: 22, crowd: 'Students', rects: [[10, 31, 39, 39]] },
    { id: 'nightlife', name: 'Neon Strip', rep: 68, traffic: 1.6, rent: 40, crowd: 'Night owls', rects: [[0, 20, 29, 30]] },
    { id: 'downtown', name: 'Downtown', rep: 80, traffic: 1.85, rent: 55, crowd: 'Office workers', rects: [[30, 11, 39, 30]] }
  ];

  const WALKABLE = { road: 1, pave: 1, prom: 1, sand: 1, plaza: 1 };

  function inRect(r, x, y) {
    return x >= r[0] && y >= r[1] && x <= r[2] && y <= r[3];
  }

  // every map gets its own copy, so a new game locks the town again
  function makeDistricts() {
    const out = [];
    for (let i = 0; i < DISTRICTS.length; i++) {
      const d = DISTRICTS[i];
      out.push({
        id: d.id,
        name: d.name,
        rep: d.rep,
        traffic: d.traffic,
        rent: d.rent,
        crowd: d.crowd,
        rects: d.rects,
        unlocked: d.rep <= 0
      });
    }
    return out;
  }

  function districtOf(map, x, y) {
    x = Math.floor(x); y = Math.floor(y);
    if (x < 0 || y < 0 || x >= W || y >= H) return null;
    const id = map.tiles[y * W + x].d;
    const list = map.districts || DISTRICTS;
    for (let i = 0; i < list.length; i++) {
      if (list[i].id === id) return list[i];
    }
    return null;
  }

  function districtName(map, x, y) {
    const d = districtOf(map, x, y);
    return d ? d.name : 'Town';
  }

  function isUnlocked(map, x, y) {
    const d = districtOf(map, x, y);
    return !!(d && d.unlocked);
  }

  function tileAt(map, x, y) {
    x = Math.floor(x); y = Math.floor(y);
    if (x < 0 || y < 0 || x >= W || y >= H) return null;
    return map.tiles[y * W + x];
  }

  function walkable(map, x, y) {
    x = Math.floor(x); y = Math.floor(y);
    if (x < 0 || y < 0 || x >= W || y >= H) return false;
    return !!WALKABLE[map.tiles[y * W + x].t];
  }

  function trafficAt(map, x, y) {
    const d = districtOf(map, x, y);
    return d ? d.traffic : 1;
  }

  function unlockedCount(map) {
    let n = 0;
    const list = map.districts || [];
    for (let i = 0; i < list.length; i++) if (list[i].unlocked) n++;
    return n;
  }

  function unlockedIds(map) {
    const out = [];
    const list = map.districts || [];
    for (let i = 0; i < list.length; i++) {
      if (list[i].unlocked) out.push(list[i].id);
    }
    return out;
  }

  // open every district the reputation has earned; returns the new ones
  function syncUnlocked(map, rep) {
    const fresh = [];
    if (!isFinite(rep)) return fresh;
    const list = map.districts || [];
    for (let i = 0; i < list.length; i++) {
      const d = list[i];
      if (d.unlocked || rep < d.rep) continue;
      d.unlocked = true;
      fresh.push(d);
    }
    fresh.sort(function (a, b) { return a.rep - b.rep; });
    return fresh;
  }

  function applyUnlocked(map, ids, rep) {
    const list = map.districts || [];
    const saved = Array.isArray(ids) ? ids : [];
    for (let i = 0; i < list.length; i++) {
      const d = list[i];
      if (d.rep <= 0 || saved.indexOf(d.id) >= 0) d.unlocked = true;
    }
    syncUnlocked(map, rep);
  }

  // the next district a reputation milestone will open
  function nextDistrict(map) {
    let best = null;
    const list = map.districts || [];
    for (let i = 0; i < list.length; i++) {
      const d = list[i];
      if (d.unlocked) continue;
      if (!best || d.rep < best.rep) best = d;
    }
    return best;
  }

  function create() {
    const tiles = new Array(W * H);
    for (let i = 0; i < tiles.length; i++) tiles[i] = { t: 'grass', d: '', plot: null };

    const map = {
      W: W,
      H: H,
      tiles: tiles,
      buildings: [],
      plots: [],
      decor: [],
      spawns: [],
      districts: makeDistricts()
    };

    function idx(x, y) { return y * W + x; }
    function inside(x, y) { return x >= 0 && y >= 0 && x < W && y < H; }
    function set(x, y, t) { if (inside(x, y)) tiles[idx(x, y)].t = t; }

    function fill(x, y, w, h, t) {
      for (let yy = y; yy < y + h; yy++) {
        for (let xx = x; xx < x + w; xx++) set(xx, yy, t);
      }
    }

    function addBuilding(x, y, w, h, style) {
      for (let yy = y; yy < y + h; yy++) {
        for (let xx = x; xx < x + w; xx++) {
          if (inside(xx, yy)) tiles[idx(xx, yy)].t = 'building';
        }
      }
      map.buildings.push({ x: x, y: y, w: w, h: h, style: style });
    }

    function addPlot(x, y) {
      if (!inside(x, y)) return;
      const tile = tiles[idx(x, y)];
      if (tile.t !== 'grass') return;
      tile.t = 'plot';
      tile.plot = { shopId: null };
      map.plots.push({ x: x, y: y });
    }

    function addPark(x, y, w, h) { fill(x, y, w, h, 'park'); }
    function deco(type, x, y) { map.decor.push({ type: type, x: x, y: y }); }

    // ---- Coast: sea, sand, boardwalk promenade
    fill(0, 0, W, 3, 'water');
    fill(0, 3, W, 2, 'sand');
    fill(0, 5, W, 3, 'prom');

    // ---- Streets
    fill(0, 9, W, 2, 'road');
    fill(0, 20, W, 2, 'road');
    fill(0, 31, W, 2, 'road');
    fill(7, 9, 2, 31, 'road');
    fill(19, 9, 2, 31, 'road');
    fill(30, 9, 2, 31, 'road');

    // ---- Pavements ring every street
    for (let y = 0; y < H; y++) {
      for (let x = 0; x < W; x++) {
        if (tiles[idx(x, y)].t !== 'road') continue;
        const nbrs = [[1, 0], [-1, 0], [0, 1], [0, -1]];
        for (let n = 0; n < nbrs.length; n++) {
          const nx = x + nbrs[n][0], ny = y + nbrs[n][1];
          if (!inside(nx, ny)) continue;
          const nt = tiles[idx(nx, ny)].t;
          if (nt === 'grass' || nt === 'sand' || nt === 'prom') tiles[idx(nx, ny)].t = 'pave';
        }
      }
    }

    // ---- The starting corner: small park, plots, a bench and a lamp
    addPark(0, 36, 3, 4);
    deco('tree', 0.5, 36.5);
    deco('tree', 2.2, 38.4);
    deco('bench', 1.6, 39.4);
    deco('lamp', 4.5, 33.5);

    addPlot(1, 34);
    addPlot(2, 34);
    addPlot(3, 34);
    addPlot(5, 35);
    addPlot(5, 37);

    // ---- The rest of the town
    function fillBlock(x0, y0, x1, y1, kind) {
      const w = x1 - x0 + 1;
      const h = y1 - y0 + 1;
      const ix0 = x0 + 1, iy0 = y0 + 1, ix1 = x1 - 1, iy1 = y1 - 1;
      const iw = ix1 - ix0 + 1, ih = iy1 - iy0 + 1;
      const midX = x0 + Math.floor((w - 1) / 2);

      if (kind === 'homes') {
        if (iw >= 6 && ih >= 5) {
          addBuilding(ix0, iy0, 2, 2, 'house');
          addBuilding(ix1 - 1, iy0, 2, 2, 'house');
          addBuilding(ix0, iy1 - 1, 2, 2, 'house');
          addBuilding(ix1 - 1, iy1 - 1, 2, 2, 'house');
          fill(ix0 + 2, iy0 + 2, 2, 1, 'park');
          deco('tree', ix0 + 2.6, iy0 + 2.5);
        } else if (iw >= 2 && ih >= 2) {
          addBuilding(ix0, iy0, 2, 2, 'house');
          addBuilding(ix1 - 1, iy1 - 1, 2, 2, 'house');
        }
      } else if (kind === 'plaza') {
        fill(ix0, iy0, iw, ih, 'plaza');
        deco('fountain', (ix0 + ix1) / 2 + 0.5, (iy0 + iy1) / 2 + 0.5);
      } else if (kind === 'park') {
        fill(ix0, iy0, iw, ih, 'park');
        deco('tree', ix0 + 1.2, iy0 + 1.3);
        deco('tree', ix0 + 3.1, iy0 + 2.6);
        deco('bench', ix0 + 2.0, iy0 + 3.6);
      } else if (kind === 'offices') {
        addBuilding(ix0, iy0, 3, 2, 'office');
        addBuilding(ix1 - 1, iy0 + 1, 2, 3, 'office');
        addBuilding(ix0, iy1 - 1, 3, 2, 'cafe');
      }

      const spots = [[x0, y0], [x1, y0], [midX, y0], [x0, y1], [x1, y1], [midX, y1]];
      for (let i = 0; i < spots.length; i++) addPlot(spots[i][0], spots[i][1]);
    }

    const blocks = [
      [0, 12, 5, 18, 'homes'],
      [10, 12, 17, 18, 'homes'],
      [22, 12, 28, 18, 'plaza'],
      [33, 12, 39, 18, 'offices'],
      [0, 23, 5, 29, 'homes'],
      [10, 23, 17, 29, 'homes'],
      [22, 23, 28, 29, 'offices'],
      [33, 23, 39, 29, 'offices'],
      [10, 34, 17, 39, 'homes'],
      [22, 34, 28, 39, 'park'],
      [33, 34, 39, 39, 'offices']
    ];

    for (let i = 0; i < blocks.length; i++) {
      fillBlock(blocks[i][0], blocks[i][1], blocks[i][2], blocks[i][3], blocks[i][4]);
    }

    // ---- Street lamps along the promenade and the plaza
    for (let x = 2; x < W; x += 9) deco('lamp', x + 0.5, 8.4);
    deco('lamp', 24.5, 13.5);
    deco('lamp', 26.5, 17.5);

    // ---- District tags
    for (let y = 0; y < H; y++) {
      for (let x = 0; x < W; x++) {
        let id = '';
        for (let i = 0; i < map.districts.length; i++) {
          const d = map.districts[i];
          for (let j = 0; j < d.rects.length; j++) {
            if (inRect(d.rects[j], x, y)) { id = d.id; break; }
          }
          if (id) break;
        }
        tiles[idx(x, y)].d = id;
      }
    }

    // ---- Where people come in from, one pair of pavements per district
    map.spawns = [
      { x: 0, y: 31, d: 'riverside' },
      { x: 2, y: 32, d: 'riverside' },
      { x: 7, y: 39, d: 'riverside' },
      { x: 0, y: 9, d: 'beach' },
      { x: 39, y: 10, d: 'beach' },
      { x: 7, y: 13, d: 'suburb' },
      { x: 8, y: 16, d: 'suburb' },
      { x: 19, y: 14, d: 'plaza' },
      { x: 20, y: 17, d: 'plaza' },
      { x: 30, y: 15, d: 'downtown' },
      { x: 31, y: 25, d: 'downtown' },
      { x: 3, y: 20, d: 'nightlife' },
      { x: 15, y: 21, d: 'nightlife' },
      { x: 34, y: 31, d: 'eastend' },
      { x: 20, y: 32, d: 'eastend' }
    ];

    return map;
  }

  return {
    W: W,
    H: H,
    DISTRICTS: DISTRICTS,
    create: create,
    tileAt: tileAt,
    walkable: walkable,
    districtOf: districtOf,
    districtName: districtName,
    isUnlocked: isUnlocked,
    trafficAt: trafficAt,
    unlockedCount: unlockedCount,
    unlockedIds: unlockedIds,
    syncUnlocked: syncUnlocked,
    applyUnlocked: applyUnlocked,
    nextDistrict: nextDistrict
  };
})();
