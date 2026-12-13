const express = require('express');
const mongoose = require('mongoose');
const auth = require('../middleware/auth');
const Club = require('../models/Club');
const ClubOuting = require('../models/ClubOuting');
const OutingSeries = require('../models/OutingSeries');
const { canManage } = require('../utils/clubRoles');
const {
  normalizeRecurrence, normalizePaceGroups, normalizeLocation, normalizeRoute,
  applyRsvp, checkinBlocker, attendanceSummary, occurrences,
} = require('../utils/outingSchedule');
const { syncClubOutings, materializeSeries, outingSummary, outingDetail } = require('../services/clubOutings');

// Salidas grupales de un club (fase 1 del Panel): únicas o recurrentes,
// punto de encuentro con mapa, ruta, grupos de ritmo, cupo, inscripción y
// asistencia. Montado en /api/clubs/:id. Ver docs/PANEL.md.

const router = express.Router({ mergeParams: true });
const HOUR = 3600000;
const MAX_UPCOMING = 30;

function fail(res, error) {
  res.status(error.status || 500).json({ error: error.message });
}

async function loadClub(req, res) {
  if (!mongoose.isValidObjectId(req.params.id)) { res.status(404).json({ error: 'Club no encontrado' }); return null; }
  const club = await Club.findOne({ _id: req.params.id, members: req.user._id });
  if (!club) { res.status(404).json({ error: 'Club no encontrado' }); return null; }
  return club;
}

async function loadOuting(req, res, club) {
  if (!mongoose.isValidObjectId(req.params.oid)) { res.status(404).json({ error: 'Salida no encontrada' }); return null; }
  const o = await ClubOuting.findOne({ _id: req.params.oid, club: club._id });
  if (!o) { res.status(404).json({ error: 'Salida no encontrada' }); return null; }
  return o;
}

const isOwnerOf = (doc, userId) => String(doc.createdBy) === String(userId);

/** Campos comunes de salida/serie desde el body (con validación). */
function outingFields(body, { partial = false } = {}) {
  const out = {};
  if (!partial || body.title !== undefined) {
    out.title = String(body.title || 'Salida grupal').trim().slice(0, 60) || 'Salida grupal';
  }
  if (!partial || body.description !== undefined) out.description = String(body.description || '').trim().slice(0, 500);
  if (!partial || body.meetingPoint !== undefined) out.meetingPoint = String(body.meetingPoint || '').trim().slice(0, 120);
  if (!partial || body.location !== undefined) out.location = normalizeLocation(body.location) || undefined;
  if (!partial || body.paceGroups !== undefined) out.paceGroups = normalizePaceGroups(body.paceGroups);
  if (!partial || body.capacity !== undefined) {
    const c = Math.floor(Number(body.capacity) || 0);
    out.capacity = Math.max(0, Math.min(5000, c));
  }
  if (!partial || body.route !== undefined) {
    const r = normalizeRoute(body.route);
    out.route = r.route;
    const km = Number(body.distanceKm);
    out.distanceKm = Number.isFinite(km) && km > 0 ? Math.min(400, Math.round(km * 100) / 100) : r.distanceKm;
  } else if (body.distanceKm !== undefined) {
    const km = Number(body.distanceKm);
    out.distanceKm = Number.isFinite(km) && km > 0 ? Math.min(400, Math.round(km * 100) / 100) : 0;
  }
  return out;
}

// GET /api/clubs/:id/outings[?past=true&weeks=8] → próximas (o pasadas) salidas
router.get('/outings', auth, async (req, res) => {
  try {
    const club = await loadClub(req, res);
    if (!club) return;
    const now = new Date();
    let q;
    if (req.query.past === 'true') {
      const weeks = Math.max(1, Math.min(52, Number(req.query.weeks) || 8));
      q = ClubOuting.find({ club: club._id, date: { $lt: now, $gte: new Date(now - weeks * 7 * 24 * HOUR) } })
        .sort({ date: -1 }).limit(200);
    } else {
      await syncClubOutings(club, now);
      q = ClubOuting.find({ club: club._id, date: { $gte: new Date(now - 6 * HOUR) } })
        .sort({ date: 1 }).limit(MAX_UPCOMING);
    }
    const list = await q.select('-route').lean();
    res.json({
      success: true,
      canManage: canManage(club, req.user._id),
      outings: list.map((o) => outingSummary(o, req.user._id)),
    });
  } catch (error) {
    fail(res, error);
  }
});

// POST /api/clubs/:id/outings
//   { title, date, meetingPoint, location?, route?, distanceKm?, paceGroups?, capacity?, description?,
//     recurrence?: { weekdays: [0-6], time: "HH:MM", until? } }
// Salida única: cualquier miembro. Recurrente: solo organizadores.
router.post('/outings', auth, async (req, res) => {
  try {
    const club = await loadClub(req, res);
    if (!club) return;
    const body = req.body || {};
    const fields = outingFields(body);

    if (body.recurrence) {
      if (!canManage(club, req.user._id)) {
        return res.status(403).json({ error: 'Solo los organizadores pueden crear salidas recurrentes' });
      }
      const rec = normalizeRecurrence(body.recurrence);
      if ((await OutingSeries.countDocuments({ club: club._id, active: true })) >= 20) {
        return res.status(400).json({ error: 'Máximo 20 salidas recurrentes activas por club' });
      }
      const series = await OutingSeries.create({ ...fields, ...rec, club: club._id, createdBy: req.user._id, startDate: new Date() });
      await materializeSeries(club._id, new Date(), [series.toObject()]);
      const next = occurrences(series, new Date(), new Date(Date.now() + 60 * 24 * HOUR))[0] || null;
      return res.status(201).json({ success: true, seriesId: series._id, nextDate: next });
    }

    const date = new Date(body.date);
    if (Number.isNaN(date.getTime()) || date.getTime() < Date.now() - HOUR) {
      return res.status(400).json({ error: 'Elige una fecha futura' });
    }
    if (date.getTime() > Date.now() + 365 * 24 * HOUR) return res.status(400).json({ error: 'Máximo un año hacia adelante' });
    const upcoming = await ClubOuting.countDocuments({ club: club._id, series: null, cancelled: false, date: { $gte: new Date() } });
    if (upcoming >= 30) return res.status(400).json({ error: 'Máximo 30 salidas únicas programadas' });
    const o = await ClubOuting.create({
      ...fields, club: club._id, date, createdBy: req.user._id,
      rsvps: [{ user: req.user._id, at: new Date() }],
    });
    res.status(201).json({ success: true, outing: outingSummary(o, req.user._id) });
  } catch (error) {
    fail(res, error);
  }
});

// GET /api/clubs/:id/outings/:oid → detalle con ruta, inscritos y asistencia
router.get('/outings/:oid', auth, async (req, res) => {
  try {
    const club = await loadClub(req, res);
    if (!club) return;
    const o = await loadOuting(req, res, club);
    if (!o) return;
    await o.populate([
      { path: 'rsvps.user', select: 'displayName username avatar' },
      { path: 'checkins.user', select: 'displayName username avatar' },
    ]);
    const manager = canManage(club, req.user._id);
    res.json({
      success: true,
      canManage: manager,
      canEdit: manager || isOwnerOf(o, req.user._id),
      outing: outingDetail(o.toObject(), req.user._id),
    });
  } catch (error) {
    fail(res, error);
  }
});

// PUT /api/clubs/:id/outings/:oid (quien la creó u organizadores). `applyToSeries: true`
// también cambia la plantilla de la serie (afecta a las próximas que se generen).
router.put('/outings/:oid', auth, async (req, res) => {
  try {
    const club = await loadClub(req, res);
    if (!club) return;
    const o = await loadOuting(req, res, club);
    if (!o) return;
    if (!canManage(club, req.user._id) && !isOwnerOf(o, req.user._id)) {
      return res.status(403).json({ error: 'Solo quien la creó o un organizador puede editarla' });
    }
    const fields = outingFields(req.body || {}, { partial: true });
    if (req.body?.date !== undefined) {
      const date = new Date(req.body.date);
      if (Number.isNaN(date.getTime())) return res.status(400).json({ error: 'Fecha inválida' });
      fields.date = date;
    }
    if (fields.capacity > 0 && fields.capacity < o.rsvps.length) {
      return res.status(400).json({ error: `Ya hay ${o.rsvps.length} inscritos: el cupo no puede ser menor` });
    }
    if (fields.paceGroups) {
      // Quien estaba en un grupo que ya no existe queda sin grupo.
      for (const r of o.rsvps) if (r.paceGroup && !fields.paceGroups.includes(r.paceGroup)) r.paceGroup = null;
    }
    Object.assign(o, fields);
    await o.save();
    if (req.body?.applyToSeries && o.series) {
      const { date, ...template } = fields;
      await OutingSeries.updateOne({ _id: o.series, club: club._id }, { $set: template });
      // Las próximas ya generadas sin inscritos se actualizan también.
      await ClubOuting.updateMany(
        { series: o.series, date: { $gt: o.date }, cancelled: false, 'rsvps.0': { $exists: false } },
        { $set: template },
      );
    }
    res.json({ success: true, outing: outingSummary(o, req.user._id) });
  } catch (error) {
    fail(res, error);
  }
});

// DELETE /api/clubs/:id/outings/:oid → cancela la salida (queda visible como cancelada)
router.delete('/outings/:oid', auth, async (req, res) => {
  try {
    const club = await loadClub(req, res);
    if (!club) return;
    const o = await loadOuting(req, res, club);
    if (!o) return;
    if (!canManage(club, req.user._id) && !isOwnerOf(o, req.user._id)) {
      return res.status(403).json({ error: 'Solo quien la creó o un organizador puede cancelarla' });
    }
    o.cancelled = true;
    await o.save();
    res.json({ success: true });
  } catch (error) {
    fail(res, error);
  }
});

// POST /api/clubs/:id/outings/:oid/rsvp { going?: bool, paceGroup? }
// Sin `going` alterna (compatibilidad con la app anterior).
router.post('/outings/:oid/rsvp', auth, async (req, res) => {
  try {
    const club = await loadClub(req, res);
    if (!club) return;
    const o = await loadOuting(req, res, club);
    if (!o) return;
    if (o.cancelled) return res.status(400).json({ error: 'La salida fue cancelada' });
    if (new Date(o.date).getTime() < Date.now() - 3 * HOUR) return res.status(400).json({ error: 'Esta salida ya pasó' });
    const { rsvps, going } = applyRsvp(o, req.user._id, req.body || {});
    o.rsvps = rsvps;
    await o.save();
    res.json({ success: true, going, attendees: o.rsvps.length });
  } catch (error) {
    fail(res, error);
  }
});

// POST /api/clubs/:id/outings/:oid/checkin
//   corredor: { lat, lng } → "Llegué" (1 h antes a 3 h después, a ≤ 300 m)
//   organizador: { userId, present: true|false } → pasar lista (hasta 7 días después)
router.post('/outings/:oid/checkin', auth, async (req, res) => {
  try {
    const club = await loadClub(req, res);
    if (!club) return;
    const o = await loadOuting(req, res, club);
    if (!o) return;
    const body = req.body || {};
    const now = new Date();
    const forOther = body.userId && String(body.userId) !== String(req.user._id);

    if (forOther || body.present === false) {
      if (!canManage(club, req.user._id)) return res.status(403).json({ error: 'Solo los organizadores pasan lista' });
      const target = forOther ? String(body.userId) : String(req.user._id);
      if (!club.members.some((m) => String(m) === target)) return res.status(400).json({ error: 'Esa persona no es miembro del club' });
      const blocker = checkinBlocker(o, now, { asManager: true });
      if (blocker) return res.status(400).json({ error: blocker });
      o.checkins = o.checkins.filter((c) => String(c.user) !== target);
      if (body.present !== false) o.checkins.push({ user: target, at: now, by: req.user._id, method: 'organizer' });
      await o.save();
      return res.json({ success: true, checkins: o.checkins.length });
    }

    if (o.checkins.some((c) => String(c.user) === String(req.user._id))) {
      return res.json({ success: true, already: true, checkins: o.checkins.length });
    }
    const blocker = checkinBlocker(o, now, { pos: { lat: body.lat, lng: body.lng } });
    if (blocker) return res.status(400).json({ error: blocker });
    // Quien llega sin haberse inscrito queda inscrito (si hay cupo, si no igual cuenta la asistencia).
    try {
      o.rsvps = applyRsvp(o, req.user._id, { going: true }).rsvps;
    } catch (_) { /* cupo lleno: igual marcamos asistencia */ }
    o.checkins.push({ user: req.user._id, at: now, by: req.user._id, method: normalizeLocation(o.location) ? 'gps' : 'self' });
    await o.save();
    res.json({ success: true, checkins: o.checkins.length });
  } catch (error) {
    fail(res, error);
  }
});

// GET /api/clubs/:id/series → salidas recurrentes activas
router.get('/series', auth, async (req, res) => {
  try {
    const club = await loadClub(req, res);
    if (!club) return;
    const list = await OutingSeries.find({ club: club._id, active: true }).select('-route').sort({ createdAt: 1 }).lean();
    res.json({
      success: true,
      series: list.map((s) => ({
        _id: s._id, title: s.title, weekdays: s.weekdays, time: s.time, until: s.until,
        meetingPoint: s.meetingPoint, paceGroups: s.paceGroups, capacity: s.capacity, distanceKm: s.distanceKm,
        createdBy: s.createdBy,
      })),
    });
  } catch (error) {
    fail(res, error);
  }
});

// DELETE /api/clubs/:id/series/:sid → deja de repetirse y cancela las próximas
router.delete('/series/:sid', auth, async (req, res) => {
  try {
    const club = await loadClub(req, res);
    if (!club) return;
    if (!mongoose.isValidObjectId(req.params.sid)) return res.status(404).json({ error: 'Serie no encontrada' });
    const s = await OutingSeries.findOne({ _id: req.params.sid, club: club._id });
    if (!s) return res.status(404).json({ error: 'Serie no encontrada' });
    if (!canManage(club, req.user._id) && !isOwnerOf(s, req.user._id)) {
      return res.status(403).json({ error: 'Solo los organizadores pueden detener una salida recurrente' });
    }
    s.active = false;
    await s.save();
    const r = await ClubOuting.updateMany({ series: s._id, date: { $gt: new Date() } }, { $set: { cancelled: true } });
    res.json({ success: true, cancelled: r.modifiedCount || 0 });
  } catch (error) {
    fail(res, error);
  }
});

// GET /api/clubs/:id/attendance?weeks=8 → asistencia por miembro (organizadores)
router.get('/attendance', auth, async (req, res) => {
  try {
    const club = await loadClub(req, res);
    if (!club) return;
    if (!canManage(club, req.user._id)) return res.status(403).json({ error: 'Solo los organizadores ven la asistencia' });
    const weeks = Math.max(1, Math.min(52, Number(req.query.weeks) || 8));
    const now = new Date();
    await club.populate('members', 'displayName username avatar');
    const outings = await ClubOuting.find({ club: club._id, date: { $lte: now, $gte: new Date(now - weeks * 7 * 24 * HOUR) } })
      .select('date cancelled rsvps.user checkins.user').lean();
    const r = attendanceSummary(club.members.map((m) => ({ _id: m._id, name: m.displayName || m.username, avatar: m.avatar })), outings, now);
    res.json({
      success: true,
      weeks,
      outings: r.outings,
      withAttendance: r.withAttendance,
      members: r.rows.map((x) => ({ ...x.member, attended: x.attended, signedUp: x.signedUp, noShows: x.noShows, rate: x.rate, lastAttended: x.lastAttended })),
    });
  } catch (error) {
    fail(res, error);
  }
});

module.exports = router;
