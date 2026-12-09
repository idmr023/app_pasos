const test = require('node:test');
const assert = require('node:assert/strict');
const { normalizeSegmentPoints, matchSegment, leaderboard, distToSegment } = require('../utils/segments');
const { cumulativeTrack } = require('../utils/bestEfforts');
const { straightTrack, latAt, LNG0 } = require('./helpers');

const seg = [[latAt(1000), LNG0], [latAt(1500), LNG0], [latAt(2000), LNG0]];

test('segmentos: normaliza y valida largo mínimo', () => {
  const n = normalizeSegmentPoints(seg);
  assert.equal(n.points.length, 3);
  assert.ok(Math.abs(n.distance - 1000) < 3);
  assert.throws(() => normalizeSegmentPoints([[latAt(0), LNG0], [latAt(50), LNG0]]), /al menos 200 m/);
  assert.throws(() => normalizeSegmentPoints('x'), /inválidos/);
});

test('segmentos: detecta el tramo y mide su tiempo', () => {
  const pts = straightTrack([{ meters: 1000, secPerKm: 360 }, { meters: 1000, secPerKm: 240 }, { meters: 500, secPerKm: 360 }]);
  const m = matchSegment(cumulativeTrack(pts), seg);
  assert.ok(m, 'debió detectar el segmento');
  assert.ok(Math.abs(m.elapsedSec - 240) <= 20, `${m.elapsedSec}`);
});

test('segmentos: con muestreo espaciado igual lo detecta', () => {
  const pts = straightTrack([{ meters: 2500, secPerKm: 300 }], { stepM: 90 });
  assert.ok(matchSegment(cumulativeTrack(pts), seg));
});

test('segmentos: no lo detecta si la carrera no pasa por ahí o va al revés', () => {
  const lejos = straightTrack([{ meters: 2500, secPerKm: 300 }], { lng: LNG0 + 0.01 });
  assert.equal(matchSegment(cumulativeTrack(lejos), seg), null);
  const corto = straightTrack([{ meters: 1600, secPerKm: 300 }]);
  assert.equal(matchSegment(cumulativeTrack(corto), seg), null);
  const reves = straightTrack([{ meters: 2500, secPerKm: 300 }]).reverse()
    .map((p, i, arr) => ({ ...p, timestamp: new Date(arr[arr.length - 1 - i].timestamp) }));
  assert.equal(matchSegment(cumulativeTrack(reves), seg), null);
});

test('segmentos: ranking con el mejor intento por persona', () => {
  const board = leaderboard([
    { user: 'a', elapsedSec: 300, date: '2026-01-01' },
    { user: 'b', elapsedSec: 280, date: '2026-01-02' },
    { user: 'a', elapsedSec: 270, date: '2026-01-03' },
  ]);
  assert.deepEqual(board.map((e) => [e.user, e.elapsedSec, e.rank]), [['a', 270, 1], ['b', 280, 2]]);
});

test('segmentos: distancia punto-tramo', () => {
  const d = distToSegment([latAt(500), LNG0], { lat: latAt(0), lng: LNG0 }, { lat: latAt(1000), lng: LNG0 });
  assert.ok(d < 1);
});
