const express = require('express');
const auth = require('../middleware/auth');
const TrainingPlan = require('../models/TrainingPlan');
const TrackingSession = require('../models/TrackingSession');
const { generatePlan, sessionForDate, planProgress, localDateStr, patternFromTemplate } = require('../services/planGenerator');
const { parsePlanTable, buildImportedPlan } = require('../services/planImport');
const RunnerProfile = require('../models/RunnerProfile');
const { addLogEntry, removeLogEntry, buildJournal } = require('../services/planJournal');
const { StravaError, hasStrava } = require('../services/stravaClient');
const { syncAppRuns, syncStrava } = require('../services/planSync');
const TrainingGroup = require('../models/TrainingGroup');
const SessionComment = require('../models/SessionComment');
const { pacesView, paceForSession, commentView, normalizeComment } = require('../utils/coachTools');
const ChangeRequest = require('../models/ChangeRequest');
const { COUNTED, quota, normalizeRequest, requestView } = require('../utils/changeRequests');

// Plan de entrenamiento con calendario. Las sesiones se marcan solas al
// cerrar una carrera ese día (runPostProcess) o a mano. Ver docs/RUN_FEATURES.md.

const router = express.Router();

function tzOf(v, fallback = -300) {
  const tz = parseInt(v, 10);
  return Number.isFinite(tz) && Math.abs(tz) <= 14 * 60 ? tz : fallback;
}

/**
 * Lo del coach para quien sigue el plan de un grupo: nombre del grupo, mis
 * ritmos, comentarios sin leer, en qué días hay comentarios y mis cambios
 * del mes (cupo + estado de la solicitud de cada día). null si no.
 */
async function coachExtras(plan, userId, today) {
  if (!plan?.group) return null;
  const group = await TrainingGroup.findById(plan.group).select('name club paces members').lean();
  if (!group || !(group.members || []).some((m) => String(m) === String(userId))) return null;
  const mine = (group.paces || []).find((p) => String(p.user) === String(userId)) || null;
  const byDate = await SessionComment.aggregate([
    { $match: { group: group._id, athlete: userId } },
    { $group: { _id: '$date', n: { $sum: 1 }, unread: { $sum: { $cond: [{ $and: ['$fromCoach', { $eq: ['$readAt', null] }] }, 1, 0] } } } },
  ]);
  const month = String(today || new Date().toISOString()).slice(0, 7);
  const [used, recent] = await Promise.all([
    ChangeRequest.countDocuments({ athlete: userId, month, status: { $in: COUNTED } }),
    ChangeRequest.find({ group: group._id, athlete: userId, status: { $ne: 'cancelled' }, date: { $gte: today || '' } })
      .sort({ createdAt: 1 }).select('date status reply').lean(),
  ]);
  return {
    changes: {
      ...quota(used, month),
      // Última solicitud de cada día (de hoy en adelante): { _id, status, reply }
      days: Object.fromEntries(recent.map((r) => [r.date, { _id: r._id, status: r.status, reply: r.reply || '' }])),
    },
    group: { _id: group._id, name: group.name, club: group.club },
    paces: pacesView(mine),
    unread: byDate.reduce((a, d) => a + d.unread, 0),
    commentDays: Object.fromEntries(byDate.map((d) => [d._id, { count: d.n, unread: d.unread }])),
  };
}

function view(plan, today, coach = null) {
  if (!plan) return null;
  const p = plan.toObject ? plan.toObject() : plan;
  const sessions = coach?.paces ? p.sessions.map((s) => ({ ...s, pace: paceForSession(s.type, coach.paces) })) : p.sessions;
  return {
    coach,
    _id: p._id,
    goalKm: p.goalKm,
    goalLabel: p.goalLabel,
    raceName: p.raceName,
    raceDate: p.raceDate,
    startDate: p.startDate,
    daysPerWeek: p.daysPerWeek,
    weeks: p.weeks,
    sessions,
    stravaSyncedAt: p.stravaSyncedAt || null,
    source: p.source || 'generated',
    today: sessionForDate(p, today),
    progress: planProgress(p, today),
    daysToRace: Math.round((Date.parse(p.raceDate) - Date.parse(today)) / 86400000),
  };
}

// GET /api/plan?tz=-300 → plan activo con "hoy toca"
router.get('/', auth, async (req, res) => {
  try {
    const plan = await TrainingPlan.findOne({ user: req.user._id, active: true });
    const today = localDateStr(new Date(), tzOf(req.query.tz, plan?.tzOffsetMin));
    res.json({ success: true, today, plan: view(plan, today, await coachExtras(plan, req.user._id, today)) });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

// POST /api/plan { goalKm, raceDate, daysPerWeek, raceName?, tzOffsetMin?, preview? }
router.post('/', auth, async (req, res) => {
  try {
    const tz = tzOf(req.body?.tzOffsetMin);
    const today = localDateStr(new Date(), tz);
    // Volumen actual: media de las últimas 4 semanas de carreras grabadas.
    const since = new Date(Date.now() - 28 * 86400000);
    const runs = await TrackingSession.find({ runner: req.user._id, status: 'completed', deletedAt: null, sport: { $ne: 'ride' }, startedAt: { $gte: since } })
      .select('totalDistance').lean();
    const currentWeeklyKm = runs.reduce((a, r) => a + (r.totalDistance || 0), 0) / 4;

    // Respeta la semana tipo del perfil de corredor (días de calidad y fondo).
    const runner = await RunnerProfile.findOne({ user: req.user._id }).select('weekTemplate').lean();
    const pattern = req.body?.useTemplate === false ? null : patternFromTemplate(runner?.weekTemplate);
    let gen;
    try {
      gen = generatePlan({
        pattern,
        goalKm: req.body?.goalKm,
        raceDate: req.body?.raceDate,
        startDate: today,
        daysPerWeek: req.body?.daysPerWeek,
        currentWeeklyKm,
      });
    } catch (e) {
      return res.status(400).json({ error: e.message });
    }
    const doc = {
      ...gen,
      user: req.user._id,
      raceName: String(req.body?.raceName || '').trim().slice(0, 80),
      tzOffsetMin: tz,
      active: true,
    };
    if (req.body?.preview) return res.json({ success: true, today, plan: view(doc, today) });

    await TrainingPlan.updateMany({ user: req.user._id, active: true }, { active: false });
    const plan = await TrainingPlan.create(doc);
    res.status(201).json({ success: true, today, plan: view(plan, today) });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

// POST /api/plan/import { text, raceDate?, raceName?, goalKm?, tzOffsetMin?, preview? }
// Plan propio pegado desde una hoja: una fila por sesión (fecha, tipo, km).
router.post('/import', auth, async (req, res) => {
  try {
    const text = String(req.body?.text || '');
    if (text.length > 200000) return res.status(400).json({ error: 'La hoja es demasiado grande' });
    const tz = tzOf(req.body?.tzOffsetMin);
    const today = localDateStr(new Date(), tz);
    const year = parseInt((req.body?.raceDate || today).slice(0, 4), 10);
    // Las hojas suelen empezar antes del año de la carrera (p. ej. ene–may).
    const { sessions, skipped, gymDays } = parsePlanTable(text, { defaultYear: Number.isFinite(year) ? year : undefined });
    let gen;
    try {
      gen = buildImportedPlan(sessions, { raceDate: req.body?.raceDate, goalKm: req.body?.goalKm, gymDays });
    } catch (e) {
      return res.status(400).json({ error: e.message, skipped });
    }
    const doc = { ...gen, user: req.user._id, raceName: String(req.body?.raceName || '').trim().slice(0, 80), tzOffsetMin: tz, active: true };
    if (req.body?.preview) return res.json({ success: true, today, plan: view(doc, today), skipped, count: gen.sessions.length });
    await TrainingPlan.updateMany({ user: req.user._id, active: true }, { active: false });
    const plan = await TrainingPlan.create(doc);
    res.status(201).json({ success: true, today, plan: view(plan, today), skipped, count: gen.sessions.length });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

// PATCH /api/plan/sessions/:sid { done } → marcar/desmarcar a mano
router.patch('/sessions/:sid', auth, async (req, res) => {
  try {
    const plan = await TrainingPlan.findOne({ user: req.user._id, active: true });
    if (!plan) return res.status(404).json({ error: 'No tienes un plan activo' });
    const s = plan.sessions.id(req.params.sid);
    if (!s) return res.status(404).json({ error: 'Sesión no encontrada' });
    s.done = req.body?.done === true;
    if (!s.done) { s.doneKm = undefined; s.sessionCode = undefined; }
    await plan.save();
    const today = localDateStr(new Date(), plan.tzOffsetMin);
    res.json({ success: true, today, plan: view(plan, today, await coachExtras(plan, req.user._id, today)) });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

// ───────────── Comentarios del coach (Sprint 7) ─────────────

async function groupPlan(req, res) {
  const plan = await TrainingPlan.findOne({ user: req.user._id, active: true }).select('group');
  if (!plan?.group) { res.status(404).json({ error: 'Tu plan no es de un grupo con coach' }); return null; }
  const group = await TrainingGroup.findOne({ _id: plan.group, members: req.user._id }).select('_id name');
  if (!group) { res.status(404).json({ error: 'Ya no estás en el grupo de este plan' }); return null; }
  return group;
}

// GET /api/plan/comments?date=YYYY-MM-DD → conversación con el coach (todas o de un día); marca como leídas las del coach
router.get('/comments', auth, async (req, res) => {
  try {
    const group = await groupPlan(req, res);
    if (!group) return;
    const q = { group: group._id, athlete: req.user._id };
    if (/^\d{4}-\d{2}-\d{2}$/.test(String(req.query.date || ''))) q.date = req.query.date;
    const list = await SessionComment.find(q).sort({ date: -1, createdAt: 1 }).limit(200).populate('author', 'displayName username').lean();
    await SessionComment.updateMany({ ...q, fromCoach: true, readAt: null }, { $set: { readAt: new Date() } });
    res.json({ group: { _id: group._id, name: group.name }, comments: list.map((c) => commentView(c, req.user._id)) });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

// POST /api/plan/comments { date, text } → el atleta responde (o cuenta cómo le fue)
router.post('/comments', auth, async (req, res) => {
  try {
    const group = await groupPlan(req, res);
    if (!group) return;
    let body;
    try { body = normalizeComment(req.body); } catch (e) { return res.status(400).json({ error: e.message }); }
    const c = await SessionComment.create({ group: group._id, athlete: req.user._id, author: req.user._id, fromCoach: false, ...body });
    await c.populate('author', 'displayName username');
    res.status(201).json({ success: true, comment: commentView(c.toObject(), req.user._id) });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

// ───────────── Solicitudes de cambio (máx. 5 al mes) ─────────────

// GET /api/plan/change-requests?tz → mi cupo del mes y mis últimas solicitudes
router.get('/change-requests', auth, async (req, res) => {
  try {
    const group = await groupPlan(req, res);
    if (!group) return;
    const month = localDateStr(new Date(), tzOf(req.query.tz)).slice(0, 7);
    const [used, list] = await Promise.all([
      ChangeRequest.countDocuments({ athlete: req.user._id, month, status: { $in: COUNTED } }),
      ChangeRequest.find({ group: group._id, athlete: req.user._id }).sort({ createdAt: -1 }).limit(30).lean(),
    ]);
    res.json({ group: { _id: group._id, name: group.name }, quota: quota(used, month), requests: list.map(requestView) });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

// POST /api/plan/change-requests { date, reason, wanted?, tzOffsetMin? } → pido
// a mi coach cambiar la sesión de ese día (de hoy en adelante, sin hacer).
router.post('/change-requests', auth, async (req, res) => {
  try {
    const group = await groupPlan(req, res);
    if (!group) return;
    let body;
    try { body = normalizeRequest(req.body); } catch (e) { return res.status(400).json({ error: e.message }); }
    const plan = await TrainingPlan.findOne({ user: req.user._id, active: true }).select('sessions tzOffsetMin').lean();
    const today = localDateStr(new Date(), tzOf(req.body?.tzOffsetMin, plan.tzOffsetMin));
    const session = (plan.sessions || []).find((s) => s.date === body.date);
    if (!session) return res.status(400).json({ error: 'Ese día no tienes sesión en tu plan' });
    if (body.date < today) return res.status(400).json({ error: 'Solo puedes pedir cambios de hoy en adelante' });
    if (session.done) return res.status(400).json({ error: 'Esa sesión ya está hecha' });
    const month = today.slice(0, 7);
    const used = await ChangeRequest.countDocuments({ athlete: req.user._id, month, status: { $in: COUNTED } });
    if (used >= quota(used, month).limit) {
      return res.status(409).json({ error: `Ya usaste tus ${quota(used, month).limit} cambios de este mes. Se renuevan el día 1.`, code: 'CHANGE_LIMIT', quota: quota(used, month) });
    }
    let doc;
    try {
      doc = await ChangeRequest.create({ group: group._id, athlete: req.user._id, month, sessionTitle: String(session.title || '').slice(0, 120), ...body });
    } catch (e) {
      if (e.code === 11000) return res.status(409).json({ error: 'Ya pediste un cambio para ese día: espera la respuesta de tu coach', code: 'PENDING' });
      throw e;
    }
    res.status(201).json({ success: true, request: requestView(doc), quota: quota(used + 1, month) });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

// DELETE /api/plan/change-requests/:rid → retiro una solicitud pendiente (devuelve el cambio)
router.delete('/change-requests/:rid', auth, async (req, res) => {
  try {
    if (!/^[a-f0-9]{24}$/i.test(req.params.rid)) return res.status(404).json({ error: 'Solicitud no encontrada' });
    const r = await ChangeRequest.findOneAndUpdate(
      { _id: req.params.rid, athlete: req.user._id, status: 'pending' },
      { $set: { status: 'cancelled', resolvedAt: new Date() } },
    );
    if (!r) return res.status(404).json({ error: 'Esa solicitud ya fue respondida' });
    res.json({ success: true });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

// DELETE /api/plan → abandona el plan activo
router.delete('/', auth, async (req, res) => {
  try {
    await TrainingPlan.updateMany({ user: req.user._id, active: true }, { active: false });
    res.json({ success: true });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

// ───────────── Bitácora ─────────────

async function sendJournal(res, plan, tz, extra = {}) {
  const today = localDateStr(new Date(), tz ?? plan.tzOffsetMin);
  res.json({ success: true, ...extra, journal: buildJournal(plan, today) });
}

async function activePlan(req, res) {
  const plan = await TrainingPlan.findOne({ user: req.user._id, active: true });
  if (!plan) res.status(404).json({ error: 'No tienes un plan activo' });
  return plan;
}

// GET /api/plan/journal?tz=-300 → meta, semanas que faltan, avance y entradas
router.get('/journal', auth, async (req, res) => {
  try {
    const plan = await activePlan(req, res);
    if (!plan) return;
    if (await syncAppRuns(plan)) {
      plan.markModified('sessions');
      await plan.save();
    }
    await sendJournal(res, plan, tzOf(req.query.tz, plan.tzOffsetMin));
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

// POST /api/plan/log { date, km, durationSec?, name?, source: 'gpx'|'manual', externalId? }
router.post('/log', auth, async (req, res) => {
  try {
    const plan = await activePlan(req, res);
    if (!plan) return;
    const source = req.body?.source === 'gpx' ? 'gpx' : 'manual';
    let result;
    try {
      result = addLogEntry(plan, { ...req.body, source });
    } catch (e) {
      return res.status(400).json({ error: e.message });
    }
    if (result.duplicate) return res.status(409).json({ error: 'Ese entreno ya está en tu bitácora', code: 'DUPLICATE' });
    plan.markModified('sessions');
    await plan.save();
    const outside = result.entry.date < plan.startDate || result.entry.date > plan.raceDate;
    await sendJournal(res.status(201), plan, plan.tzOffsetMin, {
      marked: result.marked ? { title: result.marked.title, date: result.marked.date } : null,
      outside,
    });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

// DELETE /api/plan/log/:id (las carreras de la app se quitan desde Mis carreras)
router.delete('/log/:id', auth, async (req, res) => {
  try {
    const plan = await activePlan(req, res);
    if (!plan) return;
    const entry = (plan.log || []).find((e) => String(e._id) === req.params.id);
    if (!entry) return res.status(404).json({ error: 'Entrada no encontrada' });
    if (entry.source === 'app') return res.status(400).json({ error: 'Esta carrera se grabó en la app: elimínala desde "Mis carreras".' });
    removeLogEntry(plan, req.params.id);
    plan.markModified('sessions');
    await plan.save();
    await sendJournal(res, plan, plan.tzOffsetMin);
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

// POST /api/plan/strava-sync → trae las carreras de Strava desde el inicio del plan
router.post('/strava-sync', auth, async (req, res) => {
  try {
    const plan = await activePlan(req, res);
    if (!plan) return;
    if (!hasStrava(req.user)) return res.status(409).json({ error: 'Conecta Strava primero', code: 'STRAVA_NOT_CONNECTED' });
    const { added, seen } = await syncStrava(req.user, plan);
    plan.markModified('sessions');
    await plan.save();
    await sendJournal(res, plan, plan.tzOffsetMin, { added, seen });
  } catch (error) {
    if (error instanceof StravaError) return res.status(error.status).json({ error: error.message });
    const status = error.response?.status;
    if (status === 429) return res.status(429).json({ error: 'Strava limitó las peticiones. Intenta en 15 minutos.' });
    if (status === 401) return res.status(401).json({ error: 'La conexión con Strava expiró, vuelve a conectar', code: 'STRAVA_NOT_CONNECTED' });
    res.status(500).json({ error: 'No se pudo sincronizar con Strava' });
  }
});

module.exports = router;
