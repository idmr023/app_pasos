const test = require('node:test');
const assert = require('node:assert/strict');
const { computeBestEfforts, diffRecords, cumulativeTrack, bestEffortFor } = require('../utils/bestEfforts');
const { straightTrack } = require('./helpers');

test('récords: encuentra el 1K más rápido dentro de la carrera', () => {
  // 2 km a 6:00, 1 km a 4:30, 2 km a 6:00 → mejor 1K = 270 s
  const pts = straightTrack([{ meters: 2000, secPerKm: 360 }, { meters: 1000, secPerKm: 270 }, { meters: 2050, secPerKm: 360 }]);
  const e = computeBestEfforts(pts);
  assert.ok(Math.abs(e[1000] - 270) <= 1, `1K = ${e[1000]}`);
  // 5K exactos: 4×360 + 270 = 1710 s
  assert.ok(Math.abs(e[5000] - 1710) <= 2, `5K = ${e[5000]}`);
  assert.equal(e[10000], undefined);
});

test('récords: interpola el inicio aunque los puntos estén espaciados', () => {
  const pts = straightTrack([{ meters: 3000, secPerKm: 300 }], { stepM: 70 });
  const sec = bestEffortFor(cumulativeTrack(pts), 1000);
  assert.ok(Math.abs(sec - 300) <= 1, `${sec}`);
});

test('récords: descarta saltos de GPS imposibles y puntos imprecisos', () => {
  const pts = straightTrack([{ meters: 1500, secPerKm: 360 }]);
  pts.splice(50, 0, { latitude: -12.0, longitude: -77.0, timestamp: new Date(pts[49].timestamp.getTime() + 500), accuracy: 5 });
  pts.splice(80, 0, { latitude: -12.2, longitude: -77.03, timestamp: new Date(pts[79].timestamp.getTime() + 500), accuracy: 200 });
  const track = cumulativeTrack(pts);
  assert.ok(Math.abs(track[track.length - 1].d - 1500) < 5);
});

test('récords: diff marca primeros récords y mejoras, ignora peores', () => {
  const out = diffRecords({ 1000: 280, 5000: 1600, 10000: 3500 }, { 1000: 300, 5000: 1500 });
  assert.deepEqual(out.map((r) => r.label), ['1K', '10K']);
  assert.equal(out[0].improvement, 20);
  assert.equal(out[1].first, true);
});
