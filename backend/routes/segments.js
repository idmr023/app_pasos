const express = require('express');
const mongoose = require('mongoose');
const auth = require('../middleware/auth');
const Segment = require('../models/Segment');
const SegmentEffort = require('../models/SegmentEffort');
const TrackingSession = require('../models/TrackingSession');
const TrackingLocation = require('../models/TrackingLocation');
const { normalizeSegmentPoints, matchSegment, leaderboard } = require('../utils/segments');
const { cumulativeTrack } = require('../utils/bestEfforts');
const { bbox } = require('../utils/geo');

// Segmentos "rey de la montaña": cualquiera crea un tramo desde una de sus
// carreras; se detecta solo al cerrar cada carrera (runPostProcess). Ver
// docs/RUN_FEATURES.md.

const router = express.Router();
const MAX_SEGMENTS_PER_USER = 50;

async function summaries(segments, userId) {
  const ids = segments.map((s) => s._id);
  const [kings, mine] = await Promise.all([
    SegmentEffort.aggregate([
      { $match: { segment: { $in: ids } } },
      { $sort: { elapsedSec: 1 } },
      { $group: { _id: '$segment', elapsedSec: { $first: '$elapsedSec' }, user: { $first: '$user' } } },
      { $lookup: { from: 'users', localField: 'user', foreignField: '_id', as: 'u' } },
    ]),
    SegmentEffort.aggregate([
      { $match: { segment: { $in: ids }, user: userId } },
      { $group: { _id: '$segment', best: { $min: '$elapsedSec' }, attempts: { $sum: 1 } } },
    ]),
  ]);
  const kingBy = new Map(kings.map((k) => [String(k._id), k]));
  const mineBy = new Map(mine.map((m) => [String(m._id), m]));
  return segments.map((s) => {
    const k = kingBy.get(String(s._id));
    const m = mineBy.get(String(s._id));
    return {
      _id: s._id,
      name: s.name,
      distance: s.distance,
      points: s.points,
      effortCount: s.effortCount,
      isMine: String(s.creator) === String(userId),
      king: k ? { name: k.u?.[0]?.displayName || k.u?.[0]?.username || 'Corredor', elapsedSec: k.elapsedSec, isMe: String(k.user) === String(userId) } : null,
      myBest: m ? m.best : null,
      myAttempts: m ? m.attempts : 0,
    };
  });
}

// GET /api/segments?lat=&lng=&radiusKm=10  (sin lat/lng: los que corrí o creé)
router.get('/', auth, async (req, res) => {
  try {
    const lat = Number(req.query.lat);
    const lng = Number(req.query.lng);
    let filter;
    if (Number.isFinite(lat) && Number.isFinite(lng)) {
      const r = Math.min(Number(req.query.radiusKm) || 10, 50) / 111;
      filter = { minLat: { $lte: lat + r }, maxLat: { $gte: lat - r }, minLng: { $lte: lng + r }, maxLng: { $gte: lng - r } };
    } else {
      const ran = await SegmentEffort.distinct('segment', { user: req.user._id });
      filter = { $or: [{ creator: req.user._id }, { _id: { $in: ran } }] };
    }
    const segments = await Segment.find(filter).sort({ effortCount: -1 }).limit(50).lean();
    res.json({ success: true, segments: await summaries(segments, req.user._id) });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

// POST /api/segments { name, points: [[lat,lng],...], sessionCode? }
// Al crearlo se buscan también tus carreras recientes por esa zona.
router.post('/', auth, async (req, res) => {
  try {
    const name = String(req.body?.name || '').trim().slice(0, 60);
    if (name.length < 3) return res.status(400).json({ error: 'El nombre debe tener al menos 3 caracteres' });
    let norm;
    try {
      norm = normalizeSegmentPoints(req.body?.points);
    } catch (e) {
      return res.status(400).json({ error: e.message });
    }
    if ((await Segment.countDocuments({ creator: req.user._id })) >= MAX_SEGMENTS_PER_USER) {
      return res.status(400).json({ error: `Máximo ${MAX_SEGMENTS_PER_USER} segmentos por usuario` });
    }
    const box = bbox(norm.points);
    const seg = await Segment.create({ name, creator: req.user._id, points: norm.points, distance: norm.distance, ...box });

    // Retro-detección en las últimas 20 carreras del creador.
    const recent = await TrackingSession.find({ runner: req.user._id, status: 'completed', deletedAt: null, sport: { $ne: 'ride' } })
      .sort({ startedAt: -1 }).limit(20).select('code startedAt').lean();
    let found = 0;
    for (const s of recent) {
      const pts = await TrackingLocation.find({ roomCode: s.code }).sort({ timestamp: 1 })
        .select('latitude longitude timestamp accuracy').lean();
      const match = matchSegment(cumulativeTrack(pts), seg.points, { distance: seg.distance });
      if (!match) continue;
      await SegmentEffort.updateOne(
        { segment: seg._id, sessionCode: s.code },
        { $setOnInsert: { user: req.user._id, elapsedSec: match.elapsedSec, date: s.startedAt } },
        { upsert: true },
      );
      found++;
    }
    if (found) await Segment.updateOne({ _id: seg._id }, { effortCount: found });

    const [summary] = await summaries([await Segment.findById(seg._id).lean()], req.user._id);
    res.status(201).json({ success: true, segment: summary, matchedRuns: found });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

// GET /api/segments/:id → detalle + ranking (mejor intento por persona)
router.get('/:id', auth, async (req, res) => {
  try {
    if (!mongoose.isValidObjectId(req.params.id)) return res.status(404).json({ error: 'Segmento no encontrado' });
    const seg = await Segment.findById(req.params.id).lean();
    if (!seg) return res.status(404).json({ error: 'Segmento no encontrado' });
    const efforts = await SegmentEffort.find({ segment: seg._id }).sort({ elapsedSec: 1 }).limit(1000)
      .populate('user', 'displayName username avatar').lean();
    const board = leaderboard(efforts, 50).map((e) => ({
      rank: e.rank,
      name: e.user?.displayName || e.user?.username || 'Corredor',
      avatar: e.user?.avatar,
      elapsedSec: e.elapsedSec,
      date: e.date,
      sessionCode: e.sessionCode,
      isMe: String(e.user?._id) === String(req.user._id),
    }));
    const myHistory = efforts
      .filter((e) => String(e.user?._id) === String(req.user._id))
      .sort((a, b) => new Date(b.date) - new Date(a.date))
      .slice(0, 20)
      .map((e) => ({ elapsedSec: e.elapsedSec, date: e.date, sessionCode: e.sessionCode }));
    const [summary] = await summaries([seg], req.user._id);
    res.json({ success: true, segment: summary, leaderboard: board, myHistory });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

router.delete('/:id', auth, async (req, res) => {
  try {
    if (!mongoose.isValidObjectId(req.params.id)) return res.status(404).json({ error: 'Segmento no encontrado' });
    const seg = await Segment.findOne({ _id: req.params.id, creator: req.user._id });
    if (!seg) return res.status(404).json({ error: 'Solo quien lo creó puede borrarlo' });
    await SegmentEffort.deleteMany({ segment: seg._id });
    await seg.deleteOne();
    res.json({ success: true });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

module.exports = router;
