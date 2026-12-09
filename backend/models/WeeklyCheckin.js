const mongoose = require('mongoose');

// Check-in del domingo: lo que el corredor anota (dolor, sueño, salud,
// eventos) + la foto automática de sus datos y el veredicto del coach.
// Una por usuario y semana (weekStart = lunes de la semana que termina).

const weeklyCheckinSchema = new mongoose.Schema({
  user: { type: mongoose.Schema.Types.ObjectId, ref: 'User', required: true },
  weekStart: { type: String, required: true },
  pains: [{
    injuryId: String,
    label: { type: String, maxlength: 60 },
    level: { type: Number, min: 0, max: 10 },
    changesGait: { type: Boolean, default: false },
    days: { type: Number, min: 0, max: 7, default: 0 },
    _id: false,
  }],
  sleepAvg: Number,
  sick: { fever: { type: Boolean, default: false }, belowNeck: { type: Boolean, default: false } },
  nextEvents: [{
    date: String,
    name: { type: String, maxlength: 80 },
    km: Number,
    kind: { type: String, enum: ['race', 'trail', 'other'], default: 'race' },
    _id: false,
  }],
  notes: { type: String, maxlength: 1000 },
  snapshot: mongoose.Schema.Types.Mixed,   // datos automáticos usados
  decision: mongoose.Schema.Types.Mixed,   // veredicto, cambios, vigilar
  reply: String,                           // texto del coach
}, { timestamps: true });

weeklyCheckinSchema.index({ user: 1, weekStart: -1 }, { unique: true });

module.exports = mongoose.model('WeeklyCheckin', weeklyCheckinSchema);
