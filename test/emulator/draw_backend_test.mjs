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
  if (Array.isArray(value)) return {arrayValue:{values:value.map(firestoreValue)}};
  if (value && typeof value === 'object') return {
    mapValue:{fields:Object.fromEntries(Object.entries(value).map(([key, item]) => [key, firestoreValue(item)]))},
  };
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

async function fixture({status = 'closed', linked = true, restricted = false, preferences = true} = {}) {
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
  for (const [id, likes] of preferences ?
      [[adminId, 'Libros'], [memberId, 'Plantas'], ...(linked ? [[linkedId, 'Música']] : [])] : []) {
    writes.push(docWrite(registration(id) + '/private/preferences', {
      likes, preferences:'', ideas:'', registeredAt:stamp, updatedAt:stamp,
    }));
  }
  if (restricted) {
    const recipientId = linked ? linkedId : memberId;
    writes.push(docWrite(`${exchange}/restrictions/${adminId}~${recipientId}`, {giverId:adminId, recipientId, createdAt:stamp}));
  }
  await expectStatus(commit(writes), 200, 'Preparación del intercambio');
  return {groupId, group, exchangeId, exchange, admin, member, adminId, memberId, linkedId, dependentPath, dependentId, registration};
}

async function inclusionFixture() {
  const f = await fixture({linked: false});
  const admin2 = await account();
  const addMember = (user, role, joinedAt = stamp) => docWrite(
    `${f.group}/members/${user.uid}`, {uid:user.uid, displayName:'Cuenta de prueba', role, joinedAt},
  );
  const addProfile = async (user, id = key(), active = true) => {
    await expectStatus(commit([docWrite(`users/${user.uid}/dependents/${id}`, {
      guardianUid:user.uid, displayName:'Persona a cargo', age:25, active, createdAt:stamp, updatedAt:stamp,
    })]), 200);
    return id;
  };
  await expectStatus(commit([addMember(admin2, 'admin')]), 200);
  await addProfile(f.member, f.dependentId);
  const manage = (actor, action, subjectId = f.dependentId, extra = {}) => request(functions + '/manageInclusion', {
    method:'POST', actor, data:{data:{groupId:f.groupId, action, subjectId, ...extra}},
  });
  return {...f, admin2, manage, addMember, addProfile,
    requestPath: id => f.group + '/joinRequests/' + id,
    linkPath: (uid = f.member.uid, id = f.dependentId) => `${f.group}/linkedParticipants/${uid}_${id}`,
    feed: f.group + '/joinEvents',
    inbox: `users/${f.member.uid}/notifications`,
  };
}

test('las solicitudes se crean una sola vez y una resolución concurrente prevalece', async () => {
  const f = await inclusionFixture();
  await expectStatus(call('finalizeDraw', f.admin, f), 200);
  const frozen = await expectStatus(read(f.exchange), 200);
  const assignments = await expectStatus(read(f.exchange + '/assignments'), 200);
  assert.equal(assignments.documents.length, 2);
  const outsider = await account();
  const unverified = await account(false);
  const ownId = await f.addProfile(f.admin);
  await expectStatus(f.manage(null, 'submit'), 401);
  await expectStatus(f.manage(unverified, 'submit'), 403);
  await expectStatus(f.manage(outsider, 'submit'), 403);
  await expectStatus(f.manage(f.admin2, 'submit'), 403);
  await expectStatus(f.manage(f.member, 'submit', f.dependentId, {guardianUid:f.admin.uid}), 400);
  const submitted = await Promise.all([f.manage(f.member, 'submit'), f.manage(f.member, 'submit')]);
  assert.deepEqual(submitted.map(item => item.status).sort(), [200, 409]);
  const created = submitted.find(item => item.status === 200).body.result;
  assert.equal(created.status, 'pending');
  const id = created.requestId;
  await expectStatus(read(f.linkPath(), f.member), 404);
  await expectStatus(read(f.requestPath(id), f.member), 200);
  await expectStatus(read(f.requestPath(id), outsider), 403);
  await expectStatus(f.manage(f.member, 'approve', id), 403);
  await expectStatus(f.manage(f.admin, 'cancel', id), 403);
  const attempts = await Promise.all([f.manage(f.admin, 'approve', id), f.manage(f.admin2, 'approve', id)]);
  assert.deepEqual(attempts.map(item => item.status).sort(), [200, 400]);
  const state = await expectStatus(read(f.requestPath(id), f.admin2), 200);
  assert.equal(state.fields.status.stringValue, 'accepted');
  const link = await expectStatus(read(f.linkPath(), f.member), 200);
  const published = await expectStatus(read(f.linkPath() + '/details/profile', f.admin2), 200);
  assert.deepEqual(published.fields.linkedAt, link.fields.linkedAt);
  assert.deepEqual(Object.keys(published.fields).sort(), ['displayName', 'linkedAt']);
  assert.equal(link.fields.guardianUid.stringValue, f.member.uid);
  await expectStatus(read(f.dependentPath, f.admin2), 403);
  const noticeTypes = (await expectStatus(read(f.inbox, f.member), 200)).documents
    .map((doc) => doc.fields.type.stringValue).sort();
  assert.deepEqual(noticeTypes, ['accepted', 'drawAvailable']);
  await expectStatus(read(f.inbox, f.admin), 403);
  await expectStatus(f.manage(f.member, 'remind', id), 400);
  await expectStatus(f.manage(f.member, 'submit'), 409);
  assert.deepEqual((await expectStatus(f.manage(f.admin, 'submit', ownId), 200)).result, {status:'accepted'});
  await expectStatus(read(f.linkPath(f.admin.uid, ownId), f.member), 200);
  assert.equal((await expectStatus(read(f.group + '/joinRequests'), 200)).documents.length, 1);
  assert.deepEqual(await expectStatus(read(f.exchange), 200), frozen);
  assert.deepEqual(await expectStatus(read(f.exchange + '/assignments'), 200), assignments);
});

test('los recordatorios usan 24 horas del servidor y el historial permite rechazar y cancelar', async () => {
  const f = await inclusionFixture();
  const send = async () => (await expectStatus(f.manage(f.member, 'submit'), 200)).result.requestId;
  const id = await send();
  await expectStatus(f.manage(f.member, 'remind', id), 400);
  await expectStatus(f.manage(f.member, 'remind', id, {requestedAt:'2000-01-01'}), 400);
  const earlier = new Date(Date.now() - 25 * 60 * 60 * 1000);
  const patch = (path, fields) => {
    const write = docWrite(path, fields);
    write.updateMask = {fieldPaths:Object.keys(fields)};
    return write;
  };
  await expectStatus(commit([patch(f.requestPath(id), {requestedAt:earlier})]), 200);
  const reminders = await Promise.all([f.manage(f.member, 'remind', id), f.manage(f.member, 'remind', id)]);
  assert.deepEqual(reminders.map(item => item.status).sort(), [200, 400]);
  const entry = (await expectStatus(read(f.requestPath(id)), 200)).fields;
  assert.equal(entry.reminderCount.integerValue, '1');
  assert.ok(Date.parse(entry.lastReminderAt.timestampValue) > earlier.getTime());
  assert.equal((await expectStatus(read(f.feed, f.admin), 200)).documents.length, 2);
  await expectStatus(f.manage(f.member, 'remind', id), 400);
  await expectStatus(f.manage(f.admin, 'reject', id, {reason:'  Por ahora no  '}), 200);
  await expectStatus(f.manage(f.member, 'submit'), 400);
  await expectStatus(f.manage(f.member, 'remind', id), 400);
  await expectStatus(read(f.linkPath()), 404);
  const inbox = (await expectStatus(read(f.inbox, f.member), 200)).documents;
  assert.equal(inbox[0].fields.reason.stringValue, 'Por ahora no');
  await expectStatus(commit([patch(f.requestPath(id), {resolvedAt:earlier})]), 200);
  const next = await send();
  assert.notEqual(next, id);
  await expectStatus(f.manage(f.member, 'cancel', next), 200);
  await expectStatus(f.manage(f.member, 'remind', next), 400);
  await expectStatus(f.manage(f.admin, 'approve', next), 400);
  const third = await send();
  assert.notEqual(third, next);
  assert.equal((await expectStatus(read(f.group + '/joinRequests'), 200)).documents.length, 3);
});

test('se preservan los vínculos previos y se comprueban actividad y permisos actuales', async () => {
  const f = await inclusionFixture();
  const {manage, member, admin, admin2, requestPath, group, dependentId} = f;
  const send = async (id) => (await expectStatus(manage(member, 'submit', id), 200)).result.requestId;
  const pending = await send(dependentId);
  await expectStatus(commit([f.addMember(admin2, 'member')]), 200);
  await expectStatus(manage(admin2, 'approve', pending), 403);
  await f.addProfile(member, dependentId, false);
  await expectStatus(manage(member, 'remind', pending), 403);
  assert.deepEqual((await expectStatus(manage(admin, 'approve', pending), 200)).result, {status:'canceled'});
  await expectStatus(read(f.linkPath()), 404);
  await expectStatus(manage(member, 'submit'), 403);
  const other = await f.addProfile(member);
  const left = await send(other);
  const membership = `${database}/documents/${group}/members/${member.uid}`;
  await expectStatus(commit([{delete:membership}]), 200);
  await expectStatus(manage(member, 'cancel', left), 403);
  assert.deepEqual((await expectStatus(manage(admin, 'approve', left), 200)).result, {status:'canceled'});
  await expectStatus(read(requestPath(left), member), 403);
  await expectStatus(commit([f.addMember(member, 'member', new Date(stamp.getTime() + 1000))]), 200);
  const oldEpoch = await send(other);
  const newestJoin = new Date(stamp.getTime() + 2000);
  await expectStatus(commit([f.addMember(member, 'member', newestJoin)]), 200);
  assert.deepEqual((await expectStatus(manage(admin, 'approve', oldEpoch), 200)).result, {status:'canceled'});
  const legacy = f.linkPath(member.uid, other);
  await expectStatus(commit([
    docWrite(legacy, {guardianUid:member.uid, dependentId:other, membershipJoinedAt:newestJoin, linkedAt:stamp}),
    docWrite(legacy + '/details/profile', {displayName:'Persona a cargo', linkedAt:stamp}),
  ]), 200);
  await expectStatus(read(legacy + '/details/profile', admin), 200);
  await expectStatus(manage(member, 'submit', other), 409);
  await expectStatus(commit([{delete:`${database}/documents/${legacy}`}]), 200);
  assert.ok(await send(other));
  await expectStatus(read(f.exchange), 200);
});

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
  const drawId = frozen.fields.drawId.stringValue;
  for (const account of [f.admin, f.member]) {
    const inbox = `users/${account.uid}/notifications`;
    const events = await expectStatus(read(inbox, account), 200);
    assert.equal(events.documents.length, 1);
    const notice = await expectStatus(read(`${inbox}/${drawId}`, account), 200);
    assert.deepEqual(Object.keys(notice.fields).sort(),
      ['createdAt', 'exchangeId', 'exchangeName', 'groupId', 'groupName', 'type']);
    assert.equal(notice.fields.type.stringValue, 'drawAvailable');
    assert.equal(notice.fields.exchangeId.stringValue, f.exchangeId);
    await expectStatus(read(`${inbox}/${drawId}`, outsider), 403);
  }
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
  const gifts = (await expectStatus(call('getMyDrawGifts', f.member, f), 200)).result.gifts;
  assert.deepEqual(gifts.map((gift) => gift.id).sort(), [f.linkedId,f.memberId].sort());
  for (const gift of gifts) assert.deepEqual(Object.keys(gift).sort(), ['id','name']);
  await expectStatus(call('getMyDrawGifts', outsider, f), 403);
  await expectStatus(call('getMyDrawResult', f.admin, f, {giverId:f.linkedId}), 403);
  await expectStatus(call('getMyDrawResult', f.member, f, {giverId:f.adminId}), 403);
  await expectStatus(call('getMyDrawResult', outsider, f, {giverId:f.adminId}), 403);
  await expectStatus(read(f.registration(f.memberId) + '/private/preferences', f.admin), 403);

  for (const actor of [f.member, outsider]) {
    await expectStatus(call('getDrawGivers', actor, f), 403);
    await expectStatus(call('revealDraw', actor, f, {scope:'all'}), 400);
    await expectStatus(call('revealDraw', actor, f, {giverId:f.adminId}), 403);
  }

  await expectStatus(commit([docWrite(f.dependentPath, {
    guardianUid:f.member.uid, displayName:'Persona C', age:62, active:false, createdAt:stamp, updatedAt:stamp,
  })]), 200);
  await expectStatus(call('getMyDrawResult', f.member, f, {giverId:f.linkedId}), 403);
  assert.deepEqual((await expectStatus(call('getMyDrawGifts', f.member, f), 200)).result.gifts.map((gift) => gift.id),
    [f.memberId]);
  const stillAssigned = (await expectStatus(call('getMyDrawResult', f.member, f, {giverId:f.memberId}), 200)).result;
  assert.equal(stillAssigned.recipientName, 'Persona C');
  assert.equal(stillAssigned.notes, null);
  await expectStatus(call('revealDraw', f.admin, f, {scope:'all'}), 400);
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

test('solo la asignación concede los campos autorizados actualmente y respeta las omisiones específicas', async () => {
  const f = await fixture({restricted:true});
  const personal = `users/${f.member.uid}/personal/gifts`;
  const dependent = f.dependentPath + '/personal/gifts';
  const specific = f.registration(f.memberId) + '/private/preferences';
  const privateLikes = '  Preferencia privada  ';
  const consent = (values, shared) => ({values, shared, updatedAt:stamp});
  await expectStatus(commit([
    docWrite(personal, consent(
      {age:33, likes:'Gusto general', ideas:'Idea general', wishlist:'Cuaderno', about:'Dato privado', shoeSize:'26', shoeSystem:'MX'},
      ['likes','ideas','wishlist','shoeSize'],
    )),
    docWrite(dependent, consent({avatar:'leaf', about:'Dato del perfil a cargo', avoid:'Evitar dulces'}, ['avatar','age','avoid'])),
    docWrite(specific, {
      likes:privateLikes, ideas:'', shared:['ideas'], registeredAt:stamp, updatedAt:stamp,
    }),
  ]), 200);
  await expectStatus(call('finalizeDraw', f.admin, f), 200);
  await expectStatus(read(personal, f.admin), 403);
  await expectStatus(read(dependent, f.admin), 403);
  await expectStatus(call('getMyDrawResult', f.admin, f, {giverId:f.memberId, includeProfile:true}), 403);
  const own = (await expectStatus(call('getMyDrawResult', f.admin, f,
    {giverId:f.adminId, includeProfile:true}), 200)).result;
  assert.deepEqual(own.notes, {likes:'', preferences:'', ideas:'', wishlist:'Cuaderno'});
  assert.deepEqual(own.profile, {shoeSize:'26', shoeSystem:'MX'});
  const assigned = (await expectStatus(call('getMyDrawResult', f.member, f,
    {giverId:f.memberId, includeProfile:true}), 200)).result;
  assert.deepEqual(assigned.profile, {avatar:'leaf', age:62});
  assert.equal(assigned.notes.avoid, 'Evitar dulces');
  const legacy = (await expectStatus(call('getMyDrawResult', f.member, f, {giverId:f.memberId}), 200)).result;
  assert.equal('profile' in legacy, false);
  await expectStatus(call('revealDraw', f.admin, f, {giverId:f.memberId, includeProfile:true}), 400);
  const adminResult = (await expectStatus(call('revealDraw', f.admin, f, {giverId:f.memberId}), 200)).result;
  assert.deepEqual(adminResult, {giverId:f.memberId, recipientName:'Persona C'});

  // The responsible account can revoke consent after finalization through client rules.
  const revoke = ({update, ...write}) => ({
    ...write, update: {...update, fields:Object.fromEntries(Object.entries(update.fields).filter(([key])=>key !== 'updatedAt'))},
    updateTransforms:[{fieldPath:'updatedAt',setToServerValue:'REQUEST_TIME'}],
  });
  const saveAsMember = writes => request(documents + ':commit', {method:'POST', actor:f.member, data:{writes}});
  const onlyLikes = {likes:privateLikes, ideas:'', registeredAt:stamp, updatedAt:stamp};
  const assignmentsBefore = await expectStatus(read(f.exchange + '/assignments'), 200);
  await expectStatus(saveAsMember([revoke(docWrite(specific, {...onlyLikes, shared:['likes']}))]), 200);
  const afterGrant = (await expectStatus(call('getMyDrawResult', f.admin, f, {giverId:f.adminId}), 200)).result;
  assert.equal(afterGrant.notes.likes, privateLikes);
  await expectStatus(saveAsMember([revoke(docWrite(specific, {...onlyLikes, likes:privateLikes.trim(), shared:['likes']}))]), 200);
  const afterEdit = (await expectStatus(call('getMyDrawResult', f.admin, f, {giverId:f.adminId}), 200)).result;
  assert.equal(afterEdit.notes.likes, privateLikes.trim());
  await expectStatus(saveAsMember([revoke(docWrite(specific, {...onlyLikes, shared:[]}))]), 200);
  const afterRevocation = await expectStatus(read(specific, f.member), 200);
  assert.equal(afterRevocation.fields.likes.stringValue, privateLikes);
  await expectStatus(saveAsMember([revoke(docWrite(dependent,
    consent({avatar:'leaf', about:'Dato del perfil a cargo', avoid:'Evitar dulces'}, [])))]), 200);
  const revoked = (await expectStatus(call('getMyDrawResult', f.member, f,
    {giverId:f.memberId, includeProfile:true}), 200)).result;
  assert.equal('profile' in revoked, false);
  assert.equal(revoked.notes.avoid, undefined);
  assert.deepEqual(await expectStatus(read(f.exchange + '/assignments'), 200), assignmentsBefore);
});

test('una pareja familiar recíproca excluye al administrador sin inscripción y avisa una vez al responsable', async () => {
  const f = await fixture();
  await expectStatus(commit([{delete:`${database}/documents/${f.registration(f.adminId)}`}]), 200);
  assert.deepEqual((await expectStatus(call('finalizeDraw', f.admin, f), 200)).result, {status:'drawn'});
  const rows = (await expectStatus(read(f.exchange + '/assignments'), 200)).documents;
  assert.equal(rows.length, 2);
  const recipients = new Map(rows.map((row) => [row.name.split('/').at(-1), row.fields.recipientId.stringValue]));
  assert.equal(recipients.get(f.memberId), f.linkedId);
  assert.equal(recipients.get(f.linkedId), f.memberId);
  assert.equal(recipients.has(f.adminId), false);
  await expectStatus(call('getMyDrawResult', f.admin, f, {giverId:f.adminId}), 403);
  assert.equal((await expectStatus(read(`users/${f.member.uid}/notifications`,f.member), 200)).documents.length, 1);
  assert.equal((await expectStatus(read(`users/${f.admin.uid}/notifications`,f.admin), 200)).documents?.length ?? 0, 0);
});

test('agotar los intentos uniformes deja sin publicar estado, asignaciones y notificaciones', async () => {
  const f = await fixture({linked:false});
  const population = [f.adminId, f.memberId];
  const writes = [];
  for (let i = 0; i < 20; i++) {
    const uid = key();
    const id = `account_${uid}`;
    population.push(id);
    writes.push(
      docWrite(`${f.group}/members/${uid}`, {uid, role:'member', displayName:`Persona ficticia ${i}`, joinedAt:stamp}),
      docWrite(f.registration(id), {kind:'account', sourceId:uid, ownerUid:uid, sourceAt:stamp, registeredAt:stamp}),
    );
  }
  for (const [index, giverId] of population.entries()) {
    const next = population[(index + 1) % population.length];
    for (const recipientId of population.filter((id) => id !== giverId && id !== next)) {
      writes.push(docWrite(`${f.exchange}/restrictions/${giverId}~${recipientId}`,
        {giverId, recipientId, createdAt:stamp}));
    }
  }
  await expectStatus(commit(writes), 200);
  const response = await expectStatus(call('finalizeDraw', f.admin, f), 429);
  assert.equal(response.error.status, 'RESOURCE_EXHAUSTED');
  assert.equal(response.error.details.reason, 'uniform-sampling-limit');
  assert.equal((await expectStatus(read(f.exchange), 200)).fields.status.stringValue, 'closed');
  assert.equal((await expectStatus(read(f.exchange + '/assignments'), 200)).documents?.length ?? 0, 0);
  for (const actor of [f.admin, f.member]) {
    assert.equal((await expectStatus(read(`users/${actor.uid}/notifications`, actor), 200)).documents?.length ?? 0, 0);
  }
});

test('solo el propietario cambia roles y concede consulta individual con revocación atómica', async () => {
  const f = await fixture({restricted:true});
  const [additional, outsider] = await Promise.all([account(), account()]);
  const memberPath = uid => `${f.group}/members/${uid}`;
  const indexPath = uid => `users/${uid}/memberships/${f.groupId}`;
  const grantPath = uid => `${f.group}/drawGrants/${uid}`;
  const manage = (actor, uid, action) => request(functions + '/manageGroupAccess', {
    method:'POST', actor, data:{data:{groupId:f.groupId, uid, action}},
  });
  const asGroupOwner = (uid, action) => manage(f.admin, uid, action);
  await expectStatus(commit([
    docWrite(memberPath(additional.uid), {uid:additional.uid, displayName:'Otra persona', role:'member', joinedAt:stamp}),
    docWrite(indexPath(additional.uid), {groupId:f.groupId, joinedAt:stamp}),
  ]), 200);
  await expectStatus(manage(f.member, f.member.uid, 'promote'), 403);
  await expectStatus(asGroupOwner(f.admin.uid, 'demote'), 403);
  await expectStatus(asGroupOwner(f.dependentId, 'promote'), 403);
  await expectStatus(asGroupOwner(outsider.uid, 'promote'), 403);
  await expectStatus(asGroupOwner(f.member.uid, 'grant'), 403);
  await expectStatus(asGroupOwner(f.member.uid, 'promote'), 200);
  await expectStatus(asGroupOwner(additional.uid, 'promote'), 200);
  await expectStatus(manage(f.member, f.member.uid, 'grant'), 403);
  await expectStatus(manage(f.member, additional.uid, 'grant'), 403);
  await expectStatus(call('getDrawGivers', f.admin, f), 400);
  await expectStatus(call('finalizeDraw', f.admin, f), 200);
  await expectStatus(call('getDrawGivers', null, f), 401);
  for (const actor of [f.member, additional, outsider]) {
    await expectStatus(call('getDrawGivers', actor, f), 403);
    await expectStatus(call('revealDraw', actor, f, {giverId:f.adminId}), 403);
  }

  await expectStatus(asGroupOwner(f.member.uid, 'grant'), 200);
  await expectStatus(asGroupOwner(additional.uid, 'grant'), 200);
  for (const actor of [f.admin, f.member, additional]) {
    const summary = (await expectStatus(call('getDrawGivers', actor, f), 200)).result;
    assert.equal(summary.givers.length, 3);
    assert.deepEqual(Object.keys(summary), ['givers']);
    for (const giver of summary.givers) assert.deepEqual(Object.keys(giver).sort(), ['id', 'name']);
    const row = (await expectStatus(call('revealDraw', actor, f, {giverId:f.adminId}), 200)).result;
    assert.deepEqual(row, {giverId:f.adminId, recipientName:'Cuenta B'});
    await expectStatus(read(f.exchange + '/assignments', actor), 403);
    await expectStatus(read(f.registration(f.memberId) + '/private/preferences', actor === f.member ? additional : actor), 403);
    await expectStatus(call('revealDraw', actor, f, {giverIds:[f.adminId, f.memberId]}), 400);
  }
  await expectStatus(call('getMyDrawResult', additional, f, {giverId:f.adminId, includeProfile:true}), 403);
  await expectStatus(asGroupOwner(f.member.uid, 'revoke'), 200);
  await expectStatus(call('getDrawGivers', f.member, f), 403);
  await expectStatus(call('revealDraw', f.member, f, {giverId:f.adminId}), 403);
  assert.equal((await expectStatus(read(memberPath(f.member.uid)), 200)).fields.role.stringValue, 'admin');
  await expectStatus(asGroupOwner(f.member.uid, 'grant'), 200);
  await expectStatus(asGroupOwner(f.member.uid, 'demote'), 200);
  await expectStatus(read(grantPath(f.member.uid)), 404);
  await expectStatus(asGroupOwner(f.member.uid, 'promote'), 200);
  await expectStatus(call('getDrawGivers', f.member, f), 403);

  await expectStatus(manage(additional, additional.uid, 'leave'), 200);
  await expectStatus(call('getDrawGivers', additional, f), 403);
  await expectStatus(read(grantPath(additional.uid)), 404);
  await expectStatus(read(indexPath(additional.uid)), 404);
  const events = (await expectStatus(read(f.group + '/groupAccessEvents', f.admin), 200)).documents;
  assert.ok(events.some(({fields}) => fields.action.stringValue === 'leave' && fields.permissionChanged.booleanValue));
  assert.ok(events.some(({fields}) => fields.action.stringValue === 'demote' && fields.permissionChanged.booleanValue));
  for (const {fields} of events) assert.deepEqual(Object.keys(fields).sort(),
    fields.action.stringValue === 'reveal' ? ['action', 'actorUid', 'createdAt', 'exchangeId'] :
      ['action', 'actorUid', 'createdAt', 'permissionChanged', 'subjectUid']);
});

test('el sorteo incluye perfiles básicos y deja incorporar preferencias después de finalizar', async () => {
  const f = await fixture({restricted:true, preferences:false});
  await expectStatus(call('finalizeDraw', f.admin, f), 200);
  const managedGifts = (await expectStatus(call('getMyDrawGifts', f.member, f), 200)).result.gifts;
  assert.deepEqual(managedGifts.map(({id}) => id).sort(), [f.memberId, f.linkedId].sort());
  const readOwn = async () => (await expectStatus(call('getMyDrawResult', f.admin, f,
    {giverId:f.adminId, includeProfile:true}), 200)).result;
  assert.equal((await readOwn()).recipientName, 'Cuenta B');
  assert.equal((await readOwn()).notes, null);
  const specific = f.registration(f.memberId) + '/private/preferences';
  const entry = docWrite(specific, {likes:'Rompecabezas', shared:['likes'], registeredAt:stamp});
  entry.updateTransforms = [{fieldPath:'updatedAt', setToServerValue:'REQUEST_TIME'}];
  const save = actor => request(documents + ':commit', {method:'POST', actor, data:{writes:[entry]}});
  await expectStatus(save(f.admin), 403);
  await expectStatus(save(f.member), 200);
  assert.equal((await readOwn()).notes.likes, 'Rompecabezas');
});

test('la viabilidad previa no publica resultados y los estados anteriores se pueden sortear', async () => {
  const f = await fixture({status:'draft', restricted:true});
  const other = `${f.exchange}/restrictions/${f.linkedId}~${f.adminId}`;
  await expectStatus(commit([docWrite(other, {giverId:f.linkedId, recipientId:f.adminId, createdAt:stamp})]), 200);
  await expectStatus(call('checkDraw', f.member, f), 403);
  const impossible = await expectStatus(call('checkDraw', f.admin, f), 200);
  assert.equal(impossible.result.feasible, false);
  assert.equal((await expectStatus(read(f.exchange + '/assignments'), 200)).documents?.length ?? 0, 0);
  await expectStatus(commit([{delete:`${database}/documents/${other}`}]), 200);
  assert.equal((await expectStatus(call('checkDraw', f.admin, f), 200)).result.feasible, true);
  await expectStatus(call('finalizeDraw', f.admin, f), 200);
  const open = await fixture({status:'open', linked:false});
  await expectStatus(call('finalizeDraw', open.admin, open), 200);
});

test('los gustos compartidos se consultan antes del sorteo sin acceso a los datos privados', async () => {
  const f = await fixture({status:'draft'});
  const recipient = `users/${f.member.uid}/personal/gifts`;
  const specific = f.registration(f.memberId) + '/private/preferences';
  await expectStatus(commit([
    docWrite(recipient, {values:{likes:'General', wishlist:'Cuaderno', about:'Privado'}, shared:['likes','wishlist'], updatedAt:stamp}),
    docWrite(specific, {likes:'Específico', ideas:'Solo titular', shared:['likes'], registeredAt:stamp, updatedAt:stamp}),
  ]), 200);
  const response = await expectStatus(call('getParticipantPreferences', f.admin, f, {giverId:f.memberId}), 200);
  assert.deepEqual(response.result, {notes:{likes:'Específico', preferences:'', ideas:'', wishlist:'Cuaderno'}});
  await expectStatus(call('getParticipantPreferences', f.member, f, {giverId:f.adminId}), 403);
  await expectStatus(read(specific, f.admin), 403);
  const manage = (action) => request(functions + '/manageGroupAccess', {method:'POST', actor:f.admin,
    data:{data:{groupId:f.groupId, uid:f.member.uid, action}}});
  await expectStatus(manage('promote'), 200);
  await expectStatus(call('getParticipantPreferences', f.member, f, {giverId:f.adminId}), 200);
  await expectStatus(call('getDrawGivers', f.member, f), 403);
  await expectStatus(manage('demote'), 200);
  await expectStatus(call('getParticipantPreferences', f.member, f, {giverId:f.adminId}), 403);
});

test('propietarios y administradores vigentes eliminan el intercambio y limpian resultados y avisos ante reintentos', async () => {
  const f = await fixture({restricted:true});
  const different = f.group + '/exchanges/diferente';
  const general = `users/${f.member.uid}/personal/gifts`;
  await expectStatus(commit([
    docWrite(different, {name:'Otro intercambio', status:'draft'}),
    docWrite(general, {values:{likes:'General'}, shared:['likes'], updatedAt:stamp}),
  ]), 200);
  await expectStatus(call('finalizeDraw', f.admin, f), 200);
  const drawId = (await expectStatus(read(f.exchange), 200)).fields.drawId.stringValue;
  const notice = `users/${f.member.uid}/notifications/${drawId}`;
  const receipt = `users/${f.member.uid}/notificationReads/${drawId}`;
  await expectStatus(commit([docWrite(receipt, {readAt:stamp})]), 200);
  await expectStatus(call('deleteExchange', null, f), 401);
  await expectStatus(call('deleteExchange', f.member, f), 403);
  const changeRole = action => request(functions + '/manageGroupAccess', {method:'POST', actor:f.admin,
    data:{data:{groupId:f.groupId, uid:f.member.uid, action}}});
  await expectStatus(changeRole('promote'), 200);
  await expectStatus(changeRole('demote'), 200);
  await expectStatus(call('deleteExchange', f.member, f), 403);
  await expectStatus(changeRole('promote'), 200);
  await Promise.all([f.admin, f.member].map(actor => expectStatus(call('deleteExchange', actor, f), 200)));
  await expectStatus(changeRole('demote'), 200);
  await expectStatus(call('deleteExchange', f.member, f), 403);
  await expectStatus(call('deleteExchange', f.admin, f), 200);
  for (const path of [f.exchange, f.registration(f.adminId), f.registration(f.memberId) + '/private/preferences',
      f.exchange + '/assignments/' + f.adminId, f.exchange + '/restrictions/' + f.adminId + '~' + f.linkedId, notice, receipt]) {
    await expectStatus(read(path), 404);
  }
  await expectStatus(call('getMyDrawResult', f.admin, f, {giverId:f.adminId}), 403);
  await expectStatus(call('revealDraw', f.admin, f, {giverId:f.adminId}), 400);
  for (const path of [f.group, different, general, f.dependentPath]) await expectStatus(read(path), 200);
  const canceled = await fixture({status:'canceled', linked:false});
  await expectStatus(call('deleteExchange', canceled.admin, canceled), 200);
  const draft = await fixture({status:'draft', linked:false});
  await Promise.all([expectStatus(call('deleteExchange', draft.admin, draft), 200),
    call('finalizeDraw', draft.admin, draft).then(({status}) => assert.ok([200,400,404].includes(status)))]);
  await expectStatus(read(draft.exchange), 404);
});

test('una eliminación interrumpida bloquea los papelitos y un administrador vigente reanuda el registro pendiente', async () => {
  const f = await fixture({restricted:true});
  await expectStatus(call('finalizeDraw', f.admin, f), 200);
  const drawId = (await expectStatus(read(f.exchange), 200)).fields.drawId.stringValue;
  const tombstone = `${f.group}/exchangeDeletions/${f.exchangeId}`;
  const source = docWrite(f.exchange, {status:'deleting'});
  source.updateMask = {fieldPaths:['status']};
  await expectStatus(commit([
    source,
    docWrite(tombstone, {drawId, uids:[f.admin.uid, f.member.uid]}),
    {delete:`${database}/documents/${f.exchange}/assignments/${f.adminId}`},
  ]), 200);

  await expectStatus(read(f.registration(f.memberId), f.member), 403);
  await expectStatus(call('getMyDrawResult', f.member, f, {giverId:f.memberId}), 400);
  await expectStatus(call('deleteExchange', f.member, f), 403);
  await expectStatus(request(functions + '/manageGroupAccess', {method:'POST', actor:f.admin,
    data:{data:{groupId:f.groupId, uid:f.member.uid, action:'promote'}}}), 200);
  await expectStatus(call('deleteExchange', f.member, f), 200);
  await expectStatus(read(f.exchange), 404);
  await expectStatus(read(`users/${f.member.uid}/notifications/${drawId}`), 404);
  const completed = await expectStatus(read(tombstone), 200);
  assert.deepEqual(Object.keys(completed.fields), ['completedAt']);
});
