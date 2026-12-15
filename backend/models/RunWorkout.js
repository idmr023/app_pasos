const mongoose = require('mongoose');

// Rutina de resistencia (plantilla reutilizable) de correr, trail, bici o natación: "15' suave + 6×800 m a 4:30
// rec 2' + 10' suave". Cada vez que la haces queda una sesión de
// Entrenamiento ligada (`TrainingSession.runWorkout`) y así se ve el progreso
// de la misma rutina en el tiempo. Ver docs/TRAINING.md.

const stepSchema = new mongoose.Schema({
  // drill = técnica (sobre todo natación).
  kind: { type: String, enum: ['warmup', 'run', 'interval', 'cooldown', 'drill'], required: true },
  repeat: { type: Number, min: 1, max: 50, default: 1 },     // solo interval
  distanceKm: { type: Number, min: 0, max: 100, default: null },
  durationMin: { type: Number, min: 0, max: 600, default: null },
  target: { type: String, maxlength: 40, default: '' },       // "4:30", "Z2", "suave", "RPE 8"
  restDistanceKm: { type: Number, min: 0, max: 10, default: null },
  restDurationMin: { type: Number, min: 0, max: 30, default: null },
  restTarget: { type: String, maxlength: 40, default: '' },   // "trote", "caminando"
  note: { type: String, maxlength: 120, default: '' },
  // Trail: desnivel positivo del paso.
  elevationGainM: { type: Number, min: 0, max: 5000, default: null },
  // Natación: estilo, material y "sales cada" (segundos, por repetición).
  stroke: { type: String, enum: ['', 'free', 'back', 'breast', 'fly', 'im', 'kick', 'choice'], default: '' },
  equipment: { type: [String], default: [] },
  sendOffSec: { type: Number, min: 0, max: 900, default: null },
}, { _id: false });

const runWorkoutSchema = new mongoose.Schema({
  user: { type: mongoose.Schema.Types.ObjectId, ref: 'User', required: true },
  name: { type: String, required: true, trim: true, maxlength: 60 },
  // Deporte de la rutina (mismo nombre que TrainingSession.sport).
  sport: { type: String, enum: ['run', 'trail', 'ride', 'swim'], default: 'run' },
  poolLengthM: { type: Number, enum: [25, 50, null], default: null }, // solo natación
  type: {
    type: String,
    enum: ['easy', 'long', 'tempo', 'intervals', 'fartlek', 'hills', 'recovery', 'race', 'technique', 'other'],
    default: 'easy',
  },
  steps: { type: [stepSchema], default: [] },
  notes: { type: String, maxlength: 500, default: '' },
}, { timestamps: true });

runWorkoutSchema.index({ user: 1, name: 1 }, { unique: true });

module.exports = mongoose.model('RunWorkout', runWorkoutSchema);
