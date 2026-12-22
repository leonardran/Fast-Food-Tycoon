window.FF = window.FF || {};

FF.economy = (function () {
  'use strict';

  const U = FF.util;

  const START_CASH = 1500;
  const START_REP = 20;

  function canAfford(state, amount) { return state.cash >= amount; }

  function spend(state, amount) {
    if (state.cash < amount) return false;
    state.cash -= amount;
    return true;
  }

  function earn(state, amount) {
    state.cash += amount;
    state.stats.revenue += amount;
  }

  // a sale at the counter: the ticket comes in, the ingredients go out
  function sale(state, gross, cost) {
    state.cash += gross - cost;
    state.stats.revenue += gross;
  }

  function addRep(state, delta) {
    state.rep = U.clamp(state.rep + delta, 0, 100);
  }

  // reputation is easy to earn early and hard to earn at the top, so the
  // later districts and outlets take a real run of good service
  function repGain(rep) {
    const head = 1 - U.clamp(rep, 0, 100) / 100;
    return 0.04 + 0.55 * head * head;
  }

  // a walk-off hurts a local stand more than a famous chain
  function repLoss(rep) {
    const head = 1 - U.clamp(rep, 0, 100) / 100;
    return 0.35 + 0.65 * head;
  }

  function repLabel(rep) {
    if (rep < 15) return 'Unknown';
    if (rep < 35) return 'Local';
    if (rep < 55) return 'Familiar';
    if (rep < 75) return 'Popular';
    if (rep < 92) return 'Famous';
    return 'Legendary';
  }

  function payWages(state, total) {
    if (!total) return 0;
    const paid = Math.min(state.cash, total);
    state.cash -= paid;
    return paid;
  }

  function reset(state) {
    state.cash = START_CASH;
    state.rep = START_REP;
    state.day = 1;
    state.clock = 7 * 60;
    state.stats = { served: 0, walkoffs: 0, revenue: 0 };
  }

  return {
    START_CASH: START_CASH,
    START_REP: START_REP,
    canAfford: canAfford,
    spend: spend,
    earn: earn,
    sale: sale,
    addRep: addRep,
    repGain: repGain,
    repLoss: repLoss,
    payWages: payWages,
    repLabel: repLabel,
    reset: reset
  };
})();
