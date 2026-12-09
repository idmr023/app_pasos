const mongoose = require('mongoose');

// Segmento ("rey de la montaña"): tramo fijo que se detecta solo al terminar
// cada carrera. Ver utils/segments.js.
const segmentSchema = new mongoose.Schema({
  name: { type: String, required: true, trim: true, maxlength: 60 },
  creator: { type: mongoose.Schema.Types.ObjectId, ref: 'User', required: true },
  points: { type: [[Number]], required: true }, // [lat, lng]
  distance: { type: Number, required: true },   // m
  elevationGain: { type: Number, default: 0 },
  // Caja envolvente para descartar rápido carreras lejanas.
  minLat: Number, maxLat: Number, minLng: Number, maxLng: Number,
  effortCount: { type: Number, default: 0 },
}, { timestamps: true });

segmentSchema.index({ minLat: 1, maxLat: 1, minLng: 1, maxLng: 1 });

module.exports = mongoose.model('Segment', segmentSchema);
