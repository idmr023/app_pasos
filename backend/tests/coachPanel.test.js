const test = require('node:test');
const assert = require('node:assert/strict');
const { buildPrompt, extractJson, parseBundle, planFromBundle } = require('../services/bundleImport');
const { athleteLoad, planCompliance, athleteAlerts, mergeGroupPlan, groupSummary } = require('../utils/coachPanel');

// ---- Importación unificada ----

const AI_REPLY = `¡Claro! Aquí tienes tu entrenamiento:
\`\`\`json
{
  "plan": { "raceName": "Maratón de Lima", "raceDate": "2027-05-16", "goalKm": 42.2,
    "sessions": [
      { "date": "2027-01-04", "type": "gym", "gym": "Empuje" },
      { "date": "2027-01-05", "type": "easy", "km": 8, "title": "Rodaje suave", "gym": "Pierna" },
      { "date": "2027-01-06", "type": "rest" },
      { "date": "2027-01-07", "type": "intervals", "km": 10, "title": "6x800" },
      { "date": "2027-01-07", "type": "easy", "km": 3, "notes": "trote extra" },
      { "date": "2027-01-10", "type": "long", "km": "18,5" },
      { "type": "easy", "km": 5 }
    ] },
  "gym": [
    { "name": "Pierna", "exercises": [
      { "name": "Sentadilla", "sets": 4, "reps": "8-10", "weightKg": 60, "restSec": 120 },
      { "name": "Plancha", "sets": 3, "reps": "45s", "weightKg": null }
    ] },
    { "name": "Empuje", "exercises": ["Press banca"] }
  ],
  "runs": [
    { "name": "6x800", "type": "series", "steps": [
      { "kind": "warmup", "min": 15 },
      { "kind": "interval", "repeat": 6, "km": 0.8, "target": "4:30", "restMin": 2 },
      { "kind": "cooldown", "min": 10 }
    ] },
    { "name": "Mal", "steps": [{ "kind": "volar" }] },
  ]
}
\`\`\`
Avísame si quieres cambios.`;

test('importación: saca el JSON de la respuesta de la IA (fences, comas finales)', () => {
  assert.equal(extractJson('hola')?.plan, undefined);
  assert.deepEqual(extractJson('```json\n{"a": [1, 2,],}\n```'), { a: [1, 2] });
  assert.deepEqual(extractJson('Respuesta: {“a”: 1}'), { a: 1 });
});

test('importación: separa plan, gimnasio y rutinas de correr', () => {
  const b = parseBundle(AI_REPLY, { defaultYear: 2026 });
  assert.equal(b.format, 'json');
  // Plan: el día de gym solo no entra a km; el combinado lleva gymRoutine; el 7 se suma.
  const s = b.plan.sessions;
  assert.deepEqual(s.map((x) => x.date), ['2027-01-05', '2027-01-07', '2027-01-10']);
  assert.equal(s[0].gymRoutine, 'Pierna');
  assert.equal(s[1].distanceKm, 13);
  assert.equal(s[1].type, 'intervals');
  assert.equal(s[2].distanceKm, 18.5);
  assert.deepEqual(b.plan.gymOnlyDays, [{ date: '2027-01-04', gym: 'Empuje' }]);
  assert.equal(b.plan.skipped.length, 1);
  assert.equal(b.plan.skipped[0].reason, 'sin fecha');
  // Gimnasio → CSV de la importación de rutinas.
  const lines = b.gymCsv.trim().split('\n');
  assert.equal(lines.length, 4);
  assert.equal(lines[1], 'Pierna;Sentadilla;4;8-10;60;120;');
  assert.equal(lines[3], 'Empuje;Press banca;;;;;');
  // Correr: la buena se normaliza, la mala trae el error.
  assert.equal(b.runs[0].value.type, 'intervals');
  assert.equal(b.runs[0].value.steps[1].repeat, 6);
  assert.equal(b.runs[0].value.steps[1].restDurationMin, 2);
  assert.ok(b.runs[1].error);
});

test('importación: plan del paquete con datos de la pantalla por encima', () => {
  const b = parseBundle(AI_REPLY, { defaultYear: 2026 });
  const p = planFromBundle(b.plan, { raceName: 'Lima 42K' });
  assert.equal(p.summary.raceName, 'Lima 42K');
  assert.equal(p.summary.raceDate, '2027-05-16');
  assert.equal(p.summary.count, 3);
  assert.equal(p.summary.combinedDays, 1);
  assert.equal(p.summary.gymOnlyDays, 1);
  assert.equal(p.gen.sessions[0].gymRoutine, 'Pierna');
  assert.ok(planFromBundle(null).error);
});

test('importación: sin JSON sigue aceptando la hoja del plan y el CSV de rutinas', () => {
  const sheet = parseBundle('4 ene\tLun\tGym\t\n5 ene\tMar\tRodaje suave\t6\n7 ene\tJue\tCalidad 6x800\t8', { defaultYear: 2027 });
  assert.equal(sheet.format, 'plan-table');
  assert.equal(sheet.plan.sessions.length, 2);
  const csv = parseBundle('Ejercicio;Repeticiones;Peso\nSentadilla;8-10;60 kg\nPress banca;4x8;40', { defaultYear: 2027 });
  assert.equal(csv.format, 'gym-csv');
  assert.ok(csv.gymCsv.includes('Sentadilla'));
  const prose = parseBundle('Hola, quiero entrenar para una maratón el próximo año', { defaultYear: 2027 });
  assert.equal(prose.empty, true);
});

test('importación: el prompt pide solo la parte indicada', () => {
  const all = buildPrompt({ today: '2026-12-13' });
  assert.ok(all.includes('"plan"') && all.includes('"gym"') && all.includes('"runs"'));
  assert.ok(all.includes('Hoy es 2026-12-13'));
  const onlyPlan = buildPrompt({ only: 'plan', today: '2026-12-13' });
  assert.ok(onlyPlan.includes('"plan"'));
  assert.ok(!onlyPlan.includes('"runs"'));
});

// ---- Panel del coach ----

const NOW = new Date('2027-01-20T15:00:00Z'); // miércoles en Lima
const day = (n, km, pace = 6) => ({ startedAt: new Date(NOW.getTime() - n * 86400000), endedAt: new Date(NOW.getTime() - n * 86400000 + km * pace * 60000), totalDistance: km, avgPace: pace });

test('coach: carga semanal por lunes local, ACWR y días sin correr', () => {
  const runs = [day(1, 10), day(2, 8), day(9, 6), day(16, 6), day(23, 6), day(30, 6), day(60, 30)];
  const l = athleteLoad(runs, { now: NOW, tzOffsetMin: -300, weeks: 6 });
  assert.equal(l.weekly.length, 6);
  assert.equal(l.weekly[5].weekStart, '2027-01-18');
  assert.equal(l.weekly[5].km, 18); // lun 18 y mar 19
  assert.equal(l.weekly[4].km, 6);
  assert.equal(l.daysSinceRun, 1);
  assert.equal(l.km28, 36);
  assert.ok(l.risk.acwr > 1);
});

test('coach: cumplimiento global, 14 días, semana y sesiones seguidas sin hacer', () => {
  const plan = { sessions: [
    { date: '2027-01-04', distanceKm: 8, done: true },
    { date: '2027-01-08', distanceKm: 10, done: true },
    { date: '2027-01-12', distanceKm: 8, done: false },
    { date: '2027-01-15', distanceKm: 12, done: true, doneKm: 13 },
    { date: '2027-01-18', distanceKm: 6, done: false },
    { date: '2027-01-19', distanceKm: 8, done: false },
    { date: '2027-01-20', distanceKm: 6, done: false },
    { date: '2027-01-23', distanceKm: 16, done: false },
  ] };
  const c = planCompliance(plan, '2027-01-20');
  assert.equal(c.due, 6); // hoy no cuenta todavía
  assert.equal(c.done, 3);
  assert.equal(c.adherence, 50);
  assert.equal(c.adherence14, 40); // del 6 en adelante: 8, 12, 15, 18, 19
  assert.equal(c.weekPlannedKm, 36);
  assert.equal(c.weekDoneKm, 0);
  assert.equal(c.missedStreak, 2);
  assert.equal(c.next.date, '2027-01-20');
  assert.equal(planCompliance(null, '2027-01-20'), null);
  // Empezó a seguirlo el 15: lo anterior sin hacer no cuenta (lo hecho sí).
  const late = planCompliance(plan, '2027-01-20', { since: '2027-01-15' });
  assert.equal(late.due, 5); // 4 y 8 (hechas) + 15, 18, 19
  assert.equal(late.done, 3);
  assert.equal(late.adherence14, 50); // el 12 queda fuera: 8 y 15 hechas, 18 y 19 no

});

test('coach: avisos ordenados y resumen del grupo', () => {
  const load = { risk: { level: 'high', acwr: 1.8 }, daysSinceRun: 12, weekly: [{ km: 5 }] };
  const a = athleteAlerts(load, { missedStreak: 3, adherence14: 40 });
  assert.equal(a[0].level, 'high');
  assert.ok(a.some((x) => x.text.includes('12 días')));
  assert.ok(a.some((x) => x.text.includes('3 sesiones')));
  assert.ok(a.some((x) => x.text.includes('40 %')));
  const notFollowing = athleteAlerts({ risk: { level: 'low' }, daysSinceRun: 1, weekly: [] }, null, { following: false });
  assert.deepEqual(notFollowing.map((x) => x.level), ['info']);
  const s = groupSummary([
    { following: true, compliance: { adherence14: 80 }, load: { weekly: [{ km: 20 }], risk: { level: 'low' } }, alerts: [] },
    { following: true, compliance: { adherence14: 40 }, load: { weekly: [{ km: 5 }], risk: { level: 'high' } }, alerts: a },
    { following: false, compliance: null, load: { weekly: [{ km: 0 }], risk: { level: 'unknown' } }, alerts: notFollowing },
  ]);
  assert.deepEqual(s, { athletes: 3, following: 2, avgAdherence14: 60, weekKm: 25, atRisk: 1, withAlerts: 1 });
});

test('coach: al actualizar el plan del grupo se conserva lo hecho', () => {
  const old = [
    { date: '2027-01-10', distanceKm: 8, done: true, doneKm: 8.2, sessionCode: 'AAA' },
    { date: '2027-01-12', distanceKm: 6, done: false },
    { date: '2027-01-21', distanceKm: 10, done: true, doneKm: 10, sessionCode: 'BBB' }, // adelantada
    { date: '2027-01-14', distanceKm: 5, done: true, doneKm: 5 }, // el coach la quita
  ];
  const fresh = [
    { date: '2027-01-10', distanceKm: 12, title: 'Cambiada' },
    { date: '2027-01-12', distanceKm: 7 },
    { date: '2027-01-21', distanceKm: 14 },
    { date: '2027-01-24', distanceKm: 20 },
  ];
  const m = mergeGroupPlan(old, fresh, '2027-01-20');
  assert.deepEqual(m.map((x) => x.date), ['2027-01-10', '2027-01-12', '2027-01-14', '2027-01-21', '2027-01-24']);
  assert.equal(m[0].distanceKm, 8); // pasado hecho: no se reescribe
  assert.equal(m[1].distanceKm, 7);
  assert.equal(m[1].done, false);
  assert.equal(m[3].distanceKm, 14); // futuro: toma la versión nueva…
  assert.equal(m[3].done, true); // …y conserva que ya la hizo
  assert.equal(m[3].sessionCode, 'BBB');
  assert.equal(m[4].done, false);
});
