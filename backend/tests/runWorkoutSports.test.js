const test = require('node:test');
const assert = require('node:assert');
const rw = require('../services/runWorkouts');
const { normalizeRuns } = require('../services/bundleImport');

test('sanitizeWorkout: deporte por defecto run y campos propios de cada deporte', () => {
  const run = rw.sanitizeWorkout({ name: 'A', steps: [{ kind: 'run', distanceKm: 5, stroke: 'free', elevationGainM: 200 }] });
  assert.strictEqual(run.value.sport, 'run');
  assert.strictEqual(run.value.poolLengthM, null);
  assert.strictEqual(run.value.steps[0].stroke, '');
  assert.strictEqual(run.value.steps[0].elevationGainM, null);

  const trail = rw.sanitizeWorkout({ name: 'T', sport: 'trail', steps: [{ kind: 'run', distanceKm: 10, elevationGainM: '450' }] });
  assert.strictEqual(trail.value.steps[0].elevationGainM, 450);

  const swim = rw.sanitizeWorkout({
    name: 'S', sport: 'swim', poolLengthM: 25,
    steps: [{ kind: 'interval', repeat: 8, distanceKm: 0.1, stroke: 'free', equipment: ['pull', 'pull', 'x'], sendOffSec: 120 }],
  });
  assert.strictEqual(swim.value.poolLengthM, 25);
  assert.deepStrictEqual(swim.value.steps[0].equipment, ['pull']);
  assert.strictEqual(swim.value.steps[0].sendOffSec, 120);

  assert.strictEqual(rw.sanitizeWorkout({ name: 'X', sport: 'golf', steps: [{ kind: 'run', durationMin: 5 }] }).value.sport, 'run');
  assert.strictEqual(rw.sanitizeWorkout({ name: 'D', sport: 'swim', steps: [{ kind: 'drill', distanceKm: 0.2 }] }).value.steps[0].kind, 'drill');
});

test('summarize: natación en metros con estilo, material y "cada"', () => {
  const steps = [
    { kind: 'warmup', distanceKm: 0.3, stroke: 'free' },
    { kind: 'interval', repeat: 8, distanceKm: 0.1, stroke: 'free', target: '1:45', sendOffSec: 120, equipment: ['pull'] },
    { kind: 'drill', distanceKm: 0.2, stroke: 'kick', equipment: ['board'] },
    { kind: 'cooldown', distanceKm: 1.5 },
  ];
  assert.strictEqual(
    rw.summarize(steps, 'swim'),
    '300 m calentamiento libre · 8 × 100 m libre con pull @ 1:45 (cada 2:00) · 200 m técnica patada con tabla · 1500 m enfriamiento',
  );
  assert.strictEqual(rw.summarize([{ kind: 'run', distanceKm: 12, elevationGainM: 600 }], 'trail'), '12 km D+ 600 m');
  // Sin deporte: igual que antes.
  assert.strictEqual(rw.summarize([{ kind: 'run', distanceKm: 8, target: '5:30' }]), '8 km @ 5:30');
});

test('estimate: bici por km/h, natación por 100 m y sales cada, trail con desnivel', () => {
  assert.deepStrictEqual(rw.estimate([{ kind: 'run', distanceKm: 30, target: '30 km/h' }], 6.5, 'ride'), { km: 30, min: 60 });
  assert.deepStrictEqual(rw.estimate([{ kind: 'run', durationMin: 60 }], 6.5, 'ride'), { km: 25, min: 60 });
  // 400 m a 2:00/100 = 8 min; 8 × 100 cada 2:00 = 16 min, 800 m.
  assert.deepStrictEqual(rw.estimate([
    { kind: 'warmup', distanceKm: 0.4 },
    { kind: 'interval', repeat: 8, distanceKm: 0.1, target: '1:45', sendOffSec: 120 },
  ], 6.5, 'swim'), { km: 1.2, min: 24 });
  // Trail: 10 km a 6 × 1,25 = 75 min + 500 m D+ = 5 × 7,5 = 37,5 → 113 min.
  assert.deepStrictEqual(rw.estimate([{ kind: 'run', distanceKm: 10, elevationGainM: 500 }], 6, 'trail'), { km: 10, min: 113 });
  assert.strictEqual(rw.speedOf('Z2 28,5 km/h'), 28.5);
});

test('workoutProgress: bici en km/h y natación por 100 m', () => {
  const ride = rw.workoutProgress([
    { startDate: '2026-01-01', distance: 25000, movingTime: 3600 },
    { startDate: '2026-02-01', distance: 30000, movingTime: 3600 },
  ], 'ride');
  assert.match(ride.trend.text, /Velocidad 25 km\/h → 30 km\/h/);
  assert.match(ride.trend.text, /Mejoras|Más rápido/);

  const swim = rw.workoutProgress([
    { startDate: '2026-01-01', distance: 1000, movingTime: 1200 }, // 2:00/100
    { startDate: '2026-02-01', distance: 1000, movingTime: 1100 }, // 1:50/100
  ], 'swim');
  assert.strictEqual(swim.trend.paceDeltaSec, -10);
  assert.match(swim.trend.text, /Ritmo 2:00 → 1:50\/100 m \(−10 s\)/);
});

test('normalizeRuns: deporte, metros, estilo y alias en español', () => {
  const [r] = normalizeRuns([{
    name: 'Nado', deporte: 'Natación', poolM: 50,
    steps: [
      { kind: 'Calentamiento', m: 300, estilo: 'Libre' },
      { kind: 'interval', repeat: 4, m: 50, stroke: 'mariposa', sendOff: 70, material: ['fins'] },
      { kind: 'técnica', m: 100 },
    ],
  }]);
  assert.ok(r.value, r.error);
  assert.strictEqual(r.value.sport, 'swim');
  assert.strictEqual(r.value.poolLengthM, 50);
  assert.strictEqual(r.value.steps[0].kind, 'warmup');
  assert.strictEqual(r.value.steps[0].distanceKm, 0.3);
  assert.strictEqual(r.value.steps[0].stroke, 'free');
  assert.strictEqual(r.value.steps[1].stroke, 'fly');
  assert.deepStrictEqual(r.value.steps[1].equipment, ['fins']);
  assert.strictEqual(r.value.steps[2].kind, 'drill');

  const [b] = normalizeRuns([{ name: 'Bici', sport: 'ciclismo', steps: [{ kind: 'run', min: 90, target: 'Z2', gain: 800 }] }]);
  assert.strictEqual(b.value.sport, 'ride');
  assert.strictEqual(b.value.steps[0].elevationGainM, 800);
});
