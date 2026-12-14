const test = require('node:test');
const assert = require('node:assert/strict');
const { parseTime, fmtTime, parseResultsText, rankResults } = require('../utils/eventResults');

test('resultados: tiempos en varios formatos', () => {
  assert.equal(parseTime('45:12'), 2712);
  assert.equal(parseTime('1:02:03'), 3723);
  assert.equal(parseTime('0:45:12.6'), 2713);
  assert.equal(parseTime('105:00'), 6300); // mm:ss con más de 99 min no; 105 min sí
  assert.equal(parseTime('1h02m03s'), 3723);
  assert.equal(parseTime("45'12\""), 2712);
  assert.equal(parseTime('45:75'), null);
  assert.equal(parseTime('1:75:00'), null);
  assert.equal(parseTime('hola'), null);
  assert.equal(parseTime(''), null);
  assert.equal(fmtTime(2712), '45:12');
  assert.equal(fmtTime(3723), '1:02:03');
});

test('resultados: texto pegado con dorsal y tiempo en cualquier orden', () => {
  const { rows, skipped } = parseResultsText([
    'Dorsal\tTiempo',
    '1001\t0:41:30',
    '1002 ; 45:12',
    '45:50 1003',
    '1004 DNF',
    '1005 no largó',
    '#1006, Juan Pérez, 52:10',
    '1002 44:59',
    'Juan sin dorsal 50:00',
    '1007',
  ].join('\n'));
  assert.deepEqual(rows.map((r) => [r.bib, r.timeSec, r.status]), [
    [1001, 2490, 'finished'], [1003, 2750, 'finished'], [1004, null, 'dnf'], [1005, null, 'dns'], [1006, 3130, 'finished'], [1002, 2699, 'finished'],
  ]);
  assert.deepEqual(skipped.map((s) => s.reason), ['repetido: vale la última línea', 'sin dorsal', 'sin tiempo']);
});

test('resultados: clasificación por categoría, género, empates y ritmo', () => {
  const ev = { categories: [{ _id: 'k10', name: '10K', distanceKm: 10 }, { _id: 'k5', name: '5K', distanceKm: 5 }] };
  const reg = (bib, cat, g, status, timeSec) => ({ _id: `r${bib}`, code: `C${bib}`, bib, category: cat, data: { fullName: `Corredor ${bib}`, gender: g }, result: status ? { status, timeSec } : null });
  const out = rankResults(ev, [
    reg(1, 'k10', 'F', 'finished', 2700),
    reg(2, 'k10', 'M', 'finished', 2400),
    reg(3, 'k10', 'M', 'finished', 2700),
    reg(4, 'k10', 'F', 'dnf', null),
    reg(5, 'k10', 'F', 'finished', 3000),
    reg(6, 'k5', 'M', null, null), // sin resultado: no sale
    reg(7, 'k5', 'F', 'finished', 1500),
  ]);
  const k10 = out[0];
  assert.equal(k10.finished, 4);
  assert.deepEqual(k10.rows.map((r) => [r.bib, r.position, r.genderPosition]), [[2, 1, 1], [1, 2, 1], [3, 2, 2], [5, 4, 2], [4, undefined, undefined]]);
  assert.equal(k10.rows[1].gap, 300);
  assert.equal(k10.rows[0].pace, 4);
  assert.equal(k10.rows[4].statusLabel, 'No terminó');
  assert.equal(k10.rows[0]._id, undefined); // sin datos privados por defecto
  assert.deepEqual(out[1].rows.map((r) => r.bib), [7]);
  assert.equal(out[1].rows[0].time, '25:00');
});
