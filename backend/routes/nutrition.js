const express = require('express');
const auth = require('../middleware/auth');
const User = require('../models/User');
const TrainingPlan = require('../models/TrainingPlan');
const TrackingSession = require('../models/TrackingSession');
const NutritionPlan = require('../models/NutritionPlan');
const NutritionDay = require('../models/NutritionDay');
const { localDateStr } = require('../services/planGenerator');
const { isDate } = require('../utils/bodyStats');
const {
  dayKindFor, dailyTargets, sumMeals, normalizeMeal, normalizeNutritionPlan, templateFor,
  raceFuelPlan, addDays, daysBetween, KIND_LABEL,
} = require('../utils/nutritionStats');

// Nutrición (Sprint 9, fase 5b): objetivos del día según el plan y el peso,
// registro de comidas y agua, plan de comidas importado con el prompt y plan
// de carrera (carga, desayuno, geles, líquidos). Ver docs/NUTRITION.md.

const router = express.Router();
const DEFAULT_PACE_MIN = 6.5; // min/km si no hay carreras recientes
const RACE_WINDOW_DAYS = 14;

function tzOf(v) {
  const tz = parseInt(v, 10);
  return Number.isFinite(tz) && Math.abs(tz) <= 14 * 60 ? tz : -300;
}

function fail(res, status, error) {
  res.status(status).json({ error });
}

/** Ritmo medio (min/km) de las últimas 10 carreras de 30 días. */
async function recentPace(userId, now = new Date()) {
  const runs = await TrackingSession.find({
    runner: userId, status: 'completed', deletedAt: null, sport: { $ne: 'ride' }, totalDistance: { $gte: 1 }, startedAt: { $gte: new Date(now - 30 * 86400000) },
  }).sort({ startedAt: -1 }).limit(10).select('avgPace').lean();
  const paces = runs.map((r) => r.avgPace).filter((p) => Number.isFinite(p) && p >= 2.5 && p <= 15);
  return paces.length ? paces.reduce((s, p) => s + p, 0) / paces.length : null;
}

function planView(p) {
  if (!p) return null;
  const days = {};
  for (const [k, v] of Object.entries(p.days || {})) if (Array.isArray(v) && v.length) days[k] = v;
  // Si lo planificó un coach (source 'coach'), su nombre cuando viene poblado.
  const byCoach = p.source === 'coach';
  const coach = byCoach ? { name: p.coach?.displayName || p.coach?.username || 'Tu coach' } : null;
  return { days, gel: p.gel?.name || p.gel?.carbsG ? p.gel : null, notes: p.notes || '', source: p.source, coach, updatedAt: p.updatedAt };
}

function raceInputs({ plan, pace, query = {}, gel }) {
  const distanceKm = Number(query.distanceKm) > 0 ? Number(query.distanceKm) : plan?.goalKm || null;
  const paceMin = pace || DEFAULT_PACE_MIN;
  const targetMin = Number(query.targetMin) > 0 ? Number(query.targetMin) : distanceKm ? Math.round(distanceKm * paceMin) : null;
  const gelCarbsG = Number(query.gelCarbsG) > 0 ? Number(query.gelCarbsG) : gel?.carbsG || 25;
  return { distanceKm, targetMin, gelCarbsG, estimated: !(Number(query.targetMin) > 0), paceMin: Math.round(paceMin * 100) / 100 };
}

// GET /api/nutrition/day?date&tz → objetivos, plan de comidas del tipo de
// día, lo registrado, totales y, si la carrera está a ≤ 14 días, su plan.
router.get('/day', auth, async (req, res) => {
  try {
    const tz = tzOf(req.query.tz);
    const now = new Date();
    const today = localDateStr(now, tz);
    const date = isDate(req.query.date) ? req.query.date : today;
    const [user, plan, nPlan, log, pace] = await Promise.all([
      User.findById(req.user._id).select('weight').lean(),
      TrainingPlan.findOne({ user: req.user._id, active: true }).select('goalKm raceName raceDate sessions').lean(),
      NutritionPlan.findOne({ user: req.user._id }).populate('coach', 'displayName username').lean(),
      NutritionDay.findOne({ user: req.user._id, date }).lean(),
      recentPace(req.user._id, now),
    ]);
    const weightKg = user?.weight > 0 ? user.weight : null;
    const session = plan?.sessions?.find((s) => s.date === date && s.type !== 'rest') || null;
    const kind = dayKindFor(session, { date, raceDate: plan?.raceDate, goalKm: plan?.goalKm });
    const runMin = session?.distanceKm ? session.distanceKm * (pace || DEFAULT_PACE_MIN) : 0;
    const meals = log?.meals || [];
    let race = null;
    if (plan?.raceDate) {
      const daysTo = daysBetween(date, plan.raceDate);
      if (daysTo >= 0 && daysTo <= RACE_WINDOW_DAYS) {
        const inp = raceInputs({ plan, pace, gel: nPlan?.gel });
        race = { raceName: plan.raceName || 'Tu carrera', daysTo, estimated: inp.estimated, ...raceFuelPlan({ ...inp, weightKg, raceDate: plan.raceDate }) };
      }
    }
    res.json({
      date,
      today,
      kind,
      kindLabel: KIND_LABEL[kind],
      session: session ? { type: session.type, title: session.title, distanceKm: session.distanceKm } : null,
      weightKg,
      targets: dailyTargets({ weightKg, kind, runMin }),
      template: nPlan ? templateFor(planView(nPlan).days, kind) : null,
      hasPlan: !!nPlan,
      planCoach: planView(nPlan)?.coach?.name || null, // plan de comidas hecho por su coach
      planNotes: nPlan?.notes || '',
      gel: planView(nPlan)?.gel || null,
      log: { meals, waterMl: log?.waterMl || 0, note: log?.note || '' },
      totals: sumMeals(meals),
      race,
    });
  } catch (error) {
    fail(res, 500, error.message);
  }
});

function checkDate(req, res) {
  const date = req.params.date;
  const today = localDateStr(new Date(), tzOf(req.query.tz));
  if (!isDate(date)) { fail(res, 400, 'Fecha inválida'); return null; }
  if (date > addDays(today, 7)) { fail(res, 400, 'Solo hasta 7 días adelante'); return null; }
  if (date < addDays(today, -730)) { fail(res, 400, 'Fecha demasiado antigua'); return null; }
  return date;
}

// PUT /api/nutrition/days/:date { meals?, waterMl?, note? } → reemplaza esas partes del día
router.put('/days/:date', auth, async (req, res) => {
  try {
    const date = checkDate(req, res);
    if (!date) return;
    const b = req.body || {};
    const set = {};
    if (b.meals !== undefined) {
      if (!Array.isArray(b.meals)) return fail(res, 400, 'meals debe ser una lista');
      set.meals = b.meals.slice(0, 20)
        .map((m) => { const n = normalizeMeal(m); return n && { ...n, fromPlan: m.fromPlan === true }; })
        .filter(Boolean);
    }
    if (b.waterMl !== undefined) {
      const w = Number(b.waterMl);
      if (!Number.isFinite(w) || w < 0 || w > 10000) return fail(res, 400, 'Agua entre 0 y 10000 ml');
      set.waterMl = Math.round(w);
    }
    if (typeof b.note === 'string') set.note = b.note.trim().slice(0, 200);
    if (!Object.keys(set).length) return fail(res, 400, 'Nada que guardar');
    const doc = await NutritionDay.findOneAndUpdate({ user: req.user._id, date }, { $set: set }, { upsert: true, new: true }).lean();
    res.json({ log: { meals: doc.meals, waterMl: doc.waterMl, note: doc.note }, totals: sumMeals(doc.meals) });
  } catch (error) {
    fail(res, 500, error.message);
  }
});

// POST /api/nutrition/days/:date/water { ml } → suma (o resta) agua; nunca < 0 ni > 10 L
router.post('/days/:date/water', auth, async (req, res) => {
  try {
    const date = checkDate(req, res);
    if (!date) return;
    const ml = Math.round(Number(req.body?.ml));
    if (!Number.isFinite(ml) || ml === 0 || Math.abs(ml) > 2000) return fail(res, 400, 'ml entre -2000 y 2000');
    const doc = await NutritionDay.findOneAndUpdate(
      { user: req.user._id, date },
      [{ $set: { waterMl: { $min: [10000, { $max: [0, { $add: [{ $ifNull: ['$waterMl', 0] }, ml] }] }] }, meals: { $ifNull: ['$meals', []] } } }],
      { upsert: true, new: true },
    ).lean();
    res.json({ waterMl: doc.waterMl });
  } catch (error) {
    fail(res, 500, error.message);
  }
});

// GET /api/nutrition/race?distanceKm&targetMin&gelCarbsG&tz → plan de carrera
// (por defecto, la carrera del plan activo y el tiempo según tu ritmo medio).
router.get('/race', auth, async (req, res) => {
  try {
    const [user, plan, nPlan, pace] = await Promise.all([
      User.findById(req.user._id).select('weight').lean(),
      TrainingPlan.findOne({ user: req.user._id, active: true }).select('goalKm raceName raceDate').lean(),
      NutritionPlan.findOne({ user: req.user._id }).select('gel').lean(),
      recentPace(req.user._id),
    ]);
    const inp = raceInputs({ plan, pace, query: req.query, gel: nPlan?.gel });
    if (!inp.distanceKm) return fail(res, 400, 'Indica la distancia de la carrera');
    if (inp.distanceKm > 250 || inp.targetMin > 48 * 60) return fail(res, 400, 'Distancia o tiempo fuera de rango');
    const today = localDateStr(new Date(), tzOf(req.query.tz));
    const raceDate = plan?.raceDate && plan.raceDate >= today && Number(req.query.distanceKm || plan.goalKm) === plan.goalKm ? plan.raceDate : null;
    res.json({
      raceName: raceDate ? plan.raceName || 'Tu carrera' : null,
      estimated: inp.estimated,
      paceMin: inp.paceMin,
      gelName: nPlan?.gel?.name || null,
      ...raceFuelPlan({ ...inp, weightKg: user?.weight > 0 ? user.weight : null, raceDate }),
    });
  } catch (error) {
    fail(res, 500, error.message);
  }
});

// GET /api/nutrition/plan → plan de comidas (o null)
router.get('/plan', auth, async (req, res) => {
  try {
    res.json({ plan: planView(await NutritionPlan.findOne({ user: req.user._id }).populate('coach', 'displayName username').lean()) });
  } catch (error) {
    fail(res, 500, error.message);
  }
});

// PUT /api/nutrition/plan { days?, gel?, notes? } → mismo formato que la parte "nutrition" del prompt
router.put('/plan', auth, async (req, res) => {
  try {
    const b = req.body || {};
    if (b.days === undefined && b.gel === undefined && b.notes === undefined) return fail(res, 400, 'Nada que guardar');
    const parsed = normalizeNutritionPlan(b) || { days: {}, gel: null, notes: '' };
    const set = { source: 'manual', coach: null, group: null };
    if (b.days !== undefined) set.days = parsed.days;
    if (b.gel !== undefined) set.gel = parsed.gel || { name: '', carbsG: null };
    if (b.notes !== undefined) set.notes = parsed.notes;
    const doc = await NutritionPlan.findOneAndUpdate({ user: req.user._id }, { $set: set }, { upsert: true, new: true }).lean();
    res.json({ plan: planView(doc) });
  } catch (error) {
    fail(res, 500, error.message);
  }
});

// DELETE /api/nutrition/plan
router.delete('/plan', auth, async (req, res) => {
  try {
    await NutritionPlan.deleteOne({ user: req.user._id });
    res.json({ success: true });
  } catch (error) {
    fail(res, 500, error.message);
  }
});

module.exports = router;
module.exports.planView = planView;
