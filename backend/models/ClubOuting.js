const mongoose = require('mongoose');

// Una salida grupal concreta (única o generada por una `OutingSeries`):
// punto de encuentro, ruta, grupos de ritmo, cupo, inscritos y asistencia.
// Ver utils/outingSchedule.js y docs/PANEL.md (fase 1).
const clubOutingSchema = new mongoose.Schema({
  club: { type: mongoose.Schema.Types.ObjectId, ref: 'Club', required: true },
  series: { type: mongoose.Schema.Types.ObjectId, ref: 'OutingSeries', default: null },
  createdBy: { type: mongoose.Schema.Types.ObjectId, ref: 'User' },
  title: { type: String, required: true, maxlength: 60 },
  description: { type: String, default: '', maxlength: 500 },
  date: { type: Date, required: true },
  meetingPoint: { type: String, default: '', maxlength: 120 },
  location: { lat: Number, lng: Number },
  route: { type: [[Number]], default: [] }, // [[lat, lng], ...] ≤ 1500
  distanceKm: { type: Number, default: 0 },
  paceGroups: [{ type: String, maxlength: 20 }],
  capacity: { type: Number, default: 0, min: 0 }, // 0 = sin límite
  rsvps: [{
    _id: false,
    user: { type: mongoose.Schema.Types.ObjectId, ref: 'User', required: true },
    paceGroup: { type: String, default: null },
    at: { type: Date, default: Date.now },
  }],
  // Asistencia: el corredor marca "Llegué" (con GPS) o el organizador pasa lista.
  checkins: [{
    _id: false,
    user: { type: mongoose.Schema.Types.ObjectId, ref: 'User', required: true },
    at: { type: Date, default: Date.now },
    by: { type: mongoose.Schema.Types.ObjectId, ref: 'User' },
    method: { type: String, enum: ['gps', 'organizer', 'self'], default: 'gps' },
  }],
  cancelled: { type: Boolean, default: false },
}, { timestamps: true });

clubOutingSchema.index({ club: 1, date: 1 });
// Una sola salida por serie y fecha (la generación es idempotente).
clubOutingSchema.index(
  { series: 1, date: 1 },
  { unique: true, partialFilterExpression: { series: { $type: 'objectId' } } },
);

module.exports = mongoose.model('ClubOuting', clubOutingSchema);
