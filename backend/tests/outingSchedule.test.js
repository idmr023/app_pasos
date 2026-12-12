const test = require('node:test');
const assert = require('node:assert/strict');
const s = require('../utils/outingSchedule');

// Martes 15 dic 2026, 00:00 hora de Lima (UTC-5) = 05:00 UTC.
const TUE = new Date('2026-12-15T05:00:00Z');
const DAY = 86400000;

test('normalizeRecurrence limpia días y hora', () => {
  const r = s.normalizeRecurrence({ weekdays: [4, 2, 2, 9, 'x'], time: '6:05' });
  assert.deepEqual(r.weekdays, [2, 4]);
  assert.equal(r.time, '06:05');
  assert.equal(r.tzOffsetMin, -300);
  assert.throws(() => s.normalizeRecurrence({ weekdays: [], time: '06:00' }), /al menos un día/);
  assert.throws(() => s.normalizeRecurrence({ weekdays: [1], time: '25:00' }), /Hora inválida/);
});

test('occurrences: martes y jueves 6:00 en Lima', () => {
  const dates = s.occurrences({ weekdays: [2, 4], time: '06:00', tzOffsetMin: -300 }, TUE, new Date(TUE.getTime() + 14 * DAY));
  assert.deepEqual(dates.map((d) => d.toISOString()), [
    '2026-12-15T11:00:00.000Z', // mar 15, 6:00 Lima
    '2026-12-17T11:00:00.000Z', // jue 17
    '2026-12-22T11:00:00.000Z',
    '2026-12-24T11:00:00.000Z',
  ]);
});

test('occurrences respeta until, startDate y la hora de inicio de la ventana', () => {
  const series = { weekdays: [2, 4], time: '06:00', tzOffsetMin: -300, until: new Date('2026-12-20T00:00:00Z') };
  const dates = s.occurrences(series, TUE, new Date(TUE.getTime() + 14 * DAY));
  assert.equal(dates.length, 2);
  // Si ya pasaron las 6:00 del martes, la primera es el jueves.
  const later = s.occurrences({ weekdays: [2, 4], time: '06:00' }, new Date('2026-12-15T12:00:00Z'), new Date(TUE.getTime() + 3 * DAY));
  assert.deepEqual(later.map((d) => d.toISOString()), ['2026-12-17T11:00:00.000Z']);
  const notYet = s.occurrences({ weekdays: [2], time: '06:00', startDate: new Date('2026-12-20T00:00:00Z') }, TUE, new Date(TUE.getTime() + 14 * DAY));
  assert.deepEqual(notYet.map((d) => d.toISOString()), ['2026-12-22T11:00:00.000Z']);
});

test('occurrences: salida nocturna cerca de medianoche cae en el día local correcto', () => {
  // Domingo 23:30 Lima = lunes 04:30 UTC.
  const d = s.occurrences({ weekdays: [0], time: '23:30' }, TUE, new Date(TUE.getTime() + 7 * DAY));
  assert.deepEqual(d.map((x) => x.toISOString()), ['2026-12-21T04:30:00.000Z']);
});

test('normalizePaceGroups: máx. 6, sin repetir', () => {
  assert.deepEqual(s.normalizePaceGroups(['5:30', ' 6:00 ', '5:30', '', 'a', 'b', 'c', 'd', 'e']), ['5:30', '6:00', 'a', 'b', 'c', 'd']);
  assert.deepEqual(s.normalizePaceGroups(null), []);
});

test('normalizeRoute: distancia y muestreo', () => {
  const pts = Array.from({ length: 3001 }, (_, i) => [-12.1 + i * 0.00001, -77.03]);
  const r = s.normalizeRoute(pts);
  assert.equal(r.route.length, 1500);
  assert.ok(Math.abs(r.distanceKm - 3.34) < 0.02, `distancia ${r.distanceKm}`);
  assert.deepEqual(s.normalizeRoute([[0, 0]]), { route: [], distanceKm: 0 });
  assert.equal(s.normalizeRoute([{ lat: -12.1, lng: -77 }, { lat: -12.11, lng: -77 }]).route.length, 2);
});

test('applyRsvp: anotarse, grupo, cupo y alternar', () => {
  const o = { capacity: 2, paceGroups: ['5:30', '6:30'], rsvps: [{ user: 'a', paceGroup: null }] };
  let r = s.applyRsvp(o, 'b', { going: true, paceGroup: '5:30' });
  assert.equal(r.going, true);
  assert.equal(r.rsvps[1].paceGroup, '5:30');
  assert.throws(() => s.applyRsvp({ ...o, rsvps: r.rsvps }, 'c', { going: true }), /Cupo lleno/);
  // Cambiar de grupo no cuenta como nuevo cupo.
  r = s.applyRsvp({ ...o, rsvps: r.rsvps }, 'b', { going: true, paceGroup: '6:30' });
  assert.equal(r.rsvps.length, 2);
  assert.equal(r.rsvps[1].paceGroup, '6:30');
  assert.throws(() => s.applyRsvp(o, 'b', { going: true, paceGroup: '4:00' }), /grupo de ritmo/);
  // Sin `going`: alterna (app anterior).
  assert.equal(s.applyRsvp(o, 'a').going, false);
  assert.equal(s.applyRsvp({ ...o, rsvps: [] }, 'a').going, true);
});

test('checkinBlocker: ventana y distancia para el corredor', () => {
  const o = { date: new Date('2026-12-15T11:00:00Z'), location: { lat: -12.1218, lng: -77.0297 } };
  const at = (iso) => new Date(iso);
  const near = { lat: -12.1220, lng: -77.0299 };
  assert.match(s.checkinBlocker(o, at('2026-12-15T09:30:00Z'), { pos: near }), /abre 1 hora antes/);
  assert.equal(s.checkinBlocker(o, at('2026-12-15T10:15:00Z'), { pos: near }), null);
  assert.match(s.checkinBlocker(o, at('2026-12-15T10:15:00Z'), {}), /Activa tu ubicación/);
  assert.match(s.checkinBlocker(o, at('2026-12-15T10:15:00Z'), { pos: { lat: -12.13, lng: -77.03 } }), /lejos/);
  assert.match(s.checkinBlocker(o, at('2026-12-15T14:30:00Z'), { pos: near }), /ya cerró/);
  assert.match(s.checkinBlocker({ ...o, cancelled: true }, at('2026-12-15T11:00:00Z'), { pos: near }), /cancelada/);
  // Sin coordenadas no se exige GPS.
  assert.equal(s.checkinBlocker({ date: o.date }, at('2026-12-15T11:00:00Z')), null);
});

test('checkinBlocker: el organizador pasa lista hasta 7 días después, sin GPS', () => {
  const o = { date: new Date('2026-12-15T11:00:00Z'), location: { lat: -12.1, lng: -77 } };
  assert.equal(s.checkinBlocker(o, new Date('2026-12-20T11:00:00Z'), { asManager: true }), null);
  assert.match(s.checkinBlocker(o, new Date('2026-12-23T11:00:00Z'), { asManager: true }), /ya cerró/);
});

test('attendanceSummary: asistencias, faltas solo si se pasó lista, tasa', () => {
  const now = new Date('2026-12-20T00:00:00Z');
  const members = [{ _id: 'a' }, { _id: 'b' }, { _id: 'c' }];
  const outings = [
    { date: new Date('2026-12-15T11:00:00Z'), rsvps: [{ user: 'a' }, { user: 'b' }], checkins: [{ user: 'a' }] },
    { date: new Date('2026-12-17T11:00:00Z'), rsvps: [{ user: 'a' }, { user: 'c' }], checkins: [{ user: 'a' }, { user: 'c' }] },
    // Nadie pasó lista: no genera faltas.
    { date: new Date('2026-12-19T11:00:00Z'), rsvps: [{ user: 'b' }], checkins: [] },
    { date: new Date('2026-12-18T11:00:00Z'), cancelled: true, rsvps: [{ user: 'b' }], checkins: [] },
    // Futura: no cuenta.
    { date: new Date('2026-12-22T11:00:00Z'), rsvps: [{ user: 'c' }], checkins: [] },
  ];
  const r = s.attendanceSummary(members, outings, now);
  assert.equal(r.outings, 3);
  assert.equal(r.withAttendance, 2);
  const by = Object.fromEntries(r.rows.map((x) => [x.member._id, x]));
  assert.deepEqual([by.a.attended, by.a.noShows, by.a.rate], [2, 0, 100]);
  assert.deepEqual([by.b.attended, by.b.signedUp, by.b.noShows], [0, 2, 1]);
  assert.deepEqual([by.c.attended, by.c.rate], [1, 50]);
  assert.equal(by.a.lastAttended.toISOString(), '2026-12-17T11:00:00.000Z');
  assert.equal(r.rows[0].member._id, 'a');
});
