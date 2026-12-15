const mongoose = require('mongoose');

const trackingSessionSchema = new mongoose.Schema({
  code: {
    type: String,
    required: true,
    unique: true,
    uppercase: true,
    trim: true,
    index: true,
  },
  runner: {
    type: mongoose.Schema.Types.ObjectId,
    ref: 'User',
    required: true,
    index: true,
  },
  // Deporte: en bici la app muestra km/h en vez de ritmo (min/km).
  sport: { type: String, enum: ['run', 'trail', 'ride'], default: 'run' },
  title: {
    type: String,
    default: 'Carrera en Vivo',
    trim: true,
    maxlength: 100,
  },
  status: {
    type: String,
    enum: ['active', 'completed', 'cancelled'],
    default: 'active',
    index: true,
  },
  startedAt: {
    type: Date,
    default: Date.now,
  },
  endedAt: {
    type: Date,
  },
  totalDistance: {
    type: Number,
    default: 0, // km (calculado por finalizeSession al cerrar la sesión)
  },
  avgSpeed: {
    type: Number,
    default: 0, // km/h
  },
  maxSpeed: {
    type: Number,
    default: 0, // km/h
  },
  avgPace: {
    type: Number,
    default: 0, // min/km
  },
  pointCount: {
    type: Number,
    default: 0,
  },
  isPublic: {
    type: Boolean,
    default: true,
  },
  // true si la cerró el timer por desconexión larga del corredor: se reabre
  // sola si el corredor vuelve a conectarse (carreras con mala señal).
  autoClosed: {
    type: Boolean,
    default: false,
  },
  // Ruta planificada subida por el corredor (.gpx simplificado en la app).
  plannedRoute: {
    type: {
      name: { type: String, default: 'Ruta', maxlength: 80 },
      points: { type: [[Number]], default: undefined }, // [lat, lng, ele?]
      totalDistance: { type: Number, default: 0 },      // m
      elevationGain: { type: Number, default: 0 },      // m
    },
    default: undefined,
  },
  // Reacciones del feed de amigos (un emoji por usuario).
  reactions: {
    type: [{
      user: { type: mongoose.Schema.Types.ObjectId, ref: 'User' },
      name: { type: String, maxlength: 40 },
      type: { type: String, maxlength: 20 }, // clave de POWER_UP_TYPES (turbo, aplausos…)
      at: { type: Date, default: Date.now },
      _id: false,
    }],
    default: [],
  },
  // Zapatilla usada (suma km al cerrar).
  shoe: { type: mongoose.Schema.Types.ObjectId, ref: 'Shoe', default: null },
  shoeKmApplied: { type: Number, default: 0 }, // idempotencia si se cierra 2 veces
  // Récords y segmentos logrados en esta carrera (los calcula runPostProcess).
  achievements: {
    type: {
      records: [{ distance: Number, label: String, seconds: Number, previousSeconds: Number, first: Boolean, _id: false }],
      segments: [{ segment: mongoose.Schema.Types.ObjectId, name: String, elapsedSec: Number, rank: Number, isPR: Boolean, _id: false }],
    },
    default: undefined,
  },
  // Alertas SOS enviadas durante la carrera.
  sosAlerts: {
    type: [{
      at: { type: Date, default: Date.now },
      reason: { type: String, enum: ['manual', 'inactivity', 'fall'], default: 'manual' },
      latitude: Number,
      longitude: Number,
      resolvedAt: Date,
      _id: false,
    }],
    default: [],
  },
  // Carrera de un evento del club (seguimiento en vivo, utils/eventLive.js).
  event: { type: mongoose.Schema.Types.ObjectId, ref: 'ClubEvent', default: null },
  eventRegistration: { type: mongoose.Schema.Types.ObjectId, ref: 'EventRegistration', default: null },
  // Papelera: fecha en que el corredor la eliminó. null = visible. Pasados
  // TRASH_DAYS (utils/trackingTrash.js) se borra de verdad con sus puntos GPS.
  deletedAt: {
    type: Date,
    default: null,
  },
}, {
  timestamps: true,
});

trackingSessionSchema.index({ runner: 1, status: 1 });
trackingSessionSchema.index({ runner: 1, deletedAt: 1, startedAt: -1 });
trackingSessionSchema.index({ deletedAt: 1 }, { partialFilterExpression: { deletedAt: { $type: 'date' } } });
trackingSessionSchema.index({ createdAt: -1 });
// Mapa en vivo y tiempos de un evento.
trackingSessionSchema.index({ event: 1, status: 1 }, { partialFilterExpression: { event: { $type: 'objectId' } } });

module.exports = mongoose.model('TrackingSession', trackingSessionSchema);
