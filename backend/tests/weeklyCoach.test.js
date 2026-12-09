const test = require('node:test');
const assert = require('node:assert/strict');
const { coachWeek, formatReply, decideVerdict } = require('../services/weeklyCoach');
const { parsePlanTable, buildImportedPlan } = require('../services/planImport');
const { generatePlan, patternFromTemplate } = require('../services/planGenerator');
const { sanitizeProfile, sanitizeCheckin, ageOn, profileContextText } = require('../utils/runnerProfile');

// Corredor de ejemplo (ficticio): rodilla derecha que molesta en bajadas.
const profile = {
  easyHrMin: 140, easyHrMax: 155, fastHr: 160, hrMax: 197, sleepHours: 4.5,
  injuries: [
    { _id: 'knee', zone: 'rodilla', side: 'derecha', worseWith: 'bajadas', status: 'active' },
    { _id: 'ankle', zone: 'tobillo', side: 'derecha', status: 'recovering' },
  ],
  paces: { easy: ['7:30', '8:00'], marathon: ['7:05', '7:20'], tempo: ['6:30', '6:45'] },
  weekTemplate: [
    { kind: 'gym', label: 'Gym tren superior, core, lumbar' },
    { kind: 'easy', label: 'Rodaje suave' },
    { kind: 'quality', label: 'Calidad con el grupo' },
    { kind: 'gym', label: 'Gym piernas, pantorrillas, tobillo' },
    { kind: 'technique', label: 'Técnica + suave' },
    { kind: 'rest', label: 'Descanso' },
    { kind: 'long', label: 'Fondo largo' },
  ],
  rules: { trailUntil: '2027-02-28', asphaltFrom: '2027-03-15' },
  specialDays: [{ date: '2027-04-02', label: 'Cumpleaños', km: 24, kind: 'long' }],
  fueling: { carbsPerHour: 50, products: 'gomitas y geles' },
};
// Semana siguiente de la hoja (lun 22 mar 2027).
const nextWeekPlan = [
  { date: '2027-03-23', type: 'easy', distanceKm: 8, title: 'Suave' },
  { date: '2027-03-24', type: 'quality', distanceKm: 10, title: 'Calidad' },
  { date: '2027-03-26', type: 'technique', distanceKm: 6, title: 'Técnica' },
  { date: '2027-03-28', type: 'long', distanceKm: 22, title: 'Fondo' },
];
const base = { profile, nextWeekPlan, kmDone: 40, shoes: [], weekSessions: [] };

test('coach: ACWR y TSB en rango → seguir, sin cambios', () => {
  const d = coachWeek({ ...base, training: { acwr: 1.1, tsb: -12 }, checkin: { pains: [{ injuryId: 'knee', level: 1 }], sleepAvg: 7 } });
  assert.equal(d.verdict, 'seguir');
  assert.deepEqual(d.changes, []);
  const txt = formatReply(d, { name: 'Ana' });
  assert.match(txt, /^1\. SEGUIR: Ana, /);
  assert.match(txt, /Ninguno\. Sigue la hoja/);
  assert.match(txt, /3\. Vigila: /);
});

test('coach: ACWR 1,4 → mantener (no sube del volumen de esta semana)', () => {
  const d = coachWeek({ ...base, training: { acwr: 1.4, tsb: -15 }, checkin: {} });
  assert.equal(d.verdict, 'mantener');
  const total = 8 + 10 + 6 + 22;
  assert.ok(total > 40);
  assert.ok(d.changes.some((c) => /Fondo: 22 → 19 km/.test(c.text)), JSON.stringify(d.changes));
});

test('coach: ACWR > 1,5 o TSB < −30 → bajar ~25 %', () => {
  const d = coachWeek({ ...base, training: { acwr: 1.6, tsb: -10 }, checkin: {} });
  assert.equal(d.verdict, 'bajar');
  assert.match(d.why, /ACWR 1,6 \(> 1,5\)/);
  const long = d.changes.find((c) => c.date === '2027-03-28');
  assert.match(long.text, /22 → 16,5 km \(7:30–8:00\/km, < 155 ppm\)/);
  assert.equal(decideVerdict({ training: { acwr: 1.0, tsb: -35 }, checkin: {}, profile }).verdict, 'bajar');
});

test('coach: riesgo alto de Mi progreso cuenta sin Strava; con Strava en rango manda Entrenamiento', () => {
  assert.equal(decideVerdict({ training: null, injuryRisk: { level: 'high' }, checkin: {}, profile }).verdict, 'bajar');
  const d = decideVerdict({ training: { acwr: 1.0, tsb: -5 }, injuryRisk: { level: 'high' }, checkin: {}, profile });
  assert.equal(d.verdict, 'seguir');
  assert.ok(d.reasons.some((r) => /mando lo de Entrenamiento/.test(r)));
});

test('coach: dolor ≥ 4, cambia la pisada o > 3 días → parar y fisio', () => {
  for (const pain of [{ level: 4 }, { level: 2, changesGait: true }, { level: 3, days: 4 }]) {
    const d = coachWeek({ ...base, training: { acwr: 1.0, tsb: 0 }, checkin: { pains: [{ injuryId: 'knee', ...pain }] } });
    assert.equal(d.verdict, 'parar', JSON.stringify(pain));
    assert.match(d.why, /rodilla derecha/);
  }
  const d = coachWeek({ ...base, training: null, checkin: { pains: [{ injuryId: 'knee', level: 5 }] } });
  assert.ok(d.changes.every((c) => /sin correr|Gym sin carga/.test(c.text)));
  assert.ok(d.changes.some((c) => c.date === '2027-03-25' && /Gym sin carga/.test(c.text)));
});

test('coach: fiebre → no entrenar', () => {
  const d = coachWeek({ ...base, training: { acwr: 1.0, tsb: 0 }, checkin: { sick: { fever: true } } });
  assert.equal(d.verdict, 'no-entrenar');
  assert.equal(d.changes.length, 4);
});

test('coach: dolor leve y zapatillas → una sola cosa a vigilar', () => {
  const d = coachWeek({ ...base, training: { acwr: 1.0, tsb: 0 }, checkin: { pains: [{ injuryId: 'knee', level: 3 }] }, shoes: [{ name: 'Pegasus', km: 650 }] });
  assert.match(d.watch, /^Rodilla derecha en 3\/10/);
  const d2 = coachWeek({ ...base, training: { acwr: 1.0, tsb: 0 }, checkin: {}, shoes: [{ name: 'Pegasus', km: 650 }] });
  assert.match(d2.watch, /Pegasus lleva 650 km/);
  const d3 = coachWeek({ ...base, training: { acwr: 1.0, tsb: 0 }, checkin: {}, shoes: [{ name: 'Pegasus', km: 810, limitKm: 800 }] });
  assert.match(d3.changes.find((c) => c.date === '2027-03-28').text, /cambia de zapatillas: Pegasus \(810 km\)/);
});

test('coach: rodajes suaves sobre 160 ppm → vas rápido', () => {
  const d = coachWeek({
    ...base, training: { acwr: 1.0, tsb: 0 }, checkin: { sleepAvg: 7 },
    weekSessions: [{ type: 'easy', avgHr: 164 }, { type: 'easy', avgHr: 150 }, { type: 'long', avgHr: 152 }],
  });
  assert.match(d.watch, /1 de 3 rodajes suaves pasaron de 160 ppm/);
});

test('coach: carreras de la semana siguiente', () => {
  // Trail después de la fecha de asfalto → se salta.
  let d = coachWeek({ ...base, training: { acwr: 1.0, tsb: 0 }, checkin: { nextEvents: [{ date: '2027-03-27', name: 'Trail Lomas', km: 21, kind: 'trail' }] } });
  assert.match(d.changes.find((c) => c.date === '2027-03-27').text, /la saltas/);
  // 10K el sábado → como calidad; el miércoles pasa a suave.
  d = coachWeek({ ...base, training: { acwr: 1.0, tsb: 0 }, checkin: { nextEvents: [{ date: '2027-03-27', name: '10K Miraflores', km: 10 }] } });
  assert.match(d.changes.find((c) => c.date === '2027-03-27').text, /como calidad.*7:05–7:20/);
  assert.match(d.changes.find((c) => c.date === '2027-03-24').text, /rodaje suave 10 km/);
  // 21K → es el fondo; el domingo descansa.
  d = coachWeek({ ...base, training: { acwr: 1.0, tsb: 0 }, checkin: { nextEvents: [{ date: '2027-03-27', name: 'Media', km: 21 }] } });
  assert.match(d.changes.find((c) => c.date === '2027-03-28').text, /descanso \(el fondo es Media\)/);
});

test('coach: día especial (cumpleaños 24K el viernes) reemplaza el fondo del domingo', () => {
  const plan = [
    { date: '2027-03-30', type: 'easy', distanceKm: 8 },
    { date: '2027-03-31', type: 'quality', distanceKm: 10 },
    { date: '2027-04-02', type: 'technique', distanceKm: 6 },
    { date: '2027-04-04', type: 'long', distanceKm: 22 },
  ];
  const d = coachWeek({ ...base, nextWeekPlan: plan, training: { acwr: 1.0, tsb: 0 }, checkin: {} });
  assert.match(d.changes.find((c) => c.date === '2027-04-02').text, /Cumpleaños: 24 km como fondo/);
  assert.match(d.changes.find((c) => c.date === '2027-04-04').text, /descanso o suave corto/);
});

test('coach: sin datos de Entrenamiento → decide con lo que hay, sin inventar', () => {
  const d = coachWeek({ ...base, training: null, checkin: {} });
  assert.equal(d.verdict, 'seguir');
  assert.match(d.why, /sin datos de carga/);
  assert.doesNotMatch(formatReply(d), /ACWR \d/);
});

test('plan: importar la hoja pegada (TSV, fechas sin año, gym y descanso fuera)', () => {
  const text = [
    'Fecha\tDía\tSesión\tKm',
    '4 ene\tLun\tGym tren superior\t',
    '5 ene\tMar\tRodaje suave\t6',
    '6 ene\tMié\tCalidad: 6x800 a ritmo tempo\t8',
    '8 ene\tVie\tTécnica + suave\t5',
    '9 ene\tSáb\tDescanso\t',
    '10 ene\tDom\tFondo largo 14 km\t',
    '23 may\tDom\tMaratón de Lima\t42,2',
  ].join('\n');
  const { sessions, skipped } = parsePlanTable(text, { defaultYear: 2027 });
  assert.deepEqual(sessions.map((s) => [s.date, s.type, s.distanceKm]), [
    ['2027-01-05', 'easy', 6], ['2027-01-06', 'quality', 8], ['2027-01-08', 'technique', 5],
    ['2027-01-10', 'long', 14], ['2027-05-23', 'race', 42.2],
  ]);
  assert.equal(skipped.length, 0);
  const plan = buildImportedPlan(sessions, { goalKm: 42.2 });
  assert.equal(plan.raceDate, '2027-05-23');
  assert.equal(plan.startDate, '2027-01-05');
  assert.equal(plan.weeks[0].weekStart, '2027-01-04');
  assert.equal(plan.weeks[0].targetKm, 33);
  assert.equal(plan.sessions[4].week, 20);
  assert.equal(plan.source, 'imported');
});

test('plan: CSV con fechas completas y fila sin km', () => {
  const { sessions, skipped } = parsePlanTable('2026-12-28;fondo;18\n29/12/2026;suave;7\n30/12/2026;series 10x400\n2/1/2027;tempo 20 min;9', { defaultYear: 2026 });
  assert.deepEqual(sessions.map((s) => s.date), ['2026-12-28', '2026-12-29', '2027-01-02']);
  assert.equal(skipped[0].reason, 'sin km');
});

test('plan automático: respeta la semana tipo (calidad miércoles, fondo domingo)', () => {
  const pattern = patternFromTemplate(profile.weekTemplate);
  assert.deepEqual(pattern, { runDays: [1, 2, 4, 6], longDay: 6, qualityDay: 2 });
  const plan = generatePlan({ goalKm: 42.2, raceDate: '2027-05-23', startDate: '2027-01-04', pattern });
  const w3 = plan.sessions.filter((s) => s.week === 3);
  const dow = (d) => (new Date(`${d}T00:00:00Z`).getUTCDay() + 6) % 7;
  assert.deepEqual(w3.map((s) => dow(s.date)), [1, 2, 4, 6]);
  assert.equal(dow(w3.find((s) => s.type === 'long').date), 6);
  assert.ok(['tempo', 'intervals'].includes(w3.find((s) => dow(s.date) === 2).type));
});

test('perfil: saneado, edad y contexto para el Coach', () => {
  const p = sanitizeProfile({
    birthDate: '2003-04-02', hrMax: '197', easyHrMin: 140, easyHrMax: 155, sleepHours: '4,5',
    paces: { easy: ['7:30', '8:00'], tempo: ['6:30'] },
    injuries: [{ zone: 'rodilla', side: 'derecha', diagnosis: 'menisco medial grado II', worseWith: 'bajadas' }, { zone: '' }],
    marks: [{ label: 'Media maratón', time: '2:23:02' }, { label: 'x', time: 'rápido' }],
    weekTemplate: [{ kind: 'gym' }, { kind: 'easy' }],
    goal: { raceName: 'Maratón', raceDate: '2027-05-23', targetMin: '5:00', targetMax: '5:15' },
  });
  assert.equal(p.hrMax, 197);
  assert.equal(p.sleepHours, 4.5);
  assert.deepEqual(p.paces, { easy: ['7:30', '8:00'] });
  assert.equal(p.injuries.length, 1);
  assert.equal(p.marks[1].time, undefined);
  assert.equal(p.weekTemplate, undefined);
  assert.equal(ageOn('2003-04-02', '2027-04-01'), 23);
  assert.equal(ageOn('2003-04-02', '2027-04-02'), 24);
  const ctx = profileContextText(p, { weekStart: '2027-03-15', decision: { verdict: 'mantener', why: 'ACWR 1,4.' } }, '2027-03-21');
  assert.match(ctx, /23 años/);
  assert.match(ctx, /rodilla derecha: menisco medial grado II \(molesta en bajadas\)/);
  assert.match(ctx, /suave es 140–155 ppm/);
  assert.match(ctx, /meta 5:00–5:15/);
  assert.match(ctx, /MANTENER/);
  const c = sanitizeCheckin({ pains: [{ injuryId: 'knee', level: '3' }, { level: 11 }], sleepAvg: 5, sick: { fever: 0 }, nextEvents: [{ date: '2027-03-27', name: '10K', km: 10 }, { name: 'sin fecha' }] });
  assert.equal(c.pains.length, 1);
  assert.equal(c.pains[0].level, 3);
  assert.equal(c.nextEvents.length, 1);
  assert.equal(c.sick.fever, false);
});
