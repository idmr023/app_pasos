const mongoose = require('mongoose');

// Solicitud de cambio de una sesión del plan: el atleta que sigue el plan de
// un grupo le pide a su coach cambiar el entreno de un día y cuenta por qué.
// Máximo 5 al mes (pendientes + aprobadas; ver utils/changeRequests.js).
// `month` = 'YYYY-MM' del día en que se pidió (hora local del atleta).
// Se identifica por el día ('YYYY-MM-DD'), como los comentarios.
const changeRequestSchema = new mongoose.Schema({
  group: { type: mongoose.Schema.Types.ObjectId, ref: 'TrainingGroup', required: true },
  athlete: { type: mongoose.Schema.Types.ObjectId, ref: 'User', required: true },
  date: { type: String, required: true },
  month: { type: String, required: true },
  sessionTitle: { type: String, default: '', maxlength: 120 },
  reason: { type: String, required: true, maxlength: 300 },
  wanted: { type: String, default: '', maxlength: 200 }, // qué preferiría hacer (opcional)
  status: { type: String, enum: ['pending', 'approved', 'rejected', 'cancelled'], default: 'pending' },
  reply: { type: String, default: '', maxlength: 300 },
  resolvedBy: { type: mongoose.Schema.Types.ObjectId, ref: 'User', default: null },
  resolvedAt: { type: Date, default: null },
}, { timestamps: { createdAt: true, updatedAt: false } });

changeRequestSchema.index({ athlete: 1, month: 1, status: 1 });
changeRequestSchema.index({ group: 1, athlete: 1, createdAt: -1 });
changeRequestSchema.index({ group: 1, status: 1 });
// Una sola solicitud pendiente por día.
changeRequestSchema.index({ athlete: 1, date: 1 }, { unique: true, partialFilterExpression: { status: 'pending' } });

module.exports = mongoose.model('ChangeRequest', changeRequestSchema);
