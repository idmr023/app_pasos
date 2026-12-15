const express = require('express');
const auth = require('../middleware/auth');
const TrackingSession = require('../models/TrackingSession');
const RunRecord = require('../models/RunRecord');
const { EFFORT_DISTANCES, labelFor } = require('../utils/bestEfforts');
const { buildRunStats } = require('../utils/runStats');
const { friendIds } = require('../utils/friends');
const TrackingLocation = require('../models/TrackingLocation');
const { analyzeTrack, gapSeries } = require('../utils/runCompare');
const { POWER_UP_TYPES } = require('../utils/powerUps');

// Récords personales, dashboard de progreso y feed de amigos con reacciones.
// Ver docs/RUN_FEATURES.md.

const router = express.Router();

const REACTION_TYPES = Object.keys(POWER_UP_TYPES).filter((t) => t !== 'voz');
const FEED_DAYS = 21;

function tzFrom(req) {
  const tz = parseInt(req.query.tz, 10);
  return Number.isFinite(tz) && Math.abs(tz) <= 14 * 60 ? tz : -300;
}

// GET /api/runs/records → mejores marcas por distancia (1K … 42K)
router.get('/records', auth, async (req, res) => {
  try {
    const recs = await RunRecord.find({ user: req.user._id }).lean();
    const byDist = new Map(recs.map((r) => [r.distance, r]));
    const records = EFFORT_DISTANCES.map(({ meters, label }) => {
      const r = byDist.get(meters);
      return r
        ? { distance: meters, label, seconds: r.seconds, sessionCode: r.sessionCode, achievedAt: r.achievedAt, history: r.history || [] }
        : { distance: meters, label, seconds: null };
    });
    res.json({ success: true, records });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

// GET /api/runs/stats?weeks=12&tz=-300 → dashboard de progreso + riesgo de lesión
router.get('/stats', auth, async (req, res) => {
  try {
    const weeks = Math.min(Math.max(parseInt(req.query.weeks, 10) || 12, 4), 52);
    const since = new Date(Date.now() - 400 * 86400000);
    const runs = await TrackingSession.find({
      runner: req.user._id, status: 'completed', deletedAt: null, sport: { $ne: 'ride' }, startedAt: { $gte: since },
    }).select('startedAt endedAt totalDistance avgPace').lean();
    res.json({ success: true, stats: buildRunStats(runs, { weeks, tzOffsetMin: tzFrom(req) }) });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

const MAX_COMPARE = 3;

// GET /api/runs/compare?codes=ABC123,DEF456 → hasta 3 carreras (mías o
// públicas de compañeros de club/retos) con ruta, parciales, ritmo y altitud
// por distancia, y la diferencia de tiempo de cada una frente a la primera.
router.get('/compare', auth, async (req, res) => {
  try {
    const codes = [...new Set(String(req.query.codes || '').toUpperCase().split(',').map((c) => c.trim()).filter(Boolean))];
    if (!codes.length) return res.status(400).json({ error: 'Elige al menos una carrera' });
    if (codes.length > MAX_COMPARE) return res.status(400).json({ error: `Máximo ${MAX_COMPARE} carreras` });
    const sessions = await TrackingSession.find({ code: { $in: codes }, deletedAt: null })
      .select('code title startedAt endedAt runner isPublic totalDistance status')
      .populate('runner', 'displayName username avatar').lean();
    const me = String(req.user._id);
    const friends = new Set((await friendIds(req.user._id)).map(String));
    const byCode = new Map(sessions.map((s) => [s.code, s]));
    for (const c of codes) {
      const s = byCode.get(c);
      const allowed = s && (String(s.runner?._id) === me || (s.isPublic && friends.has(String(s.runner?._id))));
      if (!allowed) return res.status(404).json({ error: `No encontramos la carrera ${c}` });
    }
    const analyses = await Promise.all(codes.map(async (c) => {
      const points = await TrackingLocation.find({ roomCode: c }).sort({ timestamp: 1 })
        .select('latitude longitude altitude accuracy timestamp -_id').lean();
      return analyzeTrack(points);
    }));
    const runs = codes.map((c, i) => {
      const s = byCode.get(c);
      const a = analyses[i];
      const { _track, ...rest } = a || {};
      return {
        code: c,
        title: s.title,
        startedAt: s.startedAt,
        status: s.status,
        isMine: String(s.runner?._id) === me,
        runner: { _id: s.runner?._id, name: s.runner?.displayName || s.runner?.username, avatar: s.runner?.avatar },
        hasTrack: Boolean(a),
        ...(a ? rest : { distanceKm: s.totalDistance || 0, route: [], splits: [], pace: [], elevation: [] }),
      };
    });
    const base = analyses[0];
    const gaps = base
      ? codes.slice(1).map((c, i) => ({ code: c, points: analyses[i + 1] ? gapSeries(base._track, analyses[i + 1]._track) : [] }))
      : [];
    res.json({ success: true, runs, gaps });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

function feedItem(s, me) {
  const counts = {};
  for (const r of s.reactions || []) counts[r.type] = (counts[r.type] || 0) + 1;
  const mine = (s.reactions || []).find((r) => String(r.user) === String(me));
  return {
    code: s.code,
    title: s.title,
    status: s.status,
    startedAt: s.startedAt,
    endedAt: s.endedAt,
    totalDistance: s.totalDistance,
    avgPace: s.avgPace,
    runner: s.runner && { _id: s.runner._id, name: s.runner.displayName || s.runner.username, avatar: s.runner.avatar },
    achievements: {
      records: (s.achievements?.records || []).map((r) => ({ label: r.label || labelFor(r.distance), seconds: r.seconds })),
      segments: (s.achievements?.segments || []).filter((x) => x.rank <= 3 || x.isPR).map((x) => ({ name: x.name, rank: x.rank, elapsedSec: x.elapsedSec })),
    },
    reactions: counts,
    reactionCount: (s.reactions || []).length,
    myReaction: mine?.type || null,
    isMine: String(s.runner?._id) === String(me),
  };
}

// GET /api/runs/feed → carreras de amigos (clubes + retos) y mías, últimas 3 semanas
router.get('/feed', auth, async (req, res) => {
  try {
    const friends = await friendIds(req.user._id);
    const since = new Date(Date.now() - FEED_DAYS * 86400000);
    const sessions = await TrackingSession.find({
      runner: { $in: [...friends, req.user._id] },
      deletedAt: null,
      sport: { $ne: 'ride' }, // el feed muestra ritmo de carrera
      isPublic: true,
      startedAt: { $gte: since },
      $or: [{ status: 'active' }, { status: 'completed', totalDistance: { $gt: 0.2 } }],
    })
      .sort({ startedAt: -1 })
      .limit(Math.min(parseInt(req.query.limit, 10) || 30, 60))
      .select('code title status startedAt endedAt totalDistance avgPace runner reactions achievements')
      .populate('runner', 'displayName username avatar')
      .lean();
    res.json({
      success: true,
      friendsCount: friends.length,
      reactionTypes: REACTION_TYPES.map((t) => ({ type: t, emoji: POWER_UP_TYPES[t].emoji, label: POWER_UP_TYPES[t].label })),
      items: sessions.map((s) => feedItem(s, req.user._id)),
    });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

// POST /api/runs/:code/react { type } → pone/cambia/quita (mismo type) la reacción
router.post('/:code/react', auth, async (req, res) => {
  try {
    const { type } = req.body || {};
    if (!REACTION_TYPES.includes(type)) return res.status(400).json({ error: 'Reacción inválida' });
    const session = await TrackingSession.findOne({ code: String(req.params.code).toUpperCase(), deletedAt: null });
    if (!session) return res.status(404).json({ error: 'Carrera no encontrada' });

    const isOwner = String(session.runner) === String(req.user._id);
    if (!isOwner) {
      const friends = await friendIds(req.user._id);
      if (!friends.some((f) => String(f) === String(session.runner))) {
        return res.status(403).json({ error: 'Solo amigos (club o retos) pueden reaccionar' });
      }
    }
    const idx = session.reactions.findIndex((r) => String(r.user) === String(req.user._id));
    if (idx >= 0 && session.reactions[idx].type === type) {
      session.reactions.splice(idx, 1);
    } else if (idx >= 0) {
      session.reactions[idx].type = type;
      session.reactions[idx].at = new Date();
    } else {
      session.reactions.push({ user: req.user._id, name: req.user.displayName || req.user.username, type, at: new Date() });
    }
    await session.save();

    // Si la carrera sigue en vivo, el corredor la escucha como ánimo.
    const io = req.app.get('io');
    if (io && session.status === 'active' && idx < 0) {
      io.to(session.code).emit('feedReaction', { type, emoji: POWER_UP_TYPES[type].emoji, senderName: req.user.displayName || req.user.username });
    }
    await session.populate('runner', 'displayName username avatar');
    res.json({ success: true, item: feedItem(session.toObject(), req.user._id) });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

module.exports = router;
