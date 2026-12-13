const mongoose = require('mongoose');

// Salida grupal recurrente de un club ("martes y jueves 6:00 en el Parque
// Kennedy"). No se muestra sola: genera `ClubOuting` para los próximos 14 días
// (utils/outingSchedule.js → occurrences). Ver docs/PANEL.md (fase 1).
const outingSeriesSchema = new mongoose.Schema({
  club: { type: mongoose.Schema.Types.ObjectId, ref: 'Club', required: true },
  createdBy: { type: mongoose.Schema.Types.ObjectId, ref: 'User', required: true },
  title: { type: String, required: true, maxlength: 60 },
  description: { type: String, default: '', maxlength: 500 },
  // 0 = domingo … 6 = sábado, hora local "HH:MM" en tzOffsetMin (Lima = -300).
  weekdays: [{ type: Number, min: 0, max: 6 }],
  time: { type: String, required: true },
  tzOffsetMin: { type: Number, default: -300 },
  startDate: { type: Date, default: Date.now },
  until: { type: Date, default: null },
  // Plantilla que se copia a cada salida generada.
  meetingPoint: { type: String, default: '', maxlength: 120 },
  location: { lat: Number, lng: Number },
  route: { type: [[Number]], default: [] },
  distanceKm: { type: Number, default: 0 },
  paceGroups: [{ type: String, maxlength: 20 }],
  capacity: { type: Number, default: 0, min: 0 }, // 0 = sin límite
  active: { type: Boolean, default: true },
}, { timestamps: true });

outingSeriesSchema.index({ club: 1, active: 1 });

module.exports = mongoose.model('OutingSeries', outingSeriesSchema);
