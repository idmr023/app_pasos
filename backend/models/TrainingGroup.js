const mongoose = require('mongoose');

// Grupo de entrenamiento dentro de un club (fase 4 del Panel): "Maratón
// 2027", "Principiantes 10K"… Tiene coaches (miembros del club que lo
// dirigen) y atletas que se unen ellos mismos: al unirse aceptan que los
// coaches del grupo vean su carga y su cumplimiento del plan. El plan del
// grupo se copia al plan activo de quien lo sigue (TrainingPlan.group) y se
// sincroniza cuando el coach lo actualiza. Ver docs/PANEL.md.

const groupSessionSchema = new mongoose.Schema({
  date: { type: String, required: true },
  type: { type: String, default: 'easy' },
  distanceKm: Number,
  title: String,
  description: String,
  gymRoutine: String,
}, { _id: false });

const trainingGroupSchema = new mongoose.Schema({
  club: { type: mongoose.Schema.Types.ObjectId, ref: 'Club', required: true },
  name: { type: String, required: true, trim: true, maxlength: 40 },
  description: { type: String, default: '', maxlength: 300 },
  coaches: [{ type: mongoose.Schema.Types.ObjectId, ref: 'User' }],
  members: [{ type: mongoose.Schema.Types.ObjectId, ref: 'User' }],
  plan: {
    type: new mongoose.Schema({
      raceName: { type: String, default: '', maxlength: 80 },
      goalKm: Number,
      goalLabel: String,
      raceDate: String,
      startDate: String,
      sessions: [groupSessionSchema],
      updatedAt: Date,
    }, { _id: false }),
    default: null,
  },
  // Ritmos por atleta que fija el coach (s/km). Sprint 7.
  paces: [{
    _id: false,
    user: { type: mongoose.Schema.Types.ObjectId, ref: 'User', required: true },
    easyFrom: Number,
    easyTo: Number,
    marathon: Number,
    threshold: Number,
    interval: Number,
    note: { type: String, default: '', maxlength: 200 },
    updatedAt: Date,
    by: { type: mongoose.Schema.Types.ObjectId, ref: 'User' },
  }],
  createdBy: { type: mongoose.Schema.Types.ObjectId, ref: 'User' },
}, { timestamps: true });

trainingGroupSchema.index({ club: 1, name: 1 }, { unique: true });
trainingGroupSchema.index({ members: 1 });

module.exports = mongoose.model('TrainingGroup', trainingGroupSchema);
