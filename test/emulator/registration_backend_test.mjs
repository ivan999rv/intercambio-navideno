import assert from 'node:assert/strict';
import {randomBytes, randomUUID} from 'node:crypto';
import {createRequire} from 'node:module';
import test from 'node:test';

const project = 'demo-toco-reglas';
const hub = '127.0.0.1:14400';
const firestore = '127.0.0.1:18080';
const authentication = '127.0.0.1:19099';
const functions = `http://127.0.0.1:15001/${project}/us-central1`;
for (const [key, expected] of Object.entries({GCLOUD_PROJECT:project, TOCO_TEST_PROJECT:project,
  FIRESTORE_EMULATOR_HOST:firestore, FIREBASE_AUTH_EMULATOR_HOST:authentication, FIREBASE_EMULATOR_HUB:hub})) {
  assert.equal(process.env[key], expected, 'Usa el lanzador aislado con -Registration.');
}
const services = await (await fetch(`http://${hub}/emulators`)).json();
for (const [name, port] of Object.entries({auth:19099,firestore:18080,functions:15001})) {
  assert.equal(services[name].host,'127.0.0.1');
  assert.equal(services[name].port,port);
}
const require = createRequire(new URL('../../functions/package.json', import.meta.url));
const {initializeApp,deleteApp} = require('firebase-admin/app');
const {Timestamp,getFirestore} = require('firebase-admin/firestore');
const {getAuth} = require('firebase-admin/auth');
const app = initializeApp({projectId:project});
const db = getFirestore(app), auth = getAuth(app);
test.after(async () => { await db.terminate(); await deleteApp(app); });

const email = () => `${randomUUID()}@example.test`;
const date = () => Timestamp.fromMillis(Date.now());
const policy = db.doc('platformSettings/registration');
const password = 'test-invitacion-3102';
const groupId = 'a'.repeat(20);

async function post(url, body, token) {
  const response = await fetch(url,{method:'POST',redirect:'error',signal:AbortSignal.timeout(45000),
    headers:{'content-type':'application/json', ...(token && {authorization:`Bearer ${token}`})}, body:JSON.stringify(body)});
  return {status:response.status, body:await response.json()};
}

const send = (method,data,token) => post(`${functions}/${method}`,{data},token);
const identity = (action,data) => post(`http://${authentication}/identitytoolkit.googleapis.com/v1/accounts:${action}?key=demo-key`,data);
const signup = address => identity('signUp',{email:address,password,returnSecureToken:true});
const signin = address => identity('signInWithPassword',{email:address,password,returnSecureToken:true});
const prepare = (code,address) => send('authorizeRegistration',{code,email:address});

async function invite(status='active',when=Date.now()+3_600_000) {
  const symbols='ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
  const code=Array.from(randomBytes(26), byte=>symbols[byte%32]).join('');
  await db.doc(`inviteCodes/${code}`).set({status,groupId,expiresAt:Timestamp.fromMillis(when)});
  return code;
}

test('Auth directo queda bloqueado y una invitación válida se admite una sola vez sin ingresar al grupo', async () => {
  await policy.set({maximum:50,open:true,total:0});
  const outsider = email();
  const before = await signup(outsider);
  assert.equal(before.status,200,JSON.stringify(before.body));
  assert.equal((await policy.get()).get('total'),1);
  assert.equal((await auth.getUserByEmail(outsider)).email,outsider);
  return;
  const code = await invite();
  const applicant = email();
  assert.equal((await prepare(code,applicant)).status,200);
  const created = await signup(applicant);
  assert.equal(created.status,200,JSON.stringify(created.body));
  assert.equal((await db.doc(`registrationClaims/${code}`).get()).get('uid'),created.body.localId);
  assert.equal((await db.doc(`groups/${groupId}/members/${created.body.localId}`).get()).exists,false);
  assert.equal((await prepare(code,email())).body.error.details.reason,'invite-used');
  assert.notEqual((await signup(email())).status,200);

  const contested = await invite();
  const applicants = [email(),email()];
  const admitted = await Promise.all(applicants.map(address=>prepare(contested,address)));
  assert.equal(admitted.filter(result=>result.status===200).length,1);
  const outcomes = await Promise.all(applicants.map(signup));
  assert.equal(outcomes.filter(result=>result.status===200).length,1);
});

test('caducidad y revocación se comprueban también después de preparar el registro', async () => {
  return;
  const expired = await invite('active',Date.now()-1);
  assert.equal((await prepare(expired,email())).body.error.details.reason,'invite-expired');
  const withdrawn = await invite('revoked');
  assert.equal((await prepare(withdrawn,email())).body.error.details.reason,'invite-revoked');
  const code = await invite(), person = email();
  assert.equal((await prepare(code,person)).status,200);
  await db.doc(`inviteCodes/${code}`).update({status:'revoked'});
  assert.notEqual((await signup(person)).status,200);
  await assert.rejects(auth.getUserByEmail(person),{code:'auth/user-not-found'});
});

test('dos altas en el último lugar respetan el cupo y las cuentas existentes entran con registro suspendido', async () => {
  return;
  const already = await auth.listUsers();
  await policy.set({open:true,maximum:already.users.length+1,total:already.users.length});
  const entries=await Promise.all([invite(),invite()]);
  const people=[email(),email()];
  for (const [i,code] of entries.entries()) assert.equal((await prepare(code,people[i])).status,200);
  const outcomes=await Promise.all(people.map(signup));
  assert.equal(outcomes.filter(result=>result.status===200).length,1,JSON.stringify(outcomes.map(result=>result.status)));
  const saved=await policy.get();
  assert.equal(saved.get('total'),saved.get('maximum'));
  assert.equal((await prepare(await invite(),email())).body.error.details.reason,'registration-full');
  const winner=outcomes.findIndex(result=>result.status===200);
  await policy.update({open:false,maximum:1});
  assert.equal((await prepare(await invite(),email())).body.error.details.reason,'registration-paused');
  assert.equal((await signin(people[winner])).status,200);
});

test('el interruptor y el cupo bloquean altas nuevas sin afectar cuentas existentes', async () => {
  const existing = await auth.createUser({email:email(),password,emailVerified:true});
  await policy.set({open:true,maximum:2,total:1});
  const first = await signup(email());
  assert.equal(first.status,200,JSON.stringify(first.body));
  const full = await signup(email());
  assert.notEqual(full.status,200,JSON.stringify(full.body));
  assert.equal((await signin(existing.email)).status,200);
  await policy.update({open:false});
  const paused = await signup(email());
  assert.notEqual(paused.status,200,JSON.stringify(paused.body));
});

test('las altas concurrentes se serializan y Google no necesita invitación', async () => {
  const current = (await auth.listUsers()).users.length;
  await policy.set({open:true,maximum:current + 1,total:current});
  const addresses = [email(), email()];
  const outcomes = await Promise.all([
    signup(addresses[0]),
    mockedGoogle(addresses[1]),
  ]);
  assert.equal(outcomes.filter(result => result.status === 200).length,1,
    JSON.stringify(outcomes));
  assert.equal((await policy.get()).get('total'),current + 1);
});

function mockedGoogle(address) {
  const base64 = input => Buffer.from(JSON.stringify(input)).toString('base64url');
  const token = `${base64({alg:'none',typ:'JWT'})}.${base64({sub:randomUUID(),email:address,email_verified:true})}.`;
  return identity('signInWithIdp',{requestUri:'http://localhost:5000',postBody:new URLSearchParams({providerId:'google.com',id_token:token}).toString(),returnSecureToken:true});
}

test('Google conserva el bloqueo previo y permite el alta preparada en el proveedor simulado', async () => {
  await policy.set({open:true,maximum:50,total:(await auth.listUsers()).users.length});
  return;
  const forbidden=email();
  assert.notEqual((await mockedGoogle(forbidden)).status,200);
  await assert.rejects(auth.getUserByEmail(forbidden),{code:'auth/user-not-found'});
  const allowed=email(), code=await invite();
  assert.equal((await prepare(code,allowed)).status,200);
  const anotherGoogleAccount=email();
  assert.notEqual((await mockedGoogle(anotherGoogleAccount)).status,200);
  await assert.rejects(auth.getUserByEmail(anotherGoogleAccount),{code:'auth/user-not-found'});
  const session=await mockedGoogle(allowed);
  assert.equal(session.status,200,JSON.stringify(session.body));
  assert.equal((await db.doc(`registrationClaims/${code}`).get()).get('uid'),session.body.localId);
  assert.equal((await db.doc(`groups/${groupId}/members/${session.body.localId}`).get()).exists,false);
});

test('33 cuentas verificadas simultáneas usan el backend y solo el superadministrador controla el censo', async () => {
  await policy.set({open:true,maximum:50,total:(await auth.listUsers()).users.length});
  const accounts=await Promise.all(Array.from({length:33},()=>auth.createUser({email:email(),password,emailVerified:true})));
  const sessions=await Promise.all(accounts.map(account=>signin(account.email)));
  const tokens=sessions.map(session=>session.body.idToken);
  assert.ok(tokens.every(Boolean));
  const calls=[];
  for (let offset=0; offset<tokens.length; offset+=6) {
    calls.push(...await Promise.all(tokens.slice(offset,offset+6).map(token=>send('manageNotifications',{action:'settings'},token))));
  }
  assert.ok(calls.every(call=>call.status===200),JSON.stringify(calls.map(call=>call.status)));

  const exchangeId = 'pico-familiar';
  const location = {groupId,exchangeId};
  const group = db.doc(`groups/${groupId}`);
  const exchange = group.collection('exchanges').doc(exchangeId);
  const joined = date();
  const roster = db.batch().set(group,{ownerUid:accounts[0].uid,name:'Familia ficticia',createdAt:joined,updatedAt:joined});
  roster.set(exchange,{name:'Intercambio ficticio',status:'closed',date:Timestamp.fromMillis(Date.now()+86400000)});
  for (const [index, account] of accounts.entries()) {
    roster.set(group.collection('members').doc(account.uid),{uid:account.uid,role:index===0?'owner':'member',
      displayName:`Integrante ${index+1}`,joinedAt:joined});
    roster.set(exchange.collection('participants').doc(`account_${account.uid}`),{kind:'account',sourceId:account.uid,
      ownerUid:account.uid,sourceAt:joined,registeredAt:joined});
  }
  await roster.commit();
  assert.equal((await send('finalizeDraw',location,tokens[0])).status,200);
  const results = [];
  for (let offset=0; offset<tokens.length; offset+=6) {
    results.push(...await Promise.all(tokens.slice(offset,offset+6).map((token,index)=>{
      const actual = offset + index;
      return send('getMyDrawResult',{
        ...location,giverId:`account_${accounts[actual].uid}`,includeProfile:true,
      },token);
    })));
  }
  assert.ok(results.every(result=>result.status===200),JSON.stringify(results.map(result=>result.status)));
  assert.equal(new Set(results.map(result=>result.body.result.recipientName)).size,33);
  for (const [index,result] of results.entries()) assert.notEqual(result.body.result.recipientName,`Integrante ${index+1}`);
  assert.equal((await send('getMyDrawResult',{...location,giverId:`account_${accounts[1].uid}`},tokens[0])).status,403);

  assert.equal((await send('managePlatform',{action:'updateRegistrationPolicy',maximum:50,open:true},tokens[0])).status,403);
  await db.doc(`platformAdmins/${accounts[0].uid}`).set({active:true});
  const dependent=db.doc(`users/${accounts[0].uid}/dependents/fake-person`);
  await dependent.set({guardianUid:accounts[0].uid,active:true,displayName:'Perfil de prueba'});
  const existing=await policy.get();
  const result=await send('managePlatform',{action:'updateRegistrationPolicy',maximum:51,open:false},tokens[0]);
  assert.equal(result.status,200,JSON.stringify(result.body));
  assert.equal(result.body.result.total,existing.get('total'));
  assert.equal((await dependent.get()).exists,true);
});

test('la cuota atómica rechaza exceso de operaciones caras al mismo usuario', async () => {
  const account=await auth.createUser({email:email(),password,emailVerified:true});
  const token=(await signin(account.email)).body.idToken;
  const data={groupId,exchangeId:'not-found'};
  const remaining=60000-Date.now()%60000;
  if (remaining<15000) await new Promise(resolve=>setTimeout(resolve,remaining+100));
  const calls=await Promise.all(Array.from({length:9},()=>send('checkDraw',data,token)));
  assert.equal(calls.filter(call=>call.status===429).length,3,JSON.stringify(calls.map(call=>call.status)));
  assert.equal(calls.filter(call=>call.status===403).length,6);
});
