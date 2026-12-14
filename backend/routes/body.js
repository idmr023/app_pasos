const express = require('express');
const auth = require('../middleware/auth');
const BodyEntry = require('../models/BodyEntry');
const BodyProfile = require('../models/BodyProfile');
const User = require('../models/User');
const { normalizeEntry, isDate, trendSeries } = require('../utils/bodyStats');
const { localDateStr } = require('../services/planGenerator');
const { loadBody } = require('../services/bodyLog');

// Peso y medidas (Sprint 8, fase 5a): registro diario, tendencia, objetivo
// y permiso para el coach. Ver docs/BODY.md.

const router = express.Router();
const MAX_ENTRIES = 3000;

function tzOf(v) {
  const tz = parseInt(v, 10);
  return Number.isFinite(tz) && Math.abs(tz) <= 14 * 60 ? tz : -300;
}

function fail(res, status, error) {
  res.status(status).json({ error });
}

// Último peso registrado → User.weight (lo usan el Coach IA y el perfil).
async function syncUserWeight(userId) {
  const last = await BodyEntry.findOne({ user: userId, weightKg: { $ne: null } }).sort({ date: -1 }).select('weightKg').lean();
  if (last) await User.updateOne({ _id: userId }, { $set: { weight: last.weightKg } });
}

// GET /api/body?days=180&tz → { today, from, profile, summary, entries }
router.get('/', auth, async (req, res) => {
  try {
    const days = Math.min(730, Math.max(7, parseInt(req.query.days, 10) || 180));
    res.json(await loadBody(req.user._id, { tz: tzOf(req.query.tz), days }));
  } catch (error) {
    fail(res, 500, error.message);
  }
});

// PUT /api/body/profile { heightCm?, goalWeightKg? (null quita el objetivo), goalDate?, shareWithCoach? }
router.put('/profile', auth, async (req, res) => {
  try {
    const b = req.body || {};
    const set = {};
    if (b.heightCm !== undefined) {
      const h = Number(b.heightCm);
      if (!Number.isFinite(h) || h < 100 || h > 250) return fail(res, 400, 'La altura debe estar entre 100 y 250 cm');
      await User.updateOne({ _id: req.user._id }, { $set: { height: Math.round(h) } });
    }
    if (b.goalWeightKg !== undefined) {
      if (b.goalWeightKg === null || b.goalWeightKg === '') {
        Object.assign(set, { goalWeightKg: null, goalDate: null, goalStartKg: null });
      } else {
        const g = Number(b.goalWeightKg);
        if (!Number.isFinite(g) || g < 25 || g > 350) return fail(res, 400, 'El objetivo debe estar entre 25 y 350 kg');
        set.goalWeightKg = Math.round(g * 10) / 10;
        // Punto de partida = tendencia actual (para el % de avance).
        const entries = await BodyEntry.find({ user: req.user._id, weightKg: { $ne: null } })
          .sort({ date: -1 }).limit(120).select('date weightKg').lean();
        const series = trendSeries(entries);
        set.goalStartKg = series.length ? series[series.length - 1].trend : null;
      }
    }
    if (b.goalDate !== undefined && set.goalWeightKg !== null) {
      if (b.goalDate === null || b.goalDate === '') set.goalDate = null;
      else if (!isDate(b.goalDate)) return fail(res, 400, 'Fecha del objetivo inválida');
      else set.goalDate = b.goalDate;
    }
    if (typeof b.shareWithCoach === 'boolean') set.shareWithCoach = b.shareWithCoach;
    if (Object.keys(set).length) {
      await BodyProfile.updateOne({ user: req.user._id }, { $set: set }, { upsert: true });
    }
    res.json(await loadBody(req.user._id, { tz: tzOf(req.query.tz) }));
  } catch (error) {
    fail(res, 500, error.message);
  }
});

// POST /api/body/entries { date?, weightKg?, bodyFatPct?, waistCm?, …, note? }
// Un registro por día: si ya hay uno esa fecha, se reemplaza.
router.post('/entries', auth, async (req, res) => {
  try {
    const today = localDateStr(new Date(), tzOf(req.query.tz ?? req.body?.tz));
    let entry;
    try {
      entry = normalizeEntry(req.body, { today });
    } catch (e) {
      return fail(res, 400, e.message);
    }
    const exists = await BodyEntry.exists({ user: req.user._id, date: entry.date });
    if (!exists && (await BodyEntry.countDocuments({ user: req.user._id })) >= MAX_ENTRIES) {
      return fail(res, 400, `Máximo ${MAX_ENTRIES} registros`);
    }
    await BodyEntry.updateOne({ user: req.user._id, date: entry.date }, { $set: entry }, { upsert: true });
    await syncUserWeight(req.user._id);
    res.status(exists ? 200 : 201).json({ replaced: !!exists, ...(await loadBody(req.user._id, { tz: tzOf(req.query.tz) })) });
  } catch (error) {
    fail(res, 500, error.message);
  }
});

// DELETE /api/body/entries/:date
router.delete('/entries/:date', auth, async (req, res) => {
  try {
    if (!isDate(req.params.date)) return fail(res, 404, 'Registro no encontrado');
    const r = await BodyEntry.deleteOne({ user: req.user._id, date: req.params.date });
    if (!r.deletedCount) return fail(res, 404, 'Registro no encontrado');
    await syncUserWeight(req.user._id);
    res.json({ success: true });
  } catch (error) {
    fail(res, 500, error.message);
  }
});

module.exports = router;
