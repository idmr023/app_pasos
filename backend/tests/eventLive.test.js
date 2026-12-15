const test = require('node:test');
const assert = require('node:assert/strict');
const {
  normalizeLiveInput, liveView, trackingBlocker, publicRunnerName, gpsRaceTime, eventLiveRunner,
} = require('../utils/eventLive');

const START = { lat: -12.1, lng: -77.03 };
const M_PER_DEG = 111195;
const T0 = Date.UTC(2026, 11, 13, 12, 0, 0); // 7:00 en Lima

/**
 * Corredor hacia el norte a 5:00 min/km, 1 punto cada 10 s. Antes de salir
 * espera `waitSec` en la salida; `fromM` = metros antes de la salida donde empieza.
 */
function track({ km = 5, waitSec = 60, fromM = 0, startAt = T0 } = {}) {
  const pts = [];
  const speed = 1000 / 300;
  let t = startAt;
  let dist = 0;
  let pos = -fromM;
  const push = () => pts.push({ latitude: START.lat + pos / M_PER_DEG, longitude: START.lng, distance: dist / 1000, timestamp: new Date(t), accuracy: 8 });
  // Calentamiento hasta la salida.
  while (pos < 0) { push(); pos += speed * 10; dist += speed * 10; t += 10000; }
  pos = 0;
  for (let w = 0; w < waitSec; w += 10) { push(); t += 10000; }
  const runStart = t;
  while (pos < km * 1000 + 200) { push(); pos += speed * 10; dist += speed * 10; t += 10000; }
  return { pts, runStart };
}

const finishAt = (km) => ({ lat: START.lat + (km * 1000) / M_PER_DEG, lng: START.lng });

test('gpsRaceTime: neto desde que deja la salida hasta la meta', () => {
  const { pts, runStart } = track({ km: 5 });
  const r = gpsRaceTime(pts, { start: START, finish: finishAt(5), distanceKm: 5, radiusM: 60 });
  assert.ok(r);
  // 5 km a 5:00 = 1500 s; tolerancia por el radio de 60 m (≈ 18 s cada uno) y el muestreo de 10 s.
  assert.ok(Math.abs(r.netSec - 1500) <= 40, `neto ${r.netSec}`);
  assert.equal(r.gunSec, null);
  assert.equal(r.timeSec, r.netSec);
  assert.ok(r.finishedAt.getTime() > runStart);
});

test('gpsRaceTime: con largada el oficial es el de pistola (≥ neto)', () => {
  const { pts, runStart } = track({ km: 5, waitSec: 120 });
  const gun = new Date(runStart - 60000); // la largada fue 1 min antes de que cruzara
  const r = gpsRaceTime(pts, { start: START, finish: finishAt(5), gunStart: gun, distanceKm: 5 });
  assert.ok(r.gunSec >= r.netSec);
  assert.equal(r.timeSec, r.gunSec);
  assert.ok(Math.abs(r.gunSec - r.netSec - 60) <= 20, `diferencia ${r.gunSec - r.netSec}`);
});

test('gpsRaceTime: circuito (meta = salida) no termina en la salida', () => {
  // Ida y vuelta de 2,5 km: termina donde empezó.
  const { pts } = track({ km: 2.5 });
  const back = [];
  const last = pts[pts.length - 1];
  const t = new Date(last.timestamp).getTime();
  const lat = last.latitude;
  const step = (1000 / 300) * 10;
  for (let i = 1; i * step <= 2700; i++) {
    back.push({ latitude: lat - (i * step) / M_PER_DEG, longitude: START.lng, distance: last.distance + (i * step) / 1000, timestamp: new Date(t + i * 10000), accuracy: 8 });
  }
  const r = gpsRaceTime([...pts, ...back], { start: START, finish: START, distanceKm: 5 });
  assert.ok(r);
  assert.ok(r.netSec > 1500, `neto ${r.netSec}`);
});

test('gpsRaceTime: sin meta usa la distancia de la categoría; sin llegar → null', () => {
  const { pts } = track({ km: 3 });
  const r = gpsRaceTime(pts, { start: START, distanceKm: 3 });
  assert.ok(Math.abs(r.netSec - 900) <= 20, `neto ${r.netSec}`);
  assert.equal(gpsRaceTime(pts, { start: START, distanceKm: 10 }), null);
  assert.equal(gpsRaceTime(pts.slice(0, 20), { start: START, finish: finishAt(3), distanceKm: 3 }), null);
});

test('gpsRaceTime: ignora puntos imprecisos', () => {
  const { pts } = track({ km: 3 });
  const noisy = pts.map((p) => ({ ...p, accuracy: 120 }));
  assert.equal(gpsRaceTime(noisy, { start: START, finish: finishAt(3), distanceKm: 3 }), null);
});

test('normalizeLiveInput: ruta fija salida y meta; largada "now"', () => {
  const now = new Date('2026-12-13T12:00:00Z');
  const out = normalizeLiveInput({ enabled: true, route: { name: '10K', points: [[-12.1, -77.03], [-12.09, -77.03], [-12.08, -77.02]] }, startedAt: 'now' }, now);
  assert.equal(out.enabled, true);
  assert.deepEqual(out.start, { lat: -12.1, lng: -77.03 });
  assert.deepEqual(out.finish, { lat: -12.08, lng: -77.02 });
  assert.equal(out.startedAt, now);
  assert.ok(out.route.totalDistance > 2000);
  assert.throws(() => normalizeLiveInput({ start: { lat: 200, lng: 0 } }), /inválidas/);
  assert.throws(() => normalizeLiveInput({ radiusM: 5 }), /20 a 300/);
  assert.deepEqual(normalizeLiveInput({ startedAt: null, route: null }), { startedAt: null, route: null });
});

test('trackingBlocker: solo el día del evento y con el seguimiento activo', () => {
  const ev = { date: new Date('2026-12-13T12:00:00Z'), status: 'published', live: { enabled: true } };
  assert.equal(trackingBlocker(ev, new Date('2026-12-13T08:00:00Z')), null);
  assert.match(trackingBlocker(ev, new Date('2026-12-11T08:00:00Z')), /día del evento/);
  assert.match(trackingBlocker(ev, new Date('2026-12-15T08:00:00Z')), /terminó/);
  assert.match(trackingBlocker({ ...ev, live: { enabled: false } }, new Date('2026-12-13T08:00:00Z')), /no tiene/);
});

test('publicRunnerName: nombre y la inicial del apellido', () => {
  assert.equal(publicRunnerName('Ana María Pérez Gómez'), 'Ana G.');
  assert.equal(publicRunnerName('luis'), 'luis');
  assert.equal(publicRunnerName(''), 'Corredor');
});

test('eventLiveRunner y liveView: dorsal, categoría, sin nombre completo', () => {
  const cat = { _id: 'c1', name: '10K', distanceKm: 10 };
  const ev = { categories: [cat], live: { enabled: true, startedAt: new Date(T0), start: START, finish: null, route: { name: 'R', totalDistance: 3000, points: [[-12.1, -77.03], [-12.09, -77.03]] } } };
  const { pts } = track({ km: 1 });
  const now = new Date(T0 + 30 * 60000);
  const r = eventLiveRunner({ code: 'ABC123', startedAt: new Date(T0) }, pts, { bib: 1001, category: 'c1', data: { fullName: 'Rosa Quispe' }, result: {} }, ev, { now });
  assert.equal(r.bib, 1001);
  assert.equal(r.name, 'Rosa Q.');
  assert.equal(r.category, '10K');
  assert.equal(r.raceSec, 1800);
  assert.equal(r.runner, undefined);
  const v = liveView(ev);
  assert.equal(v.enabled, true);
  assert.equal(v.radiusM, 60);
  assert.equal(v.route.points.length, 2);
});
