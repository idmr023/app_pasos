const test = require('node:test');
const assert = require('node:assert/strict');
const { normalizePhone, normalizeContacts, mapsUrl } = require('../utils/safety');
const { clubRanking, progress, causeActive, monthStart } = require('../utils/clubStats');

test('SOS: normaliza teléfonos para wa.me', () => {
  assert.equal(normalizePhone('999 888 777'), '51999888777');
  assert.equal(normalizePhone('+51 999-888-777'), '51999888777');
  assert.equal(normalizePhone('0034 612 345 678'), '34612345678');
  assert.equal(normalizePhone('12345'), '');
});

test('SOS: contactos (máx 3, sin duplicados, error claro)', () => {
  const c = normalizeContacts([{ name: 'Mamá', phone: '999888777' }, { name: 'Mamá 2', phone: '+51999888777' }, { name: '', phone: '' }]);
  assert.deepEqual(c, [{ name: 'Mamá', phone: '51999888777' }]);
  assert.throws(() => normalizeContacts([{ name: 'X', phone: '12' }]), /Teléfono inválido/);
  assert.throws(() => normalizeContacts(['1', '2', '3', '4'].map((n) => ({ name: n, phone: `99988877${n}` }))), /Máximo 3/);
  assert.equal(mapsUrl(-12.1, -77), 'https://maps.google.com/?q=-12.100000,-77.000000');
});

test('clubes: ranking por km y progreso de metas', () => {
  const members = [{ _id: 'a', displayName: 'Ana' }, { _id: 'b', username: 'beto' }, { _id: 'c', displayName: 'Caro' }];
  const r = clubRanking(members, [{ runner: 'b', totalDistance: 5 }, { runner: 'a', totalDistance: 3 }, { runner: 'b', totalDistance: 2 }, { runner: 'x', totalDistance: 50 }]);
  assert.deepEqual(r.map((e) => [e.user.name, e.km, e.rank]), [['beto', 7, 1], ['Ana', 3, 2], ['Caro', 0, 3]]);
  assert.deepEqual(progress(50, 200), { km: 50, goalKm: 200, percent: 25, completed: false });
  assert.equal(progress(250, 200).percent, 100);
});

test('clubes: causa vigente y mes local', () => {
  const now = new Date('2026-12-09T12:00:00Z');
  assert.equal(causeActive({ title: 'Albergue', goalKm: 100, endDate: '2026-12-31' }, now), true);
  assert.equal(causeActive({ title: 'Albergue', goalKm: 100, endDate: '2026-12-01' }, now), false);
  assert.equal(causeActive({ title: '', goalKm: 100 }, now), false);
  // 1 de diciembre 00:00 en Lima = 05:00 UTC
  assert.equal(monthStart(now, -300).toISOString(), '2026-12-01T05:00:00.000Z');
});
