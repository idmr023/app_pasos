const express = require('express');
const auth = require('../middleware/auth');
const User = require('../models/User');
const TrackingSession = require('../models/TrackingSession');
const { normalizeContacts, SOS_REASONS, mapsUrl } = require('../utils/safety');

// Seguridad del corredor: contactos de emergencia y alertas SOS. El mensaje
// de WhatsApp lo abre la app (wa.me); aquí se guarda la alerta y se avisa en
// vivo a los espectadores de la sala. Ver docs/RUN_FEATURES.md.

const router = express.Router();

router.get('/contacts', auth, async (req, res) => {
  res.json({ success: true, contacts: req.user.emergencyContacts || [] });
});

router.put('/contacts', auth, async (req, res) => {
  try {
    let contacts;
    try {
      contacts = normalizeContacts(req.body?.contacts);
    } catch (e) {
      return res.status(400).json({ error: e.message });
    }
    await User.updateOne({ _id: req.user._id }, { emergencyContacts: contacts });
    res.json({ success: true, contacts });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

// POST /api/safety/sos { roomCode, latitude, longitude, reason }
router.post('/sos', auth, async (req, res) => {
  try {
    const reason = SOS_REASONS.includes(req.body?.reason) ? req.body.reason : 'manual';
    const latitude = Number(req.body?.latitude);
    const longitude = Number(req.body?.longitude);
    const hasPos = Number.isFinite(latitude) && Number.isFinite(longitude);
    const name = req.user.displayName || req.user.username;
    const alert = {
      reason,
      runnerName: name,
      latitude: hasPos ? latitude : null,
      longitude: hasPos ? longitude : null,
      mapsUrl: hasPos ? mapsUrl(latitude, longitude) : null,
      at: new Date().toISOString(),
    };

    const code = String(req.body?.roomCode || '').toUpperCase();
    if (code) {
      const session = await TrackingSession.findOne({ code, runner: req.user._id });
      if (session) {
        session.sosAlerts.push({ reason, latitude: alert.latitude, longitude: alert.longitude });
        if (session.sosAlerts.length > 20) session.sosAlerts.shift();
        await session.save();
        const io = req.app.get('io');
        if (io) io.to(code).emit('sosAlert', alert);
      }
    }
    res.json({ success: true, alert });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

// POST /api/safety/sos/resolve { roomCode } → "estoy bien"
router.post('/sos/resolve', auth, async (req, res) => {
  try {
    const code = String(req.body?.roomCode || '').toUpperCase();
    const session = await TrackingSession.findOne({ code, runner: req.user._id });
    if (!session) return res.status(404).json({ error: 'Sala no encontrada' });
    const last = session.sosAlerts[session.sosAlerts.length - 1];
    if (last && !last.resolvedAt) { last.resolvedAt = new Date(); await session.save(); }
    const io = req.app.get('io');
    if (io) io.to(code).emit('sosResolved', { runnerName: req.user.displayName || req.user.username, at: new Date().toISOString() });
    res.json({ success: true });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

module.exports = router;
