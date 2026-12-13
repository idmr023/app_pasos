const express = require('express');
const mongoose = require('mongoose');
const auth = require('../middleware/auth');
const Club = require('../models/Club');
const TrackingSession = require('../models/TrackingSession');
const TrackingLocation = require('../models/TrackingLocation');
const { canManage } = require('../utils/clubRoles');
const { liveRunner, PACE_WINDOW_MS } = require('../utils/clubLive');
const { clubDashboard } = require('../utils/clubDashboard');

// Tracking avanzado del club (fase 3 del Panel): mapa de todos los miembros
// que corren ahora y dashboard del club. Montado en /api/clubs/:id.
// Ver docs/PANEL.md.

const router = express.Router({ mergeParams: true });

function fail(res, error) {
  res.status(error.status || 500).json({ error: error.message });
}

function tzOf(req) {
  const tz = parseInt(req.query.tz, 10);
  return Number.isFinite(tz) && Math.abs(tz) <= 14 * 60 ? tz : -300;
}

async function loadClub(req, res) {
  if (!mongoose.isValidObjectId(req.params.id)) { res.status(404).json({ error: 'Club no encontrado' }); return null; }
  const club = await Club.findOne({ _id: req.params.id, members: req.user._id });
  if (!club) { res.status(404).json({ error: 'Club no encontrado' }); return null; }
  return club;
}

const LOCATION_FIELDS = 'latitude longitude distance accuracy timestamp -_id';

// GET /api/clubs/:id/live?since=ISO&known=CODE1,CODE2
//   → miembros corriendo ahora (carreras públicas). Para las que el cliente
//   ya conoce (`known`) solo manda los puntos posteriores a `since`; para
//   las nuevas, el recorrido completo (muestreado). El cliente consulta cada ~15 s.
router.get('/live', auth, async (req, res) => {
  try {
    const club = await loadClub(req, res);
    if (!club) return;
    const now = new Date();
    const sinceRaw = req.query.since ? new Date(String(req.query.since)) : null;
    const since = sinceRaw && !Number.isNaN(sinceRaw.getTime()) && now - sinceRaw < 60 * 60000 ? sinceRaw : null;
    const known = new Set(String(req.query.known || '').toUpperCase().split(',').filter(Boolean));

    const sessions = await TrackingSession.find({ runner: { $in: club.members }, status: 'active', isPublic: true, deletedAt: null })
      .select('code title startedAt runner').populate('runner', 'displayName username avatar').limit(50).lean();

    const runners = await Promise.all(sessions.map(async (s) => {
      const full = !since || !known.has(s.code);
      const filter = { roomCode: s.code };
      // Incremental: lo nuevo + los últimos 5 min (para el ritmo actual).
      if (!full) filter.timestamp = { $gt: new Date(Math.min(since.getTime(), now - PACE_WINDOW_MS)) };
      const points = await TrackingLocation.find(filter).sort({ timestamp: 1 }).select(LOCATION_FIELDS).lean();
      return liveRunner(s, points, { now, since, full });
    }));
    runners.sort((a, b) => a.runner.name.localeCompare(b.runner.name));
    res.json({ success: true, now: now.toISOString(), runners });
  } catch (error) {
    fail(res, error);
  }
});

// GET /api/clubs/:id/dashboard?weeks=12&tz=-300 → km por semana, periodo vs
// anterior, tabla por miembro, horarios, distancias; `inactive` solo para organizadores.
router.get('/dashboard', auth, async (req, res) => {
  try {
    const club = await loadClub(req, res);
    if (!club) return;
    await club.populate('members', 'displayName username avatar');
    const weeks = Math.min(Math.max(parseInt(req.query.weeks, 10) || 12, 4), 52);
    const since = new Date(Date.now() - (weeks * 7 + 56) * 86400000);
    const runs = await TrackingSession.find({
      runner: { $in: club.members.map((m) => m._id) }, status: 'completed', deletedAt: null, startedAt: { $gte: since },
    }).select('runner startedAt endedAt totalDistance avgPace').lean();
    const manager = canManage(club, req.user._id);
    const d = clubDashboard({ members: club.members, runs, weeks, tzOffsetMin: tzOf(req) });
    if (!manager) delete d.inactive;
    res.json({ success: true, canManage: manager, club: { _id: club._id, name: club.name }, dashboard: d });
  } catch (error) {
    fail(res, error);
  }
});

module.exports = router;
