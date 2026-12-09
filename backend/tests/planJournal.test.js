const test = require('node:test');
const assert = require('node:assert/strict');
const { generatePlan } = require('../services/planGenerator');
const { addLogEntry, removeLogEntry, buildJournal, entryFromStrava, normalizeEntry } = require('../services/planJournal');

function makePlan() {
  const plan = generatePlan({ goalKm: 10, raceDate: '2027-02-07', startDate: '2026-12-14', daysPerWeek: 4 });
  // Simula los _id de Mongo para sesiones y entradas.
  plan.sessions.forEach((s, i) => { s._id = `s${i}`; });
  plan.log = [];
  let n = 0;
  const push = plan.log.push.bind(plan.log);
  plan.log.push = (e) => push({ _id: `e${n++}`, ...e });
  return plan;
}

test('bitácora: validación de entradas', () => {
  assert.throws(() => normalizeEntry({ date: '2026-13-40', km: 5 }), /Fecha/);
  assert.throws(() => normalizeEntry({ date: '2026-12-15', km: 0 }), /Distancia/);
  const e = normalizeEntry({ date: '2026-12-15', km: 5.123, source: 'raro', durationSec: 1800 });
  assert.equal(e.source, 'manual');
  assert.equal(e.km, 5.12);
});

test('bitácora: una entrada marca la sesión del día y no se duplica', () => {
  const plan = makePlan();
  const s = plan.sessions.find((x) => x.type !== 'rest');
  const r = addLogEntry(plan, { date: s.date, km: s.distanceKm, source: 'gpx', externalId: 'gpx:abc' });
  assert.equal(r.added, true);
  assert.equal(r.marked.date, s.date);
  assert.equal(s.done, true);
  assert.equal(r.entry.planSessionId, s._id);
  const dup = addLogEntry(plan, { date: s.date, km: s.distanceKm, source: 'gpx', externalId: 'gpx:abc' });
  assert.equal(dup.duplicate, true);
  assert.equal(plan.log.length, 1);

  removeLogEntry(plan, r.entry._id);
  assert.equal(s.done, false);
  assert.equal(plan.log.length, 0);
});

test('bitácora: semanas que faltan, km y estado', () => {
  const plan = makePlan();
  const today = '2026-12-27'; // fin de la semana 2
  // Cumple todo lo planificado hasta hoy.
  for (const s of plan.sessions.filter((x) => x.date <= today)) {
    addLogEntry(plan, { date: s.date, km: s.distanceKm, durationSec: s.distanceKm * 360, source: 'manual' });
  }
  const j = buildJournal(plan, today);
  assert.equal(j.daysLeft, 42);
  assert.equal(j.weeksLeft, 6);
  assert.equal(j.weeksTotal, 8);
  assert.equal(j.currentWeek, 2);
  assert.equal(j.status, 'al-dia');
  assert.equal(j.km.done, j.km.plannedToDate);
  assert.ok(j.km.pct > 0 && j.km.pct < 100);
  assert.equal(j.avgPaceMinKm, 6);
  assert.equal(j.weeks[0].past, true);
  assert.equal(j.weeks[1].current, true);
  assert.equal(j.weeks[2].doneCumKm, null);
  assert.equal(j.weeks[1].doneCumKm, j.km.done);
  assert.equal(j.weeks[0].sessionsDone, j.weeks[0].sessionsTotal);
  assert.equal(j.entries[0].date >= j.entries[j.entries.length - 1].date, true);

  const behind = buildJournal({ ...plan, log: plan.log.slice(0, 2) }, today);
  assert.equal(behind.status, 'atrasada');
});

test('bitácora: actividades de Strava (solo carreras)', () => {
  const run = entryFromStrava({ id: 7, sport_type: 'Run', start_date_local: '2026-12-20T07:10:00Z', distance: 12034, moving_time: 4300, name: 'Fondo' });
  assert.deepEqual(run, { date: '2026-12-20', km: 12.034, durationSec: 4300, source: 'strava', externalId: 'strava:7', name: 'Fondo' });
  assert.equal(entryFromStrava({ id: 8, sport_type: 'Ride', start_date_local: '2026-12-20T07:10:00Z', distance: 30000 }), null);
});
