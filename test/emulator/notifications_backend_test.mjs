import assert from 'node:assert/strict';
import {randomUUID} from 'node:crypto';
import {readFile} from 'node:fs/promises';
import {createRequire} from 'node:module';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import test from 'node:test';
import {setTimeout as wait} from 'node:timers/promises';

const project = 'demo-toco-reglas';
const host = '127.0.0.1';
const hub = `http://${host}:14400`;
const api = `http://${host}:15001/${project}/us-central1`;
const identity = `http://${host}:19099/identitytoolkit.googleapis.com/v1`;
const dbUrl = `http://${host}:18080/v1/projects/${project}/databases/(default)/documents`;
for (const [name, value] of Object.entries({TOCO_TEST_PROJECT: project, GCLOUD_PROJECT: project,
  FIRESTORE_EMULATOR_HOST: `${host}:18080`, FIREBASE_AUTH_EMULATOR_HOST: `${host}:19099`, FIREBASE_EMULATOR_HUB: `${host}:14400`})) {
  assert.equal(process.env[name], value, 'Usa el lanzador aislado con -Notifications.');
}
const locator = JSON.parse(await readFile(join(tmpdir(), `hub-${project}.json`), 'utf8'));
assert.ok(locator.origins.includes(hub));
assert.equal((await (await fetch(hub)).json()).pid, locator.pid);
const emulators = await (await fetch(`${hub}/emulators`)).json();
for (const [name, port] of Object.entries({auth: 19099, firestore: 18080, functions: 15001, eventarc: 19299})) {
  assert.equal(emulators[name]?.host, host);
  assert.equal(emulators[name]?.port, port);
}

const require = createRequire(new URL('../../functions/package.json', import.meta.url));
const {initializeApp, deleteApp} = require('firebase-admin/app');
const {getFirestore, Timestamp} = require('firebase-admin/firestore');
const {getAuth} = require('firebase-admin/auth');
const admin = initializeApp({projectId: project});
const db = getFirestore(admin);
const auth = getAuth(admin);
test.after(async () => { await db.terminate(); await deleteApp(admin); });

const key = () => randomUUID().replaceAll('-', '');
const shortId = () => key().slice(0, 20);
const now = () => Timestamp.now();
async function request(url, {token, data} = {}) {
  const response = await fetch(url, {method: data ? 'POST' : 'GET', signal: AbortSignal.timeout(50000), redirect: 'error',
    headers: {...(token && {Authorization: `Bearer ${token}`}), ...(data && {'Content-Type': 'application/json'})},
    body: data && JSON.stringify(data)});
  return {status: response.status, body: await response.json()};
}

async function callable(actor, name, data, status = 200) {
  const result = await request(`${api}/${name}`, {token: actor?.token, data: {data}});
  assert.equal(result.status, status, `${name} ${data.action ?? ''}: ${result.body?.error?.status ?? ''}`);
  return result.body.result;
}

const noticesApi = (actor, action, data = {}, status = 200) => callable(actor, 'manageNotifications', {action, ...data}, status);
const clock = (actor, time, status = 200) => callable(actor, 'testNotificationClock', {now: new Date(time).getTime()}, status);

async function account({operator = false, verified = true} = {}) {
  const email = `aviso-${key()}@example.test`;
  const password = key();
  const {uid} = await auth.createUser({email, password, emailVerified: verified});
  const session = await request(`${identity}/accounts:signInWithPassword?key=demo`, {data: {email, password, returnSecureToken: true}});
  assert.equal(session.status, 200);
  await db.doc(`users/${uid}`).set({uid, email, displayName: 'Nombre que nunca va en push'});
  if (operator) await db.doc(`platformAdmins/${uid}`).set({active: true});
  return {uid, email, token: session.body.idToken};
}

async function eventually(probe, label) {
  const deadline = Date.now() + 15000;
  while (Date.now() < deadline) {
    const value = await probe();
    if (value) return value;
    await wait(130);
  }
  assert.fail(`Faltó ${label}`);
}

function inbox(actor, type) {
  const list = db.collection(`users/${actor.uid}/notifications`);
  return (type ? list.where('type', '==', type) : list).get().then(result => result.docs);
}

const pushSettings = (extra = {}) => ({enabled: true, activity: true, reminders: true, paper: true, ...extra});
function installation(prefix = '') {
  return {installation: key(), binding: key(), token: `toco_sim_${prefix}${key()}`};
}

async function fireNotice(actor, data = {}) {
  const ref = db.collection(`users/${actor.uid}/notifications`).doc();
  await ref.create({type: 'creationGranted', groupId: '', groupName: '', createdAt: now(), ...data});
  return ref.id;
}

const receipts = async eventId => (await db.collection('fakePushReceipts').where('eventId', '==', eventId).get()).docs;
const queue = async eventId => (await db.collection('pushDeliveries').where('eventId', '==', eventId).get()).docs;

async function groupFixture() {
  const [owner, member, other, outside] = await Promise.all([account(), account(), account(), account()]);
  const id = shortId();
  const path = `groups/${id}`;
  const group = db.doc(path);
  const joinedAt = Timestamp.fromMillis(Date.now() - 12 * 60 * 60 * 1000);
  const batch = db.batch().set(group, {ownerUid: owner.uid, name: 'Nombre privado del grupo', description: '', createdAt: joinedAt, updatedAt: joinedAt});
  for (const person of [owner, member, other]) {
    batch.set(group.collection('members').doc(person.uid), {uid: person.uid, role: person === owner ? 'owner' : 'member',
      displayName: 'Nombre privado del grupo', joinedAt});
    batch.set(db.doc(`users/${person.uid}/memberships/${id}`), {groupId: id, joinedAt});
  }
  await batch.commit();
  return {owner, member, other, outside, id, group, joinedAt};
}

async function drawn(fixture, date, {status = 'drawn', number = 2, drawnAt = fixture.joinedAt, linked = false} = {}) {
  const {group, id, owner, member, other, joinedAt} = fixture;
  const exchange = group.collection('exchanges').doc();
  const caseId = shortId();
  const people = [{actor: owner, id: `account_${owner.uid}`}, {actor: member, id: `account_${member.uid}`}];
  if (linked) people.push({actor: member, id: `linked_${member.uid}_${caseId}`, dependentId: caseId});
  else if (number === 3) people.push({actor: other, id: `account_${other.uid}`});
  const drawId = key();
  const batch = db.batch().set(exchange, {name: 'Sorpresa privada', description: '', creatorUid: owner.uid,
    date: Timestamp.fromDate(new Date(date)), createdAt: joinedAt, updatedAt: drawnAt, drawnAt, drawId, drawCount: people.length, status});
  for (const [index, from] of people.entries()) {
    const to = people[(index + 1) % people.length];
    const sourceId = from.id.split('_').slice(1).join('_');
    batch.set(exchange.collection('participants').doc(from.id), {kind: from.dependentId ? 'linked' : 'account',
      sourceId, ownerUid: from.actor.uid, sourceAt: joinedAt, registeredAt: joinedAt});
    if (from.dependentId) {
      const link = group.collection('linkedParticipants').doc(sourceId);
      batch.set(link, {guardianUid: from.actor.uid, linkedAt: joinedAt, membershipJoinedAt: joinedAt, dependentId: from.dependentId});
      batch.set(link.collection('details').doc('profile'), {displayName: 'Persona privada a cargo', linkedAt: joinedAt});
      batch.set(db.doc(`users/${from.actor.uid}/dependents/${from.dependentId}`), {displayName: 'Persona privada a cargo',
        guardianUid: from.actor.uid, age: 11, active: true, createdAt: joinedAt, updatedAt: joinedAt});
    }
    batch.set(exchange.collection('assignments').doc(from.id), {drawId, ownerUid: from.actor.uid,
      giverName: 'Nombre oculto', recipientName: 'Nombre oculto', recipientId: to.id,
      giverRegisteredAt: joinedAt, recipientRegisteredAt: joinedAt});
  }
  await batch.commit();
  return {exchange, drawId, people, location: {groupId: id, exchangeId: exchange.id}};
}

test('registra, renueva y desvincula varios dispositivos; protege la sesión al cambiar de cuenta', async () => {
  const [first, next, unverified] = await Promise.all([account(), account(), account({verified: false})]);
  const a = installation(), b = installation();
  await noticesApi(null, 'attach', a, 401);
  await noticesApi(unverified, 'attach', a, 403);
  await noticesApi(first, 'attach', a, 400);
  assert.deepEqual(await noticesApi(first, 'settings'), pushSettings({enabled: false}));
  await noticesApi(first, 'update', pushSettings());
  await Promise.all([noticesApi(first, 'attach', a), noticesApi(first, 'attach', b)]);
  const initial = await fireNotice(first);
  await eventually(async () => (await receipts(initial)).length === 2, 'ambos dispositivos');
  const rotated = {...a, token: installation().token};
  await noticesApi(first, 'attach', rotated);
  assert.equal((await db.doc(`pushDevices/${a.installation}`).get()).get('token'), rotated.token);
  await noticesApi(next, 'update', pushSettings());
  const replacement = {...rotated, binding: key()};
  await noticesApi(next, 'attach', replacement);
  assert.deepEqual(await noticesApi(first, 'detach', a), {detached: false});
  assert.deepEqual(await noticesApi(first, 'detach', b), {detached: true});
  const before = await fireNotice(first), after = await fireNotice(next);
  const delivered = await eventually(async () => (await receipts(after))[0], 'entrega para la nueva cuenta');
  assert.equal(delivered.get('uid'), next.uid);
  assert.equal((await receipts(before)).length, 0);
  assert.deepEqual(Object.keys(delivered.data()).sort(), ['body', 'category', 'eventId', 'expireAt', 'sentAt', 'title', 'uid']);
  assert.ok(!JSON.stringify(delivered.data()).includes('Nombre'));
});

test('conserva la campana desactivada la categoría de push, limpia tokens inválidos y limita reintentos', async () => {
  const [person, operator] = await Promise.all([account(), account({operator: true})]);
  const invalid = installation('invalid_'), temporary = installation('retry_');
  await noticesApi(person, 'update', pushSettings({activity: false}));
  await noticesApi(person, 'attach', invalid);
  const onlyInbox = await fireNotice(person);
  await noticesApi(person, 'update', pushSettings());
  await noticesApi(person, 'attach', temporary);
  const failing = await fireNotice(person);
  await eventually(async () => (await queue(failing)).filter(doc => doc.get('state') === 'retry' || doc.get('state') === 'invalid').length === 2,
    'clasificación de fallos de envío');
  assert.equal((await db.doc(`pushDevices/${invalid.installation}`).get()).exists, false);
  assert.equal((await receipts(onlyInbox)).length, 0);
  assert.equal((await inbox(person)).length, 2);
  const start = Date.now();
  await clock(operator, start + 20 * 60 * 1000);
  await clock(operator, start + 60 * 60 * 1000);
  const retries = (await queue(failing)).find(doc => doc.get('installation') === temporary.installation);
  assert.equal(retries.get('attempts'), 3);
  assert.equal(retries.get('state'), 'failed');
  assert.equal(retries.get('dueAt'), undefined);
});

test('actividad confirmada, acciones concurrentes y límites de autorización en las invitaciones identificadas', async () => {
  const f = await groupFixture();
  const exchangeId = shortId();
  const data = {groupId: f.id, exchangeId, name: 'Reunión', description: '', date: Date.UTC(2094, 5, 12)};
  await callable(f.member, 'manageResources', {action: 'createExchange', ...data}, 403);
  await Promise.all([callable(f.owner, 'manageResources', {action: 'createExchange', ...data}),
    callable(f.owner, 'manageResources', {action: 'createExchange', ...data})]);
  await eventually(async () => (await inbox(f.member, 'exchangeCreated')).length === 1, 'nuevo intercambio');
  await callable(f.owner, 'manageResources', {action: 'editExchange', ...data, description: 'Nuevo horario de entrega'});
  await callable(f.owner, 'manageResources', {action: 'editExchange', ...data, date: data.date + 86400000});
  await callable(f.owner, 'manageResources', {action: 'cancelExchange', groupId: f.id, exchangeId});
  for (const type of ['exchangeEdited', 'exchangeRescheduled', 'exchangeCanceled']) {
    await eventually(async () => (await inbox(f.other, type)).length === 1, type);
  }
  assert.equal((await inbox(f.owner)).length, 0);
  assert.equal((await inbox(f.outside)).length, 0);
  for (const action of ['promote', 'demote']) {
    await callable(f.owner, 'manageGroupAccess', {groupId: f.id, uid: f.member.uid, action});
  }
  assert.equal((await inbox(f.member, 'groupAdminAdded')).length, 1);
  assert.equal((await inbox(f.member, 'groupAdminRemoved')).length, 1);
  await noticesApi(f.member, 'invite', {groupId: f.id, email: f.outside.email}, 403);
  assert.deepEqual(await noticesApi(f.owner, 'invite', {groupId: f.id, email: f.outside.email}), {submitted: true});
  const invitation = (await inbox(f.outside, 'accountInvitation'))[0];
  await noticesApi(f.member, 'open', {id: invitation.id}, 404);
  await noticesApi(f.member, 'acceptInvitation', {id: invitation.id}, 404);
  assert.equal((await noticesApi(f.outside, 'open', {id: invitation.id})).groupId, f.id);
  await Promise.all([noticesApi(f.outside, 'acceptInvitation', {id: invitation.id}), noticesApi(f.outside, 'acceptInvitation', {id: invitation.id})]);
  assert.equal((await f.group.collection('members').doc(f.outside.uid).get()).get('role'), 'member');
  assert.equal((await db.doc(`users/${f.outside.uid}/memberships/${f.id}`).get()).exists, true);
  await noticesApi(f.outside, 'open', {id: invitation.id}, 404);
});

test('los cinco recordatorios usan horario de México, deduplican responsables y descartan estados y fechas vencidas', async () => {
  const [operator, f, delayed] = await Promise.all([account({operator: true}), groupFixture(), groupFixture()]);
  const delivery = '2091-12-24T00:00:00.000Z';
  const flags = await drawn(f, delivery, {linked: true});
  const removed = await drawn(f, delivery);
  await removed.exchange.delete();
  await drawn(f, delivery, {status: 'canceled'});
  await drawn(f, delivery, {status: 'draft'});
  await drawn(delayed, delivery, {drawnAt: Timestamp.fromDate(new Date('2091-12-24T16:01:00Z'))});
  const moved = await drawn(f, '2091-12-25T00:00:00Z');
  await moved.exchange.update({date: Timestamp.fromDate(new Date('2091-12-31T00:00:00Z'))});
  await clock(f.owner, '2091-12-17T16:00:00Z', 403);
  await clock(operator, '2091-12-17T17:00:00Z');
  assert.equal((await inbox(f.owner, 'reminderWeek')).length, 0);
  const hours = {reminderWeek:'2091-12-17T16:00:00Z', reminderThree:'2091-12-21T16:00:00Z',
    reminderTomorrow:'2091-12-23T16:00:00Z', reminderToday:'2091-12-24T14:00:00Z', reminderThanks:'2091-12-25T16:00:00Z'};
  for (const [type, scheduled] of Object.entries(hours)) {
    await Promise.all([clock(operator, scheduled), clock(operator, scheduled)]);
    for (const account of [f.owner, f.member]) {
      const items = (await inbox(account, type)).filter(item => item.get('exchangeId') === flags.exchange.id);
      assert.equal(items.length, 1, type);
      assert.deepEqual(Object.keys(items[0].data()).sort(), ['createdAt','deliveryDate','exchangeId','exchangeName','groupId','groupName','type']);
    }
  }
  assert.equal((await inbox(f.other)).length, 0);
  assert.equal((await inbox(delayed.owner, 'reminderToday')).length, 0);
  assert.equal((await inbox(f.owner, 'reminderToday')).length, 1);
  await clock(operator, '2091-12-24T16:00:00Z');
  assert.equal((await inbox(f.owner, 'reminderWeek')).filter(item => item.get('exchangeId') === moved.exchange.id).length, 1);
  const stale = (await inbox(f.owner, 'reminderWeek')).find(item => item.get('exchangeId') === flags.exchange.id);
  await flags.exchange.update({status: 'canceled'});
  await noticesApi(f.owner, 'open', {id: stale.id}, 404);
});

test('novedades comparan el papelito efectivo por intercambio, agrupan cambios y revalidan cada apertura', async () => {
  const f = await groupFixture();
  const normal = await drawn(f, '2091-03-20');
  const override = await drawn(f, '2091-03-22');
  const ended = await drawn(f, '2000-01-01');
  const ownerGiver = normal.people[0].id;
  const member = normal.people[1].id;
  const general = db.doc(`users/${f.member.uid}/personal/gifts`);
  const shared = {shared: [], values: {likes: 'Gusto confidencial', about: 'Privado'}};
  await override.exchange.collection('participants').doc(member).collection('private').doc('preferences')
    .set({likes: '', shared: [], registeredAt: f.joinedAt, updatedAt: now()});
  await general.set(shared);
  await general.set({shared: ['likes'], values: shared.values});
  const news = await eventually(async () => (await inbox(f.owner, 'paperUpdated'))[0], 'novedad de visibilidad');
  assert.equal(news.get('exchangeId'), normal.exchange.id);
  assert.equal(news.get('giverId'), ownerGiver);
  assert.ok(!JSON.stringify(news.data()).includes('Gusto confidencial'));
  await general.update({'values.likes': 'Gusto cambiado', 'values.about': 'Otro dato privado'});
  await general.update({'values.likes': 'Gusto cambiado'});
  assert.equal((await noticesApi(f.owner, 'open', {id: news.id})).giverId, ownerGiver);
  await noticesApi(f.member, 'open', {id: news.id}, 404);
  const result = await callable(f.owner, 'getMyDrawResult', {...normal.location, giverId: ownerGiver, includeProfile: true});
  assert.equal(result.notes.likes, 'Gusto cambiado');
  await f.group.collection('members').doc(f.owner.uid).delete();
  await noticesApi(f.owner, 'open', {id: news.id}, 404);
  const events = await inbox(f.owner, 'paperUpdated');
  assert.deepEqual(events.map(event => event.get('exchangeId')), [normal.exchange.id]);
  assert.ok(!(await inbox(f.member, 'paperUpdated')).length);
  assert.ok(!(await inbox(f.other, 'paperUpdated')).length);
  assert.equal((await ended.exchange.collection('assignments').get()).size, 2);
});

test('una actualización compartida de una persona a cargo solo llega al responsable que regala', async () => {
  const f = await groupFixture();
  const exchange = await drawn(f, '2091-08-05', {linked: true});
  const [owner, member, dependent] = exchange.people;
  const assignments = exchange.exchange.collection('assignments');
  // An admissible cycle that makes the owner's account the giver of the dependent.
  const targets = [dependent, owner, member];
  const changes = exchange.people.map((person, index) => assignments.doc(person.id).update({recipientId: targets[index].id}));
  await Promise.all(changes);
  const profile = db.doc(`users/${f.member.uid}/dependents/${dependent.dependentId}/personal/gifts`);
  await profile.set({shared: ['age', 'colors'], values: {colors: '#AABBCC'}});
  const news = await eventually(async () => (await inbox(f.owner, 'paperUpdated'))[0], 'novedad de persona a cargo');
  assert.equal(news.get('giverId'), owner.id);
  assert.equal((await inbox(f.member, 'paperUpdated')).length, 0);
  await db.doc(`users/${f.member.uid}/dependents/${dependent.dependentId}`).update({active: false});
  await noticesApi(f.owner, 'open', {id: news.id}, 404);
  await f.group.collection('members').doc(f.owner.uid).delete();
  await noticesApi(f.owner, 'open', {id: news.id}, 404);
});

test('el cliente no puede consultar colecciones privadas en Firestore', async () => {
  const operator = await account({operator: true});
  for (const path of ['pushDevices', 'pushTokenClaims', 'pushPreferences', 'pushDeliveries', 'notificationEvents',
    'paperNoticeWindows', 'fakePushReceipts', 'accountInvitations']) {
    assert.equal((await request(`${dbUrl}/${path}`, {token: operator.token})).status, 403, path);
  }
  assert.equal((await request(`${dbUrl}/users/${operator.uid}/notifications`, {token: operator.token})).status, 200);
});
