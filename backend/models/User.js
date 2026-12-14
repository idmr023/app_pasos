const mongoose = require('mongoose');

const userSchema = new mongoose.Schema({
  username: {
    type: String,
    required: true,
    unique: true,
    trim: true,
    minlength: 3
  },
  password: {
    type: String,
    required: true,
    minlength: 6
  },
  displayName: {
    type: String,
    default: ''
  },
  role: {
    type: String,
    enum: ['user', 'admin'],
    default: 'user'
  },
  // Cómo entra a la app (Sprint 10): "Soy atleta" (gratis) o "Soy coach"
  // (directo al Panel del coach; la prueba gratis y el cobro llegan en S11).
  // Es la misma cuenta: un coach también puede correr. Ver docs/PUBLIC_WEB.md.
  accountType: {
    type: String,
    enum: ['athlete', 'coach'],
    default: 'athlete'
  },
  coachSince: {
    type: Date,
    default: null
  },
  avatar: {
    type: String,
    default: 'runner'
  },
  xp: {
    type: Number,
    default: 0
  },
  gymXp: {
    type: Number,
    default: 0
  },
  gameXp: {
    type: Number,
    default: 0
  },
  level: {
    type: Number,
    default: 0
  },
  title: {
    type: String,
    default: ''
  },
  passwordChangedAt: {
    type: Date,
    default: null
  },
  securityQuestion: {
    type: String,
    default: ''
  },
  securityAnswer: {
    type: String,
    default: ''
  },
  weight: {
    type: Number,
    default: 0
  },
  height: {
    type: Number,
    default: 0
  },
  goal: {
    type: String,
    enum: ['lose_weight', 'gain_muscle', 'maintain', 'endurance', 'general'],
    default: 'general'
  },
  // Contactos de emergencia (SOS por WhatsApp). Máx. 3.
  emergencyContacts: {
    type: [{
      name: { type: String, trim: true, maxlength: 40 },
      phone: { type: String, trim: true, maxlength: 20 }, // con código de país: 51999888777
      _id: false,
    }],
    default: [],
  },
  strava: {
    accessToken: { type: String, default: '' },
    refreshToken: { type: String, default: '' },
    expiresAt: { type: Number, default: 0 },
    athleteId: { type: Number, default: null }
  }
}, {
  timestamps: true
});

module.exports = mongoose.model('User', userSchema);
