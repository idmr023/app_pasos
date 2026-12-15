const mongoose = require('mongoose');

const workoutExerciseSchema = new mongoose.Schema({
  exercise: {
    type: String,
    required: true
  },
  exerciseName: String,
  setsCompleted: {
    type: Number,
    default: 0
  },
  repsCompleted: {
    type: String,
    default: ''
  },
  weightKg: {
    type: Number,
    default: 0
  },
  // Detalle real por serie (opcional: versiones antiguas de la app no lo envían)
  setLogs: [{
    _id: false,
    weightKg: { type: Number, default: 0 },
    reps: { type: Number, default: 0 },
    seconds: { type: Number, default: 0 },
    rir: { type: Number, default: null }, // repeticiones en reserva (solo calibración); -1 = no llegó
    // Calentamiento y drop set no cuentan para récords ni progresión (utils/workoutSets.js).
    type: { type: String, enum: ['normal', 'warmup', 'drop', 'failure'], default: 'normal' }
  }]
});

const workoutSchema = new mongoose.Schema({
  user: {
    type: mongoose.Schema.Types.ObjectId,
    ref: 'User',
    required: true
  },
  routine: {
    type: mongoose.Schema.Types.ObjectId,
    ref: 'Routine',
    default: null
  },
  routineName: {
    type: String,
    default: ''
  },
  date: {
    type: Date,
    required: true
  },
  duration: {
    type: Number,
    default: 0
  },
  exercises: [workoutExerciseSchema]
}, {
  timestamps: true
});

workoutSchema.index({ user: 1, date: -1 });

module.exports = mongoose.model('Workout', workoutSchema);