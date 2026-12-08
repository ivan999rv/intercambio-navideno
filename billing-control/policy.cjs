'use strict';

const budgetMxn = 50;
const cutoffMxn = 30;
const pacific = new Intl.DateTimeFormat('en-CA', {
  timeZone: 'America/Los_Angeles', year: 'numeric', month: '2-digit',
  day: '2-digit', hour: '2-digit', minute: '2-digit', second: '2-digit', hourCycle: 'h23',
});

const parts = date => Object.fromEntries(pacific.formatToParts(date).map(part => [part.type, part.value]));

function readNotice(body, config, now) {
  const message = body?.message;
  const attrs = message?.attributes;
  if (body?.subscription !== config.subscription || attrs?.schemaVersion !== '1.0' ||
      attrs.billingAccountId !== config.account || attrs.budgetId !== config.budget ||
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
      !Number.isFinite(data.costAmount) || data.costAmount < 0 || typeof data.costIntervalStart !== 'string') return null;
  const start = new Date(data.costIntervalStart);
  const published = Date.parse(message.publishTime);
  if (!Number.isFinite(start.getTime()) || !Number.isFinite(published) || published < start.getTime() ||
      published > now.getTime() + 5 * 60_000 || start.getUTCMilliseconds() !== 0) return null;
  const from = parts(start);
  const current = parts(now);
  if (from.year !== current.year || from.month !== current.month || from.day !== '01' ||
      from.hour !== '00' || from.minute !== '00' || from.second !== '00') return null;
  return {cost: data.costAmount, period: `${from.year}-${from.month}`};
}

function correctBudget(budget, config) {
  const filter = budget?.budgetFilter;
  const amount = budget?.amount?.specifiedAmount;
  return budget?.name === `billingAccounts/${config.account}/budgets/${config.budget}` &&
    filter?.projects?.length === 1 && filter.projects[0] === `projects/${config.number}` &&
    (filter.calendarPeriod ?? 'MONTH') === 'MONTH' && !filter.customPeriod &&
    !filter.services?.length && !filter.subaccounts?.length && !Object.keys(filter.labels ?? {}).length &&
    amount?.currencyCode === 'MXN' && String(amount.units) === String(budgetMxn) && (amount.nanos ?? 0) === 0;
}

async function handleBudget(body, config, services, now = new Date()) {
  const notice = readNotice(body, config, now);
  if (!notice) return 'ignored';
  if (notice.cost < cutoffMxn) return 'below-threshold';
  const targetProject = await services.getProject();
  if (targetProject?.projectId !== config.project || targetProject.name !== `projects/${config.number}`) return 'scope-mismatch';
  if (!correctBudget(await services.getBudget(), config)) return 'scope-mismatch';
  if (config.mode === 'observe') return 'would-unlink';
  if (config.mode !== 'armed') throw new Error('Control mode unavailable');

  const key = `${config.project}/${config.account}/${config.budget}/${notice.period}.json`;
  const previous = await services.readState(key);
  if (previous?.value.done) return 'already-completed';
  if (previous?.value.until > now.getTime()) throw new Error('Control already processing');
  const lease = await services.writeState(key, {until: now.getTime() + 90_000}, previous?.generation ?? '0');

  const target = await services.getBilling();
  if (target?.projectId !== config.project || typeof target.billingEnabled !== 'boolean') {
    throw new Error('Unexpected billing response');
  }
  if (target.billingEnabled) {
    if (target.billingAccountName !== `billingAccounts/${config.account}`) throw new Error('Unexpected billing account');
    await services.unlink();
    const verified = await services.getBilling();
    if (verified?.projectId !== config.project || verified.billingEnabled !== false) throw new Error('Unlink not confirmed');
  }
  await services.writeState(key, {done: true}, lease);
  return target.billingEnabled ? 'unlinked' : 'already-unlinked';
}

module.exports = {readNotice, correctBudget, handleBudget};
