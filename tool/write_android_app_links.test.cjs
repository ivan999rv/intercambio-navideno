'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const {androidAssociation} = require('./write_android_app_links.cjs');

test('App Links exige el SHA-256 y conserva el identificador Android definitivo', () => {
  const full = 'a3:'.repeat(31) + '01';
  const expected = [{relation:['delegate_permission/common.handle_all_urls'],target:{
    namespace:'android_app',package_name:'com.toco.intercambios',sha256_cert_fingerprints:[full.toUpperCase()],
  }}];
  assert.deepEqual(androidAssociation(full),expected);
  assert.deepEqual(androidAssociation(full.replaceAll(':','')),expected);
  assert.throws(() => androidAssociation('12'.repeat(20)));
  assert.throws(() => androidAssociation(undefined));
});
