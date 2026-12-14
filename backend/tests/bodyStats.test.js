const test = require('node:test');
const assert = require('node:assert/strict');
const b = require('../utils/bodyStats');

test('normalizeEntry: valida fecha, rangos y pide al menos un valor', () => {
  const e = b.normalizeEntry({ date: '2026-12-10', weightKg: '72,46', waistCm: 81 }, { today: '2026-12-14' });
  assert.equal(e.weightKg, 72.5);
  assert.equal(e.waistCm, 81);
  assert.equal(e.hipCm, null);
  assert.equal(e.note, '');
  assert.equal(b.normalizeEntry({ weightKg: 70 }, { today: '2026-12-14' }).date, '2026-12-14');
  assert.throws(() => b.normalizeEntry({ date: '2026-12-15', weightKg: 70 }, { today: '2026-12-14' }), /futura/);
  assert.throws(() => b.normalizeEntry({ date: '2026-02-30', weightKg: 70 }), /Fecha inválida/);
  assert.throws(() => b.normalizeEntry({ date: '2026-12-01', weightKg: 10 }), /entre 25 y 350/);
  assert.throws(() => b.normalizeEntry({ date: '2026-12-01', armCm: 'mucho' }), /Valor inválido/);
  assert.throws(() => b.normalizeEntry({ date: '2026-12-01', note: 'solo nota' }), /al menos/);
});

test('trendSeries: suaviza el ruido y respeta los días sin pesaje', () => {
  const s = b.trendSeries([
    { date: '2026-12-03', weightKg: 71 },
    { date: '2026-12-01', weightKg: 70 },
    { date: '2026-12-02', weightKg: null },
    { date: '2026-12-13', weightKg: 70 },
  ]);
  assert.deepEqual(s.map((p) => p.date), ['2026-12-01', '2026-12-03', '2026-12-13']);
  assert.equal(s[0].trend, 70);
  // 2 días de hueco: α = 1 − 0,9² = 0,19 → 70 + 0,19 = 70,19
  assert.equal(s[1].trend, 70.19);
  // un pesaje de +1 kg no mueve la tendencia más de 0,2 kg
  assert.ok(s[1].trend - s[0].trend < 0.2);
});

test('weeklyRate: kg/semana con ≥ 3 pesajes en ≥ 7 días', () => {
  const entries = [];
  for (let i = 0; i < 28; i++) entries.push({ date: b.addDays('2026-11-16', i), weightKg: 80 - i * 0.1 }); // −0,7 kg/sem
  const s = b.trendSeries(entries);
  const r = b.weeklyRate(s, '2026-12-13');
  assert.ok(r < -0.4 && r > -0.8, `rate ${r}`);
  assert.equal(b.weeklyRate(s.slice(-2), '2026-12-13'), null);
  assert.equal(b.weeklyRate(s.slice(-5), '2026-12-13'), null); // 4 días: muy poco
});

test('IMC y etiqueta', () => {
  assert.equal(b.bmi(70, 175), 22.9);
  assert.equal(b.bmiLabel(22.9), 'normal');
  assert.equal(b.bmiLabel(27), 'sobrepeso');
  assert.equal(b.bmi(70, 0), null);
});

test('goalProgress: avance, fecha estimada y ritmo necesario', () => {
  const g = b.goalProgress({ current: 75, start: 80, goalKg: 70, goalDate: '2027-03-14', rate: -0.5, today: '2026-12-14' });
  assert.equal(g.remaining, -5);
  assert.equal(g.direction, 'lose');
  assert.equal(g.percent, 50);
  assert.equal(g.eta, '2027-02-22'); // 10 semanas
  assert.equal(g.onTrack, true);
  assert.equal(g.neededRate, -0.39); // −5 kg en 90 días
  // ritmo en contra → sin fecha estimada
  const up = b.goalProgress({ current: 75, goalKg: 70, rate: 0.2, today: '2026-12-14' });
  assert.equal(up.eta, null);
  assert.equal(up.percent, null);
  assert.equal(b.goalProgress({ current: 70.1, goalKg: 70, rate: -0.3, today: '2026-12-14' }).reached, true);
  assert.equal(b.goalProgress({ current: 70, goalKg: null, today: '2026-12-14' }), null);
});

test('rateWarning: bajar > 1 %/semana, subir > 0,5 kg o fecha imposible', () => {
  assert.match(b.rateWarning(-1, 70), /1 %/);
  assert.equal(b.rateWarning(-0.5, 70), null);
  assert.match(b.rateWarning(0.7, 70), /0,5 kg/);
  assert.match(b.rateWarning(null, 70, -1.2), /mueve la fecha/);
});

test('bodySummary: medidas con cambio contra hace ~30 días', () => {
  const entries = [
    { date: '2026-10-01', weightKg: 80, waistCm: 90, bodyFatPct: 22 },
    { date: '2026-11-10', weightKg: 78, waistCm: 88 },
    { date: '2026-12-10', weightKg: 76, waistCm: 85, bodyFatPct: 20 },
  ];
  const s = b.bodySummary(entries, { heightCm: 175, goalWeightKg: 72, goalStartKg: 80 }, '2026-12-14');
  assert.equal(s.latest.weightKg, 76);
  assert.equal(s.count, 3);
  assert.ok(s.trend < 80 && s.trend > 76);
  const waist = s.measures.find((m) => m.key === 'waistCm');
  assert.deepEqual([waist.value, waist.change, waist.since], [85, -3, '2026-11-10']);
  assert.equal(s.measures[0].key, 'bodyFatPct');
  assert.equal(s.measures[0].change, -2);
  assert.equal(s.goal.direction, 'lose');
  assert.equal(s.bmi, 24.8);
  assert.deepEqual(b.bodySummary([], {}, '2026-12-14').latest, null);
});
