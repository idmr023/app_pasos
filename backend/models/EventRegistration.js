const mongoose = require('mongoose');

// Inscripción a un evento. Estados: pending_payment → payment_review (subió
// comprobante) → confirmed | rejected; cancelled (por el organizador).
// `code` es el código público (QR) para consultar, pagar y el check-in.
const eventRegistrationSchema = new mongoose.Schema({
  event: { type: mongoose.Schema.Types.ObjectId, ref: 'ClubEvent', required: true },
  category: { type: mongoose.Schema.Types.ObjectId, required: true },
  user: { type: mongoose.Schema.Types.ObjectId, ref: 'User', default: null }, // si tenía sesión
  code: { type: String, required: true, unique: true },
  status: {
    type: String,
    enum: ['pending_payment', 'payment_review', 'confirmed', 'rejected', 'cancelled'],
    default: 'pending_payment',
  },
  amount: { type: Number, default: 0 },
  data: {
    fullName: String,
    docType: { type: String, enum: ['DNI', 'CE', 'PASAPORTE'], default: 'DNI' },
    docNumber: String,
    email: String,
    phone: String,
    birthDate: Date,
    gender: { type: String, enum: ['F', 'M', 'X'] },
    emergencyName: String,
    emergencyPhone: String,
    shirtSize: { type: String, default: null },
    answers: { type: mongoose.Schema.Types.Mixed, default: {} },
  },
  payment: {
    method: { type: String, default: null },
    operationCode: { type: String, default: '' },
    hasProof: { type: Boolean, default: false },
    submittedAt: Date,
    reviewedBy: { type: mongoose.Schema.Types.ObjectId, ref: 'User' },
    reviewedAt: Date,
  },
  note: { type: String, default: '' }, // motivo de rechazo / nota del organizador
  consentAt: { type: Date, required: true }, // aceptó deslinde y tratamiento de datos
  confirmedAt: Date,
  bib: { type: Number, default: null },
  checkedInAt: { type: Date, default: null },
  checkedInBy: { type: mongoose.Schema.Types.ObjectId, ref: 'User' },
  // Resultado del día (utils/eventResults.js): tiempo oficial o estado.
  result: {
    status: { type: String, enum: ['finished', 'dnf', 'dns', 'dq', null], default: null },
    timeSec: { type: Number, default: null },
    recordedAt: Date,
    // 'gps' = lo calculó el seguimiento en vivo (utils/eventLive.js); un
    // tiempo cargado a mano por el organizador nunca se reemplaza.
    source: { type: String, enum: ['manual', 'gps', null], default: null },
    netSec: { type: Number, default: null },
  },
}, { timestamps: true });

eventRegistrationSchema.index({ event: 1, status: 1, createdAt: -1 });
// Una inscripción activa por documento y evento (las rechazadas/canceladas no cuentan).
eventRegistrationSchema.index(
  { event: 1, 'data.docNumber': 1 },
  { unique: true, partialFilterExpression: { status: { $in: ['pending_payment', 'payment_review', 'confirmed'] } } },
);
eventRegistrationSchema.index({ event: 1, bib: 1 }, { unique: true, partialFilterExpression: { bib: { $type: 'number' } } });

module.exports = mongoose.model('EventRegistration', eventRegistrationSchema);
