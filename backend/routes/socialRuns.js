const express = require('express');
const auth = require('../middleware/auth');
const SocialRun = require('../models/SocialRun');
const { SOURCE, nearby } = require('../utils/socialRuns');
const { syncSocialRuns, isSyncing } = require('../services/socialRunsSync');

// Social runs y carreras cerca del usuario. Ver docs/SOCIAL_RUNS.md.

const router = express.Router();

const num = (v) => (v === undefined || v === '' ? NaN : Number(v));

// GET ?lat&lng&radiusKm&days&kind=social|race&free=1
router.get('/', auth, async (req, res) => {
  try {
    syncSocialRuns(); // en segundo plano: Render dormido no corre el intervalo
    const { query } = req;
    const lat = num(query.lat);
    const lng = num(query.lng);
    const radius = num(query.radiusKm);
    const days = Math.min(365, Math.max(1, num(query.days) || 60));
    const now = Date.now();
    const docs = await SocialRun.find({
      startAt: { $gte: new Date(now - 24 * 60 * 60 * 1000), $lte: new Date(now + days * 24 * 60 * 60 * 1000) },
    }).select('-source -externalId -sourceUpdatedAt -createdAt -updatedAt -__v').sort({ startAt: 1 }).limit(500).lean();
    const result = nearby(docs, {
      lat,
      lng,
      radiusKm: radius > 0 ? radius : null,
      kind: ['social', 'race'].includes(query.kind) ? query.kind : null,
      free: query.free === '1',
      now,
    });
    res.json({ success: true, ...result, source: { name: SOURCE.name, url: SOURCE.url }, syncing: isSyncing() });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

module.exports = router;
