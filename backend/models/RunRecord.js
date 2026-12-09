const mongoose = require('mongoose');

// Récord personal de carrera por distancia (mejor esfuerzo dentro de
// cualquier carrera grabada). Ver utils/bestEfforts.js.
const runRecordSchema = new mongoose.Schema({
  user: { type: mongoose.Schema.Types.ObjectId, ref: 'User', required: true },
  distance: { type: Number, required: true }, // m (1000, 5000, 10000, 21097, 42195)
  seconds: { type: Number, required: true },
  sessionCode: { type: String, default: '' },
  achievedAt: { type: Date, default: Date.now },
  history: [{ seconds: Number, sessionCode: String, achievedAt: Date, _id: false }],
}, { timestamps: true });

runRecordSchema.index({ user: 1, distance: 1 }, { unique: true });

module.exports = mongoose.model('RunRecord', runRecordSchema);
