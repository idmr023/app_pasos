const test = require('node:test');
const assert = require('node:assert/strict');
const t = require('../utils/coachTools');

test('ritmos: parsear, validar, sugerir y asignar por tipo de sesión', () => {
  assert.equal(t.parsePace('5:45'), 345);
  assert.equal(t.parsePace("4'30"), 270);
  assert.equal(t.parsePace(''), null);
  assert.ok(Number.isNaN(t.parsePace('5:75')));
  assert.ok(Number.isNaN(t.parsePace('1:30')));
  assert.equal(t.fmtPace(345), '5:45');

  const p = t.normalizePaces({ easyFrom: '6:30', easyTo: '6:00', threshold: '5:05', note: '  ok ' });
  assert.deepEqual([p.easyFrom, p.easyTo, p.threshold, p.note], [360, 390, 305, 'ok']); // se ordena el rango
  assert.throws(() => t.normalizePaces({}), /al menos un ritmo/);
  assert.throws(() => t.normalizePaces({ interval: 'rápido' }), /Ritmo inválido/);

  const now = new Date('2026-12-10T12:00:00Z');
  const runs = [
    { startedAt: '2026-12-01T11:00:00Z', totalDistance: 10, avgPace: 5 }, // 50:00 → VDOT 40
    { startedAt: '2026-12-05T11:00:00Z', totalDistance: 2, avgPace: 4 }, // muy corta: no cuenta
    { startedAt: '2026-06-01T11:00:00Z', totalDistance: 10, avgPace: 4 }, // más de 90 días
  ];
  const s = t.suggestPaces(runs, now);
  assert.equal(s.vdot, 40);
  assert.deepEqual(s.basedOn, { km: 10, timeSec: 3000, date: '2026-12-01' });
  assert.equal(t.fmtPace(s.paces.threshold), '5:05');
  assert.equal(t.suggestPaces([], now), null);

  const v = t.pacesView(p);
  assert.equal(v.labels.easy, '6:00–6:30');
  assert.equal(t.paceForSession('long', p), '6:00–6:30/km');
  assert.equal(t.paceForSession('tempo', p), '5:05/km');
  assert.equal(t.paceForSession('intervals', p), null); // sin ritmo de series
  assert.equal(t.paceForSession('rest', p), null);
  assert.equal(t.paceForSession('easy', null), null);
});

test('plantillas: guardar con días relativos y aplicar con otra fecha de carrera', () => {
  const plan = {
    raceName: 'Maratón de Lima', goalKm: 42.2, startDate: '2026-03-02', raceDate: '2026-05-17',
    sessions: [
      { date: '2026-03-03', type: 'easy', distanceKm: 8, title: 'Rodaje', done: true },
      { date: '2026-03-07', type: 'long', distanceKm: 16, title: 'Fondo', gymRoutine: 'Pierna' },
      { date: '2026-05-17', type: 'race', distanceKm: 42.2, title: 'Carrera' },
    ],
  };
  const tpl = t.templateFromPlan(plan, 'Maratón 11 semanas');
  assert.equal(tpl.days, 76);
  assert.deepEqual(tpl.sessions.map((x) => x.day), [1, 5, 76]);
  assert.equal(tpl.sessions[1].gymRoutine, 'Pierna');
  assert.ok(!('done' in tpl.sessions[0]));
  assert.throws(() => t.templateFromPlan(plan, 'x'), /nombre/);
  assert.throws(() => t.templateFromPlan({ sessions: [] }, 'Vacía'), /no tiene plan/);

  const g = t.planFromTemplate(tpl, { raceDate: '2027-05-16', raceName: 'Maratón 2027' });
  assert.equal(g.startDate, '2027-03-01');
  assert.equal(g.raceDate, '2027-05-16');
  assert.deepEqual(g.sessions.map((x) => x.date), ['2027-03-02', '2027-03-06', '2027-05-16']);
  assert.equal(g.raceName, 'Maratón 2027');
  const g2 = t.planFromTemplate(tpl, { startDate: '2027-01-04' });
  assert.equal(g2.raceDate, '2027-03-21');
  assert.equal(g2.raceName, 'Maratón de Lima');
  assert.throws(() => t.planFromTemplate(tpl, {}), /fecha/);

  const view = t.templateView({ ...tpl, _id: 'x' });
  assert.deepEqual([view.weeks, view.count, view.totalKm], [11, 3, 66]);
});

test('detalle del atleta: origen de cada sesión, estados, comentarios y entrenos libres', () => {
  const plan = {
    sessions: [
      { _id: 's1', date: '2026-12-01', type: 'easy', distanceKm: 8, done: true, doneKm: 8.2 },
      { _id: 's2', date: '2026-12-03', type: 'tempo', distanceKm: 10, done: true, doneKm: 10 },
      { _id: 's3', date: '2026-12-05', type: 'long', distanceKm: 16, done: false },
      { _id: 's4', date: '2026-12-06', type: 'easy', distanceKm: 6, done: true },
      { _id: 's5', date: '2026-12-10', type: 'intervals', distanceKm: 9 },
      { _id: 's6', date: '2026-12-12', type: 'long', distanceKm: 18 },
      { _id: 'old', date: '2026-10-01', type: 'easy', distanceKm: 5 },
    ],
    log: [
      { _id: 'l1', date: '2026-12-01', km: 8.2, source: 'strava', planSessionId: 's1', durationSec: 2900 },
      { _id: 'l2', date: '2026-12-03', km: 10, source: 'gpx', planSessionId: 's2' },
      { _id: 'l3', date: '2026-12-08', km: 5, source: 'app', name: 'Trote libre' },
    ],
  };
  const comments = [
    { _id: 'c1', date: '2026-12-03', text: 'Buen tempo', fromCoach: true },
    { _id: 'c2', date: '2026-12-08', text: 'Me dolió la rodilla', fromCoach: false },
  ];
  const w = t.athleteWindow(plan, comments, { threshold: 300, easyFrom: 360, easyTo: 390 }, { from: '2026-11-19', to: '2026-12-24', today: '2026-12-10' });
  const by = Object.fromEntries(w.sessions.map((x) => [x._id, x]));
  assert.equal(w.sessions.length, 6); // 'old' queda fuera de la ventana
  assert.deepEqual([by.s1.source, by.s1.sourceLabel, by.s1.durationSec], ['strava', 'Strava', 2900]);
  assert.equal(by.s2.source, 'gpx');
  assert.equal(by.s3.status, 'missed');
  assert.deepEqual([by.s4.source, by.s4.sourceLabel], ['mark', 'Marcada a mano']);
  assert.equal(by.s5.status, 'today');
  assert.equal(by.s6.status, 'upcoming');
  assert.equal(by.s2.pace, '5:00/km');
  assert.equal(by.s2.comments[0].text, 'Buen tempo');
  assert.deepEqual(w.extra, [{ date: '2026-12-08', km: 5, durationSec: null, source: 'app', sourceLabel: 'App', name: 'Trote libre' }]);
  assert.equal(w.looseComments[0]._id, 'c2');
  // Empezó a seguir el plan el 6: la del 5 sin hacer no es "fallada".
  const w2 = t.athleteWindow(plan, [], null, { from: '2026-11-19', to: '2026-12-24', today: '2026-12-10', since: '2026-12-06' });
  assert.equal(w2.sessions.find((x) => x._id === 's3').status, 'before');
  assert.equal(w2.sessions.find((x) => x._id === 's1').status, 'done');

  assert.deepEqual(t.normalizeComment({ date: '2026-12-03', text: '  Bien  ' }), { date: '2026-12-03', text: 'Bien' });
  assert.throws(() => t.normalizeComment({ date: '2026-12-03', text: ' ' }), /Escribe/);
  assert.throws(() => t.normalizeComment({ date: 'ayer', text: 'x' }), /Fecha/);
  assert.equal(t.normalizeComment({ date: '2026-12-03', text: 'a'.repeat(900) }).text.length, 500);
});

test('reporte del grupo en CSV para Excel', () => {
  const rows = [{
    user: { name: 'Pérez, Ana' },
    following: true,
    compliance: { adherence: 80, adherence14: 75, done: 12, due: 15, weekPlannedKm: 30, weekDoneKm: 22 },
    load: { weekly: [{ km: 20 }, { km: 24.5 }], km28: 90, avgPace: 5.75, risk: { level: 'moderate', acwr: 1.4 }, daysSinceRun: 1 },
    alerts: [{ text: 'Carga en zona de riesgo' }, { text: '3 sesiones "seguidas"' }],
    paces: { labels: { easy: '6:00–6:30', threshold: '5:05', interval: null } },
  }];
  const csv = t.groupReportCsv({ name: 'Maratón 2027' }, rows, '2026-12-10');
  assert.ok(csv.startsWith('﻿Reporte del grupo Maratón 2027\r\n'));
  const line = csv.trim().split('\r\n').pop();
  assert.ok(line.startsWith('"Pérez, Ana",Sí,80,75,12,15,30,22,24.5,90,5:45,Moderado,1.4,1,6:00–6:30,5:05,,'));
  assert.ok(line.endsWith('"Carga en zona de riesgo · 3 sesiones ""seguidas"""'));
});
