const mongoose = require('mongoose');

// Objetivo de peso y permiso para que los coaches lo vean (Sprint 8).
// La altura vive en User.height (cm). Ver docs/BODY.md.
const bodyProfileSchema = new mongoose.Schema({
  user: { type: mongoose.Schema.Types.ObjectId, ref: 'User', required: true, unique: true },
  goalWeightKg: { type: Number, default: null },
  goalDate: { type: String, default: null },   // YYYY-MM-DD, opcional
  goalStartKg: { type: Number, default: null }, // tendencia al fijar el objetivo (para el % de avance)
  // Opt-in: los coaches de sus grupos ven peso, tendencia y medidas.
  shareWithCoach: { type: Boolean, default: false },
}, { timestamps: true });

module.exports = mongoose.model('BodyProfile', bodyProfileSchema);
