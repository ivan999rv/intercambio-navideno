import assert from 'node:assert/strict';
import {randomUUID} from 'node:crypto';
import {readFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test from 'node:test';

const project = 'demo-toco-reglas';
const loopback = '127.0.0.1';
const auth = `http://${loopback}:19099/identitytoolkit.googleapis.com/v1`;
const database = `projects/${project}/databases/(default)`;
const documents = `http://${loopback}:18080/v1/${database}/documents`;
const hub = `http://${loopback}:14400`;
const functions = `http://${loopback}:15001/${project}/us-central1`;
const owner = {token: 'owner'};

async function request(url, {method = 'GET', actor, data} = {}) {
  const response = await fetch(url, {
    method, redirect: 'error', signal: AbortSignal.timeout(55000),
    headers: {
      ...(actor && {Authorization: `Bearer ${actor.token}`}),
      ...(data && {'Content-Type': 'application/json'}),
    },
    body: data && JSON.stringify(data),
  });
  const body = await response.text();
  return {status: response.status, body: body && JSON.parse(body)};
}

for (const [key, value] of Object.entries({
  GCLOUD_PROJECT: project, TOCO_TEST_PROJECT: project,
  FIREBASE_AUTH_EMULATOR_HOST: `${loopback}:19099`,
  FIRESTORE_EMULATOR_HOST: `${loopback}:18080`,
  FIREBASE_EMULATOR_HUB: `${loopback}:14400`,
})) {
  assert.equal(process.env[key], value, 'Usa el lanzador aislado con -Backend.');
}
const locator = JSON.parse(await readFile(join(tmpdir(), `hub-${project}.json`), 'utf8'));
assert.ok(locator.origins?.includes(hub));
assert.equal((await request(hub + '/')).body.pid, locator.pid);
const {body: services} = await request(hub + '/emulators');
for (const [name, port] of Object.entries({auth: 19099, firestore: 18080, functions: 15001})) {
  assert.equal(services[name]?.host, loopback);
  assert.equal(services[name]?.port, port);
}

async function expectStatus(promise, status, operation) {
  const result = await promise;
  assert.equal(result.status, status, operation ?? result.body?.error?.status);
  return result.body;
}

async function account(verified = true) {
  const email = `sorteo-${randomUUID()}@example.test`;
  const password = randomUUID();
  const data = {email, password, returnSecureToken: true};
  const created = await expectStatus(request(auth + '/accounts:signUp?key=emulator-key',
    {method: 'POST', data}), 200, 'Alta ficticia');
  if (!verified) return {uid: created.localId, token: created.idToken};
  await expectStatus(request(auth + `/projects/${project}/accounts:update`, {
    method: 'POST', actor: owner, data: {localId: created.localId, emailVerified: true},
  }), 200, 'Verificación de la cuenta ficticia');
  const session = await expectStatus(request(auth + '/accounts:signInWithPassword?key=emulator-key',
    {method:'POST', data}), 200, 'Ingreso ficticio');
  return {uid: created.localId, token: session.idToken};
}

function firestoreValue(value) {
  if (typeof value === 'boolean') return {booleanValue: value};
  if (typeof value === 'number') return {integerValue: String(value)};
  if (value instanceof Date) return {timestampValue: value.toISOString()};
  return {stringValue: value};
}
const docWrite = (path, fields) => ({update: {
  name: `${database}/documents/${path}`,
  fields: Object.fromEntries(Object.entries(fields).map(([key, v]) => [key, firestoreValue(v)])),
}});
const commit = (writes) => request(documents + ':commit', {method:'POST', actor:owner, data:{writes}});
const read = (path, actor = owner) => request(documents + '/' + path, {actor});
const call = (method, actor, fixture, extra = {}) => request(functions + '/' + method, {
  method:'POST', actor, data:{data:{groupId:fixture.groupId, exchangeId:fixture.exchangeId, ...extra}},
});
const key = () => randomUUID().replaceAll('-', '').slice(0, 20);
const stamp = new Date('2026-12-01T12:00:00.000Z');
const date = new Date('2027-12-24T00:00:00.000Z');

async function fixture({status = 'closed', linked = true, restricted = false} = {}) {
  const [admin, member] = await Promise.all([account(), account()]);
  const groupId = key(), exchangeId = key();
  const group = `groups/${groupId}`;
  const exchange = `${group}/exchanges/${exchangeId}`;
  const adminId = `account_${admin.uid}`, memberId = `account_${member.uid}`;
  const dependentId = key(), linkedId = `linked_${member.uid}_${dependentId}`;
  const registration = (id) => `${exchange}/participants/${id}`;
  const writes = [
    docWrite(group, {ownerUid:admin.uid, name:'Grupo de prueba', description:'', createdAt:stamp, updatedAt:stamp}),
    docWrite(exchange, {creatorUid:admin.uid, name:'Intercambio de prueba', description:'', status,
      date, budgetCents:45000, createdAt:stamp, updatedAt:stamp}),
  ];
  for (const [person, id, name, role] of [
    [admin, adminId, 'Cuenta A', 'owner'], [member, memberId, 'Cuenta B', 'member'],
  ]) {
    writes.push(docWrite(`${group}/members/${person.uid}`, {uid:person.uid, displayName:name, role, joinedAt:stamp}),
      docWrite(`users/${person.uid}/memberships/${groupId}`, {groupId, joinedAt:stamp}),
      docWrite(registration(id), {kind:'account', sourceId:person.uid, ownerUid:person.uid, sourceAt:stamp, registeredAt:stamp}));
  }
  const dependentPath = `users/${member.uid}/dependents/${dependentId}`;
  if (linked) {
    const sourceId = `${member.uid}_${dependentId}`;
    const link = `${group}/linkedParticipants/${sourceId}`;
    writes.push(docWrite(dependentPath, {guardianUid:member.uid, displayName:'Persona C', active:true, age:62,
      createdAt:stamp, updatedAt:stamp}),
      docWrite(link, {guardianUid:member.uid, dependentId, membershipJoinedAt:stamp, linkedAt:stamp}),
      docWrite(link + '/details/profile', {displayName:'Persona C', linkedAt:stamp}),
      docWrite(registration(linkedId), {kind:'linked', sourceId, ownerUid:member.uid, sourceAt:stamp, registeredAt:stamp}));
  }
  for (const [id, likes] of [[adminId, 'Libros'], [memberId, 'Plantas'], ...(linked ? [[linkedId, 'Música']] : [])]) {
    writes.push(docWrite(registration(id) + '/private/preferences', {
      likes, preferences:'', ideas:'', registeredAt:stamp, updatedAt:stamp,
    }));
  }
  if (restricted) {
    const recipientId = linked ? linkedId : memberId;
    writes.push(docWrite(`${exchange}/restrictions/${adminId}~${recipientId}`, {giverId:adminId, recipientId, createdAt:stamp}));
  }
  await expectStatus(commit(writes), 200, 'Preparación del intercambio');
  return {groupId, exchangeId, exchange, admin, member, adminId, memberId, linkedId, dependentPath, registration};
}

test('la publicación concurrente es idempotente, atómica y respeta restricciones', async () => {
  const f = await fixture({restricted: true});
  const outsider = await account();
  const unverified = await account(false);
  await expectStatus(call('finalizeDraw', null, f), 401);
  await expectStatus(call('finalizeDraw', unverified, f), 403);
  await expectStatus(call('finalizeDraw', outsider, f), 403);
  await expectStatus(call('finalizeDraw', f.member, f), 403);
  await expectStatus(call('finalizeDraw', f.admin, f, {assignments: []}), 400);
  await expectStatus(call('getMyDrawResult', f.admin, f, {giverId: f.adminId}), 400);
  await expectStatus(call('revealDraw', f.admin, f, {scope: 'all'}), 400);
  const [first, repeat] = await Promise.all([
    expectStatus(call('finalizeDraw', f.admin, f), 200),
    expectStatus(call('finalizeDraw', f.admin, f), 200),
  ]);
  assert.deepEqual(first.result, {status:'drawn'});
  assert.deepEqual(repeat.result, first.result);
  const frozen = await expectStatus(read(f.exchange), 200);
  assert.equal(frozen.fields.drawCount.integerValue, '3');
  const results = (await expectStatus(read(f.exchange + '/assignments'), 200)).documents;
  assert.equal(results.length, 3);
  assert.equal(new Set(results.map((doc) => doc.fields.recipientId.stringValue)).size, 3);
  for (const doc of results) {
    assert.notEqual(doc.name.split('/').at(-1), doc.fields.recipientId.stringValue);
    assert.equal(doc.fields.drawId.stringValue, frozen.fields.drawId.stringValue);
  }
  assert.equal(results.find((doc) => doc.name.endsWith('/' + f.adminId)).fields.recipientId.stringValue, f.memberId);
  await expectStatus(call('finalizeDraw', f.admin, f), 200);
  assert.deepEqual(await expectStatus(read(f.exchange), 200), frozen);
  await expectStatus(read(f.exchange + '/assignments', f.admin), 403);
  await expectStatus(read(f.exchange + '/assignments/' + f.adminId, f.admin), 403);
});

test('el resultado personal y las preferencias se entregan solo a la cuenta autorizada', async () => {
  const f = await fixture({restricted: true});
  const outsider = await account();
  await expectStatus(call('finalizeDraw', f.admin, f), 200);
  const own = await expectStatus(call('getMyDrawResult', f.admin, f, {giverId:f.adminId}), 200);
  assert.deepEqual(own.result, {recipientName:'Cuenta B', notes:{likes:'Plantas', preferences:'', ideas:''},
    budgetCents:45000, deliveryDate:date.getTime()});
  const managed = await expectStatus(call('getMyDrawResult', f.member, f, {giverId:f.linkedId}), 200);
  assert.equal(managed.result.recipientName, 'Cuenta A');
  assert.equal(managed.result.notes.likes, 'Libros');
  await expectStatus(call('getMyDrawResult', f.admin, f, {giverId:f.linkedId}), 403);
  await expectStatus(call('getMyDrawResult', f.member, f, {giverId:f.adminId}), 403);
  await expectStatus(call('getMyDrawResult', outsider, f, {giverId:f.adminId}), 403);
  await expectStatus(read(f.registration(f.memberId) + '/private/preferences', f.admin), 403);

  const names = (await expectStatus(call('getDrawGivers', f.admin, f), 200)).result.givers;
  assert.equal(names.length, 3);
  for (const name of names) assert.deepEqual(Object.keys(name).sort(), ['id','name']);
  await expectStatus(call('getDrawGivers', f.member, f), 403);
  await expectStatus(call('revealDraw', f.member, f, {scope:'all'}), 403);
  await expectStatus(call('revealDraw', outsider, f, {scope:'individual', giverId:f.adminId}), 403);
  const individual = (await expectStatus(call('revealDraw', f.admin, f, {
    scope:'individual', giverId:f.linkedId,
  }), 200)).result.assignments;
  assert.deepEqual(individual, [{giverName:'Persona C', recipientName:'Cuenta A'}]);
  const everyone = (await expectStatus(call('revealDraw', f.admin, f, {scope:'all'}), 200)).result.assignments;
  assert.equal(everyone.length, 3);
  for (const row of everyone) assert.deepEqual(Object.keys(row).sort(), ['giverName','recipientName']);

  await expectStatus(commit([docWrite(f.dependentPath, {
    guardianUid:f.member.uid, displayName:'Persona C', age:62, active:false, createdAt:stamp, updatedAt:stamp,
  })]), 200);
  await expectStatus(call('getMyDrawResult', f.member, f, {giverId:f.linkedId}), 403);
  const stillAssigned = (await expectStatus(call('getMyDrawResult', f.member, f, {giverId:f.memberId}), 200)).result;
  assert.equal(stillAssigned.recipientName, 'Persona C');
  assert.equal(stillAssigned.notes, null);
  await expectStatus(call('revealDraw', f.admin, f, {scope:'all'}), 200);
  await expectStatus(request(auth + `/projects/${project}/accounts:update`, {
    method: 'POST', actor: owner, data: {localId: f.admin.uid, disableUser: true},
  }), 200, 'Desactivación de la cuenta ficticia');
  await expectStatus(call('revealDraw', f.admin, f, {scope:'all'}), 401);
});

test('el sorteo no persiste datos parciales y serializa la edición concurrente del elenco', async () => {
  const impossible = await fixture({linked:false, restricted:true});
  const canceled = await fixture({status:'canceled'});
  for (const f of [impossible, canceled]) {
    await expectStatus(call('finalizeDraw', f.admin, f), 400);
    const raw = await expectStatus(read(f.exchange + '/assignments'), 200);
    assert.equal(raw.documents?.length ?? 0, 0);
    const after = await expectStatus(read(f.exchange), 200);
    assert.equal('drawId' in after.fields, false);
  }

  const f = await fixture();
  const [published, edit] = await Promise.all([
    expectStatus(call('finalizeDraw', f.admin, f), 200),
    request(documents + '/' + f.registration(f.linkedId), {method:'DELETE', actor:f.admin}),
  ]);
  assert.deepEqual(published.result, {status:'drawn'});
  assert.ok(edit.status === 200 || edit.status === 403);
  const assigned = (await expectStatus(read(f.exchange + '/assignments'), 200)).documents;
  assert.equal(assigned.length, edit.status === 200 ? 2 : 3);
  const finalState = await expectStatus(read(f.exchange), 200);
  assert.equal(Number(finalState.fields.drawCount.integerValue), assigned.length);
  if (edit.status === 200) {
    assert.ok(assigned.every((doc) => !doc.name.endsWith('/' + f.linkedId)));
  }
});
