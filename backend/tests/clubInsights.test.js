const test = require('node:test');
const assert = require('node:assert/strict');
const { straightTrack } = require('./helpers');
const { analyzeTrack, gapSeries, timeAtDistance, elevationGain } = require('../utils/runCompare');
const { liveRunner, recentPace } = require('../utils/clubLive');
const { clubDashboard, weekStart } = require('../utils/clubDashboard');

const near = (a, b, tol, msg) => assert.ok(Math.abs(a - b) <= tol, `${msg}: ${a} vs ${b}`);

// ---- Comparar carreras ----

test('comparar: parciales por km, el más rápido y el último parcial', () => {
  const pts = straightTrack([{ meters: 2000, secPerKm: 360 }, { meters: 1000, secPerKm: 300 }, { meters: 500, secPerKm: 360 }]);
  const a = analyzeTrack(pts);
  near(a.distanceKm, 3.5, 0.02, 'distancia');
  assert.equal(a.splits.length, 4);
  near(a.splits[0].sec, 360, 1, 'km 1');
  near(a.splits[2].sec, 300, 1, 'km 3');
  assert.equal(a.splits[3].partial, true);
  near(a.splits[3].meters, 500, 5, 'parcial');
  assert.equal(a.fastestKm.km, 3);
  near(a.elapsedSec, 2 * 360 + 300 + 180, 2, 'tiempo');
  near(a.avgPace, (2 * 360 + 300 + 180) / 60 / 3.5, 0.05, 'ritmo medio');
  assert.ok(a.route.length >= 2 && a.route.length <= 600);
  assert.equal(a.elevationGain, null, 'sin altitud');
});

test('comparar: serie de ritmo refleja el tramo rápido', () => {
  const a = analyzeTrack(straightTrack([{ meters: 2000, secPerKm: 360 }, { meters: 2000, secPerKm: 270 }]));
  const early = a.pace.find((p) => p.d >= 1.5);
  const late = a.pace.find((p) => p.d >= 3.8);
  near(early.pace, 6, 0.05, 'ritmo inicial');
  near(late.pace, 4.5, 0.05, 'ritmo final');
  assert.ok(a.pace.length <= 200);
});

test('comparar: pausas no cuentan como tiempo en movimiento', () => {
  const pts = straightTrack([{ meters: 1000, secPerKm: 360 }]);
  const pause = straightTrack([{ meters: 1000, secPerKm: 360 }], { start: pts[pts.length - 1].timestamp.getTime() + 600000 });
  // Segundo tramo continúa 1 km más al norte tras 10 min parado.
  const shifted = pause.slice(1).map((p) => ({ ...p, latitude: p.latitude + (pts[pts.length - 1].latitude - pause[0].latitude) }));
  const a = analyzeTrack([...pts, ...shifted]);
  near(a.movingSec, 720, 15, 'en movimiento');
  assert.ok(a.elapsedSec > 1300);
});

test('comparar: fantasma — la carrera más lenta va detrás', () => {
  const fast = analyzeTrack(straightTrack([{ meters: 3000, secPerKm: 300 }]))._track;
  const slow = analyzeTrack(straightTrack([{ meters: 2000, secPerKm: 330 }]))._track;
  const gap = gapSeries(fast, slow);
  assert.equal(gap[0].sec, 0);
  const last = gap[gap.length - 1];
  near(last.d, 2, 0.01, 'solo distancia común');
  near(last.sec, 60, 2, '30 s por km × 2');
  near(timeAtDistance(fast, 1500), 450, 1, 'interpolación');
  assert.equal(timeAtDistance(fast, 5000), null);
});

test('comparar: altitud y desnivel con histéresis', () => {
  const pts = straightTrack([{ meters: 1000, secPerKm: 360 }]).map((p, i) => ({ ...p, altitude: 100 + Math.min(i, 50) * 0.4 }));
  const a = analyzeTrack(pts);
  near(a.elevationGain, 20, 3, 'sube 20 m');
  assert.ok(a.elevation.length > 2);
  assert.equal(elevationGain([10, 11, 10, 12, 11, 10]), 0, 'ruido < 3 m no suma');
});

test('comparar: menos de 100 m → null', () => {
  assert.equal(analyzeTrack(straightTrack([{ meters: 50, secPerKm: 360 }])), null);
  assert.equal(analyzeTrack([]), null);
});

// ---- Mapa en vivo ----

function livePoints(minutes, secPerKm, { start = Date.now() - minutes * 60000 } = {}) {
  return straightTrack([{ meters: (minutes * 60 / secPerKm) * 1000, secPerKm }], { start, stepM: 20 })
    .map((p, i) => ({ ...p, distance: (i * 20) / 1000 }));
}

test('en vivo: km, ritmo de los últimos 5 min y recorrido completo', () => {
  const now = new Date();
  const pts = livePoints(20, 360, { start: now - 20 * 60000 });
  const r = liveRunner({ code: 'ABC123', title: 'Fondo', startedAt: new Date(now - 20 * 60000), runner: { _id: 'u1', displayName: 'Ana' } }, pts, { now });
  assert.equal(r.runner.name, 'Ana');
  near(r.distanceKm, 20 / 6, 0.03, 'km');
  near(r.pace, 6, 0.1, 'ritmo');
  assert.equal(r.stale, false);
  assert.equal(r.full, true);
  assert.ok(r.trail.length <= 400 && r.trail.length > 100);
  near(r.elapsedSec, 1200, 1, 'tiempo');
});

test('en vivo: incremental solo manda puntos nuevos; sin señal = stale', () => {
  const now = new Date();
  const pts = livePoints(10, 300, { start: now - 13 * 60000 }); // último punto hace 3 min
  const since = new Date(now - 5 * 60000);
  const r = liveRunner({ code: 'X', startedAt: new Date(now - 13 * 60000), runner: {} }, pts, { now, since, full: false });
  assert.equal(r.full, false);
  const expected = pts.filter((p) => p.timestamp > since).length;
  assert.equal(r.trail.length, expected);
  assert.equal(r.stale, true);
  assert.equal(r.runner.name, 'Corredor');
});

test('en vivo: puntos imprecisos se ignoran; sin puntos no hay posición', () => {
  const pts = livePoints(6, 360).map((p, i) => (i % 2 ? { ...p, accuracy: 120 } : p));
  near(recentPace(pts.filter((p) => p.accuracy < 50)), 6, 0.2, 'ritmo');
  const r = liveRunner({ code: 'Y', startedAt: new Date(), runner: {} }, []);
  assert.equal(r.position, null);
  assert.equal(r.pace, null);
  assert.equal(r.stale, true);
});

// ---- Dashboard ----

test('dashboard: semanas, periodo, miembros, horarios e inactivos', () => {
  const now = new Date('2026-12-16T15:00:00Z'); // miércoles 10:00 Lima
  const tz = -300;
  const members = [
    { _id: 'a', displayName: 'Ana' },
    { _id: 'b', displayName: 'Beto' },
    { _id: 'c', displayName: 'Caro' },
  ];
  const run = (runner, iso, km) => ({ runner, startedAt: new Date(iso), endedAt: new Date(new Date(iso).getTime() + km * 360000), totalDistance: km, avgPace: 6 });
  const runs = [
    run('a', '2026-12-15T11:00:00Z', 10), // martes 6:00 Lima, semana actual
    run('a', '2026-12-10T11:00:00Z', 8), // jueves anterior 6:00
    run('b', '2026-12-13T13:00:00Z', 21.1), // domingo 8:00
    run('b', '2026-10-01T11:00:00Z', 5), // periodo anterior
    run('x', '2026-12-15T11:00:00Z', 50), // no es miembro
  ];
  const d = clubDashboard({ members, runs, weeks: 4, tzOffsetMin: tz, now });
  assert.equal(d.weekly.length, 4);
  assert.equal(d.weekly[3].km, 10);
  assert.equal(d.weekly[2].km, 29.1);
  assert.equal(d.weekly[2].runners, 2);
  assert.equal(d.period.current.km, 39.1);
  assert.equal(d.period.current.activeRunners, 2);
  assert.equal(d.members[0].user.name, 'Beto');
  assert.equal(d.members[0].longestKm, 21.1);
  assert.equal(d.members.find((m) => m.user.name === 'Ana').weeksActive, 2);
  assert.equal(d.members.find((m) => m.user.name === 'Ana').trend, 'new');
  // Martes 5–7: 1; domingo 7–9: 1.
  assert.equal(d.heatmap.counts[1][1], 1);
  assert.equal(d.heatmap.counts[6][2], 1);
  assert.deepEqual(d.distances.map((x) => x.runs), [0, 1, 1, 1]); // 8 · 10 · 21.1
  assert.deepEqual(d.inactive.map((m) => m.user.name), ['Caro']);
  assert.equal(new Date(weekStart(now, tz)).toISOString(), '2026-12-14T05:00:00.000Z');
});
