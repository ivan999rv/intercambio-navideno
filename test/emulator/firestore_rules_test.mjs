import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import test from 'node:test';

const project = 'toco-aaae8';

function emulator(variable) {
  const value = process.env[variable];
  const url = value && new URL('http://' + value);
  if (!url || !['localhost', '127.0.0.1', '[::1]'].includes(url.hostname)) {
    throw new Error('Ejecuta esta prueba dentro de Firebase Emulator Suite.');
  }
  return url.origin;
}

const auth = emulator('FIREBASE_AUTH_EMULATOR_HOST');
const firestore = emulator('FIRESTORE_EMULATOR_HOST');
const database = `projects/${project}/databases/(default)`;
const documents = `${firestore}/v1/${database}/documents`;

async function request(url, { method = 'GET', token, data } = {}) {
  const response = await fetch(url, {
    method,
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

  assert.equal((await write(owner, target, { ...original, uid: text(other.uid) }, ['updatedAt'])).status, denied);
  assert.equal((await write(owner, target, { ...original, admin: { booleanValue: true } }, ['updatedAt'])).status, denied);
  assert.equal((await write(owner, target, { ...original, displayName: text('x'.repeat(121)) }, ['updatedAt'])).status, denied);
  assert.equal((await write(owner, target, { ...original, displayName: { integerValue: '5' } }, ['updatedAt'])).status, denied);
  const { updatedAt, ...preserved } = original;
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
