import assert from 'node:assert/strict';
import { randomBytes, randomUUID } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import test from 'node:test';
import { setTimeout as wait } from 'node:timers/promises';

const project = 'demo-toco-reglas';
const auth = 'http://127.0.0.1:19099';
const firestore = 'http://127.0.0.1:18080';
const hub = 'http://127.0.0.1:14400';

async function requireIsolatedEmulators() {
  const expectedEnvironment = {
    TOCO_TEST_PROJECT: project,
    GCLOUD_PROJECT: project,
    FIREBASE_AUTH_EMULATOR_HOST: new URL(auth).host,
    FIRESTORE_EMULATOR_HOST: new URL(firestore).host,
    FIREBASE_EMULATOR_HUB: new URL(hub).host,
  };
  for (const [name, value] of Object.entries(expectedEnvironment)) {
    assert.ok(
      process.env[name] === value,
      `Destinos de prueba rechazados: ${name} debe corresponder al entorno aislado. Usa test/emulator/run_firestore_rules_tests.ps1.`,
    );
  }

  const locator = JSON.parse(await readFile(join(tmpdir(), `hub-${project}.json`), 'utf8'));
  assert.ok(locator.origins?.includes(hub), 'El proyecto demo no tiene un hub en el puerto aislado.');
  const liveHub = await request(hub + '/');
  assert.equal(liveHub.status, 200);
  assert.equal(liveHub.body.pid, locator.pid, 'El hub activo no pertenece al proyecto demo.');

  const services = await request(hub + '/emulators');
  assert.equal(services.status, 200);
  for (const [name, port] of [['auth', 19099], ['firestore', 18080], ['logging', 14500]]) {
    assert.equal(services.body[name]?.host, '127.0.0.1', `Host aislado de ${name}`);
    assert.equal(services.body[name]?.port, port, `Puerto aislado de ${name}`);
  }
}

await requireIsolatedEmulators();

const database = `projects/${project}/databases/(default)`;
const documents = `${firestore}/v1/${database}/documents`;

async function request(url, { method = 'GET', token, data } = {}) {
  const response = await fetch(url, {
    method,
    redirect: 'error',
    signal: AbortSignal.timeout(10000),
    headers: {
      ...(token && { Authorization: `Bearer ${token}` }),
      ...(data && { 'Content-Type': 'application/json' }),
    },
    body: data && JSON.stringify(data),
  });
  return { status: response.status, body: await response.json() };
}

async function authCall(method, data) {
  const response = await request(
    `${auth}/identitytoolkit.googleapis.com/v1/accounts:${method}?key=emulator-key`,
    { method: 'POST', data },
  );
  assert.equal(response.status, 200, `Auth Emulator: ${method}`);
  return response.body;
}

async function user(verified) {
  const email = `perfil-${randomUUID()}@example.test`;
  const password = randomUUID();
  const data = await authCall('signUp', { email, password, returnSecureToken: true });
  if (!verified) return { uid: data.localId, email, token: data.idToken };
  await authCall('sendOobCode', { requestType: 'VERIFY_EMAIL', idToken: data.idToken });
  const codes = await request(`${auth}/emulator/v1/projects/${project}/oobCodes`);
  const code = codes.body.oobCodes.find(entry => entry.email === email).oobCode;
  await authCall('update', { oobCode: code });
  const session = await authCall('signInWithPassword', {
    email, password, returnSecureToken: true,
  });
  return { uid: data.localId, email, token: session.idToken };
}

const text = value => ({ stringValue: value });

function profile(account) {
  return { uid: text(account.uid), email: text(account.email), displayName: text('Cuenta de prueba') };
}

async function write(actor, target, fields, timestamps) {
  const updateTransforms = timestamps.map(fieldPath => ({
    fieldPath, setToServerValue: 'REQUEST_TIME',
  }));
  return request(`${documents}:commit`, {
    method: 'POST',
    token: actor?.token,
    data: { writes: [{
      update: { name: `${database}/documents/${target}`, fields },
      updateTransforms,
    }] },
  });
}

test('solo la cuenta propietaria verificada accede a su perfil válido', async () => {
  const owner = await user(true);
  const other = await user(true);
  const unverified = await user(false);
  const target = `users/${owner.uid}`;
  const timestamps = ['createdAt', 'updatedAt'];
  const denied = 403;

  assert.equal((await write(null, target, profile(owner), timestamps)).status, denied);
  assert.equal((await write(other, target, profile(owner), timestamps)).status, denied);
  assert.equal((await write(unverified, `users/${unverified.uid}`, profile(unverified), timestamps)).status, denied);
  assert.equal((await write(owner, target, { ...profile(owner), role: text('admin') }, timestamps)).status, denied);
  assert.equal((await write(owner, target, { ...profile(owner), email: text(other.email) }, timestamps)).status, denied);
  assert.equal((await write(owner, target, { ...profile(owner), photoUrl: text('http://example.test/avatar') }, timestamps)).status, denied);
  assert.equal((await write(owner, target, profile(owner), timestamps)).status, 200);
  const own = await request(`${documents}/${target}`, { token: owner.token });
  assert.equal(own.status, 200);
  assert.equal((await request(`${documents}/${target}`)).status, denied);
  assert.equal((await request(`${documents}/${target}`, { token: other.token })).status, denied);
  assert.equal((await request(`${documents}/users`, { token: owner.token })).status, denied);
  const original = own.body.fields;
  const { updatedAt, ...preserved } = original;

  // El correo del solicitante satisface la validación del campo. La regla
  // todavía debe comprobar la propiedad del documento que ya existe.
  assert.equal((await write(other, target, {
    ...preserved, email: text(other.email), displayName: text('Cambio de otra cuenta'),
  }, ['updatedAt'])).status, denied);
  const unchanged = await request(`${documents}/${target}`, { token: owner.token });
  assert.equal(unchanged.status, 200);
  assert.deepEqual(unchanged.body.fields, original);

  assert.equal((await write(owner, target, { ...original, uid: text(other.uid) }, ['updatedAt'])).status, denied);
  assert.equal((await write(owner, target, { ...original, admin: { booleanValue: true } }, ['updatedAt'])).status, denied);
  assert.equal((await write(owner, target, { ...original, displayName: text('x'.repeat(121)) }, ['updatedAt'])).status, denied);
  assert.equal((await write(owner, target, { ...original, displayName: { integerValue: '5' } }, ['updatedAt'])).status, denied);
  assert.equal((await write(owner, target, { ...preserved, displayName: text('Actualizado') }, timestamps)).status, denied);
  assert.equal((await write(owner, target, {
    ...preserved, displayName: text('Actualizado'), photoUrl: text('https://example.test/avatar'),
  }, ['updatedAt'])).status, 200);
  const updated = await request(`${documents}/${target}`, { token: owner.token });
  assert.equal(updated.body.fields.createdAt.timestampValue, original.createdAt.timestampValue);
  assert.equal(updated.body.fields.displayName.stringValue, 'Actualizado');
  assert.equal((await request(`${documents}/${target}`, { method: 'DELETE', token: owner.token })).status, denied);
  assert.equal((await write(owner, `groups/${owner.uid}`, profile(owner), timestamps)).status, denied);
});

const stamped = (name) => ({fieldPath: name, setToServerValue: 'REQUEST_TIME'});
const timestamp = (value) => ({timestampValue: value.toISOString()});
const integer = (value) => ({integerValue: String(value)});
const groupKey = () => randomUUID().replaceAll('-', '').slice(0, 20);
const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
const inviteKey = () => Array.from(randomBytes(26), byte => alphabet[byte % 32]).join('');

function setDocument(target, fields, times = [], patch = false) {
  return {
    update: {name: `${database}/documents/${target}`, fields},
    ...(patch && {updateMask: {fieldPaths: Object.keys(fields)}}),
    ...(times.length && {updateTransforms: times.map(stamped)}),
  };
}

const deleteDocument = target => ({delete: `${database}/documents/${target}`});

function batch(actor, ...writes) {
  return request(`${documents}:commit`, {
    method: 'POST', token: actor?.token, data: {writes},
  });
}

const read = (actor, target) => request(`${documents}/${target}`, {token: actor?.token});
const memberPath = (id, actor) => `groups/${id}/members/${actor.uid}`;
const indexPath = (id, actor) => `users/${actor.uid}/memberships/${id}`;
const invitePath = (id, code) => `groups/${id}/invites/${code}`;
const codePath = code => `inviteCodes/${code}`;
const groupFields = owner => ({ownerUid: text(owner.uid), name: text('Familia de prueba'), description: text('')});
const memberFields = (actor, role) => ({uid: text(actor.uid), displayName: text('Cuenta de prueba'), role: text(role)});
const indexFields = (id, code) => ({groupId: text(id), ...(code && {inviteCode: text(code)})});

function createGroup(owner, id) {
  return batch(owner,
    setDocument(`groups/${id}`, groupFields(owner), ['createdAt', 'updatedAt']),
    setDocument(memberPath(id, owner), memberFields(owner, 'owner'), ['joinedAt']),
    setDocument(indexPath(id, owner), indexFields(id), ['joinedAt']),
  );
}

function issue(actor, id, code, expiresAt = new Date(Date.now() + 3600000)) {
  return batch(actor,
    setDocument(codePath(code), {groupId: text(id), expiresAt: timestamp(expiresAt), status: text('active')}),
    setDocument(invitePath(id, code), {issuerUid: text(actor.uid)}, ['createdAt']),
  );
}

function redeem(actor, id, code, role = 'member', claimant = actor) {
  return batch(actor,
    setDocument(codePath(code), {status: text('used')}, [], true),
    setDocument(invitePath(id, code), {usedBy: text(claimant.uid)}, ['usedAt'], true),
    setDocument(memberPath(id, claimant), memberFields(claimant, role), ['joinedAt']),
    setDocument(indexPath(id, claimant), indexFields(id, code), ['joinedAt']),
  );
}

const rolePatch = (id, actor, role) =>
  setDocument(memberPath(id, actor), {role: text(role)}, [], true);

async function expectStatus(result, status) {
  const response = await result;
  assert.equal(response.status, status, response.body.error?.message);
  return response.body;
}

test('grupos y membresías atómicas con aislamiento y roles por grupo', async () => {
  const [owner, guest, admin, outsider, unverified] = await Promise.all([
    user(true), user(true), user(true), user(true), user(false),
  ]);
  const a = groupKey(), b = groupKey();
  const deny = 403;
  await expectStatus(batch(owner, setDocument(`groups/${a}`, groupFields(owner), ['createdAt', 'updatedAt'])), deny);
  await expectStatus(batch(owner, setDocument(indexPath(a, owner), indexFields(a), ['joinedAt'])), deny);
  await expectStatus(createGroup(unverified, groupKey()), deny);
  await expectStatus(createGroup(owner, a), 200);
  await expectStatus(createGroup(outsider, b), 200);
  await expectStatus(read(owner,`groups/${a}`), 200);
  await expectStatus(read(owner, memberPath(a,owner)), 200);
  await expectStatus(read(owner, `users/${owner.uid}/memberships`), 200);
  await expectStatus(read(owner, `groups/${a}/members`), 200);
  await expectStatus(read(null, `groups/${a}`), deny);
  await expectStatus(read(null, `groups/${a}/members`), deny);
  await expectStatus(read(null, `users/${owner.uid}/memberships`), deny);
  await expectStatus(read(null, indexPath(a, owner)), deny);
  await expectStatus(read(guest, `groups/${a}`), deny);
  await expectStatus(read(owner, `groups/${b}`), deny);
  await expectStatus(read(guest, `users/${owner.uid}/memberships`), deny);
  await expectStatus(read(guest, indexPath(a, owner)), deny);
  await expectStatus(read(guest, `groups/${a}/members`), deny);
  await expectStatus(read(guest, memberPath(a, owner)), deny);
  await expectStatus(read(owner, 'groups'), deny);
  await expectStatus(batch(guest, setDocument(memberPath(a, guest), memberFields(guest, 'owner'), ['joinedAt'])), deny);
  await expectStatus(batch(owner, deleteDocument(memberPath(a, owner)), deleteDocument(indexPath(a, owner))), deny);

  const memberInvite = inviteKey(), adminInvite = inviteKey(), secondGroup = inviteKey();
  await expectStatus(issue(owner, a, memberInvite), 200);
  await expectStatus(issue(owner, a, adminInvite), 200);
  await expectStatus(issue(outsider, b, secondGroup), 200);
  await expectStatus(redeem(guest, a, memberInvite, 'admin'), deny);
  await expectStatus(redeem(guest, a, memberInvite), 200);
  await expectStatus(redeem(admin, a, adminInvite), 200);
  await expectStatus(redeem(guest, b, secondGroup), 200);
  await expectStatus(read(guest, `groups/${a}`), 200);
  await expectStatus(read(guest, `groups/${b}`), 200);
  const index = await expectStatus(read(guest, `users/${guest.uid}/memberships`), 200);
  assert.equal(index.documents.length, 2);
  await expectStatus(read(guest, `users/${owner.uid}`), deny);

  const edit = id => setDocument(`groups/${id}`, {name:text('Nombre actualizado')}, ['updatedAt'], true);
  await expectStatus(batch(owner, edit(a)), 200);
  await expectStatus(batch(guest, edit(a)), deny);
  await expectStatus(batch(guest, rolePatch(a, guest, 'admin')), deny);
  await expectStatus(batch(owner, rolePatch(a, admin, 'admin')), 200);
  await expectStatus(batch(admin, edit(a)), 200);
  await expectStatus(batch(admin, edit(b)), deny);
  await expectStatus(batch(admin, rolePatch(a, guest, 'admin')), deny);
  await expectStatus(batch(owner, rolePatch(a, guest, 'owner')), deny);
  await expectStatus(batch(owner, rolePatch(a, owner, 'admin')), deny);
  await expectStatus(batch(owner, setDocument(`groups/${a}`, {ownerUid:text(guest.uid)}, ['updatedAt'], true)), deny);
  await expectStatus(batch(guest, deleteDocument(memberPath(a, guest))), deny);
  await expectStatus(batch(guest, deleteDocument(indexPath(a, guest))), deny);
  await expectStatus(batch(guest, deleteDocument(memberPath(a, guest)), deleteDocument(indexPath(a, guest))), 200);
  await expectStatus(read(guest, `groups/${a}`), deny);
  await expectStatus(read(guest, `groups/${b}`), 200);
});

test('el código es puntual y solo se consume una vez con una membresía nueva', async () => {
  const [owner, first, second, unverified] = await Promise.all([
    user(true), user(true), user(true), user(false),
  ]);
  const id = groupKey(), wrongId = groupKey();
  const valid = inviteKey(), revoked = inviteKey(), missing = inviteKey(), next = inviteKey();
  const deny = 403;
  await expectStatus(createGroup(owner, id), 200);
  await expectStatus(createGroup(second, wrongId), 200);
  await expectStatus(issue(first, id, valid), deny);
  await expectStatus(batch(owner, setDocument(codePath(valid), {
    groupId: text(id), expiresAt: timestamp(new Date(Date.now()+3600000)), status: text('active'),
  })), deny);
  await expectStatus(issue(owner, id, valid), 200);
  await expectStatus(read(first, 'inviteCodes'), deny);
  await expectStatus(read(null, codePath(valid)), deny);
  await expectStatus(read(unverified, codePath(valid)), deny);
  const preview = await expectStatus(read(first, codePath(valid)), 200);
  assert.deepEqual(Object.keys(preview.fields).sort(), ['expiresAt','groupId','status']);
  await expectStatus(read(first, invitePath(id,valid)), deny);
  await expectStatus(read(first, `groups/${id}/invites`), deny);
  await expectStatus(read(owner, `groups/${id}/invites`), 200);
  await expectStatus(read(first, `groups/${id}`), deny);
  await expectStatus(redeem(null, id, valid, 'member', first), deny);
  await expectStatus(read(first, codePath(missing)), 404);
  await expectStatus(redeem(first, id, missing), deny);
  await expectStatus(read(first, codePath(missing)), 404);
  await expectStatus(read(first, memberPath(id, first)), 404);
  await expectStatus(read(first, indexPath(id, first)), 404);
  const stillActive = await expectStatus(read(first, codePath(valid)), 200);
  assert.equal(stillActive.fields.status.stringValue, 'active');
  await expectStatus(batch(first, setDocument(codePath(valid), {status:text('used')}, [], true)), deny);
  await expectStatus(redeem(first, wrongId, valid), deny);
  const outcomes = await Promise.all([redeem(first, id, valid), redeem(second, id, valid)]);
  assert.deepEqual(outcomes.map(result => result.status).sort(), [200, deny]);
  const winner = outcomes[0].status === 200 ? first : second;
  const loser = winner === first ? second : first;
  await expectStatus(read(winner, `groups/${id}`), 200);
  await expectStatus(read(loser, `groups/${id}`), deny);

  const used = await expectStatus(read(owner, codePath(valid)), 200);
  const history = await expectStatus(read(owner, invitePath(id, valid)), 200);
  const winnerMember = await expectStatus(read(winner, memberPath(id, winner)), 200);
  const winnerIndex = await expectStatus(read(winner, indexPath(id, winner)), 200);
  assert.equal(used.fields.status.stringValue, 'used');
  assert.equal(used.fields.groupId.stringValue, id);
  assert.equal(history.fields.usedBy.stringValue, winner.uid);
  assert.equal(winnerMember.fields.uid.stringValue, winner.uid);
  assert.equal(winnerMember.fields.role.stringValue, 'member');
  assert.equal(winnerIndex.fields.groupId.stringValue, id);
  assert.equal(winnerIndex.fields.inviteCode.stringValue, valid);
  assert.deepEqual(winnerMember.fields.joinedAt, winnerIndex.fields.joinedAt);
  assert.deepEqual(winnerMember.fields.joinedAt, history.fields.usedAt);
  // Estas lecturas propias están permitidas incluso sin pertenecer al grupo.
  // 404 confirma ausencia del documento, a diferencia de una lectura denegada.
  await expectStatus(read(loser, memberPath(id, loser)), 404);
  await expectStatus(read(loser, indexPath(id, loser)), 404);
  await expectStatus(redeem(loser, id, valid), deny);

  await expectStatus(issue(owner, id, next), 200);
  await expectStatus(redeem(winner, id, next), deny);
  const untouched = await expectStatus(read(loser, codePath(next)), 200);
  assert.equal(untouched.fields.status.stringValue, 'active');
  await expectStatus(issue(owner, id, revoked), 200);
  const revoke = setDocument(codePath(revoked), {status:text('revoked')}, [], true);
  await expectStatus(batch(loser, revoke), deny);
  await expectStatus(batch(owner, revoke), 200);
  await expectStatus(redeem(loser, id, revoked), deny);
  await expectStatus(batch(owner, setDocument(codePath(revoked), {status:text('active')}, [], true)), deny);
  await expectStatus(issue(owner, id, inviteKey(), new Date(Date.now() - 10000)), deny);

});

test('una invitación emitida correctamente se rechaza al vencer', async () => {
  const [owner, guest] = await Promise.all([user(true), user(true)]);
  const id = groupKey(), expiring = inviteKey();
  await expectStatus(createGroup(owner, id), 200);

  const deadline = new Date(Date.now() + 20000);
  await expectStatus(issue(owner, id, expiring, deadline), 200);
  const issued = await expectStatus(read(guest, codePath(expiring)), 200);
  assert.equal(issued.fields.status.stringValue, 'active');
  const expiresAt = Date.parse(issued.fields.expiresAt.timestampValue);
  assert.equal(expiresAt, deadline.getTime());
  await wait(Math.max(0, expiresAt - Date.now() + 500));
  await expectStatus(redeem(guest, id, expiring), 403);
  const unchanged = await expectStatus(read(guest, codePath(expiring)), 200);
  assert.deepEqual(unchanged.fields, issued.fields);
  await expectStatus(read(guest, memberPath(id, guest)), 404);
  await expectStatus(read(guest, indexPath(id, guest)), 404);

  const fresh = inviteKey();
  await expectStatus(issue(owner, id, fresh), 200);
  await expectStatus(redeem(guest, id, fresh), 200);
});

test('solo administradores crean intercambios y avanzan borrador, abiertas y cerradas', async () => {
  const [owner, admin, member] = await Promise.all([user(true), user(true), user(true)]);
  const id = groupKey();
  const deny = 403;
  await expectStatus(createGroup(owner,id),200);
  const create = (actor, target, extra = {}) => setDocument(
    `groups/${id}/exchanges/${target}`,
    {
      creatorUid: text(actor.uid), name: text('Intercambio ficticio'), description: text(''),
      date: timestamp(new Date(Date.now() + 86400000)), status: text('draft'), ...extra,
    }, ['createdAt','updatedAt'],
  );
  await expectStatus(batch(owner, create(owner, 'sin-monto')), 200);
  const result = await expectStatus(read(owner, `groups/${id}/exchanges/sin-monto`), 200);
  assert.ok(!('budgetCents' in result.fields));
  await expectStatus(batch(owner, create(owner, 'monto', {budgetCents: integer(12550)})), 200);
  await expectStatus(batch(owner, create(owner, 'invalido', {budgetCents: integer(-1)})), deny);
  await expectStatus(batch(owner, create(owner, 'saltado', {status: text('open')})), deny);
  await expectStatus(read(member, `groups/${id}/exchanges`), deny);
  const a = inviteKey(), b = inviteKey();
  await expectStatus(issue(owner,id,a),200);
  await expectStatus(issue(owner,id,b),200);
  await expectStatus(redeem(admin,id,a),200);
  await expectStatus(redeem(member,id,b),200);
  await expectStatus(batch(owner, rolePatch(id,admin,'admin')),200);
  await expectStatus(batch(member, create(member,'sin-permiso')), deny);
  await expectStatus(batch(admin, create(admin,'por-admin')), 200);
  await expectStatus(issue(admin,id,inviteKey()),200);
  const transition = (status, extra = {}) => setDocument(
    `groups/${id}/exchanges/sin-monto`, {status:text(status), ...extra}, ['updatedAt'], true,
  );
  await expectStatus(batch(admin, transition('drawn')), deny);
  await expectStatus(batch(admin, transition('closed')), deny);
  await expectStatus(batch(member, transition('open')), deny);
  await expectStatus(batch(admin, transition('open', {name:text('Cambio extra')})), deny);
  await expectStatus(batch(admin, transition('open')), 200);
  await expectStatus(batch(owner, transition('closed')), 200);
  await expectStatus(batch(owner, transition('drawn')), deny);
  await expectStatus(batch(owner, transition('finished')), deny);
  await expectStatus(batch(owner, transition('open')), deny);
  await expectStatus(read(member, `groups/${id}/exchanges`), 200);
});
