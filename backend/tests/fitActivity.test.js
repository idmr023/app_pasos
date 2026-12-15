const test = require('node:test');
const assert = require('node:assert/strict');
const zlib = require('zlib');
const { fitToSession, parseFitPoints } = require('../services/fitActivity');

const FIT_EPOCH_S = 631065600;
const DEG_TO_SEMI = 2 ** 31 / 180;

// Escritor FIT mínimo para las pruebas: definiciones + datos little-endian.
function buildFit(messages) {
  const parts = [];
  for (const m of messages) {
    if (m.def) {
      const h = Buffer.alloc(6);
      h.writeUInt8(0x40 | m.local, 0);
      h.writeUInt8(0, 1);
      h.writeUInt8(0, 2); // little-endian
      h.writeUInt16LE(m.global, 3);
      h.writeUInt8(m.fields.length, 5);
      parts.push(h, Buffer.from(m.fields.flatMap(([num, size, base]) => [num, size, base])));
    } else {
      const header = m.compressed != null ? 0x80 | (m.local << 5) | m.compressed : m.local;
      const body = Buffer.concat(m.values.map(([kind, v]) => {
        const b = Buffer.alloc({ u8: 1, u16: 2, u32: 4, i32: 4 }[kind]);
        ({ u8: () => b.writeUInt8(v), u16: () => b.writeUInt16LE(v), u32: () => b.writeUInt32LE(v), i32: () => b.writeInt32LE(v) })[kind]();
        return b;
      }));
      parts.push(Buffer.from([header]), body);
    }
  }
  const data = Buffer.concat(parts);
  const header = Buffer.alloc(14);
  header.writeUInt8(14, 0);
  header.writeUInt8(0x20, 1);
  header.writeUInt16LE(2100, 2);
  header.writeUInt32LE(data.length, 4);
  header.write('.FIT', 8, 'ascii');
  return Buffer.concat([header, data, Buffer.alloc(2)]);
}

const FILE_ID = { def: true, local: 0, global: 0, fields: [[0, 1, 0x00]] };
const SESSION = { def: true, local: 1, global: 18, fields: [[5, 1, 0x00], [6, 1, 0x00]] };
// record: timestamp, lat, lon, enhanced_altitude, heart_rate, cadence, distance
const RECORD = { def: true, local: 2, global: 20, fields: [[253, 4, 0x86], [0, 4, 0x85], [1, 4, 0x85], [78, 4, 0x86], [3, 1, 0x02], [4, 1, 0x02], [5, 4, 0x86]] };
const RECORD_NO_GPS = { def: true, local: 2, global: 20, fields: [[253, 4, 0x86], [3, 1, 0x02], [5, 4, 0x86]] };

/** Carrera de `km` a 5:00 min/km hacia el norte, 1 punto cada 5 s, con FC y cadencia por pierna. */
function runFit({ km = 3, fileType = 4, sport = 1, subSport = 0, gps = true, compressedEvery = 0 } = {}) {
  const start = Date.UTC(2026, 11, 10, 11, 0, 0) / 1000 - FIT_EPOCH_S; // 6:00 en Lima
  const speed = 1000 / 300; // m/s
  const n = Math.round((km * 1000) / speed / 5);
  const msgs = [FILE_ID, { local: 0, values: [['u8', fileType]] }, gps ? RECORD : RECORD_NO_GPS];
  for (let i = 0; i <= n; i++) {
    const dist = i * 5 * speed;
    const ts = start + i * 5;
    const lat = -12.1 + dist / 111195;
    if (!gps) {
      msgs.push({ local: 2, values: [['u32', ts], ['u8', 150], ['u32', Math.round(dist * 100)]] });
      continue;
    }
    const values = [['i32', Math.round(lat * DEG_TO_SEMI)], ['i32', Math.round(-77.03 * DEG_TO_SEMI)], ['u32', (100 + 500) * 5], ['u8', 150], ['u8', 85], ['u32', Math.round(dist * 100)]];
    if (compressedEvery && i % compressedEvery) {
      // Mismo record sin timestamp, con la hora en la cabecera comprimida.
      msgs.push({ def: true, local: 3, global: 20, fields: RECORD.fields.slice(1) });
      msgs.push({ local: 3, compressed: ts % 32, values });
      msgs.push(RECORD);
    } else {
      msgs.push({ local: 2, values: [['u32', ts], ...values] });
    }
  }
  msgs.push(SESSION, { local: 1, values: [['u8', sport], ['u8', subSport]] });
  return buildFit(msgs);
}

function zipOf(name, data, deflate) {
  const body = deflate ? zlib.deflateRawSync(data) : data;
  const nameBuf = Buffer.from(name);
  const local = Buffer.alloc(30);
  local.writeUInt32LE(0x04034b50, 0);
  local.writeUInt16LE(deflate ? 8 : 0, 8);
  local.writeUInt32LE(body.length, 18);
  local.writeUInt32LE(data.length, 22);
  local.writeUInt16LE(nameBuf.length, 26);
  const cd = Buffer.alloc(46);
  cd.writeUInt32LE(0x02014b50, 0);
  cd.writeUInt16LE(deflate ? 8 : 0, 10);
  cd.writeUInt32LE(body.length, 20);
  cd.writeUInt32LE(data.length, 24);
  cd.writeUInt16LE(nameBuf.length, 28);
  cd.writeUInt32LE(0, 42);
  const cdOffset = local.length + nameBuf.length + body.length;
  const eocd = Buffer.alloc(22);
  eocd.writeUInt32LE(0x06054b50, 0);
  eocd.writeUInt16LE(1, 8);
  eocd.writeUInt16LE(1, 10);
  eocd.writeUInt32LE(cd.length + nameBuf.length, 12);
  eocd.writeUInt32LE(cdOffset, 16);
  return Buffer.concat([local, nameBuf, body, cd, nameBuf, eocd]);
}

test('fit: carrera con GPS → distancia, ritmo, FC, cadencia y parciales', () => {
  const r = fitToSession(runFit({ km: 3 }));
  assert.equal(r.error, undefined);
  const s = r.session;
  assert.equal(s.sport, 'run');
  assert.ok(Math.abs(s.distance - 3000) <= 20, `distancia ${s.distance}`);
  assert.ok(Math.abs(s.movingTime - 900) <= 10, `tiempo ${s.movingTime}`);
  assert.equal(s.averageHeartRate, 150);
  assert.equal(s.averageCadence, 170); // 85 por pierna → pasos/min
  assert.equal(s.splits.length, 3);
  assert.ok(s.bestEfforts.some((e) => e.name === '1K'));
  assert.equal(s.startDate.toISOString(), '2026-12-10T11:00:00.000Z');
  assert.equal(s.title, 'Carrera matutina');
});

test('fit: cinta sin GPS usa la distancia del reloj', () => {
  const r = fitToSession(runFit({ km: 2, gps: false }));
  assert.equal(r.error, undefined);
  assert.ok(Math.abs(r.session.distance - 2000) <= 20);
});

test('fit: trail y bici según session.sport / sub_sport', () => {
  assert.equal(fitToSession(runFit({ subSport: 3 })).session.sport, 'trail');
  assert.equal(fitToSession(runFit({ sport: 2 })).session.sport, 'ride');
});

test('fit: horas en cabecera comprimida', () => {
  const pts = parseFitPoints(runFit({ km: 1, compressedEvery: 3 })).points;
  for (let i = 1; i < pts.length; i++) assert.equal(pts[i].t - pts[i - 1].t, 5000);
});

test('fit: .zip de Garmin Connect (guardado y comprimido)', () => {
  const fit = runFit({ km: 1 });
  for (const deflate of [false, true]) {
    const r = fitToSession(zipOf('123456_ACTIVITY.fit', fit, deflate));
    assert.equal(r.error, undefined);
    assert.ok(Math.abs(r.session.distance - 1000) <= 20);
  }
});

test('fit: errores claros', () => {
  assert.match(fitToSession(Buffer.from('<gpx></gpx>')).error, /no es un archivo \.fit/i);
  assert.match(fitToSession(runFit({ fileType: 6 })).error, /ruta/);
  assert.match(fitToSession(zipOf('notas.txt', Buffer.from('hola'), false)).error, /no trae/);
  assert.match(fitToSession(runFit({ km: 1 }).subarray(0, 40)).error, /recorrido|dañado/);
});
