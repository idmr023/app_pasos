const mongoose = require('mongoose');

// Zapatillas del corredor: cada carrera suma km a la activa. Alerta a los
// 600 km y recomienda cambiarlas a los `limitKm` (800 por defecto).
const shoeSchema = new mongoose.Schema({
  user: { type: mongoose.Schema.Types.ObjectId, ref: 'User', required: true, index: true },
  name: { type: String, required: true, trim: true, maxlength: 60 },
  brand: { type: String, default: '', trim: true, maxlength: 40 },
  initialKm: { type: Number, default: 0, min: 0 },
  km: { type: Number, default: 0, min: 0 },       // km sumados por la app
  runs: { type: Number, default: 0 },
  warnKm: { type: Number, default: 600 },
  limitKm: { type: Number, default: 800 },
  active: { type: Boolean, default: false },       // la que suma por defecto
  retired: { type: Boolean, default: false },
}, { timestamps: true });

module.exports = mongoose.model('Shoe', shoeSchema);
