window.FF = window.FF || {};

FF.shops = (function () {
  'use strict';

  const U = FF.util;
  const MAP = FF.map;

  // the five outlets, each gated by reputation and bigger than the one before
  const TYPES = {
    stand: {
      id: 'stand',
      name: 'Burger Stand',
      cost: 850,
      seats: 4,
      queue: 6,
      prep: 1.9,
      baseAppeal: 1.0,
      staffMax: 2,
      rentMul: 1,
      rep: 0,
    },
    diner: {
      id: 'diner',
      name: 'Corner Diner',
      cost: 1800,
      seats: 9,
      queue: 9,
      prep: 1.7,
      baseAppeal: 1.45,
      staffMax: 3,
      rentMul: 1.6,
      rep: 32,
    },
    drivethru: {
      id: 'drivethru',
      name: 'Drive-Thru',
      cost: 3600,
      seats: 6,
      queue: 12,
      prep: 1.5,
      baseAppeal: 1.8,
      staffMax: 3,
      rentMul: 2,
      rep: 46,
    },
    foodcourt: {
      id: 'foodcourt',
      name: 'Food Court Unit',
      cost: 6400,
      seats: 14,
      queue: 15,
      prep: 1.4,
      baseAppeal: 2.1,
      staffMax: 4,
      rentMul: 2.5,
      rep: 60,
    },
    flagship: {
      id: 'flagship',
      name: 'Flagship Restaurant',
      cost: 12000,
      seats: 26,
      queue: 20,
      prep: 1.2,
      baseAppeal: 2.7,
      staffMax: 4,
      rentMul: 3.2,
      rep: 80,
    }
  };

  const TYPE_ORDER = ['stand', 'diner', 'drivethru', 'foodcourt', 'flagship'];

  function typeOf(shop) {
    return TYPES[shop.type] || TYPES.stand;
  }

  function typeUnlocked(typeId, rep) {
    const t = TYPES[typeId];
    return !!t && rep >= t.rep;
  }

  function staffCap(shop) {
    return typeOf(shop).staffMax || 2;
  }

  // what a plot asks in rent: the district's rate times the outlet's size
  function rentAt(map, x, y, typeId) {
    const type = TYPES[typeId] || TYPES.stand;
    const d = MAP.districtOf(map, x, y);
    const base = d ? d.rent : 10;
    return Math.round(base * type.rentMul);
  }

  // ------------------------------------------------------------ the menu

  // every item a shop can put on its board; rep is the reputation that unlocks it
  const MENU = [
    { id: 'burger', name: 'Burger', short: 'BURGERS', cost: 1.20, price: 4.50, rep: 0, appeal: 1.0, main: true },
    { id: 'fries', name: 'Fries', short: 'FRIES', cost: 0.45, price: 1.80, rep: 20, appeal: 0.55, side: true },
    { id: 'salad', name: 'Salad', short: 'SALADS', cost: 0.95, price: 3.40, rep: 30, appeal: 0.45, side: true },
    { id: 'coffee', name: 'Coffee', short: 'COFFEE', cost: 0.35, price: 1.60, rep: 38, appeal: 0.4, drink: true },
    { id: 'shake', name: 'Shake', short: 'SHAKES', cost: 0.80, price: 2.60, rep: 46, appeal: 0.6, drink: true },
    { id: 'chicken', name: 'Chicken', short: 'CHICKEN', cost: 1.70, price: 5.20, rep: 55, appeal: 0.85, main: true },
    { id: 'icecream', name: 'Ice cream', short: 'ICECREAM', cost: 0.60, price: 2.20, rep: 64, appeal: 0.5, drink: true }
  ];

  const MENU_BY_ID = {};
  for (let i = 0; i < MENU.length; i++) MENU_BY_ID[MENU[i].id] = MENU[i];

  const ITEM_MIN = 0.5;
  const ITEM_MAX = 20;
  const ITEM_STEP = 0.25;
  const SIDE_CHANCE = 0.42;
  const DRINK_CHANCE = 0.38;

  const COOK_COST = 140;
  const CASHIER_COST = 110;
  const COOK_WAGE = 8;
  const CASHIER_WAGE = 6;
  const GRILL_COSTS = [320, 620];
  const POWERS = {
    traffic: { name: 'Ad blitz', cost: 150, dur: 45 },
    tips: { name: 'Double tips', cost: 180, dur: 60 },
    rails: { name: 'Queue rails', cost: 140, dur: 60 }
  };

  let railsBonus = 0;

  const PRICE_MIN = 1.5;
  const PRICE_MAX = 12;
  const PRICE_STEP = 0.25;
  const DEFAULT_PRICE = 4.5;

  function defaultMenu() {
    const menu = {};
    for (let i = 0; i < MENU.length; i++) {
      menu[MENU[i].id] = { on: MENU[i].id === 'burger' || MENU[i].id === 'fries', price: MENU[i].price };
    }
    return menu;
  }

  function restoreMenu(saved, price) {
    const menu = defaultMenu();
    if (isFinite(price) && price > 0) {
      menu.burger.price = U.clamp(Number(price), ITEM_MIN, ITEM_MAX);
    }
    if (saved) {
      for (let i = 0; i < MENU.length; i++) {
        const slot = saved[MENU[i].id];
        if (!slot) continue;
        const p = Number(slot.price);
        if (isFinite(p) && p > 0) menu[MENU[i].id].price = U.clamp(p, ITEM_MIN, ITEM_MAX);
        if (MENU[i].id !== 'burger') menu[MENU[i].id].on = !!slot.on;
      }
    }
    return menu;
  }

  function ensureMenu(shop) {
    if (!shop.menu) shop.menu = defaultMenu();
    for (let i = 0; i < MENU.length; i++) {
      const id = MENU[i].id;
      const slot = shop.menu[id];
      if (!slot) {
        shop.menu[id] = { on: id === 'burger' || id === 'fries', price: MENU[i].price };
        continue;
      }
      const p = Number(slot.price);
      slot.price = isFinite(p) && p > 0 ? U.clamp(p, ITEM_MIN, ITEM_MAX) : MENU[i].price;
      slot.on = id === 'burger' ? true : !!slot.on;
    }
    shop.price = shop.menu.burger.price;
    return shop.menu;
  }

  function itemPrice(shop, id) {
    const menu = shop.menu || ensureMenu(shop);
    return menu[id] ? menu[id].price : 0;
  }

  function itemOn(shop, id) {
    const menu = shop.menu || ensureMenu(shop);
    return !!(menu[id] && menu[id].on);
  }

  function itemUnlocked(id, rep) {
    const item = MENU_BY_ID[id];
    return !!item && rep >= item.rep;
  }

  function itemName(id) {
    return MENU_BY_ID[id] ? MENU_BY_ID[id].name : id;
  }

  // what the shop really sells: unlocked and switched on
  function itemsOn(shop, rep) {
    const r = rep === undefined ? 100 : rep;
    const out = [];
    for (let i = 0; i < MENU.length; i++) {
      const item = MENU[i];
      if (r < item.rep) continue;
      if (item.id !== 'burger' && !itemOn(shop, item.id)) continue;
      out.push(item);
    }
    return out;
  }

  function pickItem(list) {
    let total = 0;
    for (let i = 0; i < list.length; i++) total += list[i].appeal;
    let r = Math.random() * total;
    for (let i = 0; i < list.length; i++) {
      r -= list[i].appeal;
      if (r <= 0) return list[i];
    }
    return list[list.length - 1];
  }

  // one customer's order: a main, maybe a side, maybe a drink
  function sale(shop, rep) {
    const items = itemsOn(shop, rep);
    const mains = [], sides = [], drinks = [];
    for (let i = 0; i < items.length; i++) {
      const item = items[i];
      if (item.main) mains.push(item);
      else if (item.side) sides.push(item);
      else drinks.push(item);
    }

    const order = [];
    if (mains.length) order.push(pickItem(mains));
    if (sides.length && Math.random() < SIDE_CHANCE) order.push(pickItem(sides));
    if (drinks.length && Math.random() < DRINK_CHANCE) order.push(pickItem(drinks));

    let ticket = 0;
    let cost = 0;
    for (let i = 0; i < order.length; i++) {
      ticket += itemPrice(shop, order[i].id);
      cost += order[i].cost;
    }

    return {
      ticket: Math.round(ticket * 100) / 100,
      cost: Math.round(cost * 100) / 100,
      items: order
    };
  }

  // what an average order is worth, for the panel
  function avgTicket(shop, rep) {
    const items = itemsOn(shop, rep);
    let mains = 0, mainSum = 0, sides = 0, sideSum = 0, drinks = 0, drinkSum = 0;
    for (let i = 0; i < items.length; i++) {
      const item = items[i];
      const p = itemPrice(shop, item.id) * item.appeal;
      if (item.main) { mains += item.appeal; mainSum += p; }
      else if (item.side) { sides += item.appeal; sideSum += p; }
      else { drinks += item.appeal; drinkSum += p; }
    }
    let t = mains ? mainSum / mains : 0;
    if (sides) t += SIDE_CHANCE * (sideSum / sides);
    if (drinks) t += DRINK_CHANCE * (drinkSum / drinks);
    return t;
  }

  // the boards painted behind the counter, at most three
  function boardItems(shop, rep) {
    const items = itemsOn(shop, rep);
    const out = [];
    for (let i = 0; i < items.length && out.length < 3; i++) {
      out.push({ title: items[i].short, value: itemPrice(shop, items[i].id) });
    }
    return out;
  }

  function setItemPrice(shop, id, price) {
    const menu = shop.menu || ensureMenu(shop);
    if (!menu[id]) return;
    menu[id].price = U.clamp(Math.round(price * 100) / 100, ITEM_MIN, ITEM_MAX);
    if (id === 'burger') shop.price = menu[id].price;
  }

  function toggleItem(shop, id) {
    const menu = shop.menu || ensureMenu(shop);
    if (!menu[id] || id === 'burger') return false;
    menu[id].on = !menu[id].on;
    return menu[id].on;
  }

  // ------------------------------------------------------- shops and rents

  function create(state, map, x, y, typeId) {
    const type = TYPES[typeId];
    if (!type) return null;

    const tile = MAP.tileAt(map, x, y);
    if (!tile || tile.t !== 'plot' || !tile.plot || tile.plot.shopId) return null;
    if (!MAP.isUnlocked(map, x, y)) return null;
    if (!FF.economy.spend(state, type.cost)) return false;

    const shop = {
      id: state.nextShopId++,
      type: typeId,
      x: x,
      y: y,
      price: DEFAULT_PRICE,
      menu: defaultMenu(),
      open: true,
      takings: 0,
      served: 0,
      servedToday: 0,
      takingsToday: 0,
      queue: [],
      service: null,
      door: findDoor(map, x, y),
      cooks: 0,
      cashiers: 0,
      grill: 0,
      rent: rentAt(map, x, y, typeId),
      appeal: 1
    };

    ensureMenu(shop);
    shop.appeal = appeal(shop, state.rep);
    tile.plot.shopId = shop.id;
    state.shops.push(shop);
    return shop;
  }

  function findDoor(map, x, y) {
    const order = [[0, 1], [1, 0], [-1, 0], [0, -1]];
    for (let i = 0; i < order.length; i++) {
      const dx = order[i][0], dy = order[i][1];
      if (MAP.walkable(map, x + dx, y + dy) && MAP.isUnlocked(map, x + dx, y + dy)) {
        return { dx: dx, dy: dy };
      }
    }
    return { dx: 0, dy: 1 };
  }

  function doorTile(shop) {
    return { x: shop.x + shop.door.dx, y: shop.y + shop.door.dy };
  }

  function queuePos(shop, i) {
    const dx = shop.door.dx, dy = shop.door.dy;
    const tx = -dy, ty = dx;
    const bx = shop.x + 0.5 + dx * 0.52;
    const by = shop.y + 0.5 + dy * 0.52;
    return { x: bx + tx * 0.32 * i, y: by + ty * 0.32 * i };
  }

  // a shop is worth a walk for its board: how much it sells, how good, how priced
  function appeal(shop, rep) {
    const type = TYPES[shop.type];
    const items = itemsOn(shop, rep);
    if (!items.length) return 0.12;

    let priceScore = 0;
    let pull = 0;
    for (let i = 0; i < items.length; i++) {
      const item = items[i];
      priceScore += U.clamp(1.9 - (itemPrice(shop, item.id) - item.price) * 0.34, 0.1, 2.2);
      pull += item.appeal;
    }
    priceScore /= items.length;

    const breadth = 0.75 + 0.12 * (items.length - 1);
    const quality = 0.9 + 0.1 * pull;
    return U.clamp(breadth * priceScore * quality * (type ? type.baseAppeal : 1), 0.12, 2.8);
  }

  function maxQueue(shop) {
    const type = TYPES[shop.type];
    const base = type ? type.queue : 4;
    return base + (shop.cashiers > 1 ? 2 : 0) + railsBonus;
  }

  function prepTime(shop) {
    const type = TYPES[shop.type];
    const base = type ? type.prep : 1.9;
    const staff = 0.72 + 0.48 * (shop.cooks || 0) + 0.28 * (shop.cashiers || 0);
    const grill = 1 - 0.12 * (shop.grill || 0);
    return Math.max(0.35, (base / staff) * grill);
  }

  function canServe(shop) {
    if (shop.visiting) return true;
    return (shop.cooks || 0) > 0 && (shop.cashiers || 0) > 0;
  }

  function wages(shop) {
    return (shop.cooks || 0) * COOK_WAGE + (shop.cashiers || 0) * CASHIER_WAGE;
  }

  function hire(state, shop, role) {
    const key = role === 'cook' ? 'cooks' : 'cashiers';
    if ((shop[key] || 0) >= staffCap(shop)) return 'max';
    const cost = role === 'cook' ? COOK_COST : CASHIER_COST;
    if (!FF.economy.spend(state, cost)) return 'cash';
    shop[key] = (shop[key] || 0) + 1;
    return 'ok';
  }

  function fire(shop, role) {
    const key = role === 'cook' ? 'cooks' : 'cashiers';
    if ((shop[key] || 0) <= 0) return 'none';
    shop[key] -= 1;
    return 'ok';
  }

  function upgrade(state, shop) {
    if ((shop.grill || 0) >= GRILL_COSTS.length) return 'max';
    if (!FF.economy.spend(state, GRILL_COSTS[shop.grill])) return 'cash';
    shop.grill += 1;
    return 'ok';
  }

  function setRails(on) {
    railsBonus = on ? 3 : 0;
  }

  function setPrice(state, shop, price) {
    setItemPrice(shop, 'burger', price);
    shop.appeal = appeal(shop, state.rep);
  }

  function toggleOpen(state, shop) {
    shop.open = !shop.open;
    if (!shop.open) shop.service = null;
  }

  function update(state, map, dt, customers) {
    for (let i = 0; i < state.shops.length; i++) {
      const shop = state.shops[i];
      if (shop.visiting) continue;

      shop.appeal = appeal(shop, state.rep);

      if (!shop.open) {
        while (shop.queue.length) customers.release(shop.queue.pop(), state, map, 'angry');
        shop.service = null;
        continue;
      }

      if (!canServe(shop)) {
        shop.service = null;
        continue;
      }

      if (shop.service) {
        shop.service.t += dt;
        if (shop.service.t >= shop.service.total) {
          complete(state, map, shop, customers);
        }
      } else if (shop.queue.length) {
        shop.service = {
          customer: shop.queue[0],
          t: 0,
          total: prepTime(shop)
        };
      }
    }
  }

  function complete(state, map, shop, customers) {
    const customer = shop.queue.shift();
    shop.service = null;

    if (!customer) return;

    customer.state = 'leaving';
    customer.beingServed = false;

    const order = sale(shop, state.rep);
    FF.economy.sale(state, order.ticket, order.cost);
    shop.takings += order.ticket;
    shop.served += 1;
    shop.servedToday += 1;
    shop.takingsToday = (shop.takingsToday || 0) + order.ticket;
    state.stats.served += 1;
    FF.economy.addRep(state, FF.economy.repGain(state.rep));
    FF.audio.cash();

    state.effects.push({
      kind: 'cash',
      x: shop.x + 0.5 + shop.door.dx * 0.4,
      y: shop.y + 0.5 + shop.door.dy * 0.4,
      text: '+' + U.money(order.ticket),
      t: 0,
      life: 1.3
    });

    customers.release(customer, state, map, 'happy');
  }

  function restore(state, map, data) {
    const tile = MAP.tileAt(map, data.x, data.y);
    if (!tile || tile.t !== 'plot' || !tile.plot || tile.plot.shopId) return null;
    if (!MAP.isUnlocked(map, data.x, data.y)) return null;

    const typeId = TYPES[data.type] ? data.type : 'stand';
    const cap = TYPES[typeId].staffMax || 2;

    const shop = {
      id: data.id,
      type: typeId,
      x: data.x,
      y: data.y,
      price: U.clamp(Number(data.price) || DEFAULT_PRICE, ITEM_MIN, ITEM_MAX),
      menu: restoreMenu(data.menu, data.price),
      open: data.open !== false,
      takings: Number(data.takings) || 0,
      served: Number(data.served) || 0,
      servedToday: 0,
      takingsToday: Number(data.takingsToday) || 0,
      queue: [],
      service: null,
      door: findDoor(map, data.x, data.y),
      cooks: Math.min(cap, Number(data.cooks) || 0),
      cashiers: Math.min(cap, Number(data.cashiers) || 0),
      grill: Math.min(GRILL_COSTS.length, Number(data.grill) || 0),
      rent: rentAt(map, data.x, data.y, typeId),
      appeal: 1
    };

    ensureMenu(shop);
    shop.appeal = appeal(shop, state.rep);
    tile.plot.shopId = shop.id;
    state.shops.push(shop);
    if (shop.id >= state.nextShopId) state.nextShopId = shop.id + 1;
    return shop;
  }

  function shopAt(state, x, y) {
    for (let i = 0; i < state.shops.length; i++) {
      const s = state.shops[i];
      if (s.x === x && s.y === y) return s;
    }
    return null;
  }

  function shopById(state, id) {
    for (let i = 0; i < state.shops.length; i++) {
      if (state.shops[i].id === id) return state.shops[i];
    }
    return null;
  }

  function totalTakingsToday(state) {
    let sum = 0;
    for (let i = 0; i < state.shops.length; i++) sum += state.shops[i].takings;
    return sum;
  }

  return {
    TYPES: TYPES,
    TYPE_ORDER: TYPE_ORDER,
    typeOf: typeOf,
    typeUnlocked: typeUnlocked,
    staffCap: staffCap,
    rentAt: rentAt,
    MENU: MENU,
    ITEM_MIN: ITEM_MIN,
    ITEM_MAX: ITEM_MAX,
    ITEM_STEP: ITEM_STEP,
    SIDE_CHANCE: SIDE_CHANCE,
    DRINK_CHANCE: DRINK_CHANCE,
    PRICE_MIN: PRICE_MIN,
    PRICE_MAX: PRICE_MAX,
    PRICE_STEP: PRICE_STEP,
    DEFAULT_PRICE: DEFAULT_PRICE,
    COOK_COST: COOK_COST,
    CASHIER_COST: CASHIER_COST,
    COOK_WAGE: COOK_WAGE,
    CASHIER_WAGE: CASHIER_WAGE,
    GRILL_COSTS: GRILL_COSTS,
    POWERS: POWERS,
    defaultMenu: defaultMenu,
    ensureMenu: ensureMenu,
    itemPrice: itemPrice,
    itemOn: itemOn,
    itemUnlocked: itemUnlocked,
    itemName: itemName,
    itemsOn: itemsOn,
    avgTicket: avgTicket,
    boardItems: boardItems,
    setItemPrice: setItemPrice,
    toggleItem: toggleItem,
    sale: sale,
    create: create,
    restore: restore,
    hire: hire,
    fire: fire,
    upgrade: upgrade,
    wages: wages,
    canServe: canServe,
    setRails: setRails,
    appeal: appeal,
    maxQueue: maxQueue,
    prepTime: prepTime,
    setPrice: setPrice,
    toggleOpen: toggleOpen,
    update: update,
    complete: complete,
    shopAt: shopAt,
    shopById: shopById,
    doorTile: doorTile,
    queuePos: queuePos,
    totalTakingsToday: totalTakingsToday
  };
})();
