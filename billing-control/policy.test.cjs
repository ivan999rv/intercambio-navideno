'use strict';
const assert = require('node:assert/strict');
const test = require('node:test');
const {sourceTopic, handleBudget: processBudget} = require('./policy.cjs');
const {verifyScope} = require('./check-scope.cjs');
const handleBudget = (body, config, services, at) => processBudget(body, config, services, () => at);
const config = {project:'toco-aaae8', number:'123456', subscription:'projects/control/subscriptions/toco-budget',
  account:'ABCDEF-ABCDEF-ABCDEF', budget:'657e38a8-c891-4260-a57a-ad4b7e1003f9', mode:'armed',
  scopeEtag:'approved-v1', armedAfter:Date.parse('2026-12-05T12:00:00Z')};
const now = new Date('2026-12-07T12:00:00Z');
const message = (data = {}, attrs = {}) => ({subscription:config.subscription, message:{publishTime: now.toISOString(), messageId:'1010',
  attributes:{schemaVersion:'1.0', billingAccountId:config.account, budgetId:config.budget, ...attrs},
  data:Buffer.from(JSON.stringify({currencyCode:'MXN', budgetAmountType:'SPECIFIED_AMOUNT', budgetAmount:50,
    costAmount:30, costIntervalStart:'2026-12-01T08:00:00Z', ...data})).toString('base64')}});

function fixture() {
  const budget = {name:`billingAccounts/${config.account}/budgets/${config.budget}`, etag:'approved-v1',
    budgetFilter:{projects:[`projects/${config.number}`], calendarPeriod:'MONTH'},
    thresholdRules:[0.1,0.2,0.4,0.6,1].map(thresholdPercent => ({thresholdPercent,spendBasis:'CURRENT_SPEND'})),
    notificationsRule:{pubsubTopic:sourceTopic,schemaVersion:'1.0'},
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

for (const costAmount of [0, 5, 10, 20, 29.99, 30, 50]) {
  test(`gasto real de ${costAmount} MXN en simulación y en corte simulado`, async () => {
    const f = fixture();
    const notice = message({costAmount});
    assert.equal(await handleBudget(notice,{...config,mode:'observe'},f.services,now),
      costAmount < 30 ? 'below-threshold' : 'would-unlink');
    assert.equal(f.count,0);
    assert.equal(f.state.size,0);
    assert.equal(await handleBudget(notice,config,f.services,now),
      costAmount < 30 ? 'below-threshold' : 'unlinked');
    assert.equal(f.count,costAmount < 30 ? 0 : 1);
  });
}

test('descarta mensajes inválidos, ajenos a Tocó y de periodos anteriores', async () => {
  const f = fixture();
  f.services.getProject = async () => assert.fail('Se consultó Google para un mensaje descartado');
  for (const invalid of [message({currencyCode:'USD'}), message({budgetAmount:40}),
    message({costIntervalStart:'2026-11-01T07:00:00Z'}), message({costIntervalStart:'2026-12-01T00:00:00Z'}),
    message({}, {budgetId:'other'}), message({}, {billingAccountId:'other'}),
    {...message(), subscription:'different'}, message({costAmount:'30'}), message({costAmount:-1}),
    message({}, {schemaVersion:'2.0'}), null]) {
    assert.equal(await handleBudget(invalid,config,f.services,now),'ignored');
  }
  assert.equal(f.count,0);
});

test('ignora alertas solo de previsión, incluso si incluyen un importe en costAmount', async () => {
  const f = fixture();
  for (const data of [{costAmount:30,forecastThresholdExceeded:1}, {costAmount:50,forecastThresholdExceeded:1},
    {costAmount:29.99,forecastThresholdExceeded:1}]) {
    assert.equal(await handleBudget(message(data),config,f.services,now),'ignored');
  }
  assert.equal(f.count,0);
  assert.equal(await handleBudget(message({costAmount:29.99,forecastThresholdExceeded:1,alertThresholdExceeded:.4}),
    config,f.services,now),'below-threshold');
  assert.equal(await handleBudget(message({costAmount:30,forecastThresholdExceeded:1,alertThresholdExceeded:.4}),
    config,f.services,now),'unlinked');
});

test('ignora mensajes tardíos del mes actual, futuros, sin ID y previos al armado', async () => {
  const f = fixture();
  for (const publishTime of ['2026-12-06T11:59:59Z','2026-12-07T12:02:00Z','2026-12-07','2026-11-31T00:00:00Z']) {
    const payload = message();
    payload.message.publishTime = publishTime;
    assert.equal(await handleBudget(payload,config,f.services,now),'ignored');
  }
  const missingId = message();
  delete missingId.message.messageId;
  assert.equal(await handleBudget(missingId,config,f.services,now),'ignored');
  assert.equal(await handleBudget(message(),{...config,armedAfter:now.getTime()+100},f.services,now),'ignored');
  assert.equal(f.count,0);
});

test('reconoce el cambio de mes en hora del Pacífico, incluido horario de verano', async () => {
  const f = fixture();
  const payload = message({costIntervalStart:'2026-07-01T07:00:00Z'});
  payload.message.publishTime = '2026-07-01T07:00:00.003004005Z';
  assert.equal(await handleBudget(payload,{...config,mode:'observe'},f.services,new Date('2026-07-01T07:00:01Z')),'would-unlink');
  assert.equal(await handleBudget(payload,{...config,mode:'observe'},f.services,new Date('2026-07-01T06:59:59Z')),'ignored');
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

test('bloquea presupuesto modificado, otro tema, filtros adicionales y otra cuenta de facturación', async () => {
  for (const alter of [b => b.etag = 'changed', b => b.notificationsRule.pubsubTopic = 'projects/other/topics/billing',
    b => b.budgetFilter.resourceAncestors = ['folders/123'], b => b.budgetFilter.services = ['services/123'],
    b => b.budgetFilter.labels = {env:['prod']}, b => b.budgetFilter.calendarPeriod = 'QUARTER',
    b => b.thresholdRules[3].spendBasis = 'FORECASTED_SPEND']) {
    const f = fixture();
    alter(f.budget);
    assert.equal(await handleBudget(message(),config,f.services,now),'scope-mismatch');
    assert.equal(f.count,0);
  }
  const f = fixture();
  f.services.getBilling = async () => ({projectId:config.project,billingEnabled:true,billingAccountName:'billingAccounts/other'});
  assert.equal(await handleBudget(message(),{...config,mode:'observe'},f.services,now),'scope-mismatch');
  assert.equal(await handleBudget(message(),config,f.services,now),'scope-mismatch');
  assert.equal(f.count,0);
});

test('la revisión manual exige un vínculo activo y un presupuesto exclusivo para Tocó', async () => {
  const f = fixture();
  const project = {projectId:config.project, projectNumber:config.number};
  const billing = await f.services.getBilling();
  assert.equal(verifyScope(project,billing,f.budget,config.account,config.budget).scopeEtag,config.scopeEtag);
  assert.throws(() => verifyScope(project,{...billing,billingEnabled:false},f.budget,config.account,config.budget));
  f.budget.budgetFilter.projects = [];
  assert.throws(() => verifyScope(project,billing,f.budget,config.account,config.budget));
});

test('corta una sola vez al superar el umbral incluso con dos mensajes concurrentes', async () => {
  const f = fixture();
  const anotherMessage = message({costAmount:50});
  anotherMessage.message.messageId = '1011';
  const results = await Promise.allSettled([handleBudget(message(),config,f.services,now), handleBudget(anotherMessage,config,f.services,now)]);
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

test('una entrega en curso pierde autorización antes de cortar al cambiar el mes', async () => {
  const f = fixture();
  const before = new Date('2027-01-01T07:59:59Z');
  const after = new Date('2027-01-01T08:00:00Z');
  const payload = message();
  payload.message.publishTime = before.toISOString();
  const times = [before, after];
  assert.equal(await processBudget(payload, config, f.services, () => times.shift()),'ignored');
  assert.equal(f.count,0);
});
