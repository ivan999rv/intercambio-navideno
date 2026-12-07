const assert = require('node:assert/strict');
const test = require('node:test');
const {reminderSlots} = require('../lib/draw.js');
const {eventKey, notificationCopy} = require('../lib/notification-events.js');
const {notificationRuntime} = require('../lib/push-delivery.js');
const {readPush} = require('../lib/push-devices.js');

test('calcula fechas de cada intervalo del recordatorio sin usar la zona del servidor', () => {
  const delivery = Date.UTC(2026, 11, 24);
  for (const [type, iso] of Object.entries({reminderWeek:'2026-12-17T16:01:00Z', reminderThree:'2026-12-21T16:01:00Z',
    reminderTomorrow:'2026-12-23T16:01:00Z', reminderToday:'2026-12-24T14:01:00Z', reminderThanks:'2026-12-25T16:01:00Z'})) {
    const slot = reminderSlots(new Date(iso)).find(row => row.template.type === type);
    assert.equal(slot.date, delivery);
    assert.equal(slot.dueAt.getUTCMinutes(), 0);
  }
  assert.deepEqual(reminderSlots(new Date('2026-12-17T17:00:00Z')), []);
  assert.deepEqual(reminderSlots(new Date('2026-12-24T00:00:00Z')), []);
});

test('el texto push solo se obtiene del catálogo y las preferencias requieren activación explícita', () => {
  const assembled = notificationCopy('paperUpdated');
  assert.deepEqual(Object.keys(assembled).sort(), ['body', 'category', 'title']);
  assert.match(assembled.body, /Consulta las novedades/);
  for (const value of ['toString', 'constructor', 'senderName', {title: 'token'}]) assert.equal(notificationCopy(value), null);
  assert.deepEqual(readPush(), {enabled:false, activity:true, reminders:true, paper:true});
  assert.deepEqual(readPush({enabled:'yes', activity:false}), {enabled:false, activity:false, reminders:true, paper:true});
  assert.equal(eventKey('group', 'id'), eventKey('group', 'id'));
  assert.notEqual(eventKey('group,id'), eventKey('group', 'id'));
});

test('el proveedor emulado nunca selecciona FCM real y rechaza hosts no locales', () => {
  const keys = ['FUNCTIONS_EMULATOR', 'FIRESTORE_EMULATOR_HOST', 'FIREBASE_AUTH_EMULATOR_HOST', 'GCLOUD_PROJECT', 'TOCO_NOTIFICATIONS_ENABLED'];
  const before = Object.fromEntries(keys.map(key => [key, process.env[key]]));
  try {
    for (const key of keys) delete process.env[key];
    assert.throws(notificationRuntime, {code: 'failed-precondition'});
    process.env.FUNCTIONS_EMULATOR = 'true';
    process.env.GCLOUD_PROJECT = 'toco-aaae8';
    process.env.TOCO_NOTIFICATIONS_ENABLED = 'true';
    assert.throws(notificationRuntime, {code: 'failed-precondition'});
    process.env.FIRESTORE_EMULATOR_HOST = '127.0.0.1:18080';
    process.env.FIREBASE_AUTH_EMULATOR_HOST = '127.0.0.1:19099';
    assert.equal(notificationRuntime(), 'mock');
    process.env.FIREBASE_AUTH_EMULATOR_HOST = 'example.test:19099';
    assert.throws(notificationRuntime, {code: 'failed-precondition'});
  } finally {
    for (const key of keys) {
      if (before[key] === undefined) delete process.env[key];
      else process.env[key] = before[key];
    }
  }
});
