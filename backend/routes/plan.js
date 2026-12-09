const express = require('express');
const auth = require('../middleware/auth');
const TrainingPlan = require('../models/TrainingPlan');
const TrackingSession = require('../models/TrackingSession');
const { generatePlan, sessionForDate, planProgress, localDateStr } = require('../services/planGenerator');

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

    let gen;
    try {
      gen = generatePlan({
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

module.exports = router;
