const mongoose = require('mongoose');

// Comentario sobre una sesión del plan de un atleta de un grupo de
// entrenamiento (Sprint 7): el coach comenta ("buen ritmo, mañana más
// suave") y el atleta responde. Se identifica por el día ('YYYY-MM-DD')
// porque las sesiones se regeneran cuando el coach actualiza el plan.
// readAt: cuándo lo leyó el otro lado (atleta si fromCoach, coach si no).
const sessionCommentSchema = new mongoose.Schema({
  group: { type: mongoose.Schema.Types.ObjectId, ref: 'TrainingGroup', required: true },
  athlete: { type: mongoose.Schema.Types.ObjectId, ref: 'User', required: true },
  date: { type: String, required: true },
  author: { type: mongoose.Schema.Types.ObjectId, ref: 'User', required: true },
  fromCoach: { type: Boolean, default: false },
  text: { type: String, required: true, maxlength: 500 },
  readAt: { type: Date, default: null },
}, { timestamps: { createdAt: true, updatedAt: false } });

sessionCommentSchema.index({ group: 1, athlete: 1, date: 1, createdAt: 1 });
sessionCommentSchema.index({ athlete: 1, fromCoach: 1, readAt: 1 });

module.exports = mongoose.model('SessionComment', sessionCommentSchema);
