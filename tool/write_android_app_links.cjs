'use strict';

const {existsSync, mkdirSync, writeFileSync} = require('node:fs');
const {resolve, join} = require('node:path');

function androidAssociation(fingerprint) {
  if (typeof fingerprint !== 'string' || !/^(?:[a-f\d]{64}|(?:[a-f\d]{2}:){31}[a-f\d]{2})$/i.test(fingerprint.trim())) {
    throw new Error('Proporciona el SHA-256 del certificado del APK release verificado con apksigner.');
  }
  const sha256 = fingerprint.trim().replaceAll(':', '').toUpperCase().match(/../g).join(':');
  return [{relation: ['delegate_permission/common.handle_all_urls'], target: {
    namespace: 'android_app', package_name: 'com.toco.intercambios', sha256_cert_fingerprints: [sha256],
  }}];
}

function writeAssociation(directory, fingerprint) {
  const config = androidAssociation(fingerprint);
  const web = resolve(directory);
  if (!existsSync(join(web, 'index.html')) || !existsSync(join(web, 'manifest.json'))) {
    throw new Error('Compila primero la versión web de Tocó.');
  }
  const known = join(web, '.well-known');
  mkdirSync(known, {recursive: true});
  const result = join(known, 'assetlinks.json');
  writeFileSync(result, `${JSON.stringify(config, null, 2)}\n`, 'utf8');
  return result;
}

if (require.main === module) {
  try {
    console.log(writeAssociation('build/web', process.argv[2]));
  } catch (error) {
    console.error(error.message);
    process.exitCode = 1;
  }
}

module.exports = {androidAssociation, writeAssociation};
