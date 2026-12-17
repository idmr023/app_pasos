const mongoose = require('mongoose');

// Social run o carrera publicada en un catálogo externo (hoy x1platano.com).
// Solo se guardan datos de hecho y el enlace a la ficha original: ni textos
// propios del catálogo ni afiches. Ver docs/SOCIAL_RUNS.md.
const socialRunSchema = new mongoose.Schema({
  source: { type: String, required: true },
  externalId: { type: String, required: true },
  url: { type: String, required: true },
  name: { type: String, required: true, maxlength: 160 },
  kind: { type: String, enum: ['social', 'race'], required: true },
  trail: { type: Boolean, default: false },
  startAt: { type: Date, required: true },
  allDay: { type: Boolean, default: false }, // la fuente no indica la hora
  organizer: { type: String, default: '', maxlength: 120 },
  place: { type: String, default: '', maxlength: 160 },
  locality: { type: String, default: '', maxlength: 80 },
  region: { type: String, default: '', maxlength: 80 },
  lat: { type: Number, default: null },
  lng: { type: Number, default: null },
  approx: { type: Boolean, default: true }, // centro del distrito, no el punto exacto
  distancesKm: { type: [Number], default: [] },
  price: { type: Number, default: null }, // soles; 0 = gratis, null = sin dato
  sourceUpdatedAt: { type: Date, default: null },
}, { timestamps: true });

socialRunSchema.index({ source: 1, externalId: 1 }, { unique: true });
socialRunSchema.index({ startAt: 1 });

module.exports = mongoose.model('SocialRun', socialRunSchema);
