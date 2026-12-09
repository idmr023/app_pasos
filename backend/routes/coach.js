const express = require('express');
const auth = require('../middleware/auth');
const RunnerProfile = require('../models/RunnerProfile');
const WeeklyCheckin = require('../models/WeeklyCheckin');
const { sanitizeProfile, sanitizeCheckin } = require('../utils/runnerProfile');
const { buildSnapshot, defaultWeekStart } = require('../services/coachSnapshot');
const { coachWeek, formatReply, mondayOf } = require('../services/weeklyCoach');

// Coach de maratón: perfil del corredor + check-in del domingo + veredicto
// semanal (seguir / mantener / bajar / parar / no entrenar) + bitácora del
// running (historial de check-ins). Ver docs/RUNNING_COACH.md.

const router = express.Router();
const DATE = /^\d{4}-\d{2}-\d{2}$/;

function tzOf(v) {
  const tz = parseInt(v, 10);
  return Number.isFinite(tz) && Math.abs(tz) <= 14 * 60 ? tz : -300;
}
const firstName = (u) => String(u?.displayName || u?.username || '').trim().split(/\s+/)[0] || null;

// ───── Perfil ─────

router.get('/profile', auth, async (req, res) => {
  try {
    const profile = await RunnerProfile.findOne({ user: req.user._id }).lean();
    res.json({ success: true, profile });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

// PUT /api/coach/profile → reemplaza el perfil completo (la app manda todo).
router.put('/profile', auth, async (req, res) => {
  try {
    const data = sanitizeProfile(req.body || {});
    if (data.easyHrMin && data.easyHrMax && data.easyHrMin > data.easyHrMax) {
      return res.status(400).json({ error: 'La FC suave mínima no puede ser mayor que la máxima' });
    }
    const profile = await RunnerProfile.findOneAndReplace(
      { user: req.user._id },
      { user: req.user._id, ...data },
      { upsert: true, new: true, runValidators: true }
    ).lean();
    res.json({ success: true, profile });
  } catch (error) {
    if (error.name === 'ValidationError') return res.status(400).json({ error: error.message });
    res.status(500).json({ error: error.message });
  }
});

// ───── Check-in semanal ─────

async function evaluate(req, weekStart, checkin) {
  const tz = tzOf(req.query.tz ?? req.body?.tzOffsetMin);
  const runner = await RunnerProfile.findOne({ user: req.user._id }).lean();
  const snapshot = await buildSnapshot(req.user._id, { weekStart, tz, runner });
  const decision = coachWeek({ ...snapshot, checkin: checkin || {}, profile: runner || {} });
  const reply = formatReply(decision, { name: firstName(req.user) });
  return { snapshot, decision, reply, runner };
}

// GET /api/coach/weekly?week=YYYY-MM-DD&tz=-300 → datos automáticos + check-in guardado + veredicto
router.get('/weekly', auth, async (req, res) => {
  try {
    const tz = tzOf(req.query.tz);
    const weekStart = DATE.test(String(req.query.week || '')) ? mondayOf(req.query.week) : defaultWeekStart(new Date(), tz);
    const saved = await WeeklyCheckin.findOne({ user: req.user._id, weekStart }).lean();
    const { snapshot, decision, reply, runner } = await evaluate(req, weekStart, saved);
    res.json({ success: true, weekStart, snapshot, checkin: saved, decision, reply, hasProfile: !!runner });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

// POST /api/coach/weekly { weekStart, pains, sleepAvg, sick, nextEvents, notes, tzOffsetMin }
router.post('/weekly', auth, async (req, res) => {
  try {
    const tz = tzOf(req.body?.tzOffsetMin);
    const weekStart = DATE.test(String(req.body?.weekStart || '')) ? mondayOf(req.body.weekStart) : defaultWeekStart(new Date(), tz);
    const data = sanitizeCheckin(req.body || {});
    const { snapshot, decision, reply } = await evaluate(req, weekStart, data);
    const checkin = await WeeklyCheckin.findOneAndUpdate(
      { user: req.user._id, weekStart },
      { $set: { ...data, snapshot, decision, reply } },
      { upsert: true, new: true, setDefaultsOnInsert: true }
    ).lean();
    res.json({ success: true, weekStart, snapshot, checkin, decision, reply });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

// GET /api/coach/checkins?limit=26 → bitácora del running (más reciente primero)
router.get('/checkins', auth, async (req, res) => {
  try {
    const limit = Math.min(Math.max(parseInt(req.query.limit, 10) || 26, 1), 104);
    const list = await WeeklyCheckin.find({ user: req.user._id }).sort({ weekStart: -1 }).limit(limit).lean();
    res.json({
      success: true,
      checkins: list.map((c) => ({
        _id: c._id,
        weekStart: c.weekStart,
        verdict: c.decision?.verdict || null,
        why: c.decision?.why || '',
        reply: c.reply || '',
        pains: c.pains || [],
        sleepAvg: c.sleepAvg ?? null,
        sick: c.sick || {},
        notes: c.notes || '',
        kmDone: c.snapshot?.kmDone ?? null,
        kmPlanned: c.snapshot?.kmPlanned ?? null,
        acwr: c.snapshot?.training?.acwr ?? null,
        tsb: c.snapshot?.training?.tsb ?? null,
        vdot: c.snapshot?.training?.vdot ?? null,
        risk: c.snapshot?.injuryRisk?.level || null,
      })),
    });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

router.delete('/checkins/:id', auth, async (req, res) => {
  try {
    const r = await WeeklyCheckin.deleteOne({ _id: req.params.id, user: req.user._id });
    if (!r.deletedCount) return res.status(404).json({ error: 'Check-in no encontrado' });
    res.json({ success: true });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

module.exports = router;
