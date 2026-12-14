const mongoose = require('mongoose');

// Plantilla de plan de un coach (Sprint 7): el plan de un grupo guardado con
// días relativos (day 0 = inicio) para reutilizarlo en otro grupo o en otra
// temporada eligiendo solo la fecha de la carrera. Es del coach, no del club.
const templateSessionSchema = new mongoose.Schema({
  day: { type: Number, required: true, min: 0 },
  type: { type: String, default: 'easy' },
  distanceKm: Number,
  title: String,
  description: String,
  gymRoutine: String,
}, { _id: false });

const planTemplateSchema = new mongoose.Schema({
  owner: { type: mongoose.Schema.Types.ObjectId, ref: 'User', required: true },
  name: { type: String, required: true, trim: true, maxlength: 60 },
  raceName: { type: String, default: '', maxlength: 80 },
  goalKm: Number,
  goalLabel: String,
  days: { type: Number, required: true, min: 0 }, // del inicio a la carrera
  sessions: [templateSessionSchema],
}, { timestamps: true });

planTemplateSchema.index({ owner: 1, name: 1 }, { unique: true });

module.exports = mongoose.model('PlanTemplate', planTemplateSchema);
