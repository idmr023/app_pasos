const mongoose = require('mongoose');

// Registro del cuerpo de un día (Sprint 8): peso y medidas opcionales.
// Uno por usuario y fecha local (YYYY-MM-DD); registrar de nuevo el mismo día
// lo reemplaza. Ver docs/BODY.md.
const bodyEntrySchema = new mongoose.Schema({
  user: { type: mongoose.Schema.Types.ObjectId, ref: 'User', required: true },
  date: { type: String, required: true }, // YYYY-MM-DD local
  weightKg: { type: Number, default: null },
  bodyFatPct: { type: Number, default: null },
  waistCm: { type: Number, default: null },
  hipCm: { type: Number, default: null },
  chestCm: { type: Number, default: null },
  armCm: { type: Number, default: null },
  thighCm: { type: Number, default: null },
  note: { type: String, default: '', maxlength: 140 },
}, { timestamps: true });

bodyEntrySchema.index({ user: 1, date: -1 }, { unique: true });

module.exports = mongoose.model('BodyEntry', bodyEntrySchema);
