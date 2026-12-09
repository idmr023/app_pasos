const mongoose = require('mongoose');

// Diario del coach: la respuesta del usuario a "¿ya entrenaste? / ¿cómo te
// fue?" de un día. Uno por usuario y día local. Ver docs/COACH_COMPANION.md.

const painSchema = new mongoose.Schema({
  injuryId: String,
  label: { type: String, maxlength: 60 },
  level: { type: Number, min: 0, max: 10 },
}, { _id: false });
const plannedSchema = new mongoose.Schema({ type: { type: String }, title: String, km: Number }, { _id: false });
const actualSchema = new mongoose.Schema({ km: Number, paceMinKm: Number, avgHr: Number, source: String }, { _id: false });

const dailyCheckSchema = new mongoose.Schema({
  user: { type: mongoose.Schema.Types.ObjectId, ref: 'User', required: true },
  date: { type: String, required: true, match: /^\d{4}-\d{2}-\d{2}$/ }, // día local
  status: { type: String, enum: ['done', 'skipped', 'rest'], required: true },
  feeling: { type: Number, min: 1, max: 5, default: null },  // 1 😫 … 5 🤩
  rpe: { type: Number, min: 1, max: 10, default: null },
  pain: { type: painSchema, default: null },
  reason: { type: String, enum: ['tired', 'pain', 'time', 'sick', 'weather', 'other', null], default: null },
  notes: { type: String, maxlength: 500, default: '' },
  planned: { type: plannedSchema, default: null },
  actual: { type: actualSchema, default: null },
  mood: { type: String, default: null },
  reply: { type: String, default: '' },
}, { timestamps: true });

dailyCheckSchema.index({ user: 1, date: -1 }, { unique: true });

module.exports = mongoose.model('DailyCheck', dailyCheckSchema);
