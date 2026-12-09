const test = require('node:test');
const assert = require('node:assert/strict');
const { generatePlan, sessionForDate, markRunInPlan, planProgress, localDateStr } = require('../services/planGenerator');

test('plan: 10K en 8 semanas, 4 días → termina el día de la carrera', () => {
  const plan = generatePlan({ goalKm: 10, raceDate: '2027-02-07', startDate: '2026-12-14', daysPerWeek: 4 });
  assert.equal(plan.goalLabel, '10K');
  assert.equal(plan.weeks.length, 8);
  const last = plan.sessions[plan.sessions.length - 1];
  assert.equal(last.date, '2027-02-07');
  assert.equal(last.type, 'race');
  assert.equal(last.distanceKm, 10);
  assert.ok(plan.sessions.every((s) => s.date >= '2026-12-14' && s.date <= '2027-02-07'));
  // Semanas de construcción: 4 sesiones, una de fondo (domingo).
  const w2 = plan.sessions.filter((s) => s.week === 2);
  assert.equal(w2.length, 4);
  assert.equal(w2.filter((s) => s.type === 'long').length, 1);
  // Progresión: la semana 6 tiene más volumen que la 1; hay semana de descarga (4).
  assert.ok(plan.weeks[5].targetKm > plan.weeks[0].targetKm);
  assert.equal(plan.weeks[3].phase, 'recovery');
});

test('plan: maratón respeta el tope del fondo y afina 3 semanas', () => {
  const plan = generatePlan({ goalKm: 42, raceDate: '2027-06-06', startDate: '2026-12-14', daysPerWeek: 5 });
  assert.equal(plan.goalKm, 42.2);
  assert.ok(plan.sessions.filter((s) => s.type === 'long').every((s) => s.distanceKm <= 32));
  assert.deepEqual(plan.weeks.slice(-3).map((w) => w.phase), ['taper', 'taper', 'race']);
});

test('plan: errores de fechas', () => {
  assert.throws(() => generatePlan({ goalKm: 5, raceDate: '2026-12-18', startDate: '2026-12-14' }), /al menos/);
  assert.throws(() => generatePlan({ goalKm: 5, raceDate: 'mañana', startDate: '2026-12-14' }), /inválidas/);
});

test('plan: planes muy largos se recortan a 24 semanas', () => {
  const plan = generatePlan({ goalKm: 21.1, raceDate: '2027-12-05', startDate: '2026-12-14', daysPerWeek: 3 });
  assert.equal(plan.weeks.length, 24);
});

test('plan: marcar carrera del día y progreso', () => {
  const plan = generatePlan({ goalKm: 5, raceDate: '2027-01-10', startDate: '2026-12-14', daysPerWeek: 3 });
  const s = plan.sessions[0];
  assert.equal(sessionForDate(plan, s.date), s);
  assert.equal(markRunInPlan(plan, s.date, s.distanceKm * 0.3, 'AAA'), null); // muy corta
  assert.ok(markRunInPlan(plan, s.date, s.distanceKm, 'AAA'));
  assert.equal(markRunInPlan(plan, s.date, s.distanceKm, 'BBB'), null); // ya hecha
  const prog = planProgress(plan, s.date);
  assert.equal(prog.done, 1);
  assert.equal(prog.adherence, 100);
});

test('plan: fecha local con desfase de Lima', () => {
  // 02:00 UTC del 15 = 21:00 del 14 en Lima
  assert.equal(localDateStr(new Date('2026-12-15T02:00:00Z'), -300), '2026-12-14');
});
