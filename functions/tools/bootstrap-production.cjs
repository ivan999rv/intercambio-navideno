'use strict';

const {initializeApp, applicationDefault, deleteApp} = require('firebase-admin/app');
const {getAuth} = require('firebase-admin/auth');
const {getFirestore, FieldValue} = require('firebase-admin/firestore');

const projectId = 'toco-aaae8';

async function countAccounts(auth) {
  let total = 0;
  let token;
  do {
    const page = await auth.listUsers(1000, token);
    total += page.users.length;
    token = page.pageToken;
  } while (token);
  return total;
}

function bootstrapArguments(env, args) {
  const [operation, uid, ...extra] = args;
  if (env.TOCO_PROVISION_CONFIRM !== projectId || env.GOOGLE_CLOUD_PROJECT !== projectId ||
      (env.GCLOUD_PROJECT && env.GCLOUD_PROJECT !== projectId) || env.FIREBASE_CONFIG ||
      env.FUNCTIONS_EMULATOR || env.FIRESTORE_EMULATOR_HOST || env.FIREBASE_AUTH_EMULATOR_HOST ||
      !['--check', '--initialize', '--reconcile'].includes(operation) || extra.length || typeof uid !== 'string' ||
      uid.length > 128 || uid === '.' || uid === '..' || /[/\u0000-\u0020\u007f]/.test(uid) || !uid) {
    throw new Error('Revisa la confirmación explícita, proyecto, operación y UID. Usa un operador autenticado por ADC.');
  }
  return {operation, uid};
}

async function requireClosedSignups(credential, request = fetch) {
  const {access_token: token} = await credential.getAccessToken();
  const response = await request(`https://identitytoolkit.googleapis.com/admin/v2/projects/${projectId}/config`, {
    headers: {Authorization: `Bearer ${token}`, 'x-goog-user-project': projectId},
    redirect: 'error', signal: AbortSignal.timeout(12_000),
  });
  if (!response.ok) throw new Error(`No se pudo verificar el cierre de altas de Identity Platform (HTTP ${response.status}).`);
  const config = await response.json();
  if (config.subtype !== 'IDENTITY_PLATFORM' || config.client?.permissions?.disabledUserSignup !== true) {
    throw new Error('Activa Identity Platform y deshabilita las altas de clientes antes de aprovisionar la primera cuenta.');
  }
}

async function main(env, args) {
  const {operation, uid} = bootstrapArguments(env, args);
  const credential = applicationDefault();
  if (operation !== '--reconcile') await requireClosedSignups(credential);
  const app = initializeApp({projectId, credential});
  try {
    const auth = getAuth(app);
    const db = getFirestore(app);
    const user = await auth.getUser(uid);
    if (!user.emailVerified || user.disabled || !user.email || !user.displayName?.trim()) {
      throw new Error('La cuenta debe estar activa, con correo verificado y nombre.');
    }
    if (operation === '--check') {
      process.stdout.write('Identity Platform mantiene las altas cerradas. El UID existe, está activo y tiene correo verificado y nombre.\n');
      return;
    }
    const config = db.doc('platformSettings/registration');
    const admin = db.doc(`platformAdmins/${uid}`);
    const marker = db.doc('platformSettings/bootstrap');
    const profile = db.doc(`users/${uid}`);
    const before = await config.get();
    if (operation === '--reconcile' && (!before.exists || before.get('open') !== false)) {
      throw new Error('Suspende el registro antes de conciliar el censo.');
    }
    if (operation === '--reconcile' && Date.now() - before.updateTime.toMillis() < 60_000) {
      throw new Error('Espera un minuto desde la suspensión para que finalicen las altas en curso.');
    }
    const total = await countAccounts(auth);
    await db.runTransaction(async tx => {
      const [policy, role, initial, current] = await tx.getAll(config, admin, marker, profile);
      const now = FieldValue.serverTimestamp();
      if (operation === '--reconcile') {
        if (role.get('active') !== true || policy.get('open') !== false || !policy.updateTime?.isEqual(before.updateTime)) {
          throw new Error('No se pudo verificar la autorización o la suspensión del registro.');
        }
        tx.update(config, {total, updatedAt: now});
      } else {
        if (policy.exists && initial.get('uid') === uid && role.get('active') === true) return;
        const admins = await tx.get(db.collection('platformAdmins').limit(1));
        if (policy.exists || initial.exists || !admins.empty) throw new Error('Ya existe una configuración inicial.');
        if (current.exists && (current.get('uid') !== uid ||
          current.get('email')?.toLowerCase() !== user.email.toLowerCase())) {
          throw new Error('El perfil existente no coincide con la identidad de Auth. Revisa el UID sin sobrescribir el perfil.');
        }
        if (!current.exists) tx.create(profile, {uid, email: user.email, displayName: user.displayName.trim(), createdAt: now, updatedAt: now});
        tx.create(admin, {active: true, createdAt: now});
        tx.create(marker, {uid, createdAt: now});
        tx.create(config, {maximum: 50, total, open: false, updatedAt: now});
      }
      tx.create(db.collection('platformAudit').doc(), {action: operation === '--initialize' ? 'bootstrap' : 'registrationReconcile',
        actorUid: uid, targetUid: uid, authorization: 'none', result: 'success', createdAt: now});
    });
    process.stdout.write(`Censo verificado. Cuentas de Auth contabilizadas: ${total}.\n`);
  } finally {
    await deleteApp(app);
  }
}

if (require.main === module) main(process.env, process.argv.slice(2)).catch(error => {
  process.stderr.write(`${error.message}\n`);
  process.exitCode = 1;
});

module.exports = {bootstrapArguments, requireClosedSignups};
