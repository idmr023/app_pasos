const test = require('node:test');
const assert = require('node:assert/strict');
const { buildWeek } = require('../services/weekCalendar');

// Semana del lunes 14 al domingo 20 de diciembre de 2026, hora de Lima.
const base = { weekStart: '2026-12-14', today: '2026-12-17', tz: -300 };
const run = (o) => ({ code: 'AAA111', title: 'Rodaje', sport: 'run', startedAt: '2026-12-15T11:00:00Z', totalDistance: 8, avgPace: 6, ...o });
const training = (o) => ({ _id: 't1', title: 'Morning Run', sport: 'run', startDate: '2026-12-15T11:03:00Z', distance: 8100, movingTime: 2900, ...o });
const workout = (o) => ({ _id: 'w1', routineName: 'Pierna', date: '2026-12-16T23:00:00Z', duration: 3600, exercises: [{ exerciseName: 'Sentadilla', setsCompleted: 4, repsCompleted: '8', weightKg: 60 }], ...o });
const day = (w, date) => w.days.find((d) => d.date === date);

test('junta gimnasio y carreras en siete días, de lunes a domingo', () => {
  const w = buildWeek({ ...base, weekStart: '2026-12-17', runs: [run()], workouts: [workout()] });
  assert.equal(w.days.length, 7);
  assert.equal(w.weekStart, '2026-12-14');
  assert.equal(w.weekEnd, '2026-12-20');
  assert.equal(day(w, '2026-12-15').items[0].ref.id, 'AAA111');
  assert.equal(day(w, '2026-12-16').items[0].exercises[0].name, 'Sentadilla');
  assert.deepEqual(w.totals, { done: 2, pending: 0, gym: 1, runKm: 8, minutes: 108 });
});

test('usa el día local: un gym de noche en Lima no pasa al día siguiente', () => {
  const w = buildWeek({ ...base, workouts: [workout({ date: '2026-12-17T03:00:00Z' })] });
  assert.equal(day(w, '2026-12-16').items.length, 1);
  assert.equal(day(w, '2026-12-17').items.length, 0);
});

test('la misma carrera en la app y en Strava cuenta una vez', () => {
  const w = buildWeek({ ...base, runs: [run()], trainings: [training()] });
  assert.equal(w.totals.done, 1);
  assert.equal(day(w, '2026-12-15').items[0].ref.type, 'run');
});

test('dos actividades distintas no se juntan', () => {
  const w = buildWeek({
    ...base,
    runs: [run()],
    trainings: [training({ _id: 't2', startDate: '2026-12-15T22:00:00Z' }), training({ _id: 't3', sport: 'ride' }), training({ _id: 't4', distance: 2000 })],
  });
  assert.equal(w.totals.done, 4);
});

test('ignora carreras sin distancia', () => {
  assert.equal(buildWeek({ ...base, runs: [run({ totalDistance: 0 })] }).totals.done, 0);
});

const plan = {
  sessions: [
    { date: '2026-12-15', type: 'easy', distanceKm: 8, title: 'Rodaje suave', gymRoutine: 'Torso' },
    { date: '2026-12-16', type: 'tempo', distanceKm: 6, title: 'Tempo' },
    { date: '2026-12-19', type: 'long', distanceKm: 18, title: 'Tirada larga' },
  ],
  gymDays: [{ date: '2026-12-18', routine: 'Pierna' }],
  log: [],
};

test('lo hecho reemplaza a lo planeado; lo demás queda pendiente o sin registrar', () => {
  const w = buildWeek({ ...base, plan, runs: [run()] });
  const tue = day(w, '2026-12-15').items;
  assert.deepEqual(tue.map((x) => [x.kind, x.status]), [['run', 'done'], ['gym', 'missed']]);
  assert.equal(tue[0].plannedTitle, 'Rodaje suave');
  assert.equal(day(w, '2026-12-16').items[0].status, 'missed');
  assert.deepEqual(day(w, '2026-12-18').items.map((x) => [x.kind, x.status]), [['gym', 'planned']]);
  assert.equal(day(w, '2026-12-19').items[0].km, 18);
  assert.equal(day(w, '2026-12-20').rest, true);
  assert.equal(w.totals.pending, 2);
});

test('una sesión marcada como hecha en el plan cuenta como hecha', () => {
  const w = buildWeek({ ...base, plan: { ...plan, sessions: [{ ...plan.sessions[1], done: true }] } });
  assert.equal(day(w, '2026-12-16').items[0].status, 'done');
});

test('la bitácora del plan suma lo registrado a mano sin repetir', () => {
  const log = [
    { date: '2026-12-15', km: 8, source: 'strava', externalId: 'strava:1' },
    { date: '2026-12-16', km: 6, source: 'manual', name: 'Tempo en cinta', durationSec: 1800 },
    { date: '2026-12-17', km: 5, source: 'app', externalId: 'app:BORRADA' },
    { date: '2026-12-30', km: 5, source: 'manual' },
  ];
  const w = buildWeek({ ...base, plan: { ...plan, log }, runs: [run()] });
  assert.equal(w.totals.done, 2);
  assert.equal(w.totals.runKm, 14);
  assert.equal(day(w, '2026-12-16').items[0].title, 'Tempo en cinta');
});

test('la semana tipo se muestra en la semana actual, no en las pasadas', () => {
  const profile = { weekTemplate: ['gym', 'easy', 'rest', 'cross', 'gym', 'long', 'rest'].map((kind) => ({ kind, label: '' })) };
  const now = buildWeek({ ...base, profile });
  assert.equal(day(now, '2026-12-17').items[0].kind, 'cross');
  assert.equal(now.totals.pending, 3);
  const past = buildWeek({ ...base, weekStart: '2026-12-07', profile });
  assert.equal(past.days.flatMap((d) => d.items).length, 0);
});

test('sin datos devuelve la semana vacía', () => {
  const w = buildWeek(base);
  assert.equal(w.days.length, 7);
  assert.equal(w.totals.done, 0);
});
