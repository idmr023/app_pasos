const express = require('express');
const mongoose = require('mongoose');
const auth = require('../middleware/auth');
const Club = require('../models/Club');
const TrackingSession = require('../models/TrackingSession');
const ClubOuting = require('../models/ClubOuting');
const TrainingGroup = require('../models/TrainingGroup');
const PlanTemplate = require('../models/PlanTemplate');
const { templateView } = require('../utils/coachTools');
const { syncClubOutings, outingSummary } = require('../services/clubOutings');
const { monthStart, clubRanking, progress, causeActive } = require('../utils/clubStats');
const { clubRole, canManage, setAdmin, afterLeave } = require('../utils/clubRoles');

// Clubes de running: código de invitación, ranking interno del mes, meta
// colectiva, reto solidario (km para una causa), salidas grupales y miembros
// corriendo en vivo. Ver docs/RUN_FEATURES.md.

const router = express.Router();
const MAX_MEMBERS = 200;
const MAX_CLUBS_PER_USER = 10;

function genCode() {
  return Math.random().toString(36).substring(2, 8).toUpperCase();
}

function tzOf(req) {
  const tz = parseInt(req.query.tz, 10);
  return Number.isFinite(tz) && Math.abs(tz) <= 840 ? tz : -300;
}

function cleanCause(c = {}) {
  const goalKm = Number(c.goalKm);
  const date = (v) => (v && !Number.isNaN(Date.parse(v)) ? new Date(v) : undefined);
  return {
    title: String(c.title || '').trim().slice(0, 80),
    description: String(c.description || '').trim().slice(0, 280),
    pledge: String(c.pledge || '').trim().slice(0, 120),
    goalKm: Number.isFinite(goalKm) ? Math.max(0, Math.min(1e6, goalKm)) : 0,
    startDate: date(c.startDate) || new Date(),
    endDate: date(c.endDate),
  };
}

async function sumKm(memberIds, from, to) {
  const match = { runner: { $in: memberIds }, status: 'completed', deletedAt: null, startedAt: { $gte: from } };
  if (to) match.startedAt.$lte = to;
  const [r] = await TrackingSession.aggregate([{ $match: match }, { $group: { _id: null, km: { $sum: '$totalDistance' } } }]);
  return r?.km || 0;
}

// GET /api/clubs → mis clubes (resumen)
router.get('/', auth, async (req, res) => {
  try {
    const clubs = await Club.find({ members: req.user._id }).sort({ updatedAt: -1 }).lean();
    const from = monthStart(new Date(), tzOf(req));
    const out = [];
    for (const c of clubs) {
      const km = await sumKm(c.members, from);
      out.push({
        _id: c._id, name: c.name, code: c.code, description: c.description,
        membersCount: c.members.length, isOwner: String(c.owner) === String(req.user._id),
        role: clubRole(c, req.user._id),
        month: progress(km, c.monthlyGoalKm),
        causeTitle: causeActive(c.cause) ? c.cause.title : null,
      });
    }
    res.json({ success: true, clubs: out });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

// POST /api/clubs { name, description?, monthlyGoalKm?, cause? }
router.post('/', auth, async (req, res) => {
  try {
    const name = String(req.body?.name || '').trim().slice(0, 50);
    if (name.length < 3) return res.status(400).json({ error: 'El nombre debe tener al menos 3 caracteres' });
    if ((await Club.countDocuments({ members: req.user._id })) >= MAX_CLUBS_PER_USER) {
      return res.status(400).json({ error: `Puedes estar en máximo ${MAX_CLUBS_PER_USER} clubes` });
    }
    let code = genCode();
    while (await Club.exists({ code })) code = genCode();
    const club = await Club.create({
      name,
      code,
      description: String(req.body?.description || '').trim().slice(0, 280),
      owner: req.user._id,
      members: [req.user._id],
      monthlyGoalKm: Math.max(1, Math.min(100000, Number(req.body?.monthlyGoalKm) || 100)),
      cause: req.body?.cause ? cleanCause(req.body.cause) : undefined,
    });
    res.status(201).json({ success: true, club: { _id: club._id, code: club.code, name: club.name } });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

// POST /api/clubs/join { code }
router.post('/join', auth, async (req, res) => {
  try {
    const code = String(req.body?.code || '').trim().toUpperCase();
    const club = await Club.findOne({ code });
    if (!club) return res.status(404).json({ error: 'No existe un club con ese código' });
    if (club.members.some((m) => String(m) === String(req.user._id))) {
      return res.json({ success: true, club: { _id: club._id, code: club.code, name: club.name }, already: true });
    }
    if (club.members.length >= MAX_MEMBERS) return res.status(400).json({ error: 'El club está lleno' });
    if ((await Club.countDocuments({ members: req.user._id })) >= MAX_CLUBS_PER_USER) {
      return res.status(400).json({ error: `Puedes estar en máximo ${MAX_CLUBS_PER_USER} clubes` });
    }
    club.members.push(req.user._id);
    await club.save();
    res.json({ success: true, club: { _id: club._id, code: club.code, name: club.name } });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

async function loadMemberClub(req, res) {
  if (!mongoose.isValidObjectId(req.params.id)) { res.status(404).json({ error: 'Club no encontrado' }); return null; }
  const club = await Club.findOne({ _id: req.params.id, members: req.user._id });
  if (!club) { res.status(404).json({ error: 'Club no encontrado' }); return null; }
  return club;
}

// GET /api/clubs/:id?tz=-300 → ranking del mes, meta, causa, en vivo, salidas
// GET /api/clubs/coaching → grupos de entrenamiento que dirijo (soy coach
// del grupo u organizador del club) en todos mis clubes. Panel del coach.
router.get('/coaching', auth, async (req, res) => {
  try {
    const clubs = await Club.find({ members: req.user._id }).select('name owner admins members').lean();
    const managed = clubs.filter((c) => canManage(c, req.user._id)).map((c) => c._id);
    const groups = await TrainingGroup.find({ $or: [{ coaches: req.user._id }, { club: { $in: managed } }], club: { $in: clubs.map((c) => c._id) } })
      .select('club name members plan.raceName plan.raceDate').sort({ name: 1 }).lean();
    const nameOf = new Map(clubs.map((c) => [String(c._id), c.name]));
    res.json({
      clubs: clubs.filter((c) => managed.some((m) => String(m) === String(c._id))).map((c) => ({ _id: c._id, name: c.name })),
      groups: groups.map((g) => ({
        _id: g._id, club: g.club, clubName: nameOf.get(String(g.club)) || '', name: g.name,
        memberCount: (g.members || []).length, planName: g.plan?.raceName || '', raceDate: g.plan?.raceDate || null,
      })),
    });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

// GET /api/clubs/plan-templates → mis plantillas de plan (Sprint 7)
router.get('/plan-templates', auth, async (req, res) => {
  try {
    const list = await PlanTemplate.find({ owner: req.user._id }).sort({ updatedAt: -1 }).lean();
    res.json({ templates: list.map(templateView) });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

// DELETE /api/clubs/plan-templates/:tid
router.delete('/plan-templates/:tid', auth, async (req, res) => {
  try {
    if (!mongoose.isValidObjectId(req.params.tid)) return res.status(404).json({ error: 'Plantilla no encontrada' });
    const r = await PlanTemplate.deleteOne({ _id: req.params.tid, owner: req.user._id });
    if (!r.deletedCount) return res.status(404).json({ error: 'Plantilla no encontrada' });
    res.json({ success: true });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

// GET /api/clubs/my-outings?days=14 → salidas próximas (no canceladas) de
// todos mis clubes a las que dije "voy". La app programa con esto los
// recordatorios locales (noche anterior / 1 h antes).
router.get('/my-outings', auth, async (req, res) => {
  try {
    const days = Math.min(Math.max(parseInt(req.query.days, 10) || 14, 1), 31);
    const now = new Date();
    const clubs = await Club.find({ members: req.user._id }); // docs completos: la migración guarda
    for (const c of clubs) await syncClubOutings(c, now);
    const outings = await ClubOuting.find({
      club: { $in: clubs.map((c) => c._id) },
      cancelled: { $ne: true },
      date: { $gte: now, $lte: new Date(now.getTime() + days * 86400000) },
      'rsvps.user': req.user._id,
    }).select('club title date meetingPoint').sort({ date: 1 }).limit(50).lean();
    const nameOf = new Map(clubs.map((c) => [String(c._id), c.name]));
    res.json({
      outings: outings.map((o) => ({
        _id: o._id, club: o.club, clubName: nameOf.get(String(o.club)) || '',
        title: o.title, date: o.date, meetingPoint: o.meetingPoint || '',
      })),
    });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

router.get('/:id', auth, async (req, res) => {
  try {
    const club = await loadMemberClub(req, res);
    if (!club) return;
    await club.populate('members', 'displayName username avatar');
    const memberIds = club.members.map((m) => m._id);
    const from = monthStart(new Date(), tzOf(req));
    const monthRuns = await TrackingSession.find({ runner: { $in: memberIds }, status: 'completed', deletedAt: null, startedAt: { $gte: from } })
      .select('runner totalDistance').lean();
    const ranking = clubRanking(club.members, monthRuns)
      .map((r) => ({ ...r, role: clubRole(club, r.user._id) }));
    const monthKm = ranking.reduce((a, r) => a + r.km, 0);

    let cause = null;
    if (club.cause?.title) {
      const km = await sumKm(memberIds, club.cause.startDate || club.createdAt, club.cause.endDate);
      cause = { ...club.toObject().cause, active: causeActive(club.cause), ...progress(km, club.cause.goalKm) };
    }

    const live = await TrackingSession.find({ runner: { $in: memberIds }, status: 'active', isPublic: true, deletedAt: null })
      .select('code title startedAt runner').populate('runner', 'displayName username avatar').lean();

    // Próximas salidas (colección ClubOuting; genera las recurrentes). Se
    // conservan `meetingPoint` (texto), `attendees` y `going` para las APK anteriores.
    await syncClubOutings(club);
    const outings = (await ClubOuting.find({ club: club._id, cancelled: false, date: { $gte: new Date(Date.now() - 6 * 3600000) } })
      .select('-route').sort({ date: 1 }).limit(5).lean())
      .map((o) => outingSummary(o, req.user._id));

    res.json({
      success: true,
      club: {
        _id: club._id, name: club.name, code: club.code, description: club.description,
        isOwner: String(club.owner) === String(req.user._id),
        role: clubRole(club, req.user._id),
        canManage: canManage(club, req.user._id),
        monthlyGoalKm: club.monthlyGoalKm,
        membersCount: club.members.length,
      },
      month: progress(monthKm, club.monthlyGoalKm),
      ranking,
      cause,
      live: live.map((s) => ({ code: s.code, title: s.title, startedAt: s.startedAt, name: s.runner?.displayName || s.runner?.username, avatar: s.runner?.avatar })),
      outings,
    });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

// PUT /api/clubs/:id (dueño o co-admin) { description?, monthlyGoalKm?, cause? | cause: null }
router.put('/:id', auth, async (req, res) => {
  try {
    const club = await loadMemberClub(req, res);
    if (!club) return;
    if (!canManage(club, req.user._id)) return res.status(403).json({ error: 'Solo los organizadores pueden editar el club' });
    if (typeof req.body?.description === 'string') club.description = req.body.description.trim().slice(0, 280);
    if (Number(req.body?.monthlyGoalKm) > 0) club.monthlyGoalKm = Math.min(100000, Number(req.body.monthlyGoalKm));
    if (req.body?.cause === null) club.cause = { title: '', description: '', pledge: '', goalKm: 0 };
    else if (req.body?.cause) club.cause = cleanCause(req.body.cause);
    await club.save();
    res.json({ success: true });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

// POST /api/clubs/:id/leave (si sale el dueño, pasa al siguiente; si queda vacío, se borra)
router.post('/:id/leave', auth, async (req, res) => {
  try {
    const club = await loadMemberClub(req, res);
    if (!club) return;
    club.members = club.members.filter((m) => String(m) !== String(req.user._id));
    if (!club.members.length) {
      await club.deleteOne();
      return res.json({ success: true, deleted: true });
    }
    const next = afterLeave(club, req.user._id, club.members);
    club.owner = next.owner;
    club.admins = next.admins;
    await club.save();
    res.json({ success: true });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

// GET /api/clubs/:id/members → miembros con su rol (para el panel)
router.get('/:id/members', auth, async (req, res) => {
  try {
    const club = await loadMemberClub(req, res);
    if (!club) return;
    await club.populate('members', 'displayName username avatar');
    const order = { owner: 0, admin: 1, member: 2 };
    const members = club.members
      .map((m) => ({ _id: m._id, name: m.displayName || m.username, username: m.username, avatar: m.avatar, role: clubRole(club, m._id) }))
      .sort((a, b) => order[a.role] - order[b.role] || a.name.localeCompare(b.name));
    res.json({ success: true, myRole: clubRole(club, req.user._id), members });
  } catch (error) {
    res.status(500).json({ error: error.message });
  }
});

// PUT /api/clubs/:id/admins/:userId { admin: true|false } (solo el dueño)
router.put('/:id/admins/:userId', auth, async (req, res) => {
  try {
    const club = await loadMemberClub(req, res);
    if (!club) return;
    if (clubRole(club, req.user._id) !== 'owner') return res.status(403).json({ error: 'Solo el creador puede nombrar co-admins' });
    if (!mongoose.isValidObjectId(req.params.userId)) return res.status(400).json({ error: 'Usuario inválido' });
    club.admins = setAdmin(club, new mongoose.Types.ObjectId(req.params.userId), req.body?.admin !== false);
    await club.save();
    res.json({ success: true, role: clubRole(club, req.params.userId) });
  } catch (error) {
    res.status(error.status || 500).json({ error: error.message });
  }
});

// Salidas grupales (únicas y recurrentes), inscripción, check-in y asistencia.
router.use('/:id', require('./clubOutings'));
// Eventos con inscripción pública, pagos, dorsales y check-in.
router.use('/:id', require('./clubEvents'));
// Mapa en vivo de los miembros y dashboard del club (fase 3).
router.use('/:id', require('./clubInsights'));
// Grupos de entrenamiento con plan y panel del coach (fase 4)
router.use('/:id', require('./clubGroups'));

module.exports = router;
