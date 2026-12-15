const test = require('node:test');
const assert = require('node:assert');
const {
  normalizeSetType, isWorkingSet, setsVolume, workoutVolume, workingSetCount, topWorkingWeight,
} = require('../utils/workoutSets');

test('tipo desconocido o ausente es serie normal', () => {
  assert.strictEqual(normalizeSetType(undefined), 'normal');
  assert.strictEqual(normalizeSetType('superset'), 'normal');
  assert.strictEqual(normalizeSetType('warmup'), 'warmup');
});

test('serie de trabajo: normal y al fallo; no calentamiento ni drop', () => {
  assert.ok(isWorkingSet({ type: 'normal' }));
  assert.ok(isWorkingSet({ type: 'failure' }));
  assert.ok(isWorkingSet({}));
  assert.ok(!isWorkingSet({ type: 'warmup' }));
  assert.ok(!isWorkingSet({ type: 'drop' }));
});

test('el volumen ignora el calentamiento y suma el drop set', () => {
  const logs = [
    { weightKg: 20, reps: 10, type: 'warmup' },
    { weightKg: 60, reps: 8, type: 'normal' },
    { weightKg: 40, reps: 10, type: 'drop' },
  ];
  assert.strictEqual(setsVolume(logs), 60 * 8 + 40 * 10);
  assert.strictEqual(workoutVolume([{ setLogs: logs }, { setLogs: [{ weightKg: 10, reps: 3 }] }]), 880 + 30);
  assert.strictEqual(workingSetCount([{ setLogs: logs }]), 2);
});

test('peso máximo: solo series de trabajo, con respaldo para apps antiguas', () => {
  assert.strictEqual(topWorkingWeight([
    { weightKg: 100, reps: 1, type: 'warmup' },
    { weightKg: 80, reps: 5, type: 'normal' },
    { weightKg: 90, reps: 3, type: 'drop' },
  ]), 80);
  // Solo drop sets: se usa el drop (no hay otra cosa), nunca el calentamiento.
  assert.strictEqual(topWorkingWeight([
    { weightKg: 100, reps: 1, type: 'warmup' },
    { weightKg: 50, reps: 5, type: 'drop' },
  ]), 50);
  assert.strictEqual(topWorkingWeight([]), 0);
});
