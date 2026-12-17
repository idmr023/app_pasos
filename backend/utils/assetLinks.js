// Digital Asset Links (/.well-known/assetlinks.json): vincula este dominio con
// la app Android para que Google Contraseñas comparta las credenciales
// guardadas en la web con la app (y al revés).
//
// Las huellas SHA-256 de los certificados de firma van en la variable de
// entorno ANDROID_CERT_SHA256 (separadas por coma). Sin ella se usan la clave
// de release (hybridpace-release.jks, android/key.properties) y la de debug
// (builds de desarrollo). Con Play App Signing, sumar la huella que muestra
// Play Console.
// Ver una huella: keytool -list -v -keystore <archivo> -alias <alias>

const ANDROID_PACKAGE = 'com.hybridpace.app';
const DEFAULT_FINGERPRINTS = [
  // Release (hybridpace-release.jks, alias hybridpace)
  '26:4C:54:1C:02:F5:DC:0A:F9:7C:13:3C:24:A7:54:99:7F:1A:E2:0A:A0:CF:C4:13:AE:C9:B6:F9:D2:44:F9:32',
  // Debug
  '32:11:DD:BA:DA:74:FE:13:70:B2:12:E1:D3:1E:DB:3B:40:A8:4E:86:14:4C:17:50:8E:F0:D6:DE:C0:7B:76:74',
];

const FINGERPRINT_RE = /^([0-9A-F]{2}:){31}[0-9A-F]{2}$/;

function parseFingerprints(raw) {
  if (!raw || !raw.trim()) return DEFAULT_FINGERPRINTS;
  const list = raw
    .split(',')
    .map((s) => s.trim().toUpperCase())
    .filter((s) => FINGERPRINT_RE.test(s));
  return list.length > 0 ? [...new Set(list)] : DEFAULT_FINGERPRINTS;
}

function buildAssetLinks(raw = process.env.ANDROID_CERT_SHA256) {
  return [
    {
      relation: [
        'delegate_permission/common.handle_all_urls',
        'delegate_permission/common.get_login_creds',
      ],
      target: {
        namespace: 'android_app',
        package_name: ANDROID_PACKAGE,
        sha256_cert_fingerprints: parseFingerprints(raw),
      },
    },
  ];
}

module.exports = { buildAssetLinks, parseFingerprints, ANDROID_PACKAGE, DEFAULT_FINGERPRINTS };
