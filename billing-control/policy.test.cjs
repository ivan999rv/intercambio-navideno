'use strict';
const assert = require('node:assert/strict');
const test = require('node:test');
const {handleBudget} = require('./policy.cjs');
const config = {project:'toco-example', number:'12345', subscription:'projects/control/subscriptions/toco-budget',
  account:'ABCDEF-ABCDEF-ABCDEF', budget:'budget-1', mode:'armed'};
const now = new Date('2026-12-07T12:00:00Z');
const message = (data = {}, attrs = {}) => ({subscription:config.subscription, message:{publishTime: now.toISOString(),
  attributes:{schemaVersion:'1.0', billingAccountId:config.account, budgetId:config.budget, ...attrs},
  data:Buffer.from(JSON.stringify({currencyCode:'MXN', budgetAmountType:'SPECIFIED_AMOUNT', budgetAmount:50,
    costAmount:30, costIntervalStart:'2026-12-01T08:00:00Z', ...data})).toString('base64')}});

function fixture() {
  const budget = {name:`billingAccounts/${config.account}/budgets/${config.budget}`,
    budgetFilter:{projects:[`projects/${config.number}`], calendarPeriod:'MONTH'},
    amount:{specifiedAmount:{currencyCode:'MXN', units:'50'}}};
  const state = new Map();
  let count = 0, enabled = true;
  return {budget, state, get count() { return count; }, services:{
    async getProject() { return {projectId:config.project,name:`projects/${config.number}`}; },
    async getBudget() { return budget; },
    async getBilling() { return {projectId:config.project, billingAccountName:`billingAccounts/${config.account}`,billingEnabled:enabled}; },
    async unlink() { count++; enabled=false; },
    async readState(key) { return state.get(key); },
    async writeState(key, value, gen) {
      const previous = state.get(key)?.generation ?? '0';
      if (gen !== previous) throw new Error('State concurrency');
      const generation = String(Number(gen)+1);
      state.set(key, {value,generation});
      return generation;
    },
  }};
}

test('el umbral usa gasto real de MXN, no proyecciones ni otros periodos o presupuestos', async () => {
  const f = fixture();
  for (const invalid of [message({currencyCode:'USD'}), message({budgetAmount:40}),
    message({costIntervalStart:'2026-11-01T07:00:00Z'}), message({costIntervalStart:'2026-12-01T00:00:00Z'}),
    message({}, {budgetId:'other'}), message({}, {billingAccountId:'other'}),
    {...message(), subscription:'different'}, message({costAmount:'30'})]) {
    assert.equal(await handleBudget(invalid,config,f.services,now),'ignored');
  }
  assert.equal(await handleBudget(message({costAmount:29.99,forecastThresholdExceeded:.9}),config,f.services,now),'below-threshold');
  assert.equal(f.count,0);
});

test('verifica el presupuesto remoto y observa sin desvincular', async () => {
  const f = fixture();
  assert.equal(await handleBudget(message(),{...config,mode:'observe'},f.services,now),'would-unlink');
  f.budget.budgetFilter.projects.push('projects/12340');
  assert.equal(await handleBudget(message(),config,f.services,now),'scope-mismatch');
  f.budget.budgetFilter.projects.pop();
  f.services.getProject = async () => ({projectId:config.project,name:'projects/12340'});
  assert.equal(await handleBudget(message(),config,f.services,now),'scope-mismatch');
  assert.equal(f.state.size,0);
  assert.equal(f.count,0);
});

test('corta una sola vez al superar el umbral incluso con dos mensajes concurrentes', async () => {
  const f = fixture();
  const results = await Promise.allSettled([handleBudget(message(),config,f.services,now), handleBudget(message(),config,f.services,now)]);
  assert.ok(results.some(result => result.value === 'unlinked'));
  assert.equal(await handleBudget(message(),config,f.services,now),'already-completed');
  assert.equal(f.count,1);
});

test('se recupera de la respuesta perdida sin volver a ejecutar el corte', async () => {
  const f = fixture();
  const call = f.services.unlink;
  f.services.unlink = async () => { await call(); throw new Error('Lost response'); };
  await assert.rejects(handleBudget(message(),config,f.services,now));
  await assert.rejects(handleBudget(message(),config,f.services,new Date(now.getTime()+20_000)));
  assert.equal(await handleBudget(message(),config,f.services,new Date(now.getTime()+91_000)),'already-unlinked');
  assert.equal(f.count,1);
});
