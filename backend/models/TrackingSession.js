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

module.exports = mongoose.model('TrackingSession', trackingSessionSchema);
