'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const {bootstrapArguments, requireClosedSignups} = require('../tools/bootstrap-production.cjs');

const production = {TOCO_PROVISION_CONFIRM: 'toco-aaae8', GOOGLE_CLOUD_PROJECT: 'toco-aaae8'};

test('el arranque de producción exige confirmación, UID y un entorno sin emuladores', () => {
  assert.deepEqual(bootstrapArguments(production, ['--check','candidate']), {operation:'--check',uid:'candidate'});
  assert.throws(() => bootstrapArguments(production, ['--initialize','../candidate']));
  for (const env of [{}, {...production,GCLOUD_PROJECT:'demo-toco'}, {...production,FIREBASE_CONFIG:'{}'},
    {...production,FIREBASE_AUTH_EMULATOR_HOST:'localhost:9099'}, {...production,FIRESTORE_EMULATOR_HOST:'localhost:8080'}]) {
    assert.throws(() => bootstrapArguments(env, ['--initialize','candidate']));
  }
});

test('el alta inicial se bloquea si Identity Platform no confirma altas cerradas', async () => {
  const credential = {getAccessToken: async () => ({access_token:'test'})};
  const request = config => async (url, options) => {
    assert.equal(url,'https://identitytoolkit.googleapis.com/admin/v2/projects/toco-aaae8/config');
    assert.equal(options.method,undefined);
    assert.equal(options.redirect,'error');
    return Response.json(config);
  };
  const closed = {subtype:'IDENTITY_PLATFORM', client:{permissions:{disabledUserSignup:true}}};
  await requireClosedSignups(credential,request(closed));
  await assert.rejects(requireClosedSignups(credential,request({...closed,subtype:'FIREBASE_AUTH'})));
  await assert.rejects(requireClosedSignups(credential,request({subtype:'IDENTITY_PLATFORM'})));
  await assert.rejects(requireClosedSignups(credential,async () => new Response('',{status:403})),/HTTP 403/);
});
