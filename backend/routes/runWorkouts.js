const express = require('express');
const mongoose = require('mongoose');
const auth = require('../middleware/auth');
const RunWorkout = require('../models/RunWorkout');
const TrainingSession = require('../models/TrainingSession');
const RunnerProfile = require('../models/RunnerProfile');
const { sanitizeWorkout, summarize, estimate, workoutProgress, paceToMin, SPORTS } = require('../services/runWorkouts');

// Rutinas de resistencia (correr, trail, bici, natación; plantillas): CRUD + progreso de cada rutina con las
// sesiones de Entrenamiento ligadas. Ver docs/TRAINING.md.

const router = express.Router();

async function easyPaceOf(userId) {
  const p = await RunnerProfile.findOne({ user: userId }).select('paces').lean();
  const r = p?.paces?.easy;
  const a = paceToMin(r?.[0]);
  const b = paceToMin(r?.[1]);
  return a && b ? (a + b) / 2 : 6.5;
}

// ?sport=run también trae las rutinas viejas sin deporte.
function sportFilter(user, sport) {
  if (!SPORTS.includes(sport)) return { user };
  return sport === 'run' ? { user, sport: { $in: ['run', null] } } : { user, sport };
}

function view(w, easyPace, extra = {}) {
  const sport = w.sport || 'run';
  return { ...w, sport, summary: summarize(w.steps, sport), estimate: estimate(w.steps, easyPace, sport), ...extra };
}

router.get('/', auth, async (req, res) => {
  try {
    const [list, easyPace, stats] = await Promise.all([
      RunWorkout.find(sportFilter(req.user._id, req.query.sport)).sort({ updatedAt: -1 }).lean(),
      easyPaceOf(req.user._id),
      TrainingSession.aggregate([
        { $match: { user: req.user._id, runWorkout: { $ne: null } } },
        { $group: { _id: '$runWorkout', count: { $sum: 1 }, last: { $max: '$startDate' } } },
      ]),
    ]);
    const byId = new Map(stats.map((s) => [String(s._id), s]));
    res.json({ workouts: list.map((w) => view(w, easyPace, { timesDone: byId.get(String(w._id))?.count || 0, lastDone: byId.get(String(w._id))?.last || null })) });
  } catch (error) {
    res.status(500).json({ error: 'Error al obtener rutinas de correr' });
  }
});

router.post('/', auth, async (req, res) => {
  try {
    const { value, error } = sanitizeWorkout(req.body);
    if (error) return res.status(400).json({ error });
    if (await RunWorkout.exists({ user: req.user._id, name: value.name })) return res.status(409).json({ error: 'Ya tienes una rutina con ese nombre' });
    const w = await RunWorkout.create({ ...value, user: req.user._id });
    res.status(201).json({ workout: view(w.toObject(), await easyPaceOf(req.user._id)) });
  } catch (error) {
    res.status(500).json({ error: 'Error al crear la rutina' });
  }
});

// GET /api/run-workouts/:id → rutina + historial + tendencia
router.get('/:id', auth, async (req, res) => {
  try {
    if (!mongoose.isValidObjectId(req.params.id)) return res.status(404).json({ error: 'Rutina no encontrada' });
    const w = await RunWorkout.findOne({ _id: req.params.id, user: req.user._id }).lean();
    if (!w) return res.status(404).json({ error: 'Rutina no encontrada' });
    const sessions = await TrainingSession.find({ user: req.user._id, runWorkout: w._id })
      .sort({ startDate: -1 }).limit(60)
      .select('title startDate distance movingTime averageHeartRate rpe feeling source').lean();
    const progress = workoutProgress(sessions, w.sport || 'run');
    res.json({ workout: view(w, await easyPaceOf(req.user._id), { timesDone: sessions.length }), ...progress });
  } catch (error) {
    res.status(500).json({ error: 'Error al obtener la rutina' });
  }
});

router.put('/:id', auth, async (req, res) => {
  try {
    if (!mongoose.isValidObjectId(req.params.id)) return res.status(404).json({ error: 'Rutina no encontrada' });
    const { value, error } = sanitizeWorkout(req.body);
    if (error) return res.status(400).json({ error });
    if (await RunWorkout.exists({ user: req.user._id, name: value.name, _id: { $ne: req.params.id } })) {
      return res.status(409).json({ error: 'Ya tienes una rutina con ese nombre' });
    }
    const w = await RunWorkout.findOneAndUpdate({ _id: req.params.id, user: req.user._id }, { $set: value }, { new: true, runValidators: true }).lean();
    if (!w) return res.status(404).json({ error: 'Rutina no encontrada' });
    res.json({ workout: view(w, await easyPaceOf(req.user._id)) });
  } catch (error) {
    res.status(500).json({ error: 'Error al actualizar la rutina' });
  }
});

router.delete('/:id', auth, async (req, res) => {
  try {
    if (!mongoose.isValidObjectId(req.params.id)) return res.status(404).json({ error: 'Rutina no encontrada' });
    const r = await RunWorkout.deleteOne({ _id: req.params.id, user: req.user._id });
    if (!r.deletedCount) return res.status(404).json({ error: 'Rutina no encontrada' });
    // Las sesiones se quedan; solo pierden el enlace.
    await TrainingSession.updateMany({ user: req.user._id, runWorkout: req.params.id }, { $set: { runWorkout: null } });
    res.json({ success: true });
  } catch (error) {
    res.status(500).json({ error: 'Error al eliminar la rutina' });
  }
});

module.exports = router;
