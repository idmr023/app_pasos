const test = require('node:test');
const assert = require('node:assert/strict');
const { registrationEmail } = require('../utils/eventEmails');
const { sendEmail, isEmailEnabled, buildRequest } = require('../services/mailer');

const event = {
  title: 'Aniversario <Kennedy> 10K',
  date: new Date('2027-03-14T12:00:00Z'),
  place: 'Parque Kennedy',
  categories: [{ _id: 'c10', name: '10K', distanceKm: 10 }],
  payment: { methods: ['yape', 'plin'], phone: '987654321', holderName: 'Club K', instructions: 'Pon tu DNI en el mensaje' },
};
const reg = { code: 'AB12CD34', category: 'c10', status: 'pending_payment', amount: 35, bib: null, note: '', data: { fullName: 'María Huamán', email: 'maria@example.com' } };
const url = 'https://pasos.pe/e/abc123/r/AB12CD34';

test('correo: inscrita con pago pendiente lleva monto, Yape y enlace', () => {
  const m = registrationEmail('registered', { reg, event, url });
  assert.equal(m.subject, 'Recibimos tu inscripción · Aniversario <Kennedy> 10K');
  assert.ok(m.text.startsWith('Hola María,'));
  assert.ok(m.text.includes('S/ 35.00 por Yape / Plin al 987654321 (Club K)'));
  assert.ok(m.text.includes('Pon tu DNI en el mensaje'));
  assert.ok(m.text.includes(url));
  assert.ok(m.html.includes('Aniversario &lt;Kennedy&gt; 10K')); // escapado
  assert.ok(!m.html.includes('<Kennedy>'));
  assert.ok(m.text.includes('Categoría: 10K (10 km)'));
});

test('correo: confirmado con dorsal, rechazado con motivo, sin pago si es gratis', () => {
  const c = registrationEmail('confirmed', { reg: { ...reg, status: 'confirmed', bib: 1001 }, event, url });
  assert.ok(c.text.includes('Dorsal: 1001'));
  assert.ok(c.text.includes('recoger tu kit'));
  assert.ok(!c.text.includes('S/ 35.00'));
  const r = registrationEmail('rejected', { reg: { ...reg, status: 'rejected', note: 'El monto no coincide' }, event, url });
  assert.ok(r.text.includes('Motivo: El monto no coincide'));
  assert.ok(r.text.includes('S/ 35.00'));
  const free = registrationEmail('registered', { reg: { ...reg, amount: 0 }, event, url });
  assert.ok(!free.text.includes('paga'));
  assert.throws(() => registrationEmail('otro', { reg, event, url }));
});

test('mailer: apagado sin clave; Brevo y Resend arman su petición', async () => {
  assert.equal(isEmailEnabled({}), false);
  assert.deepEqual(await sendEmail({ to: 'a@b.pe', subject: 'x', html: '', text: '' }, { env: {} }), { sent: false, reason: 'disabled' });
  const env = { BREVO_API_KEY: 'k', EMAIL_FROM: 'hola@pasos.pe' };
  assert.equal(isEmailEnabled(env), true);
  const b = buildRequest({ to: 'a@b.pe', subject: 'S', html: '<p>h</p>', text: 't' }, { provider: 'brevo', key: 'k', from: 'hola@pasos.pe', fromName: 'HybridPace' });
  assert.equal(b.url, 'https://api.brevo.com/v3/smtp/email');
  assert.equal(b.headers['api-key'], 'k');
  assert.deepEqual(b.body.to, [{ email: 'a@b.pe' }]);
  const r = buildRequest({ to: 'a@b.pe', subject: 'S', html: '', text: '' }, { provider: 'resend', key: 'k', from: 'hola@pasos.pe', fromName: 'HybridPace' });
  assert.equal(r.headers.authorization, 'Bearer k');
  assert.equal(r.body.from, 'HybridPace <hola@pasos.pe>');
  // Envío con fetch simulado: ok, error HTTP y dirección inválida.
  let seen = null;
  const ok = await sendEmail({ to: 'a@b.pe', subject: 'S', html: 'h', text: 't' }, { env, fetchImpl: async (u, o) => { seen = { u, o }; return { ok: true, status: 201 }; } });
  assert.deepEqual(ok, { sent: true });
  assert.equal(JSON.parse(seen.o.body).sender.email, 'hola@pasos.pe');
  const warn = console.warn; console.warn = () => {};
  const bad = await sendEmail({ to: 'a@b.pe', subject: 'S' }, { env, fetchImpl: async () => ({ ok: false, status: 401 }) });
  const down = await sendEmail({ to: 'a@b.pe', subject: 'S' }, { env, fetchImpl: async () => { throw new Error('x'); } });
  console.warn = warn;
  assert.deepEqual(bad, { sent: false, reason: 'http-401' });
  assert.deepEqual(down, { sent: false, reason: 'network' });
  assert.deepEqual(await sendEmail({ to: 'no-es-correo', subject: 'S' }, { env, fetchImpl: async () => ({ ok: true }) }), { sent: false, reason: 'bad-address' });
});
