const express = require('express');
const mongoose = require('mongoose');
const auth = require('../middleware/auth');
const Club = require('../models/Club');
const ClubEvent = require('../models/ClubEvent');
const EventRegistration = require('../models/EventRegistration');
const PaymentProof = require('../models/PaymentProof');
const { canManage } = require('../utils/clubRoles');
const {
  ACTIVE_REG_STATUSES, normalizeEventInput, randomCode, assignBibs, registrationsCsv, eventStats,
} = require('../utils/eventRegistration');
const {
  countsByCategory, publicUrl, publicEventView, registrationView, ownRegistrationView, notifyRegistration,
} = require('../services/clubEvents');
const { STATUSES, parseTime, parseResultsText, rankResults, fmtTime } = require('../utils/eventResults');
const { normalizeLiveInput, liveView } = require('../utils/eventLive');
const { recomputeGpsResults } = require('../services/eventLive');
const TrackingSession = require('../models/TrackingSession');

// Eventos del club con inscripción (fase 2 del Panel). Montado en
// /api/clubs/:id. Crear y gestionar: organizadores. Ver: miembros.
// La inscripción es pública (routes/publicEvents.js). Ver docs/PANEL.md.

const router = express.Router({ mergeParams: true });

function fail(res, error) {
  res.status(error.status || 500).json({ error: error.message });
}

async function loadClub(req, res) {
  if (!mongoose.isValidObjectId(req.params.id)) { res.status(404).json({ error: 'Club no encontrado' }); return null; }
  const club = await Club.findOne({ _id: req.params.id, members: req.user._id });
  if (!club) { res.status(404).json({ error: 'Club no encontrado' }); return null; }
  return club;
}

async function loadEvent(req, res, club) {
  if (!mongoose.isValidObjectId(req.params.eid)) { res.status(404).json({ error: 'Evento no encontrado' }); return null; }
  const ev = await ClubEvent.findOne({ _id: req.params.eid, club: club._id });
  if (!ev) { res.status(404).json({ error: 'Evento no encontrado' }); return null; }
  return ev;
}

/** Club + evento + permiso de organizador en una sola llamada. */
async function managed(req, res) {
  const club = await loadClub(req, res);
  if (!club) return null;
  if (!canManage(club, req.user._id)) { res.status(403).json({ error: 'Solo los organizadores gestionan eventos' }); return null; }
  const ev = req.params.eid ? await loadEvent(req, res, club) : null;
  if (req.params.eid && !ev) return null;
  return { club, ev };
}

// GET /api/clubs/:id/events → eventos (los borradores solo para organizadores)
router.get('/events', auth, async (req, res) => {
  try {
    const club = await loadClub(req, res);
    if (!club) return;
    const manager = canManage(club, req.user._id);
    const filter = { club: club._id, ...(manager ? {} : { status: { $ne: 'draft' } }) };
    const events = await ClubEvent.find(filter).sort({ date: -1 }).limit(50).lean();
    const ids = events.map((e) => e._id);
    const totals = await EventRegistration.aggregate([
      { $match: { event: { $in: ids }, status: { $in: ACTIVE_REG_STATUSES } } },
      { $group: { _id: '$event', n: { $sum: 1 }, review: { $sum: { $cond: [{ $eq: ['$status', 'payment_review'] }, 1, 0] } } } },
    ]);
    const byEvent = new Map(totals.map((t) => [String(t._id), t]));
    const mine = await EventRegistration.find({ event: { $in: ids }, user: req.user._id, status: { $in: ACTIVE_REG_STATUSES } })
      .select('event status bib code').lean();
    res.json({
      success: true,
      canManage: manager,
      events: events.map((e) => ({
        _id: e._id, slug: e.slug, url: publicUrl(req, e), title: e.title, date: e.date, place: e.place, status: e.status,
        categories: e.categories.map((c) => ({ _id: c._id, name: c.name, price: c.price, distanceKm: c.distanceKm })),
        registrations: byEvent.get(String(e._id))?.n || 0,
        toReview: manager ? byEvent.get(String(e._id))?.review || 0 : undefined,
        mine: mine.filter((m) => String(m.event) === String(e._id)).map((m) => ({ code: m.code, status: m.status, bib: m.bib }))[0] || null,
      })),
    });
  } catch (error) {
    fail(res, error);
  }
});

// POST /api/clubs/:id/events (organizadores) → crea en borrador (o `status: 'published'`)
router.post('/events', auth, async (req, res) => {
  try {
    const m = await managed(req, res);
    if (!m) return;
    const fields = normalizeEventInput(req.body || {});
    if (fields.date < new Date(Date.now() - 24 * 3600000)) return res.status(400).json({ error: 'La fecha del evento ya pasó' });
    if ((await ClubEvent.countDocuments({ club: m.club._id, status: { $in: ['draft', 'published'] } })) >= 20) {
      return res.status(400).json({ error: 'Máximo 20 eventos abiertos por club' });
    }
    let slug = randomCode(8).toLowerCase();
    while (await ClubEvent.exists({ slug })) slug = randomCode(8).toLowerCase();
    const ev = await ClubEvent.create({ ...fields, club: m.club._id, createdBy: req.user._id, slug });
    res.status(201).json({ success: true, event: { _id: ev._id, slug: ev.slug, url: publicUrl(req, ev), status: ev.status } });
  } catch (error) {
    fail(res, error);
  }
});

// GET /api/clubs/:id/events/:eid → organizador: todo + resumen; miembro: vista pública + su inscripción
router.get('/events/:eid', auth, async (req, res) => {
  try {
    const club = await loadClub(req, res);
    if (!club) return;
    const ev = await loadEvent(req, res, club);
    if (!ev) return;
    const manager = canManage(club, req.user._id);
    if (!manager && ev.status === 'draft') return res.status(404).json({ error: 'Evento no encontrado' });
    const counts = await countsByCategory(ev._id);
    const out = { success: true, canManage: manager, event: { ...publicEventView(ev, counts, req), registrationClosesAt: ev.registrationClosesAt } };
    if (manager) {
      const regs = await EventRegistration.find({ event: ev._id }).select('category status amount checkedInAt').lean();
      out.stats = eventStats(ev, regs);
      out.liveConfig = liveView(ev, { routePoints: 300 });
      out.liveConfig.running = await TrackingSession.countDocuments({ event: ev._id, status: 'active', deletedAt: null });
    }
    const mine = await EventRegistration.findOne({ event: ev._id, user: req.user._id, status: { $in: ACTIVE_REG_STATUSES } }).lean();
    out.mine = mine ? ownRegistrationView(mine, ev) : null;
    res.json(out);
  } catch (error) {
    fail(res, error);
  }
});

// PUT /api/clubs/:id/events/:eid (organizadores), cambios parciales
router.put('/events/:eid', auth, async (req, res) => {
  try {
    const m = await managed(req, res);
    if (!m) return;
    const fields = normalizeEventInput(req.body || {}, { partial: true });
    if (fields.categories) {
      // No se puede quitar una categoría que ya tiene inscritos.
      const counts = await countsByCategory(m.ev._id);
      const kept = new Set(fields.categories.filter((c) => c._id).map((c) => String(c._id)));
      const removed = m.ev.categories.find((c) => !kept.has(String(c._id)) && counts[String(c._id)]);
      if (removed) return res.status(400).json({ error: `La categoría ${removed.name} ya tiene inscritos: no se puede quitar` });
    }
    Object.assign(m.ev, fields);
    await m.ev.save();
    res.json({ success: true, status: m.ev.status });
  } catch (error) {
    fail(res, error);
  }
});

// DELETE /api/clubs/:id/events/:eid → cancela el evento (las inscripciones se conservan)
router.delete('/events/:eid', auth, async (req, res) => {
  try {
    const m = await managed(req, res);
    if (!m) return;
    m.ev.status = 'cancelled';
    await m.ev.save();
    res.json({ success: true });
  } catch (error) {
    fail(res, error);
  }
});

// GET /api/clubs/:id/events/:eid/registrations?status=&category=&q=
router.get('/events/:eid/registrations', auth, async (req, res) => {
  try {
    const m = await managed(req, res);
    if (!m) return;
    const filter = { event: m.ev._id };
    if (req.query.status) filter.status = { $in: String(req.query.status).split(',') };
    if (req.query.category && mongoose.isValidObjectId(req.query.category)) filter.category = req.query.category;
    const q = String(req.query.q || '').trim();
    if (q) {
      const rx = new RegExp(q.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'), 'i');
      const or = [{ 'data.fullName': rx }, { 'data.docNumber': rx }, { code: rx }, { 'data.email': rx }];
      if (/^\d{1,6}$/.test(q)) or.push({ bib: Number(q) });
      filter.$or = or;
    }
    const regs = await EventRegistration.find(filter).sort({ createdAt: -1 }).limit(2000).lean();
    res.json({ success: true, registrations: regs.map((r) => registrationView(r, m.ev)) });
  } catch (error) {
    fail(res, error);
  }
});

// GET /api/clubs/:id/events/:eid/export → { csv, filename } (para Excel)
router.get('/events/:eid/export', auth, async (req, res) => {
  try {
    const m = await managed(req, res);
    if (!m) return;
    const regs = await EventRegistration.find({ event: m.ev._id }).sort({ category: 1, bib: 1, createdAt: 1 }).lean();
    const name = m.ev.title.normalize('NFD').replace(/[̀-ͯ]/g, '').replace(/[^A-Za-z0-9]+/g, '_').slice(0, 40);
    res.json({ success: true, csv: registrationsCsv(m.ev, regs), filename: `inscritos_${name}.csv` });
  } catch (error) {
    fail(res, error);
  }
});

// GET /api/clubs/:id/events/:eid/registrations/:rid/proof → { contentType, data (base64) }
router.get('/events/:eid/registrations/:rid/proof', auth, async (req, res) => {
  try {
    const m = await managed(req, res);
    if (!m) return;
    if (!mongoose.isValidObjectId(req.params.rid)) return res.status(404).json({ error: 'Inscripción no encontrada' });
    const reg = await EventRegistration.exists({ _id: req.params.rid, event: m.ev._id });
    const proof = reg && (await PaymentProof.findOne({ registration: req.params.rid }).lean());
    if (!proof) return res.status(404).json({ error: 'Sin comprobante' });
    res.json({ success: true, contentType: proof.contentType, data: proof.data.toString('base64') });
  } catch (error) {
    fail(res, error);
  }
});

// PATCH /api/clubs/:id/events/:eid/registrations/:rid
//   { status?: 'confirmed'|'rejected'|'cancelled'|'pending_payment', note?, bib?: number|null }
router.patch('/events/:eid/registrations/:rid', auth, async (req, res) => {
  try {
    const m = await managed(req, res);
    if (!m) return;
    if (!mongoose.isValidObjectId(req.params.rid)) return res.status(404).json({ error: 'Inscripción no encontrada' });
    const reg = await EventRegistration.findOne({ _id: req.params.rid, event: m.ev._id });
    if (!reg) return res.status(404).json({ error: 'Inscripción no encontrada' });
    const body = req.body || {};
    const prevStatus = reg.status;
    if (body.note !== undefined) reg.note = String(body.note || '').trim().slice(0, 300);
    if (body.status !== undefined) {
      if (!['confirmed', 'rejected', 'cancelled', 'pending_payment'].includes(body.status)) {
        return res.status(400).json({ error: 'Estado inválido' });
      }
      if (body.status === 'confirmed' && reg.status !== 'confirmed') reg.confirmedAt = new Date();
      if (['payment_review', 'pending_payment'].includes(reg.status) && ['confirmed', 'rejected'].includes(body.status)) {
        reg.payment.reviewedBy = req.user._id;
        reg.payment.reviewedAt = new Date();
      }
      if (body.status !== 'confirmed') reg.bib = null; // el dorsal queda libre
      reg.status = body.status;
    }
    if (body.result !== undefined) {
      // Quitado a mano: el cálculo por GPS ya no lo vuelve a poner.
      if (body.result === null) reg.result = { status: null, timeSec: null, source: 'manual' };
      else {
        const status = STATUSES.includes(body.result.status) ? body.result.status : 'finished';
        const timeSec = status === 'finished' ? (typeof body.result.time === 'string' ? parseTime(body.result.time) : Math.round(Number(body.result.timeSec)) || null) : null;
        if (status === 'finished' && !timeSec) return res.status(400).json({ error: 'Tiempo inválido (usa 45:12 o 1:02:03)' });
        if (reg.status !== 'confirmed') return res.status(400).json({ error: 'Solo las inscripciones confirmadas tienen resultado' });
        reg.result = { status, timeSec, recordedAt: new Date(), source: 'manual' };
      }
    }
    if (body.bib !== undefined) {
      if (body.bib === null || body.bib === '') reg.bib = null;
      else {
        const bib = Math.floor(Number(body.bib));
        if (!Number.isFinite(bib) || bib < 1 || bib > 99999) return res.status(400).json({ error: 'Dorsal inválido' });
        if (reg.status !== 'confirmed') return res.status(400).json({ error: 'Solo las inscripciones confirmadas llevan dorsal' });
        reg.bib = bib;
      }
    }
    try {
      await reg.save();
    } catch (e) {
      if (e?.code === 11000 && e.keyPattern?.bib) return res.status(409).json({ error: `El dorsal ${reg.bib} ya está asignado` });
      if (e?.code === 11000) return res.status(409).json({ error: 'Esa persona ya tiene otra inscripción activa' });
      throw e;
    }
    // Correo solo cuando cambia el estado (no al poner dorsal o resultado).
    if (reg.status !== prevStatus && ['confirmed', 'rejected', 'cancelled'].includes(reg.status)) {
      notifyRegistration(reg.status, reg, m.ev, req);
    }
    res.json({ success: true, registration: registrationView(reg.toObject(), m.ev) });
  } catch (error) {
    fail(res, error);
  }
});

// POST /api/clubs/:id/events/:eid/bibs → asigna dorsales a las confirmadas que no tienen
router.post('/events/:eid/bibs', auth, async (req, res) => {
  try {
    const m = await managed(req, res);
    if (!m) return;
    const regs = await EventRegistration.find({ event: m.ev._id, status: 'confirmed' }).select('category status bib confirmedAt createdAt').lean();
    const plan = assignBibs(m.ev.categories, regs);
    if (plan.length) {
      await EventRegistration.bulkWrite(plan.map((p) => ({ updateOne: { filter: { _id: p.id, bib: null }, update: { $set: { bib: p.bib } } } })));
    }
    res.json({ success: true, assigned: plan.length });
  } catch (error) {
    fail(res, error);
  }
});

// POST /api/clubs/:id/events/:eid/checkin { code | bib } → entrega de kit / llegada el día del evento
router.post('/events/:eid/checkin', auth, async (req, res) => {
  try {
    const m = await managed(req, res);
    if (!m) return;
    const raw = String(req.body?.code ?? '').trim().toUpperCase();
    // El QR puede traer el enlace completo (…/r/CODIGO) o solo el código.
    const code = (raw.match(/([A-Z0-9]{8})$/) || [])[1];
    const bib = Number(req.body?.bib);
    let reg = null;
    if (code) reg = await EventRegistration.findOne({ event: m.ev._id, code });
    else if (Number.isInteger(bib) && bib > 0) reg = await EventRegistration.findOne({ event: m.ev._id, bib });
    if (!reg) return res.status(404).json({ error: 'No hay ninguna inscripción con ese código o dorsal en este evento' });
    if (reg.status !== 'confirmed') {
      return res.status(400).json({ error: `Inscripción ${reg.code}: ${registrationView(reg, m.ev).statusLabel.toLowerCase()}`, registration: registrationView(reg.toObject(), m.ev) });
    }
    const already = Boolean(reg.checkedInAt);
    if (req.body?.undo) {
      reg.checkedInAt = null;
    } else if (!already) {
      reg.checkedInAt = new Date();
      reg.checkedInBy = req.user._id;
    }
    await reg.save();
    res.json({ success: true, already, registration: registrationView(reg.toObject(), m.ev) });
  } catch (error) {
    fail(res, error);
  }
});

// ───── Resultados (Sprint 6) ─────

// GET /api/clubs/:id/events/:eid/results → clasificación por categoría + pendientes
router.get('/events/:eid/results', auth, async (req, res) => {
  try {
    const m = await managed(req, res);
    if (!m) return;
    const regs = await EventRegistration.find({ event: m.ev._id, status: 'confirmed' })
      .select('code category bib data.fullName data.gender result checkedInAt').lean();
    const withResult = regs.filter((r) => r.result?.status);
    res.json({
      success: true,
      publishedAt: m.ev.resultsPublishedAt,
      categories: rankResults(m.ev, regs, { withPrivate: true }),
      total: regs.length,
      recorded: withResult.length,
      // Llegaron al kit (check-in) o tienen dorsal pero aún sin tiempo.
      pending: regs.filter((r) => !r.result?.status && r.bib).map((r) => ({ _id: r._id, bib: r.bib, name: r.data?.fullName || '', checkedIn: Boolean(r.checkedInAt) }))
        .sort((a, b) => a.bib - b.bib),
    });
  } catch (error) {
    fail(res, error);
  }
});

/**
 * PUT /api/clubs/:id/events/:eid/results { text, preview?, replace? }
 * Tiempos pegados (dorsal + tiempo o DNF/DNS/DQ por línea). preview → qué
 * corredor es cada dorsal; si no, guarda. `replace` borra antes los demás.
 */
router.put('/events/:eid/results', auth, async (req, res) => {
  try {
    const m = await managed(req, res);
    if (!m) return;
    const text = String(req.body?.text || '');
    if (!text.trim()) return res.status(400).json({ error: 'Pega los tiempos: dorsal y tiempo por línea' });
    if (text.length > 200000) return res.status(413).json({ error: 'Demasiado texto (máx. 200 KB)' });
    const { rows, skipped } = parseResultsText(text);
    const regs = await EventRegistration.find({ event: m.ev._id, status: 'confirmed', bib: { $in: rows.map((r) => r.bib) } })
      .select('bib category data.fullName result').lean();
    const byBib = new Map(regs.map((r) => [r.bib, r]));
    const catName = new Map((m.ev.categories || []).map((c) => [String(c._id), c.name]));
    const matched = [];
    const unknown = [];
    for (const r of rows) {
      const reg = byBib.get(r.bib);
      if (!reg) { unknown.push(r.bib); continue; }
      matched.push({
        _id: reg._id, bib: r.bib, name: reg.data?.fullName || '', categoryName: catName.get(String(reg.category)) || '',
        status: r.status, timeSec: r.timeSec, time: fmtTime(r.timeSec), replaces: reg.result?.status ? fmtTime(reg.result.timeSec) || reg.result.status : null,
      });
    }
    if (req.body?.preview) return res.json({ success: true, preview: true, matched, unknown, skipped });
    if (!matched.length) return res.status(400).json({ error: 'Ningún dorsal coincide con inscripciones confirmadas', unknown, skipped });
    const now = new Date();
    if (req.body?.replace) {
      await EventRegistration.updateMany({ event: m.ev._id, _id: { $nin: matched.map((x) => x._id) } }, { $set: { result: { status: null, timeSec: null } } });
    }
    await EventRegistration.bulkWrite(matched.map((x) => ({
      updateOne: { filter: { _id: x._id }, update: { $set: { result: { status: x.status, timeSec: x.timeSec, recordedAt: now, source: 'manual' } } } },
    })));
    res.json({ success: true, saved: matched.length, unknown, skipped });
  } catch (error) {
    fail(res, error);
  }
});

/**
 * PUT /api/clubs/:id/events/:eid/live (organizadores), cambios parciales:
 * { enabled?, start?, finish?, route? ({name, points} | null), radiusM?, startedAt? ('now' | ISO | null) }
 * Seguimiento en vivo del día: salida, meta, ruta y largada. Ver utils/eventLive.js.
 */
router.put('/events/:eid/live', auth, async (req, res) => {
  try {
    const m = await managed(req, res);
    if (!m) return;
    const changes = normalizeLiveInput(req.body || {});
    const cur = m.ev.toObject().live || {};
    m.ev.live = { ...cur, ...changes };
    if (changes.route === null) m.ev.live.route = undefined;
    m.ev.markModified('live');
    await m.ev.save();
    res.json({ success: true, live: liveView(m.ev, { routePoints: 300 }) });
  } catch (error) {
    fail(res, error);
  }
});

// POST /api/clubs/:id/events/:eid/results/gps → recalcula los tiempos por GPS (no toca los cargados a mano)
router.post('/events/:eid/results/gps', auth, async (req, res) => {
  try {
    const m = await managed(req, res);
    if (!m) return;
    res.json({ success: true, ...(await recomputeGpsResults(m.ev)) });
  } catch (error) {
    fail(res, error);
  }
});

// POST /api/clubs/:id/events/:eid/results/publish { published } → visibles en la página pública
router.post('/events/:eid/results/publish', auth, async (req, res) => {
  try {
    const m = await managed(req, res);
    if (!m) return;
    if (req.body?.published !== false) {
      const any = await EventRegistration.exists({ event: m.ev._id, 'result.status': { $ne: null } });
      if (!any) return res.status(400).json({ error: 'Aún no hay tiempos cargados' });
    }
    m.ev.resultsPublishedAt = req.body?.published === false ? null : new Date();
    await m.ev.save();
    res.json({ success: true, publishedAt: m.ev.resultsPublishedAt });
  } catch (error) {
    fail(res, error);
  }
});

module.exports = router;
