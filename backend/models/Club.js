const mongoose = require('mongoose');

// Club de running: ranking interno, meta colectiva mensual, reto solidario
// (los km del club suman para una causa) y salidas grupales en vivo.
const clubSchema = new mongoose.Schema({
  name: { type: String, required: true, trim: true, maxlength: 50 },
  description: { type: String, default: '', trim: true, maxlength: 280 },
  code: { type: String, required: true, unique: true, uppercase: true },
  owner: { type: mongoose.Schema.Types.ObjectId, ref: 'User', required: true },
  // Co-organizadores (coach, capitanes): pueden editar el club y gestionar
  // salidas y eventos. Ver utils/clubRoles.js y docs/PANEL.md.
  admins: [{ type: mongoose.Schema.Types.ObjectId, ref: 'User' }],
  members: [{ type: mongoose.Schema.Types.ObjectId, ref: 'User' }],
  monthlyGoalKm: { type: Number, default: 100, min: 1, max: 100000 },
  cause: {
    title: { type: String, default: '', maxlength: 80 },
    description: { type: String, default: '', maxlength: 280 },
    goalKm: { type: Number, default: 0 },
    startDate: { type: Date },
    endDate: { type: Date },
    // Ej.: "1 km = 1 sol para el albergue" (lo cumple el club o un sponsor).
    pledge: { type: String, default: '', maxlength: 120 },
  },
  // Salidas grupales programadas (punto de encuentro + asistentes). El día
  // de la salida, los miembros que corren en vivo aparecen en el club.
  outings: [{
    title: { type: String, maxlength: 60 },
    date: Date,
    meetingPoint: { type: String, maxlength: 120 },
    createdBy: { type: mongoose.Schema.Types.ObjectId, ref: 'User' },
    attendees: [{ type: mongoose.Schema.Types.ObjectId, ref: 'User' }],
  }],
}, { timestamps: true });

clubSchema.index({ members: 1 });

module.exports = mongoose.model('Club', clubSchema);
