const test = require('node:test');
const assert = require('node:assert/strict');
const n = require('../utils/nutritionStats');
const { parseBundle, buildPrompt } = require('../services/bundleImport');

test('dayKindFor: tipo de sesión, carga 2 días antes de ≥ 21 km y día de carrera', () => {
  const race = { raceDate: '2027-05-16', goalKm: 42.2 };
  assert.equal(n.dayKindFor(null, { date: '2027-05-01', ...race }), 'rest');
  assert.equal(n.dayKindFor({ type: 'long' }, { date: '2027-05-01', ...race }), 'long');
  assert.equal(n.dayKindFor({ type: 'intervals' }, { date: '2027-05-01' }), 'hard');
  assert.equal(n.dayKindFor({ type: 'recovery' }, { date: '2027-05-01' }), 'easy');
  assert.equal(n.dayKindFor({ type: 'easy' }, { date: '2027-05-14', ...race }), 'carbLoad');
  assert.equal(n.dayKindFor(null, { date: '2027-05-15', ...race }), 'carbLoad');
  assert.equal(n.dayKindFor(null, { date: '2027-05-16', ...race }), 'race');
  assert.equal(n.dayKindFor({ type: 'easy' }, { date: '2027-05-15', raceDate: '2027-05-16', goalKm: 10 }), 'easy'); // 10K: sin carga
});

test('dailyTargets: g/kg por tipo de día, agua según minutos de carrera', () => {
  assert.equal(n.dailyTargets({ weightKg: 0 }), null);
  const rest = n.dailyTargets({ weightKg: 70, kind: 'rest' });
  assert.deepEqual([rest.carbsG.min, rest.carbsG.max, rest.carbsG.target], [210, 350, 280]);
  assert.equal(rest.proteinG.target, 110); // 1,6 × 70 = 112 → múltiplo de 5
  assert.equal(rest.waterMl.target, 2450);
  const load = n.dailyTargets({ weightKg: 70, kind: 'carbLoad', runMin: 30 });
  assert.equal(load.carbsG.target, 630);
  assert.equal(load.fatG.target, 50);
  assert.equal(load.waterMl.target, 2750);
  assert.ok(load.kcal.target > rest.kcal.target);
});

test('sumMeals y normalizeMeal', () => {
  const m = n.normalizeMeal({ meal: 'desayuno', hora: '7.30', food: 'Avena', carbs: '75,5', proteina: 18 });
  assert.deepEqual(m, { kind: 'desayuno', time: '07:30', text: 'Avena', kcal: null, carbsG: 75.5, proteinG: 18, fatG: null });
  assert.equal(n.normalizeMeal({ meal: 'cena' }), null);
  const t = n.sumMeals([m, { text: 'Fruta' }, { text: 'x', kcal: 100, carbsG: 20 }]);
  assert.deepEqual(t, { kcal: 100, carbsG: 96, proteinG: 18, fatG: 0, withoutMacros: 1 });
});

test('normalizeNutritionPlan: alias en español, lista u objeto, gel', () => {
  const p = n.normalizeNutritionPlan({
    dias: { suave: [{ comida: 'desayuno', alimentos: 'Pan' }], fondo: { comidas: [{ food: 'Arroz' }] }, raro: [{ food: 'x' }] },
    gel: { nombre: 'Maurten', carbohidratos: 25 },
  });
  assert.deepEqual(Object.keys(p.days).sort(), ['easy', 'long']);
  assert.equal(p.days.easy[0].text, 'Pan');
  assert.deepEqual(p.gel, { name: 'Maurten', carbsG: 25 });
  const list = n.normalizeNutritionPlan({ days: [{ type: 'carga de carbohidratos', meals: [{ food: 'Pasta' }] }] });
  assert.equal(list.days.carbLoad[0].text, 'Pasta');
  assert.equal(n.normalizeNutritionPlan({ days: {} }), null);
  // respaldo cuando falta el tipo de día
  assert.equal(n.templateFor(p.days, 'carbLoad').kind, 'long');
  assert.equal(n.templateFor(p.days, 'rest').kind, 'easy');
  assert.equal(n.templateFor({}, 'rest'), null);
});

test('raceFuelPlan: maratón con carga, geles por minuto y km', () => {
  const r = n.raceFuelPlan({ weightKg: 70, distanceKm: 42.2, targetMin: 240, gelCarbsG: 25, raceDate: '2027-05-16' });
  assert.deepEqual(r.carbLoad.dates, ['2027-05-14', '2027-05-15']);
  assert.equal(r.carbLoad.gramsPerDay, 630);
  assert.equal(r.breakfast.carbsG, 140);
  assert.equal(r.during.carbsPerHour, 75);
  assert.equal(r.during.everyMin, 20);
  assert.equal(r.during.gels[0].min, 20);
  assert.ok(r.during.gels.at(-1).min <= 230);
  assert.equal(r.during.gels.length, 11);
  assert.equal(r.during.gels[1].km, 7);
  assert.match(r.fluids.sodium, /sodio/);
  assert.equal(r.targetLabel, '4:00 h');
});

test('raceFuelPlan: 10K sin carga ni geles; media con 30–60 g/h', () => {
  const k10 = n.raceFuelPlan({ weightKg: 70, distanceKm: 10, targetMin: 55 });
  assert.equal(k10.carbLoad, null);
  assert.equal(k10.during.gels.length, 0);
  const half = n.raceFuelPlan({ distanceKm: 21.1, targetMin: 120, gelCarbsG: 25 });
  assert.equal(half.during.carbsPerHour, 45);
  assert.equal(half.during.everyMin, 33);
  assert.equal(half.breakfast.carbsG, null); // sin peso
  assert.equal(half.fluids.sodium, null);
  assert.equal(n.raceFuelPlan({ distanceKm: 0, targetMin: 10 }), null);
});

test('importación: la parte "nutrition" del prompt se separa sola', () => {
  assert.match(buildPrompt(), /"nutrition"/);
  assert.match(buildPrompt({ only: 'nutrition' }), /plan de comidas/);
  assert.doesNotMatch(buildPrompt({ only: 'plan' }), /"nutrition"/);
  const b = parseBundle('```json\n{ "plan": null, "nutrition": { "days": { "rest": [ { "meal": "cena", "food": "Sopa" } ] }, "gel": null } }\n```');
  assert.equal(b.empty, false);
  assert.equal(b.nutrition.days.rest[0].text, 'Sopa');
  assert.equal(b.nutrition.gel, null);
});
