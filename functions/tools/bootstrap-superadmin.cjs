const {randomUUID} = require('node:crypto');
const {readFile} = require('node:fs/promises');
const http = require('node:http');
const {tmpdir} = require('node:os');
const {join} = require('node:path');

const manualProject = 'toco-aaae8';
const demoProject = /^demo-[a-z0-9-]{2,25}$/;

function localAuthority(value) {
  const match = /^(127\.0\.0\.1|localhost|\[::1\]):([1-9][0-9]{0,4})$/.exec(value);
  if (!match || Number(match[2]) > 65535) return null;
  const host = match[1] === 'localhost' ? '127.0.0.1' : match[1];
  return host + ':' + match[2];
}

function localRequest(url, body) {
  const target = new URL(url);
  if (target.protocol !== 'http:' ||
      !localAuthority(target.hostname + ':' + (target.port || '80')) ||
      target.username || target.password) {
    throw new Error('Solo se permiten solicitudes HTTP a emuladores de loopback.');
  }
  const payload = body === undefined ? undefined : JSON.stringify(body);
  return new Promise((resolve, reject) => {
    // Use a direct connection, with neither a proxy nor automatic redirects.
    const request = http.request(target, {
      hostname: target.hostname === '[::1]' ? '::1' : '127.0.0.1',
      agent: false,
      method: payload === undefined ? 'GET' : 'POST',
      signal: AbortSignal.timeout(12000),
      // "owner" is the operator context recognized by the local emulators.
      headers: payload === undefined ? {} : {
        Authorization: 'Bearer owner',
        'Content-Type': 'application/json',
        'Content-Length': Buffer.byteLength(payload),
      },
    }, response => {
      response.setEncoding('utf8');
      let data = '';
      response.on('data', chunk => { data += chunk; });
      response.on('error', reject);
      response.on('end', () => {
        if (response.statusCode < 200 || response.statusCode >= 300) {
          const error = new Error('El emulador rechazó la operación (' + response.statusCode + ').');
          error.status = response.statusCode;
          reject(error);
        } else {
          resolve(data);
        }
      });
    });
    request.on('error', reject);
    request.end(payload);
  });
}

async function post(url, body) {
  return JSON.parse(await localRequest(url, body));
}

async function verifyLocalEmulators(projectId, env, {
  readLocator = filename => readFile(filename, 'utf8'),
  request = localRequest,
} = {}) {
  const manual = projectId === manualProject;
  if ((!manual && !demoProject.test(projectId ?? '')) || env.GCLOUD_PROJECT !== projectId) {
    throw new Error('El proyecto debe ser toco-aaae8 o un proyecto demo y coincidir con GCLOUD_PROJECT.');
  }
  const auth = localAuthority(env.FIREBASE_AUTH_EMULATOR_HOST);
  const firestore = localAuthority(env.FIRESTORE_EMULATOR_HOST);
  if (!auth || !firestore || auth === firestore ||
      (manual && (auth !== '127.0.0.1:9099' || firestore !== '127.0.0.1:8080'))) {
    throw new Error('Configura los hosts locales de Auth y Firestore. Para toco-aaae8 usa 127.0.0.1:9099 y 127.0.0.1:8080.');
  }

  const locatorPath = join(tmpdir(), 'hub-' + projectId + '.json');
  let locator;
  try {
    locator = JSON.parse(await readLocator(locatorPath));
  } catch {
    throw new Error('No se encontró un localizador válido del Emulator Hub para ' + projectId + '.');
  }
  const origins = locator?.origins;
  if (!Number.isSafeInteger(locator?.pid) || locator.pid < 1 ||
      typeof locator.version !== 'string' || !locator.version ||
      !Array.isArray(origins) || origins.length === 0 ||
      !origins.every(origin => typeof origin === 'string' && origin.startsWith('http://') &&
        localAuthority(origin.slice(7)))) {
    throw new Error('El localizador del Emulator Hub no identifica un proceso y orígenes locales válidos.');
  }

  const origin = origins.find(value => !value.includes('[::1]')) ?? origins[0];
  const hub = 'http://' + localAuthority(origin.slice(7));
  let live, services;
  try {
    live = JSON.parse(await request(hub + '/'));
    if (live?.pid !== locator.pid || live.version !== locator.version ||
        !Array.isArray(live.origins) || !live.origins.includes(origin) ||
        (live.projectId !== undefined && live.projectId !== projectId)) {
      throw new Error('Identidad del Hub distinta del localizador.');
    }
    services = JSON.parse(await request(hub + '/emulators'));
  } catch (error) {
    throw new Error('No se pudo verificar el Emulator Hub de ' + projectId + '. ' + error.message);
  }
  const matches = (name, expected) => {
    const service = services?.[name];
    return service?.name === name && Number.isInteger(service.port) &&
      localAuthority(service.host + ':' + service.port) === expected;
  };
  if (!matches('auth', auth) || !matches('firestore', firestore) ||
      (manual && services?.functions && !matches('functions', '127.0.0.1:5001'))) {
    throw new Error('El Emulator Hub no anuncia los servicios en los hosts y puertos esperados.');
  }

  try {
    const [config, health] = await Promise.all([
      request('http://' + auth + '/emulator/v1/projects/' + projectId + '/config'),
      request('http://' + firestore + '/'),
    ]);
    if (typeof JSON.parse(config)?.signIn?.allowDuplicateEmails !== 'boolean' || health.trim() !== 'Ok') {
      throw new Error('Respuesta inesperada de los servicios locales.');
    }
  } catch (error) {
    throw new Error('Los emuladores de Auth y Firestore deben responder antes del alta. ' + error.message);
  }
  return {auth, firestore};
}

async function bootstrap(database, base, uid) {
  const root = database + '/documents/';
  const role = root + 'platformAdmins/' + uid;
  const marker = root + 'platformSettings/bootstrap';
  const profile = root + 'users/' + uid;
  const {transaction} = await post(base + ':beginTransaction', {});
  let committed = false;
  try {
    const rows = await post(base + ':batchGet', {documents:[role, marker, profile],transaction});
    const found = new Map(rows.flatMap(row => row.found ? [[row.found.name,row.found.fields]] : []));
    if (!found.has(profile)) throw new Error('La cuenta debe completar su registro en Tocó.');
    if (found.has(marker)) {
      if (found.get(marker).uid?.stringValue === uid && found.get(role)?.active?.booleanValue === true) {
        return 'La cuenta ya está configurada.';
      }
      throw new Error('Ya se configuró la primera cuenta de superadministración.');
    }
    const existing = await post(base + ':runQuery', {
      structuredQuery:{from:[{collectionId:'platformAdmins'}],limit:1},transaction,
    });
    if (existing.some(row => row.document)) throw new Error('Ya existen registros de superadministración.');
    const text = value => ({stringValue:value});
    const create = (name, fields) => ({
      update:{name,fields}, currentDocument:{exists:false},
      updateTransforms:[{fieldPath:'createdAt',setToServerValue:'REQUEST_TIME'}],
    });
    await post(base + ':commit', {transaction,writes:[
      create(role,{active:{booleanValue:true}}),
      create(marker,{uid:text(uid)}),
      create(root + 'platformAudit/' + randomUUID(),{
        action:text('bootstrap'), actorUid:text(uid), targetUid:text(uid),
        authorization:text('none'), result:text('success'),
      }),
    ]});
    committed = true;
    return 'Superadministración configurada en el emulador.';
  } finally {
    if (!committed) await post(base + ':rollback',{transaction}).catch(() => {});
  }
}

async function main() {
  const [projectId, uid, ...extra] = process.argv.slice(2);
  const checking = uid === '--check';
  if (extra.length || (!checking &&
      (!uid || uid.length > 128 || uid === '.' || uid === '..' || /[/\u0000-\u001f\u007f]/.test(uid)))) {
    throw new Error('Indica el proyecto y el UID de la cuenta o usa --check para verificar los emuladores.');
  }
  const {auth, firestore} = await verifyLocalEmulators(projectId, process.env);
  if (checking) {
    process.stdout.write('Emuladores verificados para ' + projectId + ': Auth en ' + auth + ', Firestore en ' + firestore + '.\n');
    return;
  }
  const users = await post('http://' + auth + '/identitytoolkit.googleapis.com/v1/projects/' +
    projectId + '/accounts:lookup', {localId:[uid]});
  const account = users.users?.find(user => user.localId === uid);
  if (!account?.emailVerified || account.disabled) throw new Error('La cuenta debe estar activa y verificada.');
  const database = 'projects/' + projectId + '/databases/(default)';
  for (let attempt = 0; ; attempt++) {
    try {
      const result = await bootstrap(database, 'http://' + firestore + '/v1/' + database + '/documents', uid);
      process.stdout.write(result + '\n');
      return;
    } catch (error) {
      if (error.status !== 409 || attempt >= 2) throw error;
    }
  }
}

if (require.main === module) {
  main().catch(error => {
    process.stderr.write(error.message + '\n');
    process.exitCode = 1;
  });
}

module.exports = {verifyLocalEmulators};
