window.FF = window.FF || {};

FF.ui = (function () {
  'use strict';

  const U = FF.util;

  let on = {};
  let els = {};
  let interiorKey = '';
  let menuCache = '';
  let toastTimer = null;
  let toastShown = false;
  const toastQueue = [];

  function $(id) { return document.getElementById(id); }

  function init(callbacks) {
    on = callbacks;

    els = {
      cash: $('cashValue'),
      today: $('todayValue'),
      day: $('dayValue'),
      rep: $('repValue'),
      repFill: $('repFill'),
      repNext: $('repNext'),
      speeds: $('speeds'),
      sound: $('soundBtn'),
      newBtn: $('newBtn'),
      tut: $('tutorial'),
      tutText: $('tutText'),
      tutDots: $('tutDots'),
      tutClose: $('tutClose'),
      build: $('buildMenu'),
      shop: $('shopPanel'),
      toast: $('toast'),
      spName: $('spName'),
      spWhere: $('spWhere'),
      spTakings: $('spTakings'),
      spServed: $('spServed'),
      spQueue: $('spQueue'),
      spToggle: $('spToggle'),
      spClose: $('spClose'),
      spMenuList: $('spMenuList'),
      spMenuAvg: $('spMenuAvg'),
      spInterior: $('spInterior'),
      spVisit: $('spVisit'),
      spCook: $('spCook'),
      spCash: $('spCash'),
      spCookMinus: $('spCookMinus'),
      spCookPlus: $('spCookPlus'),
      spCashMinus: $('spCashMinus'),
      spCashPlus: $('spCashPlus'),
      spGrill: $('spGrill'),
      spWages: $('spWages'),
      spRent: $('spRent'),
      spWarn: $('spWarn'),
      spUpgrade: $('spUpgrade'),
      pwTraffic: $('pwTraffic'),
      pwTips: $('pwTips'),
      pwRails: $('pwRails'),
      visitHud: $('visitHud'),
      visitName: $('visitName'),
      visitTakings: $('visitTakings'),
      visitServed: $('visitServed'),
      visitReady: $('visitReady'),
      visitCombo: $('visitCombo'),
      visitExit: $('visitExit'),
      visitHint: $('visitHint'),
      start: $('startScreen'),
      startPlay: $('startPlay'),
      startShop: $('startShop'),
      startStats: $('startStats'),
      hud: $('hud'),
      hint: $('hint')
    };

    const hasSave = callbacks.hasSave ? callbacks.hasSave() : false;

    const buttons = els.speeds.querySelectorAll('button');
    for (let i = 0; i < buttons.length; i++) {
      buttons[i].addEventListener('click', function (e) {
        FF.audio.click();
        on.setSpeed(Number(e.currentTarget.dataset.speed));
      });
    }

    els.sound.addEventListener('click', function () { on.toggleSound(); });

    if (els.startPlay) {
      els.startPlay.addEventListener('click', function () {
        if (!hasSave) on.newGame(true);
        FF.audio.init();
        hideStart();
        on.begin();
      });
    }
    if (els.startShop) els.startShop.addEventListener('click', showStartShop);
    if (els.startStats) els.startStats.addEventListener('click', showStartStats);
    els.newBtn.addEventListener('click', function () { on.newGame(); });
    els.tutClose.addEventListener('click', function () { on.dismissTutorial(); });
    if (els.spVisit) els.spVisit.addEventListener('click', function () { on.visitShop(); });
    if (els.visitExit) els.visitExit.addEventListener('click', function () { on.exitVisit(); });
    els.spClose.addEventListener('click', function () { on.closePanels(); });
    els.spToggle.addEventListener('click', function () { on.toggleShop(); });

    if (els.spCookPlus) els.spCookPlus.addEventListener('click', function () { on.hire('cook'); });
    if (els.spCookMinus) els.spCookMinus.addEventListener('click', function () { on.fire('cook'); });
    if (els.spCashPlus) els.spCashPlus.addEventListener('click', function () { on.hire('cashier'); });
    if (els.spCashMinus) els.spCashMinus.addEventListener('click', function () { on.fire('cashier'); });
    if (els.spUpgrade) els.spUpgrade.addEventListener('click', function () { on.upgrade(); });

    if (els.shop) {
      els.shop.addEventListener('click', function (e) {
        const b = e.target.closest('[data-power]');
        if (b) { on.power(b.dataset.power); return; }
        const it = e.target.closest('[data-item-price]');
        if (it) { on.itemPrice(it.dataset.itemPrice, Number(it.dataset.dir)); return; }
        const tg = e.target.closest('[data-item-toggle]');
        if (tg) on.itemToggle(tg.dataset.itemToggle);
      });
    }

    els.build.addEventListener('click', function (e) {
      const card = e.target.closest('[data-build]');
      if (card) { on.build(card.dataset.build); return; }
      if (e.target.closest('[data-close]')) on.closePanels();
    });

    els.tutDots.innerHTML = '';
    for (let i = 0; i < 4; i++) {
      const dot = document.createElement('i');
      els.tutDots.appendChild(dot);
    }

    setText(els.cash, U.money0(FF.economy.START_CASH));
    FF.visitToast = toast;
  }

  function showStartShop() {
    const has = on.hasSave && on.hasSave();
    if (!has) {
      toast('No chain yet — press Play to start one.');
      return;
    }
    const chain = on.chainInfo ? on.chainInfo() : null;
    if (!chain) return;

    callbacksDialog(
      'Your chain',
      '<div class="rows">' +
        '<div class="row"><span>Cash</span><b>' + U.money0(chain.cash) + '</b></div>' +
        '<div class="row"><span>Day</span><b>' + chain.day + '</b></div>' +
        '<div class="row"><span>Reputation</span><b>' + Math.round(chain.rep) + ' · ' + FF.economy.repLabel(chain.rep) + '</b></div>' +
        '<div class="row"><span>Shops</span><b>' + chain.shops + '</b></div>' +
        '<div class="row"><span>Served</span><b>' + chain.served + '</b></div>' +
      '</div>' +
      '<p class="sub">Upkeep and upgrades are bought from each shop panel in town.</p>',
      'Continue chain',
      function () {
        FF.audio.init();
        hideStart();
        on.begin();
      },
      'Start over',
      function () {
        on.newGame(true);
        hideStart();
        on.begin();
      }
    );
    FF.audio.click();
  }

  function showStartStats() {
    const chain = (on.hasSave && on.hasSave() && on.chainInfo) ? on.chainInfo() : null;

    callbacksDialog(
      chain ? 'Chain so far' : 'No chain yet',
      chain
        ? '<div class="rows">' +
            '<div class="row"><span>Cash</span><b>' + U.money0(chain.cash) + '</b></div>' +
            '<div class="row"><span>Served</span><b>' + chain.served + '</b></div>' +
            '<div class="row"><span>Reputation</span><b>' + Math.round(chain.rep) + ' · ' + FF.economy.repLabel(chain.rep) + '</b></div>' +
            '<div class="row"><span>Restaurants</span><b>' + chain.shops + '</b></div>' +
          '</div>' +
          '<p class="sub">Play the stand yourself for bigger tips and combos.</p>'
        : '<p class="sub">Press Play to open your first burger stand.</p>',
      'Back',
      null,
      null,
      null
    );
    FF.audio.click();
  }

  function hideStart() {
    if (!els.start) return;
    hideDialog();
    els.start.classList.add('hidden');
    if (els.hud) els.hud.classList.remove('hidden');
    if (els.hint) els.hint.classList.remove('hidden');
  }

  function callbacksDialog(title, body, primary, onPrimary, secondary, onSecondary) {
    els.build.classList.remove('hidden');
    els.build.classList.add('dialog');
    const dw = Math.min(330, window.innerWidth - 20);
    els.build.style.width = dw + 'px';
    els.build.style.left = Math.max(10, (window.innerWidth - dw) / 2) + 'px';
    els.build.style.top = Math.max(70, Math.min(window.innerHeight * 0.28, window.innerHeight - 260)) + 'px';
    els.build.innerHTML =
      '<div class="panel-head"><div><h2>' + title + '</h2></div>' +
        '<button type="button" class="xbtn" data-dialog-close="1" aria-label="Close">×</button></div>' +
      body +
      (primary ? '<button type="button" class="primary" data-dialog-primary="1">' + primary + '</button>' : '') +
      (secondary ? '<button type="button" class="primary secondary" data-dialog-secondary="1">' + secondary + '</button>' : '');

    els.build.onclick = function (e) {
      if (e.target.closest('[data-dialog-close]')) { hideDialog(); return; }
      if (e.target.closest('[data-dialog-primary]')) {
        hideDialog();
        if (onPrimary) onPrimary();
        return;
      }
      if (e.target.closest('[data-dialog-secondary]')) {
        hideDialog();
        if (onSecondary) onSecondary();
      }
    };
  }

  function hideDialog() {
    els.build.classList.add('hidden');
    els.build.classList.remove('dialog');
    els.build.onclick = null;
    els.build.style.width = '';
  }

  function setText(el, text) {
    if (!el) return;
    if (el.textContent !== text) el.textContent = text;
  }

  function todayTakings(state) {
    let sum = 0;
    for (let i = 0; i < state.shops.length; i++) sum += state.shops[i].takingsToday || 0;
    return sum;
  }

  function tick(state, map) {
    setText(els.cash, U.money0(state.cash));
    setText(els.today, U.money0(todayTakings(state)));
    setText(els.day, 'Day ' + state.day + ' · ' + U.clockText(state.clock));
    setText(els.rep, Math.round(state.rep) + ' · ' + FF.economy.repLabel(state.rep));
    if (els.repFill) els.repFill.style.width = Math.round(state.rep) + '%';

    const next = FF.map.nextDistrict(map);
    if (els.repNext) {
      setText(els.repNext, next
        ? 'Next · ' + next.name + ' at rep ' + next.rep
        : 'Every district is open');
    }

    setText(els.sound, state.muted ? 'Sound off' : 'Sound on');

    const buttons = els.speeds.querySelectorAll('button');
    for (let i = 0; i < buttons.length; i++) {
      buttons[i].classList.toggle('on', Number(buttons[i].dataset.speed) === state.speed);
    }

    if (state.mode === 'visit') {
      const vit = FF.visit.stats();
      setText(els.visitTakings, U.money(vit.takings));
      setText(els.visitServed, String(vit.served));
      setText(els.visitReady, vit.ready + ' / ' + vit.cap);
      if (FF.visit.combo) setText(els.visitCombo, String(FF.visit.combo()));
      els.tut.classList.add('hidden');
    } else {
      tutorial(state);
    }

    if (state.selected != null) {
      const shop = FF.shops.shopById(state, state.selected);
      if (shop) updateShopPanel(state, shop, false);
    }
  }

  function enterVisit(state, shop, map) {
    closePanels(state);
    els.tut.classList.add('hidden');
    if (els.visitHud) {
      els.visitHud.classList.remove('hidden');
      setText(els.visitName, FF.shops.typeOf(shop).name + ' · ' + FF.map.districtName(map, shop.x, shop.y));
    }
    if (els.visitHint) els.visitHint.classList.remove('hidden');
    setText(els.visitTakings, '$0.00');
    setText(els.visitServed, '0');
    setText(els.visitReady, '0');
    setText(els.visitCombo, '0');
  }

  function exitVisit(state) {
    if (els.visitHud) els.visitHud.classList.add('hidden');
    if (els.visitHint) els.visitHint.classList.add('hidden');
    els.tut.classList.remove('hidden');
  }

  function tutorial(state) {
    if (!els.tut) return;

    if (state.tutorialDismissed) {
      els.tut.classList.add('hidden');
      return;
    }

    els.tut.classList.remove('hidden');

    const texts = [
      'Tap a glowing empty plot near your corner to build. Start with a Burger Stand — the Diner comes at reputation 32.',
      'Click your new stand to open its panel. Hire a cook and a cashier, then set a price around $4.50.',
      'Customers walk in from the road, queue at the counter and pay one at a time. Wait for the first sale.',
      'Serving people raises your reputation, and reputation opens new districts and bigger outlets.'
    ];

    const step = Math.min(3, state.tutorialStep);
    setText(els.tutText, texts[step]);

    const dots = els.tutDots.children;
    for (let i = 0; i < dots.length; i++) {
      dots[i].className = i < step ? 'done' : (i === step ? 'on' : '');
    }
  }

  function showBuild(state, map, x, y, clientX, clientY) {
    const district = FF.map.districtOf(map, x, y);
    const traffic = district ? district.traffic : 1;
    const cards = [];

    for (let i = 0; i < FF.shops.TYPE_ORDER.length; i++) {
      const type = FF.shops.TYPES[FF.shops.TYPE_ORDER[i]];
      const locked = state.rep < type.rep;
      const poor = !locked && state.cash < type.cost;
      const rent = FF.shops.rentAt(map, x, y, type.id);
      const detail = locked
        ? 'Reputation ' + type.rep + ' to unlock'
        : type.seats + ' seats · queue ' + type.queue + ' · rent ' + U.money0(rent) + '/day';

      cards.push(
        '<button type="button" class="build-card" data-build="' + type.id + '"' +
          (locked || poor ? ' disabled' : '') + '>' +
          '<span class="thumb t-' + type.id + '"></span>' +
          '<span class="bc-text"><b>' + type.name + '</b><small>' + detail + '</small></span>' +
          '<span class="bc-cost">' + (locked ? 'rep ' + type.rep : U.money0(type.cost)) + '</span>' +
        '</button>'
      );
    }

    let cheapest = Infinity;
    for (let i = 0; i < FF.shops.TYPE_ORDER.length; i++) {
      const t = FF.shops.TYPES[FF.shops.TYPE_ORDER[i]];
      if (state.rep >= t.rep && t.cost < cheapest) cheapest = t.cost;
    }
    if (state.cash < cheapest) {
      cards.push('<p class="bhint">Serve a few more customers to afford these.</p>');
    }

    els.build.classList.remove('dialog');
    els.build.onclick = null;
    els.build.style.width = '';
    els.build.innerHTML =
      '<div class="panel-head">' +
        '<div><h2>Build here</h2><p class="sub">' + FF.map.districtName(map, x, y) + ' · ' + traffic + '× traffic</p></div>' +
        '<button type="button" class="xbtn" data-close="1" aria-label="Close">×</button>' +
      '</div>' +
      '<div class="build-list">' + cards.join('') + '</div>';

    // show it, then measure, so the panel never opens off screen
    els.build.style.left = '0px';
    els.build.style.top = '0px';
    els.build.classList.remove('hidden');
    els.shop.classList.add('hidden');

    const panelW = els.build.offsetWidth || 274;
    const panelH = els.build.offsetHeight || 300;
    const left = U.clamp(clientX - 46, 10, Math.max(10, window.innerWidth - panelW - 10));
    const top = U.clamp(clientY - 70, 76, Math.max(76, window.innerHeight - panelH - 10));

    els.build.style.left = left + 'px';
    els.build.style.top = top + 'px';
  }

  function showShop(state, map, shop) {
    els.build.classList.add('hidden');
    els.shop.classList.remove('hidden');
    setText(els.spName, FF.shops.typeOf(shop).name);
    setText(els.spWhere, FF.map.districtName(map, shop.x, shop.y) + ' · ' +
      FF.map.trafficAt(map, shop.x, shop.y) + '× traffic');
    interiorKey = '';
    menuCache = '';
    updateShopPanel(state, shop, true);
  }

  function updateShopPanel(state, shop, force) {
    if (!shop) return;

    setText(els.spCook, String(shop.cooks || 0));
    setText(els.spCash, String(shop.cashiers || 0));
    setText(els.spGrill, (shop.grill || 0) === 0 ? 'Standard' : (shop.grill === 1 ? 'Fast' : 'Turbo'));
    setText(els.spWages, U.money0(FF.shops.wages(shop)) + ' / day');
    setText(els.spRent, U.money0(shop.rent || 0) + ' / day');

    const staffed = (shop.cooks || 0) > 0 && (shop.cashiers || 0) > 0;
    if (els.spWarn) els.spWarn.classList.toggle('hidden', staffed);

    const level = shop.grill || 0;
    if (level >= FF.shops.GRILL_COSTS.length) {
      setText(els.spUpgrade, 'Grill maxed');
    } else {
      setText(els.spUpgrade, 'Faster grill · ' + U.money0(FF.shops.GRILL_COSTS[level]));
    }

    const pw = state.power || { traffic: 0, tips: 0, rails: 0 };

    if (els.pwTraffic) {
      const def = FF.shops.POWERS.traffic;
      setText(els.pwTraffic, pw.traffic > 0 ? def.name + ' · ' + Math.ceil(pw.traffic) + 's' : def.name + ' · ' + U.money0(def.cost));
      els.pwTraffic.classList.toggle('on', pw.traffic > 0);
    }
    if (els.pwTips) {
      const def = FF.shops.POWERS.tips;
      setText(els.pwTips, pw.tips > 0 ? def.name + ' · ' + Math.ceil(pw.tips) + 's' : def.name + ' · ' + U.money0(def.cost));
      els.pwTips.classList.toggle('on', pw.tips > 0);
    }
    if (els.pwRails) {
      const def = FF.shops.POWERS.rails;
      setText(els.pwRails, pw.rails > 0 ? def.name + ' · ' + Math.ceil(pw.rails) + 's' : def.name + ' · ' + U.money0(def.cost));
      els.pwRails.classList.toggle('on', pw.rails > 0);
    }

    setText(els.spTakings, U.money(shop.takings));
    setText(els.spServed, String(shop.served));
    setText(els.spQueue, shop.queue.length + ' / ' + FF.shops.maxQueue(shop));
    setText(els.spToggle, shop.open ? 'Close the shop' : 'Open the shop');
    els.spToggle.classList.toggle('closed', !shop.open);

    renderMenu(state, shop, force);

    const key = shop.id + ':' + menuKey(shop, state.rep) + ':' + (shop.open ? '1' : '0');
    if (force || key !== interiorKey) {
      interiorKey = key;
      FF.renderer.drawInterior(els.spInterior, shop, state.rep);
    }
  }

  function menuCacheKey(state, shop) {
    const menu = shop.menu || {};
    let key = shop.id + '|' + Math.round(state.rep);
    for (let i = 0; i < FF.shops.MENU.length; i++) {
      const id = FF.shops.MENU[i].id;
      const slot = menu[id];
      key += '|' + id + ':' + (slot ? (slot.on ? 1 : 0) + ':' + slot.price.toFixed(2) : '-');
    }
    return key;
  }

  function menuKey(shop, rep) {
    const items = FF.shops.itemsOn(shop, rep);
    let key = '';
    for (let i = 0; i < items.length; i++) {
      key += items[i].id + FF.shops.itemPrice(shop, items[i].id).toFixed(2) + ',';
    }
    return key;
  }

  function renderMenu(state, shop, force) {
    if (!els.spMenuList) return;

    const cache = menuCacheKey(state, shop);
    if (!force && cache === menuCache) return;
    menuCache = cache;

    const rows = [];
    const menu = FF.shops.MENU;

    for (let i = 0; i < menu.length; i++) {
      const item = menu[i];
      const unlocked = FF.shops.itemUnlocked(item.id, state.rep);

      if (!unlocked) {
        rows.push(
          '<div class="mrow locked">' +
            '<span class="mname">' + item.name + '</span>' +
            '<span class="mlock">rep ' + item.rep + '</span>' +
          '</div>'
        );
        continue;
      }

      const price = FF.shops.itemPrice(shop, item.id);
      const on = FF.shops.itemOn(shop, item.id);
      const fixed = item.id === 'burger';

      rows.push(
        '<div class="mrow' + (on ? '' : ' off') + '">' +
          '<button type="button" class="mtoggle' + (on ? ' on' : '') + '"' +
            ' data-item-toggle="' + item.id + '"' + (fixed ? ' disabled' : '') +
            ' aria-label="Sell ' + item.name + '">' + (on ? '✓' : '+') + '</button>' +
          '<span class="mname">' + item.name + '<small>cost ' + U.money(item.cost) + '</small></span>' +
          '<span class="mstepper">' +
            '<button type="button" data-item-price="' + item.id + '" data-dir="-1" aria-label="Cheaper ' + item.name + '">−</button>' +
            '<b>' + U.money(price) + '</b>' +
            '<button type="button" data-item-price="' + item.id + '" data-dir="1" aria-label="Dearer ' + item.name + '">+</button>' +
          '</span>' +
        '</div>'
      );
    }

    els.spMenuList.innerHTML = rows.join('');
    setText(els.spMenuAvg, U.money(FF.shops.avgTicket(shop, state.rep)) + ' a ticket');
  }

  function closePanels(state) {
    hideDialog();
    els.build.classList.add('hidden');
    els.shop.classList.add('hidden');
    interiorKey = '';
    menuCache = '';
    if (state) {
      state.selected = null;
      state.buildTarget = null;
    }
  }

  function reset(state, map) {
    els.build.classList.add('hidden');
    els.shop.classList.add('hidden');
    els.tut.classList.remove('hidden');
    if (els.visitHud) els.visitHud.classList.add('hidden');
    if (els.visitHint) els.visitHint.classList.add('hidden');
    interiorKey = '';
    menuCache = '';
    toastQueue.length = 0;
    tick(state, map);
  }

  function toast(msg) {
    if (!els.toast) return;
    if (toastShown) {
      if (toastQueue.length >= 3) toastQueue.shift();
      toastQueue.push(msg);
      return;
    }
    showToast(msg);
  }

  // one toast at a time, so a day's bill is never wiped out by the next news
  function showToast(msg) {
    els.toast.textContent = msg;
    els.toast.classList.add('show');
    toastShown = true;
    if (toastTimer) clearTimeout(toastTimer);
    toastTimer = setTimeout(function () {
      toastTimer = null;
      if (toastQueue.length) {
        showToast(toastQueue.shift());
        return;
      }
      toastShown = false;
      els.toast.classList.remove('show');
    }, 2400);
  }

  return {
    init: init,
    tick: tick,
    reset: reset,
    showBuild: showBuild,
    showShop: showShop,
    dialog: callbacksDialog,
    hideDialog: hideDialog,
    updateShopPanel: updateShopPanel,
    closePanels: closePanels,
    enterVisit: enterVisit,
    exitVisit: exitVisit,
    hideStart: hideStart,
    updateShopPanel: updateShopPanel,
    toast: toast
  };
})();
