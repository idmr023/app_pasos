const express = require('express');
const mongoose = require('mongoose');
const auth = require('../middleware/auth');
const Club = require('../models/Club');
const TrainingGroup = require('../models/TrainingGroup');
const TrainingPlan = require('../models/TrainingPlan');
const TrackingSession = require('../models/TrackingSession');
const { canManage } = require('../utils/clubRoles');
const { parseBundle, planFromBundle } = require('../services/bundleImport');
const { localDateStr } = require('../services/planGenerator');
const { athleteLoad, planCompliance, athleteAlerts, mergeGroupPlan, groupSummary } = require('../utils/coachPanel');

// Panel del coach (fase 4): grupos de entrenamiento del club con su plan,
// y carga + cumplimiento de cada atleta. Montado en /api/clubs/:id.
//
// Quién puede qué:
//   organizadores del club → crear/borrar grupos y nombrar coaches
//   coaches del grupo      → editar el grupo, subir su plan, ver atletas
//   miembros del club      → unirse/salir (al unirse aceptan compartir su
//                            carga y cumplimiento con los coaches) y seguir el plan
// Ver docs/PANEL.md.

const router = express.Router({ mergeParams: true });
const same = (a, b) => String(a?._id ?? a) === String(b?._id ?? b);
const USER_FIELDS = 'displayName username avatar';

function fail(res, status, error) {
  res.status(status).json({ error });
}

function tzOf(v) {
  const tz = parseInt(v, 10);
  return Number.isFinite(tz) && Math.abs(tz) <= 14 * 60 ? tz : -300;
}

async function loadClub(req, res) {
  if (!mongoose.isValidObjectId(req.params.id)) { fail(res, 404, 'Club no encontrado'); return null; }
  const club = await Club.findOne({ _id: req.params.id, members: req.user._id });
  if (!club) { fail(res, 404, 'Club no encontrado'); return null; }
  return club;
}

async function loadGroup(req, res, club) {
  if (!mongoose.isValidObjectId(req.params.gid)) { fail(res, 404, 'Grupo no encontrado'); return null; }
  const group = await TrainingGroup.findOne({ _id: req.params.gid, club: club._id });
  if (!group) { fail(res, 404, 'Grupo no encontrado'); return null; }
  return group;
}

const isCoach = (group, userId) => (group.coaches || []).some((c) => same(c, userId));
const canCoach = (club, group, userId) => canManage(club, userId) || isCoach(group, userId);
const person = (u) => (u ? { _id: u._id, name: u.displayName || u.username, avatar: u.avatar || '' } : null);

function planSummary(plan) {
  if (!plan) return null;
  const sessions = plan.sessions || [];
  return {
    raceName: plan.raceName || '',
    goalKm: plan.goalKm,
    goalLabel: plan.goalLabel,
    raceDate: plan.raceDate,
    startDate: plan.startDate,
    count: sessions.length,
    totalKm: Math.round(sessions.reduce((a, s) => a + (s.distanceKm || 0), 0)),
    updatedAt: plan.updatedAt,
  };
}

function groupView(group, club, userId, followingGroupId) {
  return {
    _id: group._id,
    name: group.name,
    description: group.description,
    coaches: (group.coaches || []).map((c) => (c.displayName || c.username ? person(c) : { _id: c })),
    memberCount: (group.members || []).length,
    isMember: (group.members || []).some((m) => same(m, userId)),
    isCoach: isCoach(group, userId),
    canCoach: canCoach(club, group, userId),
    following: followingGroupId != null && same(followingGroupId, group._id),
    plan: planSummary(group.plan),
  };
}

/** Plan del grupo → documento TrainingPlan de un atleta. */
function athletePlanDoc(group, userId, tz) {
  const p = group.plan;
  const sessions = p.sessions.map((s) => ({ ...(s.toObject ? s.toObject() : s), done: false }));
  const mondayOf = (d) => {
    const dt = new Date(`${d}T00:00:00Z`);
    return new Date(dt.getTime() - ((dt.getUTCDay() + 6) % 7) * 86400000).toISOString().slice(0, 10);
  };
  const weeksMap = new Map();
  const first = Date.parse(mondayOf(p.startDate));
  for (const s of sessions) {
    const ws = mondayOf(s.date);
    const index = Math.round((Date.parse(ws) - first) / (7 * 86400000)) + 1;
    s.week = index;
    const w = weeksMap.get(index) || { index, phase: 'custom', weekStart: ws, targetKm: 0 };
    w.targetKm = Math.round((w.targetKm + (s.distanceKm || 0)) * 10) / 10;
    weeksMap.set(index, w);
  }
  return {
    user: userId,
    goalKm: p.goalKm || 42.2,
    goalLabel: p.goalLabel,
    raceName: p.raceName || group.name,
    raceDate: p.raceDate,
    startDate: p.startDate,
    daysPerWeek: Math.round(sessions.length / Math.max(1, weeksMap.size)),
    tzOffsetMin: tz,
    weeks: [...weeksMap.values()].sort((a, b) => a.index - b.index),
    sessions,
    active: true,
    source: 'coach',
    group: group._id,
  };
}

// GET /api/clubs/:id/groups → grupos del club
router.get('/groups', auth, async (req, res) => {
  try {
    const club = await loadClub(req, res);
    if (!club) return;
    const [groups, mine] = await Promise.all([
      TrainingGroup.find({ club: club._id }).sort({ name: 1 }).populate('coaches', USER_FIELDS).lean(),
      TrainingPlan.findOne({ user: req.user._id, active: true }).select('group').lean(),
    ]);
    res.json({ canManage: canManage(club, req.user._id), groups: groups.map((g) => groupView(g, club, req.user._id, mine?.group)) });
  } catch (error) {
    fail(res, 500, error.message);
  }
});

// POST /api/clubs/:id/groups { name, description? } → solo organizadores
router.post('/groups', auth, async (req, res) => {
  try {
    const club = await loadClub(req, res);
    if (!club) return;
    if (!canManage(club, req.user._id)) return fail(res, 403, 'Solo los organizadores crean grupos');
    const name = String(req.body?.name || '').trim().slice(0, 40);
    if (name.length < 2) return fail(res, 400, 'Ponle nombre al grupo');
    if (await TrainingGroup.countDocuments({ club: club._id }) >= 30) return fail(res, 400, 'Máximo 30 grupos por club');
    if (await TrainingGroup.exists({ club: club._id, name })) return fail(res, 409, 'Ya hay un grupo con ese nombre');
    const group = await TrainingGroup.create({
      club: club._id,
      name,
      description: String(req.body?.description || '').trim().slice(0, 300),
      coaches: [req.user._id],
      createdBy: req.user._id,
    });
    res.status(201).json({ group: groupView(group.toObject(), club, req.user._id, null) });
  } catch (error) {
    fail(res, 500, error.message);
  }
});

// PUT /api/clubs/:id/groups/:gid { name?, description? } → coach u organizador
router.put('/groups/:gid', auth, async (req, res) => {
  try {
    const club = await loadClub(req, res);
    if (!club) return;
    const group = await loadGroup(req, res, club);
    if (!group) return;
    if (!canCoach(club, group, req.user._id)) return fail(res, 403, 'Solo los coaches del grupo');
    if (req.body?.name != null) {
      const name = String(req.body.name).trim().slice(0, 40);
      if (name.length < 2) return fail(res, 400, 'Ponle nombre al grupo');
      if (name !== group.name && await TrainingGroup.exists({ club: club._id, name })) return fail(res, 409, 'Ya hay un grupo con ese nombre');
      group.name = name;
    }
    if (req.body?.description != null) group.description = String(req.body.description).trim().slice(0, 300);
    await group.save();
    res.json({ group: groupView(group.toObject(), club, req.user._id, null) });
  } catch (error) {
    fail(res, 500, error.message);
  }
});

// DELETE /api/clubs/:id/groups/:gid → organizadores. Los atletas conservan
// su plan (deja de sincronizarse).
router.delete('/groups/:gid', auth, async (req, res) => {
  try {
    const club = await loadClub(req, res);
    if (!club) return;
    const group = await loadGroup(req, res, club);
    if (!group) return;
    if (!canManage(club, req.user._id)) return fail(res, 403, 'Solo los organizadores borran grupos');
    await TrainingPlan.updateMany({ group: group._id }, { $set: { group: null } });
    await group.deleteOne();
    res.json({ success: true });
  } catch (error) {
    fail(res, 500, error.message);
  }
});

// POST /api/clubs/:id/groups/:gid/join → me uno (y comparto carga y cumplimiento con los coaches)
router.post('/groups/:gid/join', auth, async (req, res) => {
  try {
    const club = await loadClub(req, res);
    if (!club) return;
    const group = await loadGroup(req, res, club);
    if (!group) return;
    if ((group.members || []).length >= 300) return fail(res, 400, 'El grupo está lleno');
    await TrainingGroup.updateOne({ _id: group._id }, { $addToSet: { members: req.user._id } });
    res.json({ success: true });
  } catch (error) {
    fail(res, 500, error.message);
  }
});

// POST /api/clubs/:id/groups/:gid/leave → salgo; mi plan se queda pero ya no se sincroniza
router.post('/groups/:gid/leave', auth, async (req, res) => {
  try {
    const club = await loadClub(req, res);
    if (!club) return;
    const group = await loadGroup(req, res, club);
    if (!group) return;
    await TrainingGroup.updateOne({ _id: group._id }, { $pull: { members: req.user._id } });
    await TrainingPlan.updateMany({ user: req.user._id, group: group._id }, { $set: { group: null } });
    res.json({ success: true });
  } catch (error) {
    fail(res, 500, error.message);
  }
});

// PUT /api/clubs/:id/groups/:gid/coaches/:userId { coach } → organizadores
router.put('/groups/:gid/coaches/:userId', auth, async (req, res) => {
  try {
    const club = await loadClub(req, res);
    if (!club) return;
    const group = await loadGroup(req, res, club);
    if (!group) return;
    if (!canManage(club, req.user._id)) return fail(res, 403, 'Solo los organizadores nombran coaches');
    const target = req.params.userId;
    if (!(club.members || []).some((m) => same(m, target))) return fail(res, 400, 'Esa persona no es miembro del club');
    const makeCoach = req.body?.coach !== false;
    if (makeCoach && (group.coaches || []).length >= 10) return fail(res, 400, 'Máximo 10 coaches por grupo');
    if (!makeCoach && group.coaches.length <= 1 && isCoach(group, target)) return fail(res, 400, 'El grupo necesita al menos un coach');
    await TrainingGroup.updateOne({ _id: group._id }, makeCoach ? { $addToSet: { coaches: target } } : { $pull: { coaches: target } });
    res.json({ success: true });
  } catch (error) {
    fail(res, 500, error.message);
  }
});

/**
 * PUT /api/clubs/:id/groups/:gid/plan
 * { text, preview?, raceName?, raceDate?, goalKm?, tzOffsetMin? } → coach.
 * Lo pegado es lo mismo que en la importación unificada (respuesta de la IA
 * o filas de la hoja); solo se usa la parte del plan. Al guardar, quien ya
 * sigue el plan del grupo recibe la versión nueva (conserva lo que hizo).
 */
router.put('/groups/:gid/plan', auth, async (req, res) => {
  try {
    const club = await loadClub(req, res);
    if (!club) return;
    const group = await loadGroup(req, res, club);
    if (!group) return;
    if (!canCoach(club, group, req.user._id)) return fail(res, 403, 'Solo los coaches del grupo suben su plan');
    const text = String(req.body?.text || '');
    if (!text.trim()) return fail(res, 400, 'Pega primero la respuesta de tu IA');
    if (text.length > 200000) return fail(res, 413, 'El texto es demasiado grande (máx. 200 KB)');
    const tz = tzOf(req.body?.tzOffsetMin);
    const today = localDateStr(new Date(), tz);
    const parsed = parseBundle(text, { defaultYear: parseInt(today.slice(0, 4), 10) });
    const plan = planFromBundle(parsed.plan, req.body || {});
    if (plan.error) return res.status(400).json({ error: plan.error, skipped: parsed.plan?.skipped || [] });
    const followers = await TrainingPlan.countDocuments({ group: group._id, active: true });
    if (req.body?.preview) return res.json({ preview: true, plan: plan.summary, followers });

    const g = plan.gen;
    group.plan = {
      raceName: g.raceName,
      goalKm: g.goalKm,
      goalLabel: g.goalLabel,
      raceDate: g.raceDate,
      startDate: g.startDate,
      sessions: g.sessions.map(({ date, type, distanceKm, title, description, gymRoutine }) => ({ date, type, distanceKm, title, description, gymRoutine })),
      updatedAt: new Date(),
    };
    await group.save();
    // Sincroniza a quienes lo siguen.
    const plans = await TrainingPlan.find({ group: group._id, active: true });
    for (const p of plans) {
      const fresh = athletePlanDoc(group, p.user, p.tzOffsetMin ?? tz);
      const pToday = localDateStr(new Date(), p.tzOffsetMin ?? tz);
      p.sessions = mergeGroupPlan(p.sessions.map((s) => s.toObject()), fresh.sessions, pToday);
      Object.assign(p, { goalKm: fresh.goalKm, goalLabel: fresh.goalLabel, raceName: fresh.raceName, raceDate: fresh.raceDate, startDate: p.sessions[0]?.date || fresh.startDate, weeks: fresh.weeks, daysPerWeek: fresh.daysPerWeek });
      await p.save();
    }
    res.json({ success: true, plan: planSummary(group.plan), synced: plans.length });
  } catch (error) {
    fail(res, 500, error.message);
  }
});

// DELETE /api/clubs/:id/groups/:gid/plan → coach. Los atletas conservan su copia.
router.delete('/groups/:gid/plan', auth, async (req, res) => {
  try {
    const club = await loadClub(req, res);
    if (!club) return;
    const group = await loadGroup(req, res, club);
    if (!group) return;
    if (!canCoach(club, group, req.user._id)) return fail(res, 403, 'Solo los coaches del grupo');
    group.plan = null;
    await group.save();
    await TrainingPlan.updateMany({ group: group._id }, { $set: { group: null } });
    res.json({ success: true });
  } catch (error) {
    fail(res, 500, error.message);
  }
});

// POST /api/clubs/:id/groups/:gid/plan/follow { tzOffsetMin? } → el plan del grupo pasa a ser mi plan
router.post('/groups/:gid/plan/follow', auth, async (req, res) => {
  try {
    const club = await loadClub(req, res);
    if (!club) return;
    const group = await loadGroup(req, res, club);
    if (!group) return;
    if (!group.plan?.sessions?.length) return fail(res, 400, 'El grupo aún no tiene plan');
    if (!(group.members || []).some((m) => same(m, req.user._id))) {
      await TrainingGroup.updateOne({ _id: group._id }, { $addToSet: { members: req.user._id } });
    }
    const tz = tzOf(req.body?.tzOffsetMin);
    await TrainingPlan.updateMany({ user: req.user._id, active: true }, { active: false });
    const plan = await TrainingPlan.create(athletePlanDoc(group, req.user._id, tz));
    res.status(201).json({ success: true, planId: plan._id, count: plan.sessions.length });
  } catch (error) {
    fail(res, 500, error.message);
  }
});

// GET /api/clubs/:id/groups/:gid/athletes?tz → panel del coach
router.get('/groups/:gid/athletes', auth, async (req, res) => {
  try {
    const club = await loadClub(req, res);
    if (!club) return;
    const group = await loadGroup(req, res, club);
    if (!group) return;
    if (!canCoach(club, group, req.user._id)) return fail(res, 403, 'Solo los coaches del grupo ven a sus atletas');
    await group.populate('members', USER_FIELDS);
    await group.populate('coaches', USER_FIELDS);
    const ids = group.members.map((m) => m._id);
    const tz = tzOf(req.query.tz);
    const now = new Date();
    const today = localDateStr(now, tz);
    const since = new Date(now.getTime() - 42 * 86400000);
    const [runs, plans] = await Promise.all([
      TrackingSession.find({ runner: { $in: ids }, status: 'completed', deletedAt: null, startedAt: { $gte: since } })
        .select('runner startedAt endedAt totalDistance avgPace').lean(),
      TrainingPlan.find({ user: { $in: ids }, active: true }).select('user group source sessions raceName raceDate createdAt').lean(),
    ]);
    const runsBy = new Map();
    for (const r of runs) {
      const k = String(r.runner);
      if (!runsBy.has(k)) runsBy.set(k, []);
      runsBy.get(k).push(r);
    }
    const planBy = new Map(plans.map((p) => [String(p.user), p]));
    const rows = group.members.map((m) => {
      const plan = planBy.get(String(m._id)) || null;
      const following = !!plan && same(plan.group, group._id);
      const load = athleteLoad(runsBy.get(String(m._id)) || [], { now, tzOffsetMin: tz });
      const compliance = plan ? planCompliance(plan, today, { since: plan.createdAt ? localDateStr(plan.createdAt, tz) : null }) : null;
      return {
        user: person(m),
        following,
        planName: plan ? (following ? group.plan?.raceName || group.name : plan.raceName || 'Plan propio') : null,
        load,
        compliance,
        alerts: athleteAlerts(load, compliance, { following: following || !group.plan }),
      };
    });
    const order = { high: 0, moderate: 1, info: 2 };
    rows.sort((a, b) => (order[a.alerts[0]?.level] ?? 3) - (order[b.alerts[0]?.level] ?? 3) || a.user.name.localeCompare(b.user.name));
    res.json({
      today,
      group: { ...groupView(group.toObject(), club, req.user._id, null), coaches: group.coaches.map(person) },
      summary: groupSummary(rows),
      athletes: rows,
      canManage: canManage(club, req.user._id),
    });
  } catch (error) {
    fail(res, 500, error.message);
  }
});

module.exports = router;
