'use strict';

const budgetMxn = 50;
const cutoffMxn = 30;
const targetProjectId = 'toco-aaae8';
const sourceTopic = `projects/${targetProjectId}/topics/toco-budget-alerts`;
const actualThresholds = [0.1, 0.2, 0.4, 0.6, 1];
const maxMessageAge = 24 * 60 * 60 * 1000;
const pacific = new Intl.DateTimeFormat('en-CA', {
  timeZone: 'America/Los_Angeles', year: 'numeric', month: '2-digit',
  day: '2-digit', hour: '2-digit', minute: '2-digit', second: '2-digit', hourCycle: 'h23',
});

const parts = date => Object.fromEntries(pacific.formatToParts(date).map(part => [part.type, part.value]));

function parseInstant(value) {
  if (typeof value !== 'string' || !/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d{1,9})?Z$/.test(value)) return NaN;
  const time = Date.parse(value);
  return Number.isFinite(time) && new Date(time).toISOString().slice(0, 19) === value.slice(0, 19) ? time : NaN;
}

function readNotice(body, config, now) {
  const message = body?.message;
  const attrs = message?.attributes;
  if (body?.subscription !== config.subscription || attrs?.schemaVersion !== '1.0' ||
      attrs.billingAccountId !== config.account || attrs.budgetId !== config.budget ||
      typeof message.messageId !== 'string' || !/^[\x21-\x7e]{1,128}$/.test(message.messageId) ||
      typeof message.data !== 'string' || message.data.length > 24_000 ||
      !/^[A-Za-z0-9+/]+={0,2}$/.test(message.data)) return null;
  let data;
  try {
    const bytes = Buffer.from(message.data, 'base64');
    if (bytes.toString('base64') !== message.data) return null;
    data = JSON.parse(new TextDecoder('utf-8', {fatal: true}).decode(bytes));
  } catch {
    return null;
  }
  if (data?.currencyCode !== 'MXN' || data.budgetAmountType !== 'SPECIFIED_AMOUNT' || data.budgetAmount !== budgetMxn ||
      !Number.isFinite(data.costAmount) || data.costAmount < 0) return null;
  const actual = data.alertThresholdExceeded;
  const forecast = data.forecastThresholdExceeded;
  if ((actual !== undefined && (!Number.isFinite(actual) || actual < 0)) ||
      (forecast !== undefined && (!Number.isFinite(forecast) || forecast < 0 || actual === undefined))) return null;
  const start = parseInstant(data.costIntervalStart);
  const published = parseInstant(message.publishTime);
  if (!Number.isFinite(start) || !Number.isFinite(published) || published < start || start % 1000 !== 0 ||
      published > now.getTime() + 60_000 || published < now.getTime() - maxMessageAge || now.getTime() < start ||
      (config.mode === 'armed' && (published < config.armedAfter || now.getTime() < config.armedAfter))) return null;
  const from = parts(new Date(start));
  const current = parts(now);
  if (from.year !== current.year || from.month !== current.month || from.day !== '01' ||
      from.hour !== '00' || from.minute !== '00' || from.second !== '00') return null;
  return {cost: data.costAmount, period: `${from.year}-${from.month}`};
}

function correctBudget(budget, config) {
  const filter = budget?.budgetFilter;
  const amount = budget?.amount?.specifiedAmount;
  const actual = (Array.isArray(budget?.thresholdRules) ? budget.thresholdRules : [])
    .filter(rule => [undefined, 'BASIS_UNSPECIFIED', 'CURRENT_SPEND'].includes(rule?.spendBasis))
    .map(rule => rule?.thresholdPercent);
  return budget?.name === `billingAccounts/${config.account}/budgets/${config.budget}` &&
    typeof budget.etag === 'string' && /^\S{1,256}$/.test(budget.etag) &&
    (config.mode !== 'armed' || budget.etag === config.scopeEtag) &&
    Array.isArray(filter?.projects) && filter.projects.length === 1 && filter.projects[0] === `projects/${config.number}` &&
    (filter.calendarPeriod ?? 'MONTH') === 'MONTH' && !filter.customPeriod &&
    !filter.services?.length && !filter.subaccounts?.length && !filter.resourceAncestors?.length &&
    !Object.keys(filter.labels ?? {}).length && !budget.spendCap &&
    budget.notificationsRule?.pubsubTopic === sourceTopic && budget.notificationsRule.schemaVersion === '1.0' &&
    actualThresholds.every(threshold => actual.some(value => Number.isFinite(value) && Math.abs(value - threshold) < 0.000001)) &&
    amount?.currencyCode === 'MXN' && String(amount.units) === String(budgetMxn) && (amount.nanos ?? 0) === 0;
}

async function handleBudget(body, config, services, clock = () => new Date()) {
  const now = clock();
  const notice = readNotice(body, config, now);
  if (!notice) return 'ignored';
  if (notice.cost < cutoffMxn) return 'below-threshold';
  const targetProject = await services.getProject();
  if (targetProject?.projectId !== config.project || targetProject.name !== `projects/${config.number}`) return 'scope-mismatch';
  if (!correctBudget(await services.getBudget(), config)) return 'scope-mismatch';
  async function verifiedBilling() {
    const billing = await services.getBilling();
    if (billing?.projectId !== config.project || typeof billing.billingEnabled !== 'boolean') {
      throw new Error('Unexpected billing response');
    }
    if (billing.billingEnabled && billing.billingAccountName !== `billingAccounts/${config.account}`) return null;
    return billing;
  }
  if (config.mode === 'observe') {
    const billing = await verifiedBilling();
    return billing ? (billing.billingEnabled ? 'would-unlink' : 'already-unlinked') : 'scope-mismatch';
  }
  if (config.mode !== 'armed' || !Number.isFinite(config.armedAfter)) throw new Error('Control mode unavailable');

  const key = `${config.project}/${config.account}/${config.budget}/${notice.period}.json`;
  const previous = await services.readState(key);
  if (previous?.value.done === true) return 'already-completed';
  if (previous && !Number.isFinite(previous.value.until)) throw new Error('Invalid control state');
  if (previous?.value.until > now.getTime()) throw new Error('Control already processing');
  const lease = await services.writeState(key, {until: now.getTime() + 90_000}, previous?.generation ?? '0');

  const target = await verifiedBilling();
  if (!target) return 'scope-mismatch';
  if (target.billingEnabled) {
    const beforeCut = clock();
    if (!readNotice(body, config, beforeCut)) return 'ignored';
    if (beforeCut.getTime() >= now.getTime() + 80_000) throw new Error('Control lease too close to expiry');
    await services.unlink();
    const verified = await verifiedBilling();
    if (verified?.billingEnabled !== false) throw new Error('Unlink not confirmed');
  }
  await services.writeState(key, {done: true}, lease);
  return target.billingEnabled ? 'unlinked' : 'already-unlinked';
}

module.exports = {targetProjectId, sourceTopic, parseInstant, readNotice, correctBudget, handleBudget};
