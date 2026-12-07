const assert = require('node:assert/strict');
const test = require('node:test');
const {mexicoCalendarDay} = require('../lib/platform-resources.js');
const {mode} = require('../lib/platform.js');
const {applyLimitPatch, effectiveLimits, overrides, parseLimits} = require('../lib/platform-limits.js');

test('el cupo mantiene la fecha civil de Ciudad de México al cruzar medianoche UTC', () => {
  assert.equal(mexicoCalendarDay(new Date('2026-12-25T00:05:00Z')), Date.UTC(2026, 11, 24));
  assert.equal(mexicoCalendarDay(new Date('2026-12-25T06:00:00Z')), Date.UTC(2026, 11, 25));
  assert.equal(mexicoCalendarDay(new Date('2027-01-01T04:00:00Z')), Date.UTC(2026, 11, 31));
});

test('un valor histórico ausente o desconocido no concede autorización', () => {
  for (const value of [undefined, null, 'owner', 'admin', true, 'consumed']) {
    assert.equal(mode(value), 'none');
  }
  assert.equal(mode('once'), 'once');
  assert.equal(mode('permanent'), 'permanent');
});

test('los límites combinan valores generales con excepciones válidas campo por campo', () => {
  const configuration = {data: () => ({groups: 7})};
  const account = {get: () => ({exchanges: 1, participants: 101, mode: 'once'})};
  assert.deepEqual(effectiveLimits(configuration, account), {
    groups: 7, exchanges: 1, participants: 100,
  });
  assert.deepEqual(overrides(undefined), {});
  assert.deepEqual(applyLimitPatch({groups: 6, participants: 8},
    parseLimits({groups: null, exchanges: 4}, true)), {participants: 8, exchanges: 4});
  for (const wrong of [{mode: 'once'}, {exchanges: '2'}, {participants: 101}]) {
    assert.throws(() => parseLimits(wrong, true), {code: 'invalid-argument'});
  }
});
