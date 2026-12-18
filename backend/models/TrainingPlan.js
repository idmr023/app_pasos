const mongoose = require('mongoose');

// Plan de entrenamiento generado por services/planGenerator.js. Un plan
// activo por usuario; las fechas son 'YYYY-MM-DD' en hora local.
const planSessionSchema = new mongoose.Schema({
  date: { type: String, required: true },
  week: Number,
  type: { type: String, enum: ['easy', 'long', 'tempo', 'intervals', 'quality', 'technique', 'recovery', 'race', 'rest'], default: 'easy' },
  distanceKm: Number,
  title: String,
  description: String,
  done: { type: Boolean, default: false },
  doneKm: Number,
  sessionCode: String,
  gymRoutine: String, // día combinado: después (o antes) de correr toca esta rutina de gimnasio
  custom: Boolean, // el coach la ajustó solo para este atleta (solicitud de cambio): no la pisa el plan del grupo
}, { _id: true });

// Bitácora: cada entreno registrado (carrera de la app, .gpx, Strava o manual).
const logEntrySchema = new mongoose.Schema({
  date: { type: String, required: true },
  km: { type: Number, required: true },
  durationSec: Number,
  source: { type: String, enum: ['app', 'gpx', 'strava', 'manual'], default: 'manual' },
  externalId: String, // app:<código>, strava:<id>, gpx:<hash>: evita duplicados
  name: String,
  planSessionId: String,
}, { _id: true, timestamps: { createdAt: true, updatedAt: false } });

const trainingPlanSchema = new mongoose.Schema({
  user: { type: mongoose.Schema.Types.ObjectId, ref: 'User', required: true, index: true },
  goalKm: { type: Number, required: true },
  goalLabel: String,
  raceName: { type: String, default: '', maxlength: 80 },
  raceDate: { type: String, required: true },
  startDate: { type: String, required: true },
  daysPerWeek: Number,
  tzOffsetMin: { type: Number, default: -300 }, // Lima por defecto
  weeks: [{ index: Number, phase: String, weekStart: String, targetKm: Number, _id: false }],
  sessions: [planSessionSchema],
  // Días solo de gimnasio (sin km): el coach los cuenta como día de entreno,
  // no de descanso. Los días combinados van en sessions[].gymRoutine.
  gymDays: [{ date: { type: String, required: true }, routine: { type: String, default: 'Gimnasio', maxlength: 60 }, _id: false }],
  log: [logEntrySchema],
  stravaSyncedAt: Date,
  active: { type: Boolean, default: true },
  source: { type: String, enum: ['generated', 'imported', 'coach'], default: 'generated' }, // imported = hoja propia; coach = plan de un grupo
  group: { type: mongoose.Schema.Types.ObjectId, ref: 'TrainingGroup', default: null }, // grupo cuyo plan sigue (se actualiza cuando el coach lo cambia)
}, { timestamps: true });

trainingPlanSchema.index({ user: 1, active: 1 });

module.exports = mongoose.model('TrainingPlan', trainingPlanSchema);
