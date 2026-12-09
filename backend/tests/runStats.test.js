const test = require('node:test');
const assert = require('node:assert/strict');
const { buildRunStats, assessInjuryRisk } = require('../utils/runStats');

const NOW = new Date('2026-12-09T15:00:00Z'); // miércoles
const DAY = 86400000;

function run(daysAgo, km, paceMin, hourUTC = 11) {
  const start = new Date(NOW.getTime() - daysAgo * DAY);
  start.setUTCHours(hourUTC, 0, 0, 0);
  return { startedAt: start, endedAt: new Date(start.getTime() + km * paceMin * 60000), totalDistance: km, avgPace: paceMin };
}

test('riesgo: salto de carga > 30 % con ritmo más lento → alto', () => {
  const base = [8, 12, 15, 19, 22, 26, 29, 33].map((d) => run(d, 5, 6)); // 40 km en 4 semanas = 10/sem
  const acute = [1, 2, 4].map((d) => run(d, 6, 6.5)); // 18 km, más lento
  const r = assessInjuryRisk([...base, ...acute], NOW);
  assert.equal(r.level, 'high');
  assert.equal(r.loadChangePct, 80);
  assert.equal(r.slowerPace, true);
});

test('riesgo: salto sin fatiga → moderado; carga estable → bajo; sin historial → unknown', () => {
  const base = [8, 12, 15, 19, 22, 26, 29, 33].map((d) => run(d, 5, 6));
  assert.equal(assessInjuryRisk([...base, ...[1, 2, 4].map((d) => run(d, 6, 5.8))], NOW).level, 'moderate');
  assert.equal(assessInjuryRisk([...base, ...[1, 4].map((d) => run(d, 5, 6))], NOW).level, 'low');
  assert.equal(assessInjuryRisk([run(1, 5, 6)], NOW).level, 'unknown');
});

test('dashboard: semanas, tendencia de ritmo, mes y hora local', () => {
  const runs = [];
  for (let w = 0; w < 8; w++) runs.push(run(w * 7 + 1, 5, 5.5 + w * 0.1)); // más antigua = más lenta: mejora
  const s = buildRunStats(runs, { now: NOW, weeks: 8, tzOffsetMin: -300 });
  assert.equal(s.weekly.length, 8);
  assert.equal(s.weekly[7].weekStart, '2026-12-07');
  assert.equal(s.totals.runs, 8);
  assert.equal(s.paceTrend.direction, 'improving');
  assert.equal(s.favoriteHour, 6); // 11:00 UTC = 06:00 Lima
  assert.ok(s.byMonth[11].runs >= 1);
});
