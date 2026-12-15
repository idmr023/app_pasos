// Eventos con inscripción: consultas a la base de datos y vistas para la app
// y la página pública. Lógica pura en utils/eventRegistration.js.

const mongoose = require('mongoose');
const EventRegistration = require('../models/EventRegistration');
const { fmtTime } = require('../utils/eventResults');
const PaymentProof = require('../models/PaymentProof');
const { sendEmail } = require('./mailer');
const { registrationEmail } = require('../utils/eventEmails');
const {
  ACTIVE_REG_STATUSES, PRIVACY_TEXT, STATUS_LABELS, randomCode, registrationBlocker, spotsLeft,
  validateRegistration, initialStatus,
} = require('../utils/eventRegistration');

const MAX_PROOF_BYTES = 1.5 * 1024 * 1024;

/** { [categoryId]: inscripciones activas } */
async function countsByCategory(eventId) {
  const rows = await EventRegistration.aggregate([
    { $match: { event: new mongoose.Types.ObjectId(String(eventId)), status: { $in: ACTIVE_REG_STATUSES } } },
    { $group: { _id: '$category', n: { $sum: 1 } } },
  ]);
  return Object.fromEntries(rows.map((r) => [String(r._id), r.n]));
}

function baseUrl(req) {
  const fixed = String(process.env.PUBLIC_BASE_URL || '').replace(/\/+$/, '');
  return fixed || `${req.protocol}://${req.get('host')}`;
}

function publicUrl(req, event) {
  return `${baseUrl(req)}/e/${event.slug}`;
}

/** Lo que ve cualquiera (página pública y corredores en la app). */
function publicEventView(event, counts, req) {
  return {
    _id: event._id,
    slug: event.slug,
    url: req ? publicUrl(req, event) : undefined,
    title: event.title,
    description: event.description,
    date: event.date,
    place: event.place,
    location: event.location?.lat != null ? { lat: event.location.lat, lng: event.location.lng } : null,
    registrationClosesAt: event.registrationClosesAt || event.date,
    status: event.status,
    blocker: registrationBlocker(event),
    categories: (event.categories || []).map((c) => ({
      _id: c._id, name: c.name, distanceKm: c.distanceKm, price: c.price, minAge: c.minAge,
      capacity: c.capacity, bibStart: c.bibStart, spotsLeft: spotsLeft(c, counts),
    })),
    payment: event.payment,
    askShirtSize: event.askShirtSize,
    shirtSizes: event.shirtSizes,
    customFields: event.customFields,
    waiver: event.waiver,
    privacy: PRIVACY_TEXT,
    hasResults: Boolean(event.resultsPublishedAt),
    live: event.live?.enabled ? { enabled: true, startedAt: event.live.startedAt || null, url: req ? `${publicUrl(req, event)}/vivo` : undefined } : null,
  };
}

/** Inscripción para el organizador (lista y detalle). */
function registrationView(r, event) {
  const cat = (event.categories || []).find((c) => String(c._id) === String(r.category));
  return {
    _id: r._id,
    code: r.code,
    status: r.status,
    statusLabel: STATUS_LABELS[r.status],
    category: r.category,
    categoryName: cat?.name || '',
    amount: r.amount,
    bib: r.bib,
    data: r.data,
    payment: r.payment,
    note: r.note,
    createdAt: r.createdAt,
    confirmedAt: r.confirmedAt,
    checkedInAt: r.checkedInAt,
    result: r.result?.status ? { status: r.result.status, timeSec: r.result.timeSec, time: fmtTime(r.result.timeSec) } : null,
  };
}

/** Lo que ve la persona inscrita con su código + documento. */
function ownRegistrationView(r, event) {
  const cat = (event.categories || []).find((c) => String(c._id) === String(r.category));
  return {
    code: r.code,
    status: r.status,
    statusLabel: STATUS_LABELS[r.status],
    fullName: r.data.fullName,
    categoryName: cat?.name || '',
    amount: r.amount,
    bib: r.bib,
    note: r.status === 'rejected' ? r.note : '',
    payment: { method: r.payment?.method, operationCode: r.payment?.operationCode, hasProof: r.payment?.hasProof, submittedAt: r.payment?.submittedAt },
    checkedInAt: r.checkedInAt,
    result: event.resultsPublishedAt && r.result?.status ? { status: r.result.status, time: fmtTime(r.result.timeSec) } : null,
    event: { title: event.title, date: event.date, place: event.place, slug: event.slug, payment: event.payment },
  };
}

/** Crea la inscripción (valida, respeta cupos y un documento por evento). */
async function createRegistration(event, body, userId = null) {
  const blocker = registrationBlocker(event);
  if (blocker) throw Object.assign(new Error(blocker), { status: 400 });
  const counts = await countsByCategory(event._id);
  const { category, data } = validateRegistration(event, body, counts);
  const status = initialStatus(category);
  for (let attempt = 0; attempt < 5; attempt++) {
    try {
      return await EventRegistration.create({
        event: event._id,
        category: category._id,
        user: userId,
        code: randomCode(8),
        status,
        amount: category.price,
        data,
        consentAt: new Date(),
        confirmedAt: status === 'confirmed' ? new Date() : undefined,
      });
    } catch (e) {
      if (e?.code !== 11000) throw e;
      if (e.keyPattern?.['data.docNumber']) {
        throw Object.assign(new Error('Ya hay una inscripción con ese documento. Consulta su estado con tu código.'), { status: 409 });
      }
      // Código repetido (muy raro): se intenta con otro.
    }
  }
  throw new Error('No se pudo generar el código de inscripción');
}

/** "data:image/jpeg;base64,…" → { contentType, data } validado. */
function decodeProof(dataUrl) {
  const m = /^data:(image\/(?:jpeg|png|webp));base64,([A-Za-z0-9+/=]+)$/.exec(String(dataUrl || ''));
  if (!m) throw Object.assign(new Error('El comprobante debe ser una imagen (JPG o PNG)'), { status: 400 });
  const data = Buffer.from(m[2], 'base64');
  if (data.length > MAX_PROOF_BYTES) throw Object.assign(new Error('La imagen pesa más de 1,5 MB'), { status: 400 });
  return { contentType: m[1], data };
}

async function saveProof(registrationId, dataUrl) {
  const proof = decodeProof(dataUrl);
  await PaymentProof.findOneAndUpdate({ registration: registrationId }, proof, { upsert: true });
}

/**
 * Correo a la persona inscrita (si hay proveedor configurado). No espera ni
 * falla: la respuesta al usuario no depende del correo.
 */
function notifyRegistration(kind, reg, event, req) {
  const to = reg?.data?.email;
  if (!to) return;
  let msg;
  try {
    msg = registrationEmail(kind, { reg, event, url: `${publicUrl(req, event)}/r/${reg.code}` });
  } catch (e) {
    return;
  }
  sendEmail({ to, ...msg }).catch(() => {});
}

module.exports = {
  notifyRegistration, countsByCategory, publicUrl, publicEventView, registrationView, ownRegistrationView,
  createRegistration, decodeProof, saveProof,
};
