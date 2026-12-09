const express = require('express');
const auth = require('../middleware/auth');
const TrainingPlan = require('../models/TrainingPlan');
const TrackingSession = require('../models/TrackingSession');
const { generatePlan, sessionForDate, planProgress, localDateStr, patternFromTemplate } = require('../services/planGenerator');
const { parsePlanTable, buildImportedPlan } = require('../services/planImport');
const RunnerProfile = require('../models/RunnerProfile');
const { addLogEntry, removeLogEntry, buildJournal, entryFromStrava } = require('../services/planJournal');
const { getStravaAccessToken, stravaGet, StravaError, hasStrava } = require('../services/stravaClient');

// Plan de entrenamiento con calendario. Las sesiones se marcan solas al
// cerrar una carrera ese día (runPostProcess) o a mano. Ver docs/RUN_FEATURES.md.

const router = express.Router();

function tzOf(v, fallback = -300) {
  const tz = parseInt(v, 10);
  return Number.isFinite(tz) && Math.abs(tz) <= 14 * 60 ? tz : fallback;
}

function view(plan, today) {
  if (!plan) return null;
  const p = plan.toObject ? plan.toObject() : plan;
  return {
    _id: p._id,
    goalKm: p.goalKm,
    goalLabel: p.goalLabel,
    raceName: p.raceName,
    raceDate: p.raceDate,
    startDate: p.startDate,
    daysPerWeek: p.daysPerWeek,
    weeks: p.weeks,
    sessions: p.sessions,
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
    res.json({ success: true, today, plan: view(plan, today) });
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
    const runs = await TrackingSession.find({ runner: req.user._id, status: 'completed', deletedAt: null, startedAt: { $gte: since } })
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
    const { sessions, skipped } = parsePlanTable(text, { defaultYear: Number.isFinite(year) ? year : undefined });
    let gen;
    try {
      gen = buildImportedPlan(sessions, { raceDate: req.body?.raceDate, goalKm: req.body?.goalKm });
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
    res.json({ success: true, today, plan: view(plan, today) });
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

/**
 * Agrega a la bitácora las carreras grabadas en la app dentro del plan que
 * aún no estén (planes creados antes de la bitácora) y quita las de
 * carreras eliminadas. Devuelve true si cambió algo.
 */
async function syncAppRuns(plan) {
  const tz = plan.tzOffsetMin ?? -300;
  const from = new Date(Date.parse(`${plan.startDate}T00:00:00Z`) - tz * 60000 - 86400000);
  const to = new Date(Date.parse(`${plan.raceDate}T23:59:59Z`) - tz * 60000 + 86400000);
  const runs = await TrackingSession.find({
    runner: plan.user, status: 'completed', deletedAt: null, startedAt: { $gte: from, $lte: to }, totalDistance: { $gte: 0.1 },
  }).select('code title startedAt endedAt totalDistance').lean();
  const alive = new Set(runs.map((r) => `app:${r.code}`));
  let changed = false;
  for (const e of [...(plan.log || [])]) {
    if (e.source === 'app' && !alive.has(e.externalId)) { removeLogEntry(plan, e._id); changed = true; }
  }
  for (const r of runs) {
    const date = localDateStr(r.startedAt, tz);
    if (date < plan.startDate || date > plan.raceDate) continue;
    const durationSec = r.endedAt ? Math.round((new Date(r.endedAt) - new Date(r.startedAt)) / 1000) : null;
    const res = addLogEntry(plan, { date, km: r.totalDistance, durationSec, source: 'app', externalId: `app:${r.code}`, name: r.title || 'Carrera en la app' });
    if (res.added) changed = true;
  }
  return changed;
}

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
    const token = await getStravaAccessToken(req.user);
    const tz = plan.tzOffsetMin ?? -300;
    const after = Math.floor((Date.parse(`${plan.startDate}T00:00:00Z`) - tz * 60000) / 1000) - 86400;
    let added = 0;
    let seen = 0;
    for (let page = 1; page <= 3; page++) {
      const acts = await stravaGet(token, '/athlete/activities', { after, page, per_page: 100 });
      for (const act of acts) {
        const entry = entryFromStrava(act);
        if (!entry || entry.date < plan.startDate || entry.date > plan.raceDate) continue;
        seen++;
        if (addLogEntry(plan, entry).added) added++;
      }
      if (acts.length < 100) break;
    }
    plan.stravaSyncedAt = new Date();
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
