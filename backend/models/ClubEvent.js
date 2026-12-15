const mongoose = require('mongoose');

// Evento de un club con inscripción pública (carrera, aniversario, trail…):
// categorías con precio y cupo, formulario configurable, pago por Yape/Plin y
// deslinde. Se inscriben desde /e/:slug sin instalar la app.
// Lógica en utils/eventRegistration.js; ver docs/PANEL.md (fase 2).
const categorySchema = new mongoose.Schema({
  name: { type: String, required: true, maxlength: 30 },
  distanceKm: { type: Number, default: 0 },
  price: { type: Number, default: 0 }, // soles; 0 = gratis
  capacity: { type: Number, default: 0 }, // 0 = sin límite
  minAge: { type: Number, default: 0 },
  bibStart: { type: Number, default: null }, // primer dorsal (ej. 1001)
});

const clubEventSchema = new mongoose.Schema({
  club: { type: mongoose.Schema.Types.ObjectId, ref: 'Club', required: true },
  createdBy: { type: mongoose.Schema.Types.ObjectId, ref: 'User', required: true },
  slug: { type: String, required: true, unique: true }, // enlace público /e/:slug
  title: { type: String, required: true, maxlength: 80 },
  description: { type: String, default: '', maxlength: 2000 },
  date: { type: Date, required: true },
  place: { type: String, default: '', maxlength: 120 },
  location: { lat: Number, lng: Number },
  registrationClosesAt: { type: Date, default: null }, // null = hasta la fecha del evento
  categories: [categorySchema],
  payment: {
    methods: [{ type: String }],
    phone: { type: String, default: '' }, // número de Yape/Plin
    holderName: { type: String, default: '' },
    instructions: { type: String, default: '' },
  },
  askShirtSize: { type: Boolean, default: false },
  shirtSizes: [{ type: String }],
  customFields: [{
    _id: false,
    key: String,
    label: String,
    type: { type: String, enum: ['text', 'number', 'select', 'checkbox'], default: 'text' },
    required: { type: Boolean, default: false },
    options: [String],
  }],
  waiver: { type: String, default: '' },
  status: { type: String, enum: ['draft', 'published', 'closed', 'cancelled'], default: 'draft' },
  resultsPublishedAt: { type: Date, default: null }, // resultados visibles en /e/:slug
  // Seguimiento en vivo del día (utils/eventLive.js): mapa público /e/:slug/vivo
  // y tiempos por GPS. Salida/meta las marca el organizador o salen de la ruta .gpx.
  live: {
    enabled: { type: Boolean, default: false },
    start: { lat: Number, lng: Number },
    finish: { lat: Number, lng: Number },
    radiusM: { type: Number, default: 60 },
    startedAt: { type: Date, default: null }, // largada (tiempo de pistola)
    route: {
      type: {
        name: { type: String, default: 'Ruta', maxlength: 80 },
        points: { type: [[Number]], default: undefined }, // [lat, lng, ele?]
        totalDistance: { type: Number, default: 0 }, // m
        elevationGain: { type: Number, default: 0 },
      },
      default: undefined,
    },
  },
}, { timestamps: true });

clubEventSchema.index({ club: 1, date: -1 });

module.exports = mongoose.model('ClubEvent', clubEventSchema);
