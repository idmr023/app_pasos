const mongoose = require('mongoose');

// Perfil de corredor que llena cada usuario (datos, lesiones, objetivo,
// ritmos, semana tipo, aprendizajes). Lo usa el coach semanal
// (services/weeklyCoach.js) y el Coach del chat. Ver docs/RUNNING_COACH.md.

const DAY_KINDS = ['rest', 'easy', 'quality', 'long', 'gym', 'technique', 'cross'];

const markSchema = new mongoose.Schema({
  label: { type: String, maxlength: 60 },        // "Media maratón", "Marcona Wind Trail 35K"
  distanceKm: Number,
  time: { type: String, maxlength: 12 },         // "2:23:02" o ritmo "5:50/km"
  date: String,                                  // YYYY-MM-DD
  notes: { type: String, maxlength: 200 },
}, { _id: true });

const injurySchema = new mongoose.Schema({
  zone: { type: String, required: true, maxlength: 40 },   // rodilla, tobillo…
  side: { type: String, enum: ['derecha', 'izquierda', 'ambas', 'na'], default: 'na' },
  diagnosis: { type: String, maxlength: 200 },
  worseWith: { type: String, maxlength: 100 },             // "bajadas"
  status: { type: String, enum: ['active', 'recovering', 'resolved'], default: 'active' },
  since: String,
  notes: { type: String, maxlength: 300 },
}, { _id: true });

const rangeSchema = { type: [String], default: undefined }; // ['7:30', '8:00'] min/km

const runnerProfileSchema = new mongoose.Schema({
  user: { type: mongoose.Schema.Types.ObjectId, ref: 'User', required: true, unique: true },
  birthDate: String,
  runningSince: String,       // YYYY-MM
  city: { type: String, maxlength: 60 },
  hrMax: Number,
  easyHrMin: Number,
  easyHrMax: Number,          // por encima de esto (+ margen) un rodaje es "rápido"
  fastHr: Number,             // umbral explícito de "vas rápido" (p. ej. 160)
  sleepHours: Number,
  physicalJob: { type: Boolean, default: false },
  lowBudget: { type: Boolean, default: false },
  notes: { type: String, maxlength: 600 },
  marks: [markSchema],
  injuries: [injurySchema],
  goal: {
    raceName: { type: String, maxlength: 80 },
    raceDate: String,
    distanceKm: Number,
    targetMin: String,        // "5:00"
    targetMax: String,        // "5:15"
    priority: { type: String, maxlength: 120 },   // "llegar sano y terminar fuerte"
  },
  paces: { easy: rangeSchema, marathon: rangeSchema, tempo: rangeSchema },
  // 7 días, lunes primero.
  weekTemplate: {
    type: [new mongoose.Schema({ kind: { type: String, enum: DAY_KINDS, default: 'rest' }, label: { type: String, maxlength: 80 } }, { _id: false })],
    default: undefined,
  },
  lessons: { type: [String], default: [] },
  fueling: { carbsPerHour: Number, products: { type: String, maxlength: 200 } },
  rules: {
    trailUntil: String,       // trail técnico hasta esta fecha
    trailEveryWeeks: Number,
    asphaltFrom: String,      // fondos en asfalto desde esta fecha
    summerEarly: { type: Boolean, default: true },
  },
  specialDays: [{ date: String, label: { type: String, maxlength: 80 }, km: Number, kind: { type: String, enum: DAY_KINDS, default: 'long' }, _id: false }],
}, { timestamps: true });

runnerProfileSchema.statics.DAY_KINDS = DAY_KINDS;

module.exports = mongoose.model('RunnerProfile', runnerProfileSchema);
