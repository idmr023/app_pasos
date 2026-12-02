const test = require('node:test');
const assert = require('node:assert/strict');
const { TRASH_DAYS, purgeDateFor, daysLeft, purgeCutoff } = require('../utils/trackingTrash');

const DAY = 24 * 60 * 60 * 1000;

test('papelera: 15 días de retención', () => {
  assert.equal(TRASH_DAYS, 15);
  const deletedAt = new Date('2026-12-01T10:00:00Z');
  assert.equal(purgeDateFor(deletedAt).toISOString(), '2026-12-16T10:00:00.000Z');
});

test('papelera: días restantes redondean hacia arriba y nunca son negativos', () => {
  const now = new Date('2026-12-10T00:00:00Z');
  assert.equal(daysLeft(now, now), 15);
  assert.equal(daysLeft(new Date(now.getTime() - 1), now), 15);       // recién eliminada
  assert.equal(daysLeft(new Date(now.getTime() - 14.5 * DAY), now), 1); // medio día
  assert.equal(daysLeft(new Date(now.getTime() - 20 * DAY), now), 0);   // vencida
});

test('papelera: el corte de purga es ahora − 15 días', () => {
  const now = new Date('2026-12-16T10:00:00Z');
  assert.equal(purgeCutoff(now).toISOString(), '2026-12-01T10:00:00.000Z');
});
