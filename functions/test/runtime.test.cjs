'use strict';
const assert = require('node:assert/strict');
const test = require('node:test');
const {workspaceRuntime, callableOptions, drawOptions, scheduleOptions, permanentEventError, productionServiceAccount} = require('../lib/runtime.js');

test('producción exige proyecto y configuración explícitos; cualquier mezcla se bloquea', () => {
  const live = {TOCO_ENV:'production', GCLOUD_PROJECT:'toco-aaae8'};
  const local = {FUNCTIONS_EMULATOR:'true',GCLOUD_PROJECT:'demo-toco-reglas',
    FIRESTORE_EMULATOR_HOST:'127.0.0.1:18080', FIREBASE_AUTH_EMULATOR_HOST:'localhost:19099'};
  assert.equal(workspaceRuntime(live),'production');
  assert.equal(workspaceRuntime({TOCO_ENV:'production',FIREBASE_CONFIG:'{"projectId":"toco-aaae8"}'}),'production');
  assert.equal(workspaceRuntime(local),'local');
  for (const env of [{}, {...live,GCLOUD_PROJECT:'demo-toco-reglas'}, {...local,TOCO_ENV:'production'},
    {...live,FIRESTORE_EMULATOR_HOST:'127.0.0.1:8080'}, {...local,FIREBASE_AUTH_EMULATOR_HOST:'example.test:19099'},
    {...live,GOOGLE_CLOUD_PROJECT:'demo-toco-reglas'}, {...live,FIREBASE_CONFIG:'{"projectId":"another-project"}'},
    {...live,FIREBASE_CONFIG:'malformed'}]) {
    assert.equal(workspaceRuntime(env),null);
  }
});

test('los límites permiten un pico de 33 y el sorteo serializa cada instancia', () => {
  assert.ok(callableOptions.maxInstances*callableOptions.concurrency >= 33);
  for (const options of [callableOptions,drawOptions,scheduleOptions]) assert.equal(options.minInstances,0);
  assert.equal(drawOptions.concurrency,1);
  assert.equal(scheduleOptions.maxInstances,1);
  assert.equal(callableOptions.serviceAccount,productionServiceAccount);
  assert.equal(permanentEventError({code:7}),true);
  assert.equal(permanentEventError({code:'unavailable'}),false);
});

test('el entry point de producción excluye el reloj de pruebas', () => {
  assert.equal(require('../lib/index.js').testNotificationClock,undefined);
  assert.equal(typeof require('../lib/local.js').testNotificationClock,'function');
});
