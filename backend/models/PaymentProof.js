const mongoose = require('mongoose');

// Foto del comprobante de pago (Yape/Plin) de una inscripción. Aparte de la
// inscripción para que las listas no carguen imágenes. ≤ 1,5 MB (la página la
// comprime a JPEG antes de subirla).
const paymentProofSchema = new mongoose.Schema({
  registration: { type: mongoose.Schema.Types.ObjectId, ref: 'EventRegistration', required: true, unique: true },
  contentType: { type: String, enum: ['image/jpeg', 'image/png', 'image/webp'], required: true },
  data: { type: Buffer, required: true },
}, { timestamps: true });

module.exports = mongoose.model('PaymentProof', paymentProofSchema);
