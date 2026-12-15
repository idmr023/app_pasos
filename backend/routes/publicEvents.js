const express = require('express');
const rateLimit = require('express-rate-limit');
const QRCode = require('qrcode');
const ClubEvent = require('../models/ClubEvent');
const EventRegistration = require('../models/EventRegistration');
const { PAYMENT_METHODS } = require('../utils/eventRegistration');
const { rankResults } = require('../utils/eventResults');
const { eventLiveSnapshot } = require('../services/eventLive');
const {
  countsByCategory, publicEventView, ownRegistrationView, createRegistration, saveProof, notifyRegistration,
} = require('../services/clubEvents');

// Inscripción pública a eventos de clubes, sin cuenta ni app: la usa la página
// /e/:slug (public/event.html). Para consultar o pagar una inscripción se
// pide el código + el número de documento (nadie puede ver datos ajenos solo
// con el código). Ver docs/PANEL.md (fase 2).

const router = express.Router();

const registerLimiter = rateLimit({
  windowMs: 60 * 60 * 1000,
  max: 15,
  standardHeaders: true,
  legacyHeaders: false,
  message: { error: 'Demasiadas inscripciones desde esta conexión. Intenta en una hora.' },
});
const lookupLimiter = rateLimit({
  windowMs: 15 * 60 * 1000,
  max: 60,
  standardHeaders: true,
  legacyHeaders: false,
  message: { error: 'Demasiadas consultas. Intenta en unos minutos.' },
});

// El mapa en vivo consulta cada 15 s: límite propio, más amplio.
const liveLimiter = rateLimit({
  windowMs: 15 * 60 * 1000,
  max: 400,
  standardHeaders: true,
  legacyHeaders: false,
  message: { error: 'Demasiadas consultas. Intenta en unos minutos.' },
});

function fail(res, error) {
  res.status(error.status || 500).json({ error: error.message });
}

const normDoc = (v) => String(v || '').toUpperCase().replace(/[\s.-]/g, '');

async function loadPublicEvent(req, res) {
  const slug = String(req.params.slug || '').toLowerCase();
  const ev = /^[a-z0-9]{6,12}$/.test(slug) ? await ClubEvent.findOne({ slug, status: { $ne: 'draft' } }) : null;
  if (!ev) { res.status(404).json({ error: 'Evento no encontrado' }); return null; }
  return ev;
}

/** Inscripción por código, solo si el documento coincide. */
async function loadOwnRegistration(req, res) {
  const code = String(req.params.code || '').toUpperCase();
  const reg = /^[A-Z0-9]{8}$/.test(code) ? await EventRegistration.findOne({ code }) : null;
  if (!reg || normDoc(req.query.doc ?? req.body?.doc) !== reg.data.docNumber) {
    res.status(404).json({ error: 'No encontramos una inscripción con ese código y documento' });
    return null;
  }
  const ev = await ClubEvent.findById(reg.event);
  if (!ev) { res.status(404).json({ error: 'Evento no encontrado' }); return null; }
  return { reg, ev };
}

// GET /api/public/events/:slug
router.get('/events/:slug', lookupLimiter, async (req, res) => {
  try {
    const ev = await loadPublicEvent(req, res);
    if (!ev) return;
    res.json({ success: true, event: publicEventView(ev, await countsByCategory(ev._id), req) });
  } catch (error) {
    fail(res, error);
  }
});

// POST /api/public/events/:slug/register → { code, status, amount }
router.post('/events/:slug/register', registerLimiter, async (req, res) => {
  try {
    const ev = await loadPublicEvent(req, res);
    if (!ev) return;
    const reg = await createRegistration(ev, req.body || {});
    notifyRegistration(reg.status === 'confirmed' ? 'confirmed' : 'registered', reg, ev, req);
    res.status(201).json({ success: true, registration: ownRegistrationView(reg, ev) });
  } catch (error) {
    fail(res, error);
  }
});

// GET /api/public/registrations/:code?doc=45123456
router.get('/registrations/:code', lookupLimiter, async (req, res) => {
  try {
    const r = await loadOwnRegistration(req, res);
    if (!r) return;
    res.json({ success: true, registration: ownRegistrationView(r.reg, r.ev) });
  } catch (error) {
    fail(res, error);
  }
});

// POST /api/public/registrations/:code/payment { doc, method, operationCode, proof?: "data:image/jpeg;base64,…" }
router.post('/registrations/:code/payment', lookupLimiter, async (req, res) => {
  try {
    const r = await loadOwnRegistration(req, res);
    if (!r) return;
    const { reg } = r;
    if (!['pending_payment', 'payment_review', 'rejected'].includes(reg.status)) {
      return res.status(400).json({ error: reg.status === 'confirmed' ? 'Tu inscripción ya está confirmada' : 'Esta inscripción fue cancelada' });
    }
    const method = String(req.body?.method || '');
    if (!PAYMENT_METHODS.includes(method)) return res.status(400).json({ error: 'Elige cómo pagaste' });
    const operationCode = String(req.body?.operationCode || '').trim().slice(0, 40);
    if (!operationCode && !req.body?.proof) {
      return res.status(400).json({ error: 'Escribe el número de operación o sube la foto del comprobante' });
    }
    if (req.body?.proof) await saveProof(reg._id, req.body.proof);
    reg.payment.method = method;
    reg.payment.operationCode = operationCode;
    reg.payment.hasProof = reg.payment.hasProof || Boolean(req.body?.proof);
    reg.payment.submittedAt = new Date();
    reg.status = 'payment_review';
    reg.note = '';
    const firstProof = reg.isModified('status'); // reenviar en revisión no manda otro correo
    await reg.save();
    if (firstProof) notifyRegistration('payment_received', reg, r.ev, req);
    res.json({ success: true, registration: ownRegistrationView(reg, r.ev) });
  } catch (error) {
    fail(res, error);
  }
});

// GET /api/public/events/:slug/results → clasificación (si el organizador la publicó).
// Solo nombre, dorsal, categoría y tiempo: nada del formulario.
router.get('/events/:slug/results', lookupLimiter, async (req, res) => {
  try {
    const ev = await loadPublicEvent(req, res);
    if (!ev) return;
    if (!ev.resultsPublishedAt) return res.status(404).json({ error: 'Los resultados aún no están publicados' });
    const regs = await EventRegistration.find({ event: ev._id, status: 'confirmed', 'result.status': { $ne: null } })
      .select('category bib data.fullName data.gender result').lean();
    res.json({ success: true, title: ev.title, date: ev.date, publishedAt: ev.resultsPublishedAt, categories: rankResults(ev, regs) });
  } catch (error) {
    fail(res, error);
  }
});

// GET /api/public/events/:slug/live?since=ISO&known=CODE1,CODE2
//   → mapa en vivo del evento (como el del club: incremental con since/known).
router.get('/events/:slug/live', liveLimiter, async (req, res) => {
  try {
    const ev = await loadPublicEvent(req, res);
    if (!ev) return;
    if (!ev.live?.enabled) return res.status(404).json({ error: 'Este evento no tiene seguimiento en vivo' });
    const now = new Date();
    const sinceRaw = req.query.since ? new Date(String(req.query.since)) : null;
    const since = sinceRaw && !Number.isNaN(sinceRaw.getTime()) && now - sinceRaw < 60 * 60000 ? sinceRaw : null;
    const known = new Set(String(req.query.known || '').toUpperCase().split(',').filter(Boolean).slice(0, 400));
    res.json({ success: true, ...(await eventLiveSnapshot(ev, { since, known, now })) });
  } catch (error) {
    fail(res, error);
  }
});

// GET /api/public/registrations/:code/qr.svg?doc= → QR con el código (check-in)
router.get('/registrations/:code/qr.svg', lookupLimiter, async (req, res) => {
  try {
    const r = await loadOwnRegistration(req, res);
    if (!r) return;
    const svg = await QRCode.toString(r.reg.code, { type: 'svg', margin: 1, errorCorrectionLevel: 'M', color: { dark: '#0B0B0C', light: '#FFFFFF' } });
    res.type('image/svg+xml').set('Cache-Control', 'private, max-age=86400').send(svg);
  } catch (error) {
    fail(res, error);
  }
});

module.exports = router;
