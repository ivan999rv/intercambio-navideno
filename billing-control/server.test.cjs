'use strict';

const assert = require('node:assert/strict');
const {generateKeyPairSync, sign} = require('node:crypto');
const {Readable} = require('node:stream');
const test = require('node:test');
const {OAuth2Client} = require('google-auth-library');
const {configuration, verifyPush, budgetReceiver, cloud} = require('./server.cjs');

const env = {K_SERVICE:'toco-billing-control',TOCO_CONTROL_PROJECT:'toco-control-test',
  TOCO_CONTROL_BUCKET:'toco-control-test-state',TOCO_BUDGET_SUBSCRIPTION:'projects/toco-control-test/subscriptions/toco-budget',
  TOCO_PROJECT_NUMBER:'123456',TOCO_BILLING_ACCOUNT:'ABCDEF-ABCDEF-ABCDEF',
  TOCO_BUDGET_ID:'657e38a8-c891-4260-a57a-ad4b7e1003f9'};
const arm = {TOCO_CONTROL_MODE:'armed',TOCO_SCOPE_ETAG:'reviewed',TOCO_ARMED_AFTER:'2026-12-07T12:00:00Z'};

test('inicia en simulación y exige revisión y fecha explícitas para armar', () => {
  assert.equal(configuration(env).mode,'observe');
  assert.equal(configuration({...env,...arm}).mode,'armed');
  assert.throws(() => configuration({...env,...arm,TOCO_SCOPE_ETAG:''}));
  assert.throws(() => configuration({...env,...arm,TOCO_ARMED_AFTER:'2026-02-30T00:00:00Z'}));
  assert.throws(() => configuration({...env,TOCO_CONTROL_PROJECT:'toco-aaae8'}));
  assert.throws(() => configuration({...env,TOCO_BUDGET_SUBSCRIPTION:'projects/toco-aaae8/subscriptions/toco-budget'}));
});

test('valida firma, audiencia y la identidad OIDC exclusiva de Pub/Sub', async () => {
  const config = configuration(env);
  const verifier = new OAuth2Client();
  const {privateKey, publicKey} = generateKeyPairSync('rsa',{modulusLength:2048});
  verifier.getFederatedSignonCertsAsync = async () => ({certs:{test:publicKey.export({type:'spki',format:'pem'})}});
  const encode = value => Buffer.from(JSON.stringify(value)).toString('base64url');
  const now = Math.floor(Date.now()/1000);
  function signed(overrides = {}) {
    const header = encode({kid:'test',alg:'RS256',typ:'JWT'});
    const claims = encode({iss:'https://accounts.google.com',aud:'https://toco-billing-control.invalid/pubsub',
      sub:'10000000001',iat:now,exp:now+60,email:config.pushEmail,email_verified:true,...overrides});
    return `Bearer ${header}.${claims}.${sign('RSA-SHA256',Buffer.from(`${header}.${claims}`),privateKey).toString('base64url')}`;
  }
  const authorize = verifyPush(config,verifier);
  assert.equal(await authorize(signed()),true);
  for (const token of [undefined,'Bearer fake.fake.fake',signed({email:config.runtimeEmail}),
    signed({email_verified:false}),signed({aud:'wrong'}),signed({iss:'https://fake.example'}),signed({iat:now-600,exp:now-400})]) {
    assert.equal(await authorize(token),false);
  }
});

test('el receptor descarta cargas inválidas y solo reintenta errores operativos', async () => {
  const log = {log:()=>{},error:()=>{}};
  async function deliver(body, outcome, admissible = true) {
    const request = Object.assign(Readable.from([Buffer.from(body)]),{method:'POST',url:'/budget',headers:{}});
    let status;
    let invoked = 0;
    const handler = budgetReceiver(async () => admissible,async notice => {
      invoked++;
      assert.deepEqual(notice,{});
      if (outcome instanceof Error) throw outcome;
      return outcome;
    },log);
    await handler(request,{writeHead(code) { status=code; return this; },end() {}});
    return {status,invoked};
  }
  assert.deepEqual(await deliver('{}','would-unlink',false),{status:401,invoked:0});
  assert.deepEqual(await deliver('{','ignored'),{status:204,invoked:0});
  assert.deepEqual(await deliver('x'.repeat(32001),'ignored'),{status:204,invoked:0});
  assert.deepEqual(await deliver('{}','scope-mismatch'),{status:204,invoked:1});
  assert.deepEqual(await deliver('{}',new Error('Temporary failure')),{status:503,invoked:1});
});

test('el adaptador solo puede desvincular Tocó y en simulación bloquea incluso la llamada directa', async () => {
  const calls = [];
  const fetcher = async (url, options) => {
    calls.push({url,options});
    return Response.json(url.includes('metadata.google.internal') ? {access_token:'fake',expires_in:3600} : {});
  };
  assert.throws(() => cloud(configuration(env),fetcher).unlink());
  assert.equal(calls.length,0);
  await cloud({...configuration({...env,...arm}),project:'otro-proyecto'},fetcher).unlink();
  assert.equal(calls.length,2);
  assert.equal(calls[1].url,'https://cloudbilling.googleapis.com/v1/projects/toco-aaae8/billingInfo');
  assert.equal(calls[1].options.method,'PUT');
  assert.deepEqual(JSON.parse(calls[1].options.body),{billingAccountName:''});
});
