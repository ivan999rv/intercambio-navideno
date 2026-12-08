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

function seedGroup(owner, id, writer = trusted) {
  return batch(writer,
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
  await expectStatus(seedGroup(unverified, groupKey(), unverified), deny);
  await expectStatus(seedGroup(owner, a), 200);
  await expectStatus(seedGroup(outsider, b), 200);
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
  await expectStatus(batch(owner, rolePatch(a, admin, 'admin')), deny);
  await expectStatus(batch(trusted, rolePatch(a, admin, 'admin')), 200);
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

test('la reserva del registro solo permite canje al UID admitido y sus documentos quedan privados', async () => {
  const [owner, invited, outsider] = await Promise.all([user(true), user(true), user(true)]);
  const group = groupKey(), code = inviteKey();
  const claim = `registrationClaims/${code}`;
  await expectStatus(seedGroup(owner, group), 200);
  await expectStatus(issue(owner, group, code), 200);
  await expectStatus(batch(trusted, setDocument(claim, {uid:text(invited.uid)})), 200);
  for (const actor of [owner, invited, outsider]) {
    await expectStatus(read(actor, claim), 403);
    await expectStatus(batch(actor, setDocument(claim, {uid:text(actor.uid)})), 403);
    await expectStatus(batch(actor, setDocument('platformSettings/registration', {maximum:{integerValue:'1000'}})), 403);
    await expectStatus(read(actor, 'registrationTickets'), 403);
    await expectStatus(read(actor, 'requestQuotas'), 403);
  }
  await expectStatus(redeem(outsider, group, code), 403);
  await expectStatus(redeem(invited, group, code), 200);
  assert.equal((await expectStatus(read(owner, codePath(code)), 200)).fields.status.stringValue,'used');
});

test('las ventanas de Inicio e historial limitan resultados y conservan el aislamiento', async () => {
  const [owner, other] = await Promise.all([user(true), user(true)]);
  const group = groupKey();
  await expectStatus(seedGroup(owner, group),200);
  const day = Date.UTC(2026, 11, 24);
  const writes = Array.from({length:19}, (_, i)=>setDocument(`groups/${group}/exchanges/exchange${i}`, {
    name:text(`Intercambio ${i}`), description:text(''), creatorUid:text(owner.uid),
    date:timestamp(new Date(day + (i-13)*86400000)), status:text(i===13?'canceled':'draft'),
  },['createdAt','updatedAt']));
  await expectStatus(batch(trusted,...writes),200);
  const inStatus = states => ({fieldFilter:{field:{fieldPath:'status'},op:'IN',value:{arrayValue:{values:states.map(text)}}}});
  const query = (actor, direction, limit, fields) => request(`${documents}/groups/${group}:runQuery`,{
    method:'POST', token:actor.token, data:{structuredQuery:{from:[{collectionId:'exchanges'}],
      where:{compositeFilter:{op:'AND',filters:fields}},orderBy:[{field:{fieldPath:'date'},direction}],limit}},
  });
  const upcoming = [inStatus(['draft','open','closed','drawn','finished']),
    {fieldFilter:{field:{fieldPath:'date'},op:'GREATER_THAN_OR_EQUAL',value:timestamp(new Date(day))}}];
  const first = await expectStatus(query(owner,'ASCENDING',3,upcoming),200);
  assert.deepEqual(first.map(row=>row.document.fields.name.stringValue),['Intercambio 14','Intercambio 15','Intercambio 16']);
  await expectStatus(query(other,'ASCENDING',3,upcoming),403);
  const history = [inStatus(['draft','open','closed','drawn','finished','canceled']),
    {fieldFilter:{field:{fieldPath:'date'},op:'GREATER_THAN_OR_EQUAL',value:timestamp(new Date(0))}}];
  assert.equal((await expectStatus(query(owner,'DESCENDING',13,history),200)).length,13);
  assert.equal((await expectStatus(query(owner,'DESCENDING',25,history),200)).length,19);
});

test('el código es puntual y solo se consume una vez con una membresía nueva', async () => {
  const [owner, first, second, unverified] = await Promise.all([
    user(true), user(true), user(true), user(false),
  ]);
  const id = groupKey(), wrongId = groupKey();
  const valid = inviteKey(), revoked = inviteKey(), missing = inviteKey(), next = inviteKey();
  const deny = 403;
  await expectStatus(seedGroup(owner, id), 200);
  await expectStatus(seedGroup(second, wrongId), 200);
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
  await expectStatus(seedGroup(owner, id), 200);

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

test('la creación y los cambios de etapa de un intercambio pasan por el servidor', async () => {
  const [owner, admin, member] = await Promise.all([user(true), user(true), user(true)]);
  const id = groupKey();
  const deny = 403;
  await expectStatus(seedGroup(owner,id),200);
  const create = (actor, target, extra = {}) => setDocument(
    `groups/${id}/exchanges/${target}`,
    {
      creatorUid: text(actor.uid), name: text('Intercambio ficticio'), description: text(''),
      date: timestamp(new Date(Date.now() + 86400000)), status: text('draft'), ...extra,
    }, ['createdAt','updatedAt'],
  );
  await expectStatus(batch(owner, create(owner, 'sin-monto')), deny);
  await expectStatus(batch(trusted, create(owner, 'sin-monto')), 200);
  const result = await expectStatus(read(owner, `groups/${id}/exchanges/sin-monto`), 200);
  assert.ok(!('budgetCents' in result.fields));
  await expectStatus(batch(trusted, create(owner, 'monto', {budgetCents: integer(12550)})), 200);
  await expectStatus(batch(owner, create(owner, 'invalido', {budgetCents: integer(-1)})), deny);
  await expectStatus(batch(owner, create(owner, 'saltado', {status: text('open')})), deny);
  await expectStatus(read(member, `groups/${id}/exchanges`), deny);
  const a = inviteKey(), b = inviteKey();
  await expectStatus(issue(owner,id,a),200);
  await expectStatus(issue(owner,id,b),200);
  await expectStatus(redeem(admin,id,a),200);
  await expectStatus(redeem(member,id,b),200);
  await expectStatus(batch(trusted, rolePatch(id,admin,'admin')),200);
  await expectStatus(batch(member, create(member,'sin-permiso')), deny);
  await expectStatus(batch(admin, create(admin,'por-admin')), deny);
  await expectStatus(issue(admin,id,inviteKey()),200);
  const transition = (status, extra = {}) => setDocument(
    `groups/${id}/exchanges/sin-monto`, {status:text(status), ...extra}, ['updatedAt'], true,
  );
  await expectStatus(batch(admin, transition('drawn')), deny);
  await expectStatus(batch(admin, transition('closed')), deny);
  await expectStatus(batch(member, transition('open')), deny);
  await expectStatus(batch(admin, transition('open', {name:text('Cambio extra')})), deny);
  await expectStatus(batch(admin, transition('open')), deny);
  await expectStatus(batch(trusted, transition('open')), 200);
  await expectStatus(batch(owner, transition('closed')), deny);
  await expectStatus(batch(trusted, transition('closed')), 200);
  await expectStatus(batch(owner, transition('drawn')), deny);
  await expectStatus(batch(owner, transition('finished')), deny);
  await expectStatus(batch(owner, transition('open')), deny);
  await expectStatus(read(member, `groups/${id}/exchanges`), 200);
});

const dependentPath = (uid, id) => `users/${uid}/dependents/${id}`;
const linkedPath = (group, uid, id) => `groups/${group}/linkedParticipants/${uid}_${id}`;
const publishedPath = (link) => `${link}/details/profile`;
const trusted = {token:'owner'};
const dependentFields = (guardian, name, extras = {}) => ({
  guardianUid: text(guardian.uid), displayName: text(name), active: {booleanValue: true}, ...extras,
});
const createDependent = (actor, guardian, id, name, extras) => batch(actor,
  setDocument(dependentPath(guardian.uid, id), dependentFields(guardian, name, extras),
    ['createdAt', 'updatedAt']));
const editDependent = (actor, path, fields) => batch(actor, setDocument(path, fields, ['updatedAt'], true));

const exchangePath = (groupId, id) => `groups/${groupId}/exchanges/${id}`;
const registrationPath = (exchange, kind, source) => `${exchange}/participants/${kind}_${source}`;
const preferencesPath = registration => `${registration}/private/preferences`;
const directionKey = id => id.replaceAll('%', '%25').replaceAll('~', '%7E');
const restrictionPath = (exchange, giver, recipient) =>
  `${exchange}/restrictions/${directionKey(giver)}~${directionKey(recipient)}`;
const restriction = (exchange, giver, recipient, extra = {}) =>
  setDocument(restrictionPath(exchange, giver, recipient), {
    giverId: text(giver), recipientId: text(recipient), ...extra,
  }, ['createdAt']);
const exchangeFields = creator => ({
  creatorUid: text(creator.uid), name: text('Regalo familiar'), description: text(''),
  date: timestamp(new Date('2027-12-24T00:00:00.000Z')), status: text('draft'),
});
const createExchange = (actor, path, fields) =>
  batch(actor, setDocument(path, fields, ['createdAt','updatedAt']));
const seedExchange = (path, fields) => createExchange(trusted, path, fields);
const changeExchange = (actor, path, fields) =>
  batch(actor, setDocument(path, fields, ['updatedAt'], true));

async function joinGroup(owner, guest, groupId) {
  const code = inviteKey();
  await expectStatus(issue(owner, groupId, code), 200);
  await expectStatus(redeem(guest, groupId, code), 200);
  return (await expectStatus(read(guest, memberPath(groupId, guest)), 200)).fields.joinedAt;
}

test('las restricciones son administrativas, direccionales, únicas y limitadas al intercambio', async () => {
  const [owner, admin, guardian, outside, unverified] = await Promise.all([
    user(true), user(true), user(true), user(true), user(false),
  ]);
  const group = groupKey();
  const path = exchangePath(group, 'restricciones'), second = exchangePath(group, 'otro');
  await expectStatus(seedGroup(owner, group), 200);
  await joinGroup(owner, admin, group);
  const guardianJoinedAt = await joinGroup(owner, guardian, group);
  await expectStatus(batch(trusted, rolePatch(group, admin, 'admin')), 200);
  await expectStatus(seedExchange(path, exchangeFields(owner)), 200);
  await expectStatus(seedExchange(second, exchangeFields(owner)), 200);

  async function registerLinked(person, joinedAt, alias) {
    const dependent = groupKey();
    await expectStatus(createDependent(person, person, dependent, alias), 200);
    const link = linkedPath(group, person.uid, dependent);
    await expectStatus(batch(trusted,
      setDocument(link, {guardianUid:text(person.uid), dependentId:text(dependent), membershipJoinedAt:joinedAt}, ['linkedAt']),
      setDocument(publishedPath(link), {displayName:text(alias)}, ['linkedAt']),
    ), 200);
    const sourceId = link.split('/').at(-1);
    const sourceAt = (await expectStatus(read(admin, link), 200)).fields.linkedAt;
    await expectStatus(batch(trusted, setDocument(registrationPath(path, 'linked', sourceId), {
      kind:text('linked'), sourceId:text(sourceId), ownerUid:text(person.uid), sourceAt,
    }, ['registeredAt'])), 200);
    return {id:`linked_${sourceId}`, dependent:dependentPath(person.uid, dependent)};
  }
  const ownerJoinedAt = (await expectStatus(read(owner, memberPath(group, owner)), 200)).fields.joinedAt;
  const first = await registerLinked(owner, ownerJoinedAt, 'Persona uno');
  const last = await registerLinked(guardian, guardianJoinedAt, 'Persona dos');
  const forward = restriction(path, first.id, last.id);
  const reverse = restriction(path, last.id, first.id);
  const forwardPath = restrictionPath(path, first.id, last.id);
  const reversePath = restrictionPath(path, last.id, first.id);

  for (const actor of [null, guardian, outside, unverified]) {
    await expectStatus(batch(actor, forward), 403);
    await expectStatus(read(actor, `${path}/restrictions`), 403);
  }
  await expectStatus(batch(admin, restriction(path, first.id, first.id)), 403);
  await expectStatus(batch(admin, restriction(path, first.id, 'account_inexistente')), 403);
  await expectStatus(batch(admin, restriction(second, first.id, last.id)), 403);
  await expectStatus(batch(admin, restriction(path, first.id, last.id, {extra:text('dato')})), 403);
  await expectStatus(batch(admin, {
    ...forward, update:{...forward.update, name:`${database}/documents/${path}/restrictions/copia`},
  }), 403);

  const race = await Promise.all([batch(owner, forward), batch(admin, forward)]);
  assert.deepEqual(race.map(r => r.status).sort(), [200,403]);
  await expectStatus(read(admin, forwardPath), 200);
  await expectStatus(read(admin, reversePath), 404);
  await expectStatus(read(guardian, forwardPath), 403);
  await expectStatus(batch(guardian, deleteDocument(forwardPath)), 403);
  await expectStatus(batch(admin, deleteDocument(forwardPath)), 200);
  // Two different linked profiles exercise the largest rule lookup case.
  await expectStatus(batch(admin, forward, reverse), 200);
  const saved = await expectStatus(read(admin, `${path}/restrictions`), 200);
  assert.equal(saved.documents.length, 2);
+  await expectStatus(batch(admin, deleteDocument(reversePath)), 200);
  await expectStatus(batch(owner,
    setDocument(first.dependent, {active:{booleanValue:false}}, ['updatedAt'], true),
    reverse,
  ), 403);
  assert.equal((await expectStatus(read(owner, first.dependent), 200)).fields.active.booleanValue, true);
  await expectStatus(batch(guardian, deleteDocument(memberPath(group, guardian)),
    deleteDocument(indexPath(group, guardian))), 200);
  await expectStatus(batch(admin, reverse), 403);
  // Existing stale restrictions can be cleaned before finalization.
  await expectStatus(batch(admin, deleteDocument(forwardPath)), 200);
});

test('los clientes no pueden publicar ni leer asignaciones y las restricciones quedan bloqueadas en un sorteo finalizado', async () => {
  const [owner, guest, outside] = await Promise.all([user(true), user(true), user(true)]);
  const group = groupKey();
  const path = exchangePath(group, 'sorteo'), canceled = exchangePath(group, 'cancelado');
  await expectStatus(seedGroup(owner, group), 200);
  const guestJoined = await joinGroup(owner, guest, group);
  const ownerJoined = (await expectStatus(read(owner, memberPath(group, owner)), 200)).fields.joinedAt;
  for (const exchange of [path, canceled]) {
    await expectStatus(seedExchange(exchange, exchangeFields(owner)), 200);
    for (const [account, joinedAt] of [[owner, ownerJoined],[guest, guestJoined]]) {
      await expectStatus(batch(trusted, setDocument(registrationPath(exchange, 'account', account.uid), {
        kind:text('account'), sourceId:text(account.uid), ownerUid:text(account.uid), sourceAt:joinedAt,
      }, ['registeredAt'])), 200);
    }
  }
  const giver = `account_${owner.uid}`, recipient = `account_${guest.uid}`;
  const drawing = `${path}/assignments/${giver}`;
  const simulatedServer = {token:'owner'};
  const assignment = setDocument(drawing, {recipientId:text(recipient)}, ['createdAt']);
  await expectStatus(batch(owner, assignment), 403);
  await expectStatus(changeExchange(owner, path, {status:text('drawn')}), 403);
  await expectStatus(batch(owner, restriction(path, giver, recipient)), 200);
  await expectStatus(changeExchange(owner, canceled, {status:text('canceled')}), 200);
  await expectStatus(batch(owner, restriction(canceled, giver, recipient)), 403);
  await expectStatus(batch(owner, restriction(path, recipient, giver),
    setDocument(path, {status:text('canceled')}, ['updatedAt'], true)), 403);

  // Seed only this isolated emulator to represent a completed authoritative draw.
  await expectStatus(batch(simulatedServer, assignment,
    setDocument(path, {status:text('drawn')}, ['updatedAt'], true)), 200);
  assert.equal((await expectStatus(read(guest, path), 200)).fields.status.stringValue, 'drawn');
  for (const actor of [null, owner, guest, outside]) {
    await expectStatus(read(actor, drawing), 403);
    await expectStatus(read(actor, `${path}/assignments`), 403);
    await expectStatus(batch(actor, deleteDocument(drawing)), 403);
  }
  await expectStatus(batch(owner, assignment), 403);
  await expectStatus(batch(owner, restriction(path, recipient, giver)), 403);
  await expectStatus(batch(owner, deleteDocument(restrictionPath(path, giver, recipient))), 403);
  await expectStatus(batch(owner, deleteDocument(registrationPath(path, 'account', guest.uid))), 403);
  await expectStatus(changeExchange(owner, path, {status:text('open')}), 403);
});

test('administración del intercambio valida permisos, presupuesto y cancelación', async () => {
  const [owner, admin, member, outsider] = await Promise.all([user(true), user(true), user(true), user(true)]);
  const group = groupKey(), foreign = groupKey(), path = exchangePath(group, 'intercambio');
  await expectStatus(seedGroup(owner, group), 200);
  await expectStatus(seedGroup(outsider, foreign), 200);
  await joinGroup(owner, admin, group);
  await joinGroup(owner, member, group);
  await expectStatus(batch(trusted, rolePatch(group, admin, 'admin')), 200);
  await expectStatus(createExchange(null, path, exchangeFields(owner)), 403);
  await expectStatus(createExchange(member, path, exchangeFields(member)), 403);
  await expectStatus(createExchange(admin, exchangePath(foreign, 'ajeno'), exchangeFields(admin)), 403);
  await expectStatus(seedExchange(path, exchangeFields(admin)), 200);
  await expectStatus(read(null, path), 403);
  await expectStatus(read(outsider, path), 403);
  const created = await expectStatus(read(member, path), 200);
  assert.equal('budgetCents' in created.fields, false);
  await expectStatus(changeExchange(member, path, {name:text('Cambio')}), 403);
  await expectStatus(changeExchange(outsider, path, {status:text('canceled')}), 403);
  await expectStatus(changeExchange(admin, path, {creatorUid:text(owner.uid)}), 403);
  await expectStatus(changeExchange(admin, path, {budgetCents:integer(0)}), 403);
  await expectStatus(changeExchange(admin, path, {budgetCents:integer(100000001)}), 403);
  await expectStatus(changeExchange(admin, path, {budgetCents:{doubleValue:12.25}}), 403);
  await expectStatus(changeExchange(admin, path, {extra:text('dato')}), 403);
  await expectStatus(changeExchange(admin, path, {
    name: text('Nuevo nombre'), description: text('Regalos'), budgetCents: integer(28500),
  }), 200);
  await expectStatus(changeExchange(admin, path, {date:timestamp(new Date('2027-12-25T00:00:00.000Z'))}), 403);
  await expectStatus(changeExchange(admin, path, {status:text('open')}), 403);
  await expectStatus(changeExchange(admin, path, {status:text('closed')}), 403);
  await expectStatus(changeExchange(trusted, path, {status:text('closed')}), 200);
  const removeBudget = setDocument(path, {name:text('Nuevo nombre')}, ['updatedAt'], true);
  removeBudget.updateMask.fieldPaths.push('budgetCents');
  await expectStatus(batch(admin, removeBudget), 200);
  const updated = await expectStatus(read(member, path), 200);
  assert.equal(updated.fields.name.stringValue, 'Nuevo nombre');
  assert.equal(updated.fields.status.stringValue, 'closed');
  assert.equal('budgetCents' in updated.fields, false);
  assert.deepEqual(updated.fields.createdAt, created.fields.createdAt);
  await expectStatus(changeExchange(member, path, {status:text('canceled')}), 403);
  await expectStatus(changeExchange(admin, path, {status:text('canceled')}), 200);
  assert.equal((await expectStatus(read(member, path), 200)).fields.status.stringValue, 'canceled');
  await expectStatus(changeExchange(owner, path, {name:text('Otro cambio')}), 403);
  await expectStatus(changeExchange(owner, path, {status:text('open')}), 403);
  await expectStatus(batch(owner, deleteDocument(path)), 403);
});

test('la selección usa identidades vigentes y las preferencias son privadas por registro', async () => {
  const [owner, guardian, peer, external, unverified] = await Promise.all([
    user(true), user(true), user(true), user(true), user(false),
  ]);
  const group = groupKey(), otherGroup = groupKey(), child = groupKey();
  const path = exchangePath(group, 'seleccion'), second = exchangePath(group, 'otro');
  await expectStatus(seedGroup(owner, group), 200);
  await expectStatus(seedGroup(external, otherGroup), 200);
  const joined = await joinGroup(owner, guardian, group);
  const peerJoined = await joinGroup(owner, peer, group);
  const ownJoined = (await expectStatus(read(owner, memberPath(group, owner)), 200)).fields.joinedAt;
  const externalJoined = (await expectStatus(read(external, memberPath(otherGroup, external)), 200)).fields.joinedAt;
  await expectStatus(seedExchange(path, exchangeFields(owner)), 200);
  await expectStatus(seedExchange(second, exchangeFields(owner)), 200);
  const profile = dependentPath(guardian.uid, child);
  await expectStatus(createDependent(guardian, guardian, child, 'Persona vinculada', {age:integer(63)}), 200);
  const link = linkedPath(group, guardian.uid, child);
  await expectStatus(batch(trusted,
    setDocument(link, {guardianUid:text(guardian.uid), dependentId:text(child), membershipJoinedAt:joined}, ['linkedAt']),
    setDocument(publishedPath(link), {displayName:text('Persona vinculada')}, ['linkedAt']),
  ), 200);
  const linkAt = (await expectStatus(read(owner, link), 200)).fields.linkedAt;
  const linkedId = link.split('/').at(-1);
  const ownEntry = registrationPath(path, 'account', owner.uid);
  const guardianEntry = registrationPath(path, 'account', guardian.uid);
  const linkedEntry = registrationPath(path, 'linked', linkedId);
  const peerEntry = registrationPath(path, 'account', peer.uid);
  const enroll = (actor, entry, kind, source, responsible, epoch, extra = {}) => batch(actor,
    setDocument(entry, {
      kind: text(kind), sourceId: text(source), ownerUid: text(responsible.uid), sourceAt: epoch, ...extra,
    }, ['registeredAt']));
  const enrollAccount = (actor, entry, who, epoch, extra) =>
    enroll(actor, entry, 'account', who.uid, who, epoch, extra);
  const enrollLinked = (actor, entry, who = guardian, extra) =>
    enroll(actor, entry, 'linked', linkedId, who, linkAt, extra);

  await expectStatus(enrollAccount(guardian, guardianEntry, guardian, joined), 403);
  await expectStatus(enrollAccount(owner, registrationPath(path, 'account', external.uid), external, externalJoined), 403);
  await expectStatus(enrollAccount(owner, registrationPath(exchangePath(group, 'inexistente'), 'account', owner.uid), owner, ownJoined), 403);
  await expectStatus(enrollLinked(owner, linkedEntry, owner), 403);
  await expectStatus(enrollLinked(owner, linkedEntry, guardian, {age:integer(63)}), 403);
  await expectStatus(enrollAccount(owner, `${path}/participants/copia`, owner, ownJoined), 403);
  await expectStatus(enrollAccount(trusted, ownEntry, owner, ownJoined), 200);
  await expectStatus(enrollAccount(trusted, guardianEntry, guardian, joined), 200);
  await expectStatus(enrollAccount(trusted, peerEntry, peer, peerJoined), 200);
  await expectStatus(enrollLinked(trusted, linkedEntry), 200);
  await expectStatus(enrollLinked(owner, linkedEntry), 403);
  await expectStatus(read(external, `${path}/participants`), 403);
  await expectStatus(read(unverified, `${path}/participants`), 403);
  const roster = await expectStatus(read(peer, `${path}/participants`), 200);
  assert.equal(roster.documents.length, 4);
  assert.deepEqual(Object.keys(roster.documents[0].fields).sort(),
    ['kind','ownerUid','registeredAt','sourceAt','sourceId']);

  const registeredAt = (await expectStatus(read(guardian, linkedEntry), 200)).fields.registeredAt;
  const selfAt = (await expectStatus(read(guardian, guardianEntry), 200)).fields.registeredAt;
  const privateDoc = preferencesPath(linkedEntry);
  const writePreferences = (actor, target, epoch, extras = {}) => batch(actor,
    setDocument(target, {
      likes:text('Libros'), preferences:text('Ediciones en español'), ideas:text('Novela'),
      registeredAt:epoch, shared:{arrayValue:{values:[text('likes')]}}, ...extras,
    }, ['updatedAt']));
  await expectStatus(read(guardian, privateDoc), 404);
  await expectStatus(writePreferences(guardian, privateDoc, registeredAt, {ideas:text('x'.repeat(501))}), 403);
  await expectStatus(writePreferences(guardian, privateDoc, registeredAt, {public:{booleanValue:true}}), 403);
  await expectStatus(writePreferences(guardian, privateDoc, selfAt), 403);
  await expectStatus(writePreferences(guardian, privateDoc, registeredAt), 200);
  await expectStatus(writePreferences(guardian, preferencesPath(guardianEntry), selfAt), 200);
  await expectStatus(read(guardian, privateDoc), 200);
  await expectStatus(read(guardian, `${linkedEntry}/private`), 403);
  await expectStatus(read(null, privateDoc), 403);
  await expectStatus(read(owner, privateDoc), 403);
  await expectStatus(read(peer, privateDoc), 403);
  await expectStatus(read(external, privateDoc), 403);
  await expectStatus(writePreferences(owner, privateDoc, registeredAt), 403);
  await expectStatus(batch(guardian, deleteDocument(guardianEntry)), 403);
  await expectStatus(batch(trusted, deleteDocument(guardianEntry)), 200);
  await expectStatus(read(guardian, preferencesPath(guardianEntry)), 403);
  await expectStatus(enrollAccount(trusted, guardianEntry, guardian, joined), 200);
  await expectStatus(writePreferences(guardian, preferencesPath(guardianEntry), selfAt), 403);

  await expectStatus(batch(guardian, deleteDocument(memberPath(group, guardian)),
    deleteDocument(indexPath(group, guardian))), 200);
  await expectStatus(enrollLinked(owner, registrationPath(second, 'linked', linkedId)), 403);
  await expectStatus(read(guardian, privateDoc), 403);
  const rejoined = await joinGroup(owner, guardian, group);
  await expectStatus(read(guardian, privateDoc), 403);
  await expectStatus(enrollAccount(trusted, guardianEntry, guardian, rejoined), 200);
  await expectStatus(enrollLinked(owner, registrationPath(second, 'linked', linkedId)), 403);
  await expectStatus(batch(trusted,
    setDocument(link, {guardianUid:text(guardian.uid), dependentId:text(child), membershipJoinedAt:rejoined}, ['linkedAt']),
    setDocument(publishedPath(link), {displayName:text('Persona vinculada')}, ['linkedAt']),
  ), 200);
  const newLinkAt = (await expectStatus(read(owner, link), 200)).fields.linkedAt;
  await expectStatus(enroll(trusted, linkedEntry, 'linked', linkedId, guardian, newLinkAt), 200);
  await expectStatus(editDependent(guardian, profile, {active:{booleanValue:false}}), 200);
  await expectStatus(enroll(owner, registrationPath(second, 'linked', linkedId), 'linked', linkedId, guardian, newLinkAt), 403);
  await expectStatus(read(guardian, privateDoc), 403);
  const newSelfAt = (await expectStatus(read(guardian, guardianEntry), 200)).fields.registeredAt;
  await expectStatus(changeExchange(owner, path, {status:text('canceled')}), 200);
  await expectStatus(batch(owner, deleteDocument(peerEntry)), 403);
  await expectStatus(writePreferences(guardian, preferencesPath(guardianEntry), newSelfAt), 403);
});

test('solo el tutor verificado administra perfiles privados con nombre y edad válidos', async () => {
  const [guardian, other, unverified] = await Promise.all([user(true), user(true), user(false)]);
  const id = groupKey(), path = dependentPath(guardian.uid, id);
  const deny = 403;
  await expectStatus(createDependent(null, guardian, id, 'Nombre'), deny);
  await expectStatus(createDependent(other, guardian, id, 'Nombre'), deny);
  await expectStatus(createDependent(unverified, unverified, id, 'Nombre'), deny);
  await expectStatus(createDependent(guardian, guardian, id, ''), deny);
  await expectStatus(createDependent(guardian, guardian, id, ' \u00A0 '), deny);
  await expectStatus(createDependent(guardian, guardian, id, 'a'.repeat(121)), deny);
  for (const age of [integer(-1), integer(121), text('9'), {doubleValue: 8.5}]) {
    await expectStatus(createDependent(guardian, guardian, id, 'Nombre', {age}), deny);
  }
  await expectStatus(createDependent(guardian, guardian, id, 'Nombre', {role: text('admin')}), deny);
  await expectStatus(createDependent(guardian, guardian, id, 'Nombre'), 200);
  const created = await expectStatus(read(guardian, path), 200);
  assert.equal('age' in created.fields, false);
  await expectStatus(read(guardian, `users/${guardian.uid}/dependents`), 200);
  await expectStatus(read(other, `users/${guardian.uid}/dependents`), deny);
  await expectStatus(read(null, path), deny);
  await expectStatus(read(other, path), deny);
  await expectStatus(editDependent(other, path, {displayName: text('Cambio ajeno')}), deny);
  await expectStatus(editDependent(guardian, path, {guardianUid: text(other.uid)}), deny);
  await expectStatus(editDependent(guardian, path, {age: integer(-1)}), deny);
  await expectStatus(editDependent(guardian, path, {displayName: text('')}), deny);
  await expectStatus(editDependent(guardian, path, {unexpected: text('dato')}), deny);
  await expectStatus(editDependent(guardian, path, {displayName: text('Nombre nuevo'), age: integer(0)}), 200);
  const edited = await expectStatus(read(guardian, path), 200);
  assert.equal(edited.fields.displayName.stringValue, 'Nombre nuevo');
  assert.equal(edited.fields.age.integerValue, '0');
  assert.deepEqual(edited.fields.createdAt, created.fields.createdAt);
  await expectStatus(batch(guardian, deleteDocument(path)), deny);
});

test('los regalos de perfil solo se administran por su titular, con campos y consentimiento válidos', async () => {
  const [guardian, admin, unrelated, unverified] = await Promise.all([user(true), user(true), user(true), user(false)]);
  const id = groupKey(), group = groupKey();
  const root = dependentPath(guardian.uid, id);
  const own = `users/${guardian.uid}/personal/gifts`, managed = root + '/personal/gifts';
  const array = fields => ({arrayValue:{values:fields.map(text)}});
  const set = (actor, target, values = {}, shared = []) => write(
    actor, target, {values:{mapValue:{fields:values}}, shared:array(shared)}, ['updatedAt'],
  );
  await expectStatus(seedGroup(admin, group), 200);
  await joinGroup(admin, guardian, group);
  await expectStatus(read(guardian, own), 404);
  await expectStatus(set(guardian, managed), 403);
  await expectStatus(createDependent(guardian, guardian, id, 'Persona de prueba', {age:integer(9)}), 200);
  await expectStatus(set(guardian, own), 200);
  for (const actor of [null, admin, unrelated, unverified]) {
    await expectStatus(read(actor, own), 403);
    await expectStatus(read(actor, managed), 403);
    await expectStatus(set(actor, managed, {avatar:text('gift')}, ['avatar']), 403);
  }
  await expectStatus(set(guardian, own, {age:integer(121)}), 403);
  await expectStatus(set(guardian, own, {avatar:text('https://example.test/a.png')}), 403);
  await expectStatus(set(guardian, own, {shoeSize:text('26')}), 403);
  await expectStatus(set(guardian, own, {colors:text('#FAF8F4,not-a-color')}), 403);
  await expectStatus(set(guardian, own, {likes:text('x'.repeat(501))}), 403);
  await expectStatus(set(guardian, own, {}, ['email']), 403);
  await expectStatus(set(guardian, own, {}, ['avatar','avatar']), 403);
  await expectStatus(set(guardian, own, {age:integer(30), avatar:text('leaf'),
    shoeSize:text('26'),shoeSystem:text('MX'),colors:text('#FAF8F4,#961F2C')}, ['avatar','shoeSize']), 200);
  await expectStatus(set(guardian, managed, {avatar:text('google')}), 403);
  await expectStatus(set(guardian, managed, {age:integer(9)}), 403);
  await expectStatus(set(guardian, managed, {about:text('Acerca de mí'), avatar:text('gift')}, ['age','avatar']), 200);
  const stored = await expectStatus(read(guardian, managed), 200);
  assert.equal(stored.fields.values.mapValue.fields.avatar.stringValue, 'gift');
  await expectStatus(set(guardian, managed, {about:text('Edición privada')}, []), 200);
  await expectStatus(read(guardian, root + '/personal'), 403);
  await expectStatus(editDependent(guardian, root, {active:{booleanValue:false}}), 200);
  await expectStatus(set(guardian, managed), 403);
});

test('los vínculos son únicos, ocultan la edad y requieren un perfil y membresía vigentes', async () => {
  const [owner, guardian, outsider, admin] = await Promise.all([user(true), user(true), user(true), user(true)]);
  const [first, second, third, foreign, id] = Array.from({length: 5}, groupKey);
  const deny = 403;
  const original = 'Nombre visible';
  const renamed = 'Nombre actualizado';
  const path = dependentPath(guardian.uid, id);
  const link = linkedPath(first, guardian.uid, id);
  const name = publishedPath(link);
  const inviteGuardian = async () => {
    const code = inviteKey();
    await expectStatus(issue(owner, first, code), 200);
    await expectStatus(redeem(guardian, first, code), 200);
    return (await expectStatus(read(guardian, memberPath(first, guardian)), 200)).fields.joinedAt;
  };
  const addLink = (actor, target, memberEpoch, fields = {}, marker = {}) => batch(actor,
    setDocument(target, {
      guardianUid: text(guardian.uid), dependentId: text(id), membershipJoinedAt: memberEpoch, ...marker,
    }, ['linkedAt']),
    setDocument(publishedPath(target), {displayName: text(original), ...fields}, ['linkedAt']));
  const publishName = (actor, target, displayName, linkedAt) =>
    batch(actor, setDocument(publishedPath(target), {displayName: text(displayName), linkedAt}));

  await expectStatus(seedGroup(owner, first), 200);
  await expectStatus(seedGroup(guardian, second), 200);
  await expectStatus(seedGroup(guardian, third), 200);
  await expectStatus(seedGroup(outsider, foreign), 200);
  const oldEpoch = await inviteGuardian();
  const adminCode = inviteKey();
  await expectStatus(issue(owner, first, adminCode), 200);
  await expectStatus(redeem(admin, first, adminCode), 200);
  await expectStatus(batch(trusted, rolePatch(first, admin, 'admin')), 200);
  await expectStatus(createDependent(guardian, guardian, id, original, {age: integer(11)}), 200);
  await expectStatus(read(admin, path), deny);
  await expectStatus(editDependent(admin, path, {displayName: text('Cambio de administrador')}), deny);

  await expectStatus(addLink(null, link, oldEpoch), deny);
  await expectStatus(addLink(outsider, link, oldEpoch), deny);
  await expectStatus(addLink(guardian, link, oldEpoch), deny);
  await expectStatus(addLink(admin, link, oldEpoch), deny);
  await expectStatus(addLink(guardian, linkedPath(foreign, guardian.uid, id), oldEpoch), deny);
  await expectStatus(batch(trusted, rolePatch(first, guardian, 'admin')), 200);
  await expectStatus(addLink(guardian, link, oldEpoch), deny);
  await expectStatus(addLink(guardian, link, oldEpoch, {age: integer(11)}), deny);
  await expectStatus(addLink(guardian, link, oldEpoch, {displayName: text('Nombre distinto')}), deny);
  await expectStatus(addLink(guardian, link, oldEpoch, {}, {dependentId: text(groupKey())}), deny);
  await expectStatus(addLink(guardian, `groups/${first}/linkedParticipants/${groupKey()}`, oldEpoch), deny);
  await expectStatus(batch(guardian, setDocument(link, {
    guardianUid: text(guardian.uid), dependentId: text(id), membershipJoinedAt: oldEpoch,
  }, ['linkedAt'])), deny);
  await expectStatus(addLink(trusted, link, oldEpoch), 200);
  await expectStatus(addLink(guardian, link, oldEpoch), deny);
  await expectStatus(batch(trusted, rolePatch(first, guardian, 'member')), 200);
  const secondEpoch = (await expectStatus(read(guardian, memberPath(second, guardian)), 200)).fields.joinedAt;
  const secondLink = linkedPath(second, guardian.uid, id);
  await expectStatus(addLink(trusted, secondLink, secondEpoch), 200);

  await expectStatus(read(null, `groups/${first}/linkedParticipants`), deny);
  await expectStatus(read(outsider, `groups/${first}/linkedParticipants`), deny);
  await expectStatus(read(outsider, link), deny);
  await expectStatus(read(outsider, name), deny);
  await expectStatus(read(admin, `groups/${first}/linkedParticipants`), 200);
  const directory = await expectStatus(read(admin, link), 200);
  assert.deepEqual(Object.keys(directory.fields).sort(),
    ['dependentId', 'guardianUid', 'linkedAt', 'membershipJoinedAt']);
  const visible = await expectStatus(read(admin, name), 200);
  assert.deepEqual(Object.keys(visible.fields).sort(), ['displayName', 'linkedAt']);
  await expectStatus(publishName(admin, link, original, visible.fields.linkedAt), deny);

  await expectStatus(editDependent(guardian, path, {displayName: text(renamed)}), 200);
  await expectStatus(read(admin, name), deny);
  await expectStatus(read(guardian, publishedPath(secondLink)), deny);
  await expectStatus(publishName(guardian, link, original, visible.fields.linkedAt), deny);
  const secondAt = (await expectStatus(read(guardian, secondLink), 200)).fields.linkedAt;
  await expectStatus(publishName(guardian, secondLink, renamed, secondAt), 200);
  await expectStatus(publishName(guardian, link, renamed, visible.fields.linkedAt), 200);
  assert.equal((await expectStatus(read(admin, name), 200)).fields.displayName.stringValue, renamed);
  await expectStatus(read(guardian, publishedPath(secondLink)), 200);

  await expectStatus(batch(guardian, deleteDocument(memberPath(first, guardian)),
    deleteDocument(indexPath(first, guardian))), 200);
  await expectStatus(read(admin, name), deny);
  await expectStatus(read(guardian, publishedPath(secondLink)), 200);
  const newEpoch = await inviteGuardian();
  assert.notDeepEqual(oldEpoch, newEpoch);
  await expectStatus(read(admin, name), deny);
  await expectStatus(addLink(guardian, link, oldEpoch, {displayName: text(renamed)}), deny);
  await expectStatus(addLink(guardian, link, newEpoch, {displayName: text(renamed)}), deny);
  await expectStatus(addLink(trusted, link, newEpoch, {displayName: text(renamed)}), 200);
  await expectStatus(read(admin, name), 200);

  await expectStatus(editDependent(guardian, path, {active: {booleanValue: false}}), 200);
  await expectStatus(read(admin, name), deny);
  await expectStatus(read(guardian, publishedPath(secondLink)), deny);
  const thirdEpoch = (await expectStatus(read(guardian, memberPath(third, guardian)), 200)).fields.joinedAt;
  await expectStatus(addLink(guardian, linkedPath(third, guardian.uid, id), thirdEpoch,
    {displayName: text(renamed)}), deny);
  await expectStatus(editDependent(guardian, path, {active: {booleanValue: true}}), deny);
});

test('las solicitudes y novedades dependen de membresía, rol y destinatario, con recibos privados', async () => {
  const [owner, guardian, other, outside, unverified] = await Promise.all([
    user(true), user(true), user(true), user(true), user(false),
  ]);
  const group = groupKey(), requestId = groupKey(), eventId = groupKey();
  const base = `groups/${group}`;
  const target = `${base}/joinRequests/${requestId}`;
  const groupEvent = `${base}/joinEvents/${eventId}`;
  const personalEvent = `users/${guardian.uid}/notifications/${eventId}`;
  const receipt = `users/${guardian.uid}/notificationReads/${eventId}`;
  const slot = `${base}/joinRequestSlots/${groupKey()}`;
  const fields = {guardianUid:text(guardian.uid), status:text('pending')};
  await expectStatus(seedGroup(owner, group), 200);
  await joinGroup(owner, guardian, group);
  await joinGroup(owner, other, group);
  await expectStatus(batch({token:'owner'}, setDocument(target, fields), setDocument(groupEvent, {}),
    setDocument(personalEvent, {}), setDocument(slot, {})), 200);
  for (const actor of [null, unverified, outside, other]) await expectStatus(read(actor, target), 403);
  await expectStatus(read(guardian, target), 200);
  await expectStatus(read(owner, target), 200);
  await expectStatus(read(guardian, `${base}/joinRequests`), 403);
  await expectStatus(read(owner, `${base}/joinRequests`), 200);
  const query = await expectStatus(request(`${documents}/${base}:runQuery`, {
    method:'POST', token:guardian.token, data:{structuredQuery:{
      from:[{collectionId:'joinRequests'}], where:{fieldFilter:{
        field:{fieldPath:'guardianUid'}, op:'EQUAL', value:text(guardian.uid),
      }},
    }},
  }), 200);
  assert.equal(query[0].document.fields.status.stringValue, 'pending');
  await expectStatus(read(owner, groupEvent), 200);
  await expectStatus(read(guardian, groupEvent), 403);
  await expectStatus(read(outside, groupEvent), 403);
  await expectStatus(read(guardian, personalEvent), 200);
  await expectStatus(read(owner, personalEvent), 403);
  await expectStatus(read(other, personalEvent), 403);
  for (const actor of [guardian, owner, other]) {
    await expectStatus(batch(actor, setDocument(target, {status:text('accepted')}, [], true)), 403);
    await expectStatus(batch(actor, setDocument(`${base}/joinRequests/${groupKey()}`, fields)), 403);
    await expectStatus(batch(actor, setDocument(groupEvent, {})), 403);
    await expectStatus(batch(actor, setDocument(personalEvent, {})), 403);
    await expectStatus(read(actor, slot), 403);
    await expectStatus(batch(actor, setDocument(slot, {})), 403);
  }
  await expectStatus(batch(guardian, setDocument(receipt, {}, ['readAt'])), 200);
  await expectStatus(read(guardian, receipt), 200);
  await expectStatus(batch(guardian, setDocument(receipt, {status:text('accepted')}, ['readAt'])), 403);
  await expectStatus(batch(other, setDocument(receipt, {}, ['readAt'])), 403);
  await expectStatus(read(owner, receipt), 403);
  assert.equal((await expectStatus(read(owner, target), 200)).fields.status.stringValue, 'pending');
  await expectStatus(batch(trusted, rolePatch(group, other, 'admin')), 200);
  await expectStatus(read(other, groupEvent), 200);
  await expectStatus(batch(trusted, rolePatch(group, other, 'member')), 200);
  await expectStatus(read(other, groupEvent), 403);
  await expectStatus(batch(guardian, deleteDocument(memberPath(group, guardian)),
    deleteDocument(indexPath(group, guardian))), 200);
  await expectStatus(read(guardian, target), 403);
  await expectStatus(read(guardian, personalEvent), 200);
});

test('las preferencias push, dispositivos y colas son privadas aun para un administrador global', async () => {
  const [actor, outside] = await Promise.all([user(true), user(true)]);
  await expectStatus(batch({token:'owner'}, setDocument(`platformAdmins/${actor.uid}`, {active:{booleanValue:true}})), 200);
  for (const collection of ['pushDevices', 'pushTokenClaims', 'pushPreferences', 'pushDeliveries', 'notificationEvents',
      'paperNoticeWindows', 'fakePushReceipts', 'accountInvitations']) {
    const path = `${collection}/${actor.uid}`;
    const stub = {marker:text('fixture')};
    await expectStatus(batch({token:'owner'}, setDocument(path, stub)), 200);
    for (const client of [actor, outside, null]) {
      await expectStatus(read(client, path), 403);
      await expectStatus(read(client, collection), 403);
      await expectStatus(batch(client, setDocument(path, stub)), 403);
    }
  }
});

test('permisos del sorteo e historial se escriben exclusivamente desde el servicio', async () => {
  const [owner, admin, member, outsider] = await Promise.all([user(true), user(true), user(true), user(true)]);
  const group = groupKey();
  const base = `groups/${group}`;
  const grant = `${base}/drawGrants/${admin.uid}`;
  const event = `${base}/groupAccessEvents/${groupKey()}`;
  await expectStatus(seedGroup(owner, group), 200);
  const adminSince = await joinGroup(owner, admin, group);
  await joinGroup(owner, member, group);
  await expectStatus(batch(trusted, rolePatch(group, admin, 'admin'),
    setDocument(grant, {joinedAt:adminSince}),
    setDocument(event, {actorUid:text(owner.uid), subjectUid:text(admin.uid), action:text('grant')}),
  ), 200);
  for (const actor of [null, owner, admin, member, outsider]) {
    await expectStatus(batch(actor, setDocument(grant, {joinedAt:adminSince})), 403);
    await expectStatus(batch(actor, deleteDocument(grant)), 403);
    await expectStatus(batch(actor, setDocument(event, {action:text('revoke')})), 403);
  }
  await expectStatus(read(owner, grant), 200);
  await expectStatus(read(admin, grant), 200);
  await expectStatus(read(owner, `${base}/drawGrants`), 200);
  await expectStatus(read(owner, event), 200);
  for (const actor of [null, admin, member, outsider]) {
    await expectStatus(read(actor, `${base}/drawGrants`), 403);
    await expectStatus(read(actor, event), 403);
    if (actor !== admin) await expectStatus(read(actor, grant), 403);
  }
  await expectStatus(batch(admin, deleteDocument(memberPath(group, admin)),
    deleteDocument(indexPath(group, admin))), 403);
  await expectStatus(batch(owner, rolePatch(group, admin, 'member')), 403);
});

test('el consentimiento de edad se puede guardar al crear una persona a cargo y sigue siendo privado', async () => {
  const [guardian, outsider] = await Promise.all([user(true), user(true)]);
  const id = groupKey();
  const path = dependentPath(guardian.uid, id);
  const profile = `${path}/personal/gifts`;
  await expectStatus(batch(guardian,
    setDocument(path, {guardianUid:text(guardian.uid), displayName:text('Persona ficticia'),
      age:integer(9), active:{booleanValue:true}}, ['createdAt','updatedAt']),
    setDocument(profile, {values:{mapValue:{}}, shared:{arrayValue:{values:[text('age')]}},
      visibilitySet:{arrayValue:{values:[]}}}, ['updatedAt']),
  ), 200);
  await expectStatus(read(guardian, profile), 200);
  await expectStatus(read(outsider, profile), 403);
  await expectStatus(batch(outsider, setDocument(profile, {values:{mapValue:{}},
    shared:{arrayValue:{values:[text('age')]}}}, ['updatedAt'])), 403);
});

test('editar los datos y gustos de una persona a cargo conserva la privacidad y falla de forma atómica', async () => {
  const [guardian, outsider] = await Promise.all([user(true), user(true)]);
  const path = dependentPath(guardian.uid, groupKey());
  const preferences = `${path}/personal/gifts`;
  await expectStatus(batch(guardian,
    setDocument(path, {guardianUid:text(guardian.uid), displayName:text('Perfil anterior'),
      age:integer(8), active:{booleanValue:true}}, ['createdAt','updatedAt']),
  ), 200);

  const basics = setDocument(path, {displayName:text('Perfil actualizado'), age:integer(9)}, ['updatedAt'], true);
  const wishes = values => setDocument(preferences, {values:{mapValue:{fields:values}},
    shared:{arrayValue:{values:[text('wishlist')]}},
    visibilitySet:{arrayValue:{values:[text('age'),text('likes')]}}}, ['updatedAt']);
  const values = {wishlist:text('Libros'), likes:text('Dato privado')};
  await expectStatus(batch(guardian, basics, wishes({...values, age:integer(9)})), 403);
  assert.equal((await expectStatus(read(guardian, path), 200)).fields.displayName.stringValue, 'Perfil anterior');
  await expectStatus(read(guardian, preferences), 404);

  await expectStatus(batch(outsider, basics, wishes(values)), 403);
  await expectStatus(batch(guardian, basics, wishes(values)), 200);
  assert.equal((await expectStatus(read(guardian, path), 200)).fields.age.integerValue, '9');
  const stored = (await expectStatus(read(guardian, preferences), 200)).fields;
  assert.equal(stored.values.mapValue.fields.age, undefined);
  assert.deepEqual(stored.shared.arrayValue.values, [text('wishlist')]);
  await expectStatus(read(outsider, path), 403);
  await expectStatus(read(outsider, preferences), 403);
});

test('los documentos globales son privados y cada creación usa exclusivamente el servidor', async () => {
  const [global, owner, outsider] = await Promise.all([user(true), user(true), user(true)]);
  const id = groupKey();
  const exchange = exchangePath(id, 'resguardado');
  const role = `platformAdmins/${global.uid}`;
  const access = `platformAccess/${owner.uid}`;
  await expectStatus(batch(trusted,
    setDocument(role, {active:{booleanValue:true}}),
    setDocument(access, {mode:text('permanent')}),
    setDocument('platformAudit/demo', {action:text('grant')}),
  ), 200);
  await expectStatus(read(global, role), 200);
  await expectStatus(read(owner, access), 200);
  await expectStatus(read(outsider, access), 403);
  await expectStatus(read(owner, role), 403);
  for (const actor of [global, owner, outsider]) {
    await expectStatus(read(actor, 'platformAudit/demo'), 403);
    await expectStatus(batch(actor, setDocument('platformAudit/demo', {action:text('alterado')})), 403);
    await expectStatus(batch(actor, setDocument(`platformAdmins/${actor.uid}`, {active:{booleanValue:true}})), 403);
    await expectStatus(batch(actor, setDocument(access, {
      limits:{mapValue:{fields:{groups:integer(99)}}},
    }, [], true)), 403);
  }
  await expectStatus(seedGroup(owner, groupKey(), owner), 403);
  await expectStatus(seedGroup(global, groupKey(), global), 403);
  await expectStatus(seedGroup(owner, id), 200);
  await expectStatus(createExchange(owner, exchange, exchangeFields(owner)), 403);
  await expectStatus(seedExchange(exchange, exchangeFields(owner)), 200);
  const member = await expectStatus(read(owner, memberPath(id, owner)), 200);
  await expectStatus(batch(owner, setDocument(registrationPath(exchange, 'account', owner.uid), {
    kind:text('account'), sourceId:text(owner.uid), ownerUid:text(owner.uid), sourceAt:member.fields.joinedAt,
  }, ['registeredAt'])), 403);
  await expectStatus(read(global, exchange), 403);
  await expectStatus(read(global, `${exchange}/assignments`), 403);
});
