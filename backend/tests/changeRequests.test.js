const test = require('node:test');
const assert = require('node:assert/strict');
const { MONTHLY_LIMIT, quota, normalizeRequest, normalizeSessionEdit, applySessionEdit, requestView } = require('../utils/changeRequests');
const { mergeGroupPlan } = require('../utils/coachPanel');

test('cupo: 5 cambios al mes y nunca negativo', () => {
  assert.equal(MONTHLY_LIMIT, 5);
  assert.deepEqual(quota(2, '2027-01'), { limit: 5, used: 2, left: 3, month: '2027-01' });
  assert.equal(quota(9, '2027-01').left, 0);
});

test('la solicitud exige fecha y motivo', () => {
  assert.throws(() => normalizeRequest({ date: 'mañana', reason: 'Me duele la rodilla' }), /Fecha/);
  assert.throws(() => normalizeRequest({ date: '2027-01-12', reason: 'no' }), /motivo/);
  const r = normalizeRequest({ date: '2027-01-12', reason: '  Me duele   la rodilla ', wanted: 'Bici suave' });
  assert.deepEqual(r, { date: '2027-01-12', reason: 'Me duele la rodilla', wanted: 'Bici suave' });
  assert.equal(normalizeRequest({ date: '2027-01-12', reason: 'x'.repeat(400) }).reason.length, 300);
});

test('el cambio del coach valida tipo y km', () => {
  assert.deepEqual(normalizeSessionEdit(null), {});
  assert.deepEqual(normalizeSessionEdit({}), {});
  assert.throws(() => normalizeSessionEdit({ type: 'yoga' }), /Tipo/);
  assert.throws(() => normalizeSessionEdit({ distanceKm: 999 }), /Kilómetros/);
  assert.throws(() => normalizeSessionEdit({ title: '  ' }), /título/);
  assert.deepEqual(normalizeSessionEdit({ type: 'easy', title: 'Rodaje', distanceKm: '6,5', gymRoutine: '' }), { type: 'easy', title: 'Rodaje', distanceKm: 6.5, gymRoutine: '' });
});

test('aplicar el cambio marca la sesión y ajusta los km de la semana', () => {
  const plan = { weeks: [{ index: 1, targetKm: 30 }] };
  const s = { date: '2027-01-12', week: 1, type: 'intervals', title: '6x800', distanceKm: 10 };
  assert.equal(applySessionEdit(plan, s, {}), false);
  assert.equal(s.custom, undefined);
  assert.equal(applySessionEdit(plan, s, { type: 'easy', title: 'Rodaje', distanceKm: 6 }), true);
  assert.equal(s.custom, true);
  assert.equal(s.title, 'Rodaje');
  assert.equal(plan.weeks[0].targetKm, 26);
});

test('el plan del grupo no pisa una sesión futura ajustada para el atleta', () => {
  const old = [
    { date: '2027-01-10', distanceKm: 8, title: 'Vieja', custom: true, done: false },
    { date: '2027-01-21', distanceKm: 6, title: 'Rodaje', custom: true, done: false, week: 1 },
    { date: '2027-01-24', distanceKm: 20, title: 'Fondo', done: false },
  ];
  const fresh = [
    { date: '2027-01-10', distanceKm: 9, title: 'Nueva', week: 1 },
    { date: '2027-01-21', distanceKm: 12, title: 'Series', week: 3 },
    { date: '2027-01-24', distanceKm: 22, title: 'Fondo largo', week: 3 },
  ];
  const m = mergeGroupPlan(old, fresh, '2027-01-20');
  assert.equal(m[0].title, 'Nueva'); // pasado sin hacer: toma la versión nueva
  assert.equal(m[1].title, 'Rodaje'); // futuro ajustado: se queda…
  assert.equal(m[1].week, 3); // …con la semana del plan nuevo
  assert.equal(m[2].distanceKm, 22);
});

test('vista de la solicitud', () => {
  const v = requestView({ _id: 'a', date: '2027-01-12', reason: 'Viaje', status: 'pending', createdAt: 1 });
  assert.deepEqual(v, { _id: 'a', date: '2027-01-12', sessionTitle: '', reason: 'Viaje', wanted: '', status: 'pending', reply: '', createdAt: 1, resolvedAt: null });
});
