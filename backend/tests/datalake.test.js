const test = require('node:test');
const assert = require('node:assert/strict');
const { hashId, coarsen, trimPrivacyZone, runRow, pointRows, partitionKey } = require('../utils/anonymize');
const { straightTrack } = require('./helpers');

const SALT = 'una-sal-de-prueba-larga';

test('data lake: hash estable, no reversible y dependiente de la sal', () => {
  assert.equal(hashId('u1', SALT), hashId('u1', SALT));
  assert.notEqual(hashId('u1', SALT), hashId('u1', `${SALT}x`));
  assert.equal(hashId('u1', SALT).length, 24);
  assert.throws(() => hashId('u1', 'corta'), /16 caracteres/);
});

test('data lake: coordenadas redondeadas', () => {
  assert.equal(coarsen(-12.04637, 0.01), -12.05);
  assert.equal(coarsen(-77.04281, 0.001), -77.043);
  assert.equal(coarsen(NaN), null);
});

test('data lake: recorta 300 m al inicio y al final (zona de privacidad)', () => {
  const pts = straightTrack([{ meters: 2000, secPerKm: 300 }]);
  const trimmed = trimPrivacyZone(pts, 300);
  assert.ok(trimmed.length > 0 && trimmed.length < pts.length);
  assert.ok(trimmed[0].latitude > pts[0].latitude + 0.0026);
  assert.deepEqual(trimPrivacyZone(pts.slice(0, 40), 300), []); // 390 m: nada se exporta
});

test('data lake: fila de carrera sin datos personales', () => {
  const pts = straightTrack([{ meters: 3000, secPerKm: 300 }]);
  const session = { code: 'ABC123', runner: '64b000000000000000000001', startedAt: new Date('2026-12-01T11:00:00Z'), endedAt: new Date('2026-12-01T11:15:00Z'), totalDistance: 3, avgPace: 5, title: 'Carrera de Jessica' };
  const row = runRow(session, pts, { salt: SALT });
  const json = JSON.stringify(row);
  assert.ok(!json.includes('ABC123') && !json.includes('64b0000') && !json.includes('Jessica'));
  assert.equal(row.dt, '2026-12-01');
  assert.equal(row.start_hour, 6);
  assert.equal(row.duration_s, 900);
  assert.equal(String(row.cell_lat).split('.')[1].length <= 2, true);
  const prows = pointRows(session, pts, { salt: SALT });
  assert.ok(prows.length > 0 && prows.every((p) => p.run_id === row.run_id));
});

test('data lake: claves de partición Hive', () => {
  assert.equal(partitionKey('/app-pasos/', 'runs', '2026-12-01'), 'app-pasos/runs/dt=2026-12-01/part-0000.jsonl.gz');
  assert.equal(partitionKey('', 'daily_steps', '2026-12-01', 3), 'daily_steps/dt=2026-12-01/part-0003.jsonl.gz');
});
