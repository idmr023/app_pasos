const test = require('node:test');
const assert = require('node:assert');
const { parsePlanTable, buildImportedPlan, mergeGymDays } = require('../services/planImport');

test('la hoja guarda los días de gimnasio en vez de descartarlos', () => {
  const text = [
    'lun\t03/03/2027\tRodaje\t8',
    'mar\t04/03/2027\tGimnasio pierna',
    'jue\t06/03/2027\tSeries\t10',
    'sáb\t08/03/2027\tDescanso',
  ].join('\n');
  const { sessions, gymDays } = parsePlanTable(text, { defaultYear: 2027 });
  assert.equal(sessions.length, 2);
  assert.equal(gymDays.length, 1);
  assert.equal(gymDays[0].date, '2027-03-04');
  const plan = buildImportedPlan(sessions, { gymDays });
  assert.deepStrictEqual(plan.gymDays.map((g) => g.date), ['2027-03-04']);
});

test('dos rutinas el mismo día se juntan', () => {
  assert.deepStrictEqual(
    mergeGymDays([{ date: '2027-03-04', routine: 'Pierna' }, { date: '2027-03-04', routine: 'Core' }, { date: 'x', routine: 'Mal' }]),
    [{ date: '2027-03-04', routine: 'Pierna + Core' }]
  );
});
