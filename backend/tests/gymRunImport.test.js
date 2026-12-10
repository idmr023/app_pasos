const test = require('node:test');
const assert = require('node:assert/strict');
const csv = require('../services/routineCsv');
const { gpxToSession, elevationGain } = require('../services/gpxActivity');
const rw = require('../services/runWorkouts');

// ───── Rutinas de gym en CSV ─────

const catalog = csv.indexCatalog([
  { id: 'e1', name: 'barbell bench press', nameSpanish: 'Press de banca con barra', imageUrl: 'https://img/1.gif' },
  { id: 'e2', name: 'dumbbell bench press', nameSpanish: '', imageUrl: 'https://img/2.gif' },
  { id: 'e3', name: 'barbell full squat', nameSpanish: 'Sentadilla', imageUrl: 'https://img/3.gif' },
  { id: 'e4', name: 'lever lying leg curl', nameSpanish: '', imageUrl: 'https://img/4.gif' },
  { id: 'e5', name: 'sled 45° leg press', nameSpanish: '', imageUrl: 'https://img/5.gif' },
  { id: 'e6', name: 'dumbbell lateral raise', nameSpanish: '', imageUrl: 'https://img/6.gif' },
  { id: 'e7', name: 'cable lat pulldown', nameSpanish: '', imageUrl: 'https://img/7.gif' },
  { id: 'e8', name: 'chin-up', nameSpanish: '', imageUrl: 'https://img/8.gif' },
  { id: 'e9', name: 'barbell deadlift', nameSpanish: '', imageUrl: 'https://img/9.gif' },
  { id: 'e10', name: 'barbell romanian deadlift', nameSpanish: '', imageUrl: 'https://img/10.gif' },
  { id: 'e11', name: 'dumbbell seated shoulder press', nameSpanish: '', imageUrl: 'https://img/11.gif' },
  { id: 'e12', name: 'chest dip', nameSpanish: '', imageUrl: 'https://img/12.gif' },
]);

test('CSV: encabezado en español, rutinas por columna, rangos y pesos', () => {
  const { routines, skipped } = csv.parseRoutineCsv(csv.TEMPLATE);
  assert.deepEqual(routines.map((r) => [r.name, r.rows.length]), [['Pierna', 3], ['Empuje', 3]]);
  const squat = routines[0].rows[0];
  assert.equal(squat.input, 'Sentadilla');
  assert.equal(squat.sets, 4);
  assert.equal(squat.reps, '8-10');
  assert.equal(squat.repsMin, 8);
  assert.equal(squat.repsMax, 10);
  assert.equal(squat.weightKg, 60);
  assert.equal(squat.restTime, 120);
  const dips = routines[1].rows[2];
  assert.equal(dips.reps, 'Al fallo');
  assert.equal(dips.weightKg, 0);
  assert.equal(dips.loadNote, 'peso corporal');
  assert.equal(routines[1].rows[1].weightKg, 14);
  assert.deepEqual(skipped, []);
});

test('CSV: "Nombre - Repeticiones - Peso" sin encabezado, lb y 4x10', () => {
  const { routines } = csv.parseRoutineCsv('Press banca - 4x10 - 40\nSentadilla - 8-12 - 135 lb\nPlancha - 45 s - ', { defaultName: 'Mi rutina' });
  assert.equal(routines[0].name, 'Mi rutina');
  const [a, b, c] = routines[0].rows;
  assert.deepEqual([a.sets, a.reps, a.weightKg], [4, '10', 40]);
  assert.deepEqual([b.reps, b.unit, b.weightKg], ['8-12', 'lb', 61.25]);
  assert.equal(c.reps, '45s');
  assert.equal(c.weightKg, null);
});

test('CSV: secciones "# Nombre", comillas y coma decimal', () => {
  const { routines } = csv.parseRoutineCsv('# Torso\nEjercicio,Reps,Peso\nPress banca,4x8,"42,5"\nRemo,12,30 kg c/lado\n# Pierna\nPrensa,10,100');
  assert.deepEqual(routines.map((r) => r.name), ['Torso', 'Pierna']);
  assert.equal(routines[0].rows[0].weightKg, 42.5);
  assert.equal(routines[0].rows[1].loadNote, 'por lado');
});

test('CSV: avisos y filas sin nombre', () => {
  const { routines, skipped } = csv.parseRoutineCsv('Ejercicio;Repeticiones;Peso\nSentadilla;muchas;mucho\n;10;20');
  assert.equal(routines[0].rows[0].reps, '10');
  assert.equal(routines[0].rows[0].warnings.length, 2);
  assert.equal(skipped.length, 1);
});

test('emparejar nombres en español con el catálogo', () => {
  const cases = {
    'Press banca': 'barbell bench press',
    'press banca con mancuernas': 'dumbbell bench press',
    'Sentadillas': 'barbell full squat',
    'Curl femoral': 'lever lying leg curl',
    Prensa: 'sled 45° leg press',
    'Elevaciones laterales': 'dumbbell lateral raise',
    'Jalón al pecho': 'cable lat pulldown',
    Dominadas: 'chin-up',
    'Peso muerto rumano': 'barbell romanian deadlift',
    'Press militar con mancuernas': 'dumbbell seated shoulder press',
    Fondos: 'chest dip',
  };
  for (const [q, want] of Object.entries(cases)) {
    const m = csv.matchExercise(q, catalog);
    assert.equal(m.best?.name, want, q);
    assert.ok(m.best.imageUrl);
  }
  assert.equal(csv.matchExercise('Burpees con giro', catalog).confidence, 'none');
});

test('exportar: CSV con BOM, rangos y peso actual; se puede volver a importar', () => {
  const text = csv.routinesToCsv(
    [{ name: 'Pierna', exercises: [{ exercise: 'e3', exerciseName: 'Sentadilla', sets: 4, reps: '8-10', repsMin: 8, repsMax: 10, restTime: 120, order: 0 }] }],
    new Map([['e3', { currentWeightKg: 62.5, loadNote: '' }]]),
  );
  assert.ok(text.startsWith('﻿Rutina;Ejercicio;Series;Repeticiones;Peso (kg)'));
  assert.match(text, /Pierna;Sentadilla;4;8-10;"62,5";120;/);
  const back = csv.parseRoutineCsv(text).routines[0].rows[0];
  assert.deepEqual([back.input, back.sets, back.repsMin, back.weightKg], ['Sentadilla', 4, 8, 62.5]);
});

// ───── GPX ─────

/** GPX sintético: 5 km a ~6:00/km, pausa de 2 min en el km 2, subida de 20 m, FC y cadencia por pierna. */
function makeGpx({ withHr = true, withTime = true } = {}) {
  const pts = [];
  const t0 = Date.parse('2027-03-09T11:00:00Z');
  const v = 1000 / 360; // m/s
  let t = 0;
  let d = 0;
  const lat0 = -12.1;
  const mPerDeg = 111320;
  while (d < 5040) {
    if (Math.abs(d - 2000) < v / 2 + 0.01 && t < 1000) t += 120; // pausa
    const ele = 100 + (d > 3000 && d < 4000 ? (d - 3000) / 50 : d >= 4000 ? 20 : 0);
    const hr = Math.round(140 + d / 250);
    pts.push(`<trkpt lat="${(lat0 + d / mPerDeg).toFixed(7)}" lon="-77.0300000"><ele>${ele.toFixed(1)}</ele>${withTime ? `<time>${new Date(t0 + t * 1000).toISOString()}</time>` : ''}<extensions><gpxtpx:TrackPointExtension>${withHr ? `<gpxtpx:hr>${hr}</gpxtpx:hr>` : ''}<gpxtpx:cad>85</gpxtpx:cad></gpxtpx:TrackPointExtension></extensions></trkpt>`);
    t += 1;
    d += v;
  }
  return `<?xml version="1.0"?><gpx creator="Garmin"><trk><name>Rodaje del martes</name><type>running</type><trkseg>${pts.join('')}</trkseg></trk></gpx>`;
}

test('GPX: distancia, tiempo en movimiento sin la pausa, ritmo, FC, cadencia, desnivel', () => {
  const { session, stats, hash, error } = gpxToSession(makeGpx());
  assert.equal(error, undefined);
  assert.equal(session.title, 'Rodaje del martes');
  assert.equal(session.sport, 'run');
  assert.ok(Math.abs(session.distance - 5030) < 30, `distancia ${session.distance}`);
  assert.ok(Math.abs(session.movingTime - 1814) < 10, `movimiento ${session.movingTime}`);
  assert.ok(session.elapsedTime >= 1915, `total ${session.elapsedTime}`);
  assert.ok(stats.pausedSec >= 110);
  assert.ok(session.averageHeartRate >= 145 && session.averageHeartRate <= 152);
  assert.equal(session.maxHeartRate, 160);
  assert.equal(session.averageCadence, 170); // 85 por pierna → 170 pasos/min
  assert.ok(Math.abs(session.elevationGain - 20) <= 3, `desnivel ${session.elevationGain}`);
  assert.equal(session.splits.length, 5);
  assert.ok(Math.abs(session.splits[0].movingTime - 360) <= 3);
  assert.ok(session.splits[3].elevationDiff >= 18);
  const k5 = session.bestEfforts.find((e) => e.name === '5K');
  assert.ok(k5 && k5.elapsedTime >= 1800, '5K incluye la pausa (tiempo real)');
  const k1 = session.bestEfforts.find((e) => e.name === '1K');
  assert.ok(Math.abs(k1.elapsedTime - 360) <= 3);
  assert.equal(hash.length, 24);
  assert.equal(gpxToSession(makeGpx()).hash, hash, 'mismo archivo → misma huella');
});

test('GPX: sin FC, ruta sin horas y archivo vacío', () => {
  assert.equal(gpxToSession(makeGpx({ withHr: false })).session.averageHeartRate, 0);
  assert.match(gpxToSession(makeGpx({ withTime: false })).error, /ruta planificada/);
  assert.match(gpxToSession('<gpx></gpx>').error, /no tiene un recorrido/);
  assert.equal(gpxToSession(makeGpx(), { sport: 'trail' }).session.sport, 'trail');
});

test('desnivel: el ruido del GPS no suma', () => {
  const noisy = Array.from({ length: 200 }, (_, i) => 100 + (i % 2 ? 1 : -1));
  assert.equal(elevationGain(noisy), 0);
});

// ───── Rutinas de correr ─────

const series = {
  name: '6x800',
  type: 'intervals',
  steps: [
    { kind: 'warmup', durationMin: 15, target: 'suave' },
    { kind: 'interval', repeat: 6, distanceKm: 0.8, target: '4:30', restDurationMin: 2, restTarget: 'trote' },
    { kind: 'cooldown', durationMin: 10 },
  ],
};

test('rutina de correr: validar, resumir y estimar', () => {
  const { value } = rw.sanitizeWorkout(series);
  assert.equal(value.steps[1].repeat, 6);
  assert.equal(rw.summarize(value.steps), '15 min calentamiento @ suave · 6 × 800 m @ 4:30 (rec 2 min trote) · 10 min enfriamiento');
  const est = rw.estimate(value.steps, 6.5);
  assert.ok(est.km > 9 && est.km < 10.5, `km ${est.km}`);
  assert.ok(est.min > 55 && est.min < 60, `min ${est.min}`);
  assert.match(rw.sanitizeWorkout({ name: 'x', steps: [{ kind: 'run' }] }).error, /distancia o tiempo/);
  assert.match(rw.sanitizeWorkout({ name: '', steps: [] }).error, /nombre/);
  assert.equal(rw.SESSION_TYPE.fartlek, 'intervals');
});

test('rutina de correr: progreso con la misma rutina', () => {
  const day = (n) => new Date(Date.UTC(2027, 0, 1 + n * 7));
  const sessions = [
    { _id: 1, startDate: day(0), distance: 8000, movingTime: 8 * 360, averageHeartRate: 155 },
    { _id: 2, startDate: day(1), distance: 8000, movingTime: 8 * 355, averageHeartRate: 154 },
    { _id: 3, startDate: day(2), distance: 8000, movingTime: 8 * 345, averageHeartRate: 153 },
    { _id: 4, startDate: day(3), distance: 8000, movingTime: 8 * 340, averageHeartRate: 152 },
  ];
  const { history, trend } = rw.workoutProgress(sessions.reverse());
  assert.equal(history[0]._id, 1);
  assert.equal(history[3].paceMinKm, 5.67);
  assert.ok(trend.paceDeltaSec <= -10);
  assert.match(trend.text, /Mejoras/);
  assert.equal(rw.workoutProgress(sessions.slice(0, 1)).trend, null);
});
