const assert = require('node:assert/strict');
const {once} = require('node:events');
const http = require('node:http');
const test = require('node:test');
const {verifyLocalEmulators} = require('../tools/bootstrap-superadmin.cjs');

const manual = 'toco-aaae8';
const origin = 'http://127.0.0.1:4400';
const version = '15.37.0';
const env = {
  GCLOUD_PROJECT: manual,
  FIREBASE_AUTH_EMULATOR_HOST: '127.0.0.1:9099',
  FIRESTORE_EMULATOR_HOST: '127.0.0.1:8080',
};

function setup(projectId = manual, configuration = env) {
  const locator = {pid: 12, version, origins: [origin, 'http://[::1]:4400']};
  const advertised = name => {
    const host = configuration[name === 'auth' ? 'FIREBASE_AUTH_EMULATOR_HOST' : 'FIRESTORE_EMULATOR_HOST'];
    const [address, port] = host.split(':');
    return {name, host: address, port: Number(port)};
  };
  const services = {auth: advertised('auth'), firestore: advertised('firestore')};
  if (projectId === manual) services.functions = {name: 'functions', host: '127.0.0.1', port: 5001};
  const local = host => host.replace(/^localhost:/, '127.0.0.1:');
  const auth = 'http://' + local(configuration.FIREBASE_AUTH_EMULATOR_HOST) +
    '/emulator/v1/projects/' + projectId + '/config';
  const firestore = 'http://' + local(configuration.FIRESTORE_EMULATOR_HOST) + '/';
  const requests = [];
  const responses = {
    [origin + '/']: JSON.stringify(locator),
    [origin + '/emulators']: JSON.stringify(services),
    [auth]: JSON.stringify({signIn: {allowDuplicateEmails: false}}),
    [firestore]: 'Ok\n',
  };
  const readLocator = async path => {
    assert.ok(path.endsWith('hub-' + projectId + '.json'));
    return JSON.stringify(locator);
  };
  const request = async (url, body) => {
    assert.equal(body, undefined, 'La verificación solo puede realizar lecturas');
    requests.push(url);
    assert.ok(Object.hasOwn(responses, url), 'Destino inesperado: ' + url);
    return responses[url];
  };
  return {locator, services, requests, responses, auth, firestore, readLocator, request};
}

test('toco-aaae8 exige un Hub compatible y comprueba Auth y Firestore con lecturas locales', async () => {
  const fixture = setup();
  assert.deepEqual(await verifyLocalEmulators(manual, env, fixture), {
    auth: '127.0.0.1:9099', firestore: '127.0.0.1:8080',
  });
  assert.deepEqual(fixture.requests, [origin + '/', origin + '/emulators', fixture.auth, fixture.firestore]);
});

test('los proyectos demo conservan puertos independientes y localhost se resuelve a loopback', async () => {
  const projectId = 'demo-toco-reglas';
  const configuration = {
    GCLOUD_PROJECT: projectId,
    FIREBASE_AUTH_EMULATOR_HOST: 'localhost:19099',
    FIRESTORE_EMULATOR_HOST: '127.0.0.1:18080',
  };
  const fixture = setup(projectId, configuration);
  assert.deepEqual(await verifyLocalEmulators(projectId, configuration, fixture), {
    auth: '127.0.0.1:19099', firestore: '127.0.0.1:18080',
  });
});

test('bloquea proyectos, hosts y puertos no autorizados antes de leer el Hub', async () => {
  const unused = () => assert.fail('El entorno inválido no debe realizar E/S');
  const dependencies = {readLocator: unused, request: unused};
  const scenarios = [
    ['otro-proyecto', {...env, GCLOUD_PROJECT: 'otro-proyecto'}],
    [manual, {...env, GCLOUD_PROJECT: 'demo-toco-reglas'}],
    [manual, {...env, FIREBASE_AUTH_EMULATOR_HOST: undefined}],
    [manual, {...env, FIREBASE_AUTH_EMULATOR_HOST: 'identitytoolkit.googleapis.com:443'}],
    [manual, {...env, FIREBASE_AUTH_EMULATOR_HOST: '127.0.0.1:19099'}],
    [manual, {...env, FIRESTORE_EMULATOR_HOST: 'firestore.googleapis.com:443'}],
    [manual, {...env, FIRESTORE_EMULATOR_HOST: '127.0.0.1:8081'}],
    [manual, {...env, FIRESTORE_EMULATOR_HOST: '127.0.0.1:9099'}],
    [manual, {...env, FIRESTORE_EMULATOR_HOST: '127.0.0.1:65536'}],
  ];
  for (const [projectId, configuration] of scenarios) {
    await assert.rejects(verifyLocalEmulators(projectId, configuration, dependencies), /proyecto debe|hosts locales/);
  }
});

test('un localizador ausente, corrupto o remoto no permite consultar el Hub', async () => {
  const unused = () => assert.fail('No se debe contactar un Hub sin un localizador válido');
  for (const content of ['{', JSON.stringify({pid: 12, version, origins: ['http://example.test:4400']}),
    JSON.stringify({pid: 0, version, origins: [origin]})]) {
    await assert.rejects(verifyLocalEmulators(manual, env, {
      readLocator: async () => content, request: unused,
    }), /localizador/);
  }
  await assert.rejects(verifyLocalEmulators(manual, env, {
    readLocator: async () => { throw new Error('ENOENT'); }, request: unused,
  }), /localizador/);
});

test('rechaza un proceso distinto, otro proyecto anunciado o un Hub que dejó de responder', async () => {
  for (const changes of [{pid: 99}, {projectId: 'demo-toco-otro'}, {origins: ['http://127.0.0.1:4499']}]) {
    const fixture = setup();
    fixture.responses[origin + '/'] = JSON.stringify({...fixture.locator, ...changes});
    await assert.rejects(verifyLocalEmulators(manual, env, fixture), /verificar el Emulator Hub/);
    assert.deepEqual(fixture.requests, [origin + '/']);
  }
  const fixture = setup();
  await assert.rejects(verifyLocalEmulators(manual, env, {
    ...fixture, request: async () => { throw new Error('ECONNREFUSED'); },
  }), /verificar el Emulator Hub/);
});

test('bloquea servicios ausentes o con puertos distintos en el registro del Hub', async () => {
  for (const service of ['auth', 'firestore', 'functions']) {
    const fixture = setup();
    fixture.services[service].port++;
    fixture.responses[origin + '/emulators'] = JSON.stringify(fixture.services);
    await assert.rejects(verifyLocalEmulators(manual, env, fixture), /hosts y puertos esperados/);
    assert.deepEqual(fixture.requests, [origin + '/', origin + '/emulators']);
  }
  const fixture = setup();
  delete fixture.services.auth;
  fixture.responses[origin + '/emulators'] = JSON.stringify(fixture.services);
  await assert.rejects(verifyLocalEmulators(manual, env, fixture), /hosts y puertos esperados/);
});

test('rechaza que un servicio anunciado no esté activo o responda como un servidor distinto', async () => {
  for (const key of ['auth', 'firestore']) {
    const fixture = setup();
    fixture.responses[fixture[key]] = '{}';
    await assert.rejects(verifyLocalEmulators(manual, env, fixture), /Auth y Firestore deben responder/);
    const inactive = setup();
    const request = async url => {
      if (url === inactive[key]) throw new Error('ECONNREFUSED');
      return inactive.request(url);
    };
    await assert.rejects(verifyLocalEmulators(manual, env, {...inactive, request}), /Auth y Firestore deben responder/);
  }
});

test('las solicitudes reales al Hub no siguen redirecciones', async t => {
  let attempted = false;
  const destination = http.createServer((_request, response) => {
    attempted = true;
    response.end('{}');
  });
  destination.listen(0, '127.0.0.1');
  await once(destination, 'listening');
  t.after(() => destination.close());
  const redirect = http.createServer((_request, response) => {
    response.writeHead(302, {Location: 'http://127.0.0.1:' + destination.address().port + '/'});
    response.end();
  });
  redirect.listen(0, '127.0.0.1');
  await once(redirect, 'listening');
  t.after(() => redirect.close());
  await assert.rejects(verifyLocalEmulators(manual, env, {
    readLocator: async () => JSON.stringify({
      pid: 12, version, origins: ['http://127.0.0.1:' + redirect.address().port],
    }),
  }), /302/);
  assert.equal(attempted, false);
});
