const test = require('node:test');
const assert = require('node:assert/strict');
const e = require('../utils/eventRegistration');

const EVENT_DATE = new Date('2027-03-14T12:00:00Z');
const event = {
  date: EVENT_DATE,
  status: 'published',
  askShirtSize: true,
  shirtSizes: ['S', 'M', 'L'],
  categories: [
    { _id: 'c5', name: '5K', price: 0, capacity: 0, minAge: 0 },
    { _id: 'c10', name: '10K', price: 50, capacity: 2, minAge: 16 },
  ],
  customFields: [
    { key: 'club', label: 'Club', type: 'text', required: false, options: [] },
    { key: 'dist', label: 'Distrito', type: 'select', required: true, options: ['Miraflores', 'Surco'] },
  ],
};
const ok = {
  categoryId: 'c10', fullName: 'Ana  Flores Quispe', docType: 'DNI', docNumber: '4512-3456',
  email: 'Ana@Correo.pe', phone: '987 654 321', birthDate: '1995-06-01', gender: 'F',
  emergencyName: 'Luis Flores', emergencyPhone: '912345678', shirtSize: 'M',
  answers: { dist: 'Surco' }, acceptWaiver: true, acceptPrivacy: true,
};

test('normalizeEventInput: categorías, pago y preguntas', () => {
  const r = e.normalizeEventInput({
    title: '10K Kennedy', date: '2027-03-14T12:00:00Z',
    categories: [{ name: '5K', price: '0' }, { name: '10K', price: '49.999', capacity: '300', bibStart: '1001', distanceKm: 10 }],
    payment: { methods: ['yape', 'bitcoin', 'plin'], phone: '987-654-321 abc', holderName: 'Club Kennedy' },
    customFields: [{ label: '¿Cuál es tu club?' }, { label: 'Distrito', type: 'select', options: ['A', 'B', 'A'] }],
  });
  assert.equal(r.categories[1].price, 50);
  assert.equal(r.categories[1].capacity, 300);
  assert.equal(r.categories[1].bibStart, 1001);
  assert.equal(r.categories[0].bibStart, null);
  assert.deepEqual(r.payment.methods, ['yape', 'plin']);
  assert.equal(r.payment.phone, '987654321 ');
  assert.equal(r.customFields[0].key, 'cual_es_tu_club');
  assert.deepEqual(r.customFields[1].options, ['A', 'B']);
  assert.equal(r.waiver, e.DEFAULT_WAIVER);
});

test('normalizeEventInput: errores claros', () => {
  assert.throws(() => e.normalizeEventInput({ title: 'X', date: '2027-01-01', categories: [{ name: '5K' }] }), /al menos 3/);
  assert.throws(() => e.normalizeEventInput({ title: 'Carrera', date: '2027-01-01', categories: [] }), /al menos una categoría/);
  assert.throws(() => e.normalizeEventInput({ title: 'Carrera', date: '2027-01-01', categories: [{ name: '5K' }, { name: '5k' }] }), /repetida/);
  assert.throws(() => e.normalizeEventInput({ title: 'Carrera', date: 'x', categories: [{ name: '5K' }] }), /Fecha/);
  assert.throws(() => e.normalizeEventInput({ title: 'Carrera', date: '2027-01-01', categories: [{ name: '5K' }], customFields: [{ label: 'Talla', type: 'select', options: ['S'] }] }), /2 opciones/);
  // Parcial: solo lo que viene.
  assert.deepEqual(e.normalizeEventInput({ status: 'published' }, { partial: true }), { status: 'published' });
});

test('registrationBlocker', () => {
  const now = new Date('2027-03-01T00:00:00Z');
  assert.equal(e.registrationBlocker(event, now), null);
  assert.match(e.registrationBlocker({ ...event, status: 'draft' }, now), /aún no/);
  assert.match(e.registrationBlocker({ ...event, status: 'cancelled' }, now), /cancelado/);
  assert.match(e.registrationBlocker({ ...event, registrationClosesAt: new Date('2027-02-28T00:00:00Z') }, now), /cerradas/);
  assert.match(e.registrationBlocker(event, new Date('2027-03-15T00:00:00Z')), /cerradas/);
});

test('validateRegistration limpia los datos', () => {
  const { category, data } = e.validateRegistration(event, ok);
  assert.equal(category.name, '10K');
  assert.equal(data.fullName, 'Ana Flores Quispe');
  assert.equal(data.docNumber, '45123456');
  assert.equal(data.email, 'ana@correo.pe');
  assert.equal(data.phone, '987654321');
  assert.deepEqual(data.answers, { club: null, dist: 'Surco' });
  assert.equal(e.initialStatus(category), 'pending_payment');
  assert.equal(e.initialStatus(event.categories[0]), 'confirmed');
});

test('validateRegistration: cada error con un mensaje para la persona', () => {
  const bad = (patch, re) => assert.throws(() => e.validateRegistration(event, { ...ok, ...patch }), re);
  bad({ categoryId: 'x' }, /Elige una categoría/);
  bad({ fullName: 'Ana' }, /nombre y apellido/);
  bad({ docNumber: '1234567' }, /8 dígitos/);
  bad({ docType: 'CE', docNumber: '12345' }, /extranjería/);
  bad({ email: 'ana@' }, /Correo/);
  bad({ phone: '12345' }, /Celular inválido/);
  bad({ birthDate: '2015-01-01' }, /desde los 16 años/);
  bad({ gender: '' }, /sexo/);
  bad({ emergencyPhone: '987654321' }, /otra persona/);
  bad({ shirtSize: 'XXL' }, /talla/);
  bad({ answers: {} }, /Distrito/);
  bad({ answers: { dist: 'Lima' } }, /Elige una opción/);
  bad({ acceptWaiver: false }, /deslinde/);
  bad({ acceptPrivacy: undefined }, /datos/);
  // Sin cupo.
  assert.throws(() => e.validateRegistration(event, ok, { c10: 2 }), /ya no tiene cupos/);
  assert.equal(e.spotsLeft(event.categories[1], { c10: 1 }), 1);
  assert.equal(e.spotsLeft(event.categories[0], { c5: 999 }), null);
});

test('ageOn cuenta el cumpleaños', () => {
  assert.equal(e.ageOn(new Date('2011-03-14'), EVENT_DATE), 16);
  assert.equal(e.ageOn(new Date('2011-03-15'), EVENT_DATE), 15);
});

test('assignBibs: rangos por categoría, sin repetir y en orden de confirmación', () => {
  const cats = [{ _id: 'a', bibStart: null }, { _id: 'b', bibStart: 1001 }, { _id: 'c', bibStart: null }];
  const regs = [
    { _id: 1, category: 'a', status: 'confirmed', confirmedAt: '2027-01-02' },
    { _id: 2, category: 'a', status: 'confirmed', bib: 1, confirmedAt: '2027-01-01' },
    { _id: 3, category: 'a', status: 'pending_payment' },
    { _id: 4, category: 'b', status: 'confirmed', confirmedAt: '2027-01-05' },
    { _id: 5, category: 'b', status: 'confirmed', confirmedAt: '2027-01-03' },
    { _id: 6, category: 'c', status: 'confirmed', confirmedAt: '2027-01-01' },
  ];
  const r = Object.fromEntries(e.assignBibs(cats, regs).map((x) => [x.id, x.bib]));
  assert.deepEqual(r, { 1: 2, 5: 1001, 4: 1002, 6: 1003 });
});

test('registrationsCsv: BOM, encabezados, comillas y celdas "fórmula" neutralizadas', () => {
  const csv = e.registrationsCsv(event, [{
    code: 'K7F3Q9XZ', status: 'confirmed', category: 'c10', bib: 1001, amount: 50,
    payment: { method: 'yape', operationCode: '=HYPERLINK("x")' }, createdAt: new Date('2027-01-05T15:30:00Z'),
    data: { ...ok, fullName: 'Ana "La Rápida" Flores', docNumber: '45123456', birthDate: new Date('1995-06-01'), answers: { club: 'Kennedy, Runners', dist: 'Surco' } },
  }]);
  assert.ok(csv.startsWith('﻿Código,Estado,Categoría,Dorsal,Nombre'));
  assert.match(csv, /Talla/);
  assert.match(csv, /"Ana ""La Rápida"" Flores"/);
  assert.match(csv, /"Kennedy, Runners"/);
  assert.match(csv, /"'=HYPERLINK\(""x""\)"/);
  assert.match(csv, /Confirmada,10K,1001/);
  assert.match(csv, /50\.00,yape/);
});

test('eventStats', () => {
  const s = e.eventStats(event, [
    { category: 'c10', status: 'confirmed', amount: 50, checkedInAt: new Date() },
    { category: 'c10', status: 'payment_review', amount: 50 },
    { category: 'c5', status: 'confirmed', amount: 0 },
    { category: 'c10', status: 'rejected', amount: 50 },
  ]);
  assert.equal(s.total, 3);
  assert.equal(s.collected, 50);
  assert.equal(s.pending, 50);
  assert.equal(s.checkedIn, 1);
  assert.deepEqual(s.byCategory.c10, { active: 2, confirmed: 1 });
  assert.equal(s.byStatus.rejected, 1);
});

test('randomCode no usa caracteres ambiguos', () => {
  const c = e.randomCode(200);
  assert.equal(c.length, 200);
  assert.doesNotMatch(c, /[01ILO]/);
});
