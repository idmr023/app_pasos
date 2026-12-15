const test = require('node:test');
const assert = require('node:assert');
const { buildAssetLinks, parseFingerprints, ANDROID_PACKAGE, DEFAULT_FINGERPRINTS } = require('../utils/assetLinks');

const FP = 'AA:BB:CC:DD:EE:FF:00:11:22:33:44:55:66:77:88:99:AA:BB:CC:DD:EE:FF:00:11:22:33:44:55:66:77:88:99';

test('sin variable usa la huella por defecto', () => {
  assert.deepStrictEqual(parseFingerprints(undefined), DEFAULT_FINGERPRINTS);
  assert.deepStrictEqual(parseFingerprints('  '), DEFAULT_FINGERPRINTS);
});

test('acepta varias huellas, normaliza y quita repetidas e inválidas', () => {
  const raw = `${FP.toLowerCase()}, ${FP}, no-es-huella, ${DEFAULT_FINGERPRINTS[0]}`;
  assert.deepStrictEqual(parseFingerprints(raw), [FP, DEFAULT_FINGERPRINTS[0]]);
});

test('si todas son inválidas cae a la huella por defecto', () => {
  assert.deepStrictEqual(parseFingerprints('abc,123'), DEFAULT_FINGERPRINTS);
});

test('declara compartir credenciales con el paquete de la app', () => {
  const [stmt] = buildAssetLinks(FP);
  assert.ok(stmt.relation.includes('delegate_permission/common.get_login_creds'));
  assert.strictEqual(stmt.target.namespace, 'android_app');
  assert.strictEqual(stmt.target.package_name, ANDROID_PACKAGE);
  assert.deepStrictEqual(stmt.target.sha256_cert_fingerprints, [FP]);
});
