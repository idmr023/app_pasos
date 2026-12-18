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
const User = require('../models/User');
const SessionComment = require('../models/SessionComment');
const PlanTemplate = require('../models/PlanTemplate');
const { freshenPlan } = require('../services/planSync');
const {
  suggestPaces, normalizePaces, pacesView, templateFromPlan, planFromTemplate, templateView,
  athleteWindow, commentView, normalizeComment, groupReportCsv, addDays,
} = require('../utils/coachTools');
const { hasStrava } = require('../services/stravaClient');
const { bodyForCoach } = require('../services/bodyLog');
const ChangeRequest = require('../models/ChangeRequest');
const NutritionPlan = require('../models/NutritionPlan');
const { COUNTED, quota, normalizeSessionEdit, applySessionEdit, requestView } = require('../utils/changeRequests');
const { normalizeNutritionPlan } = require('../utils/nutritionStats');
const { extractJson } = require('../services/bundleImport');
const { planView: nutritionView } = require('./nutrition');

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

/**
 * Guarda `gen` ({raceName, goalKm, goalLabel, raceDate, startDate, sessions})
 * como plan del grupo y lo sincroniza a quienes lo siguen. Devuelve cuántos.
 */
async function applyGroupPlan(group, g, tz) {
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
  const plans = await TrainingPlan.find({ group: group._id, active: true });
  for (const p of plans) {
    const fresh = athletePlanDoc(group, p.user, p.tzOffsetMin ?? tz);
    const pToday = localDateStr(new Date(), p.tzOffsetMin ?? tz);
    p.sessions = mergeGroupPlan(p.sessions.map((s) => s.toObject()), fresh.sessions, pToday);
    Object.assign(p, { goalKm: fresh.goalKm, goalLabel: fresh.goalLabel, raceName: fresh.raceName, raceDate: fresh.raceDate, startDate: p.sessions[0]?.date || fresh.startDate, weeks: fresh.weeks, daysPerWeek: fresh.daysPerWeek });
    await p.save();
  }
  return plans.length;
}

const pacesOf = (group, userId) => (group.paces || []).find((p) => same(p.user, userId)) || null;

/** Filas del panel: carga, cumplimiento, avisos, ritmos y comentarios sin leer. */
async function athleteRows(group, tz, now = new Date()) {
  const ids = group.members.map((m) => m._id);
  const today = localDateStr(now, tz);
  const since = new Date(now.getTime() - 42 * 86400000);
  const [runs, plans, unread, pending] = await Promise.all([
    TrackingSession.find({ runner: { $in: ids }, status: 'completed', deletedAt: null, sport: { $ne: 'ride' }, startedAt: { $gte: since } })
      .select('runner startedAt endedAt totalDistance avgPace').lean(),
    TrainingPlan.find({ user: { $in: ids }, active: true }).select('user group source sessions raceName raceDate createdAt').lean(),
    SessionComment.aggregate([
      { $match: { group: group._id, fromCoach: false, readAt: null } },
      { $group: { _id: '$athlete', n: { $sum: 1 } } },
    ]),
    ChangeRequest.aggregate([
      { $match: { group: group._id, status: 'pending' } },
      { $group: { _id: '$athlete', n: { $sum: 1 } } },
    ]),
  ]);
  const pendingBy = new Map(pending.map((u) => [String(u._id), u.n]));
  const runsBy = new Map();
  for (const r of runs) {
    const k = String(r.runner);
    if (!runsBy.has(k)) runsBy.set(k, []);
    runsBy.get(k).push(r);
  }
  const planBy = new Map(plans.map((p) => [String(p.user), p]));
  const unreadBy = new Map(unread.map((u) => [String(u._id), u.n]));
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
      paces: pacesView(pacesOf(group, m._id)),
      unread: unreadBy.get(String(m._id)) || 0,
      requests: pendingBy.get(String(m._id)) || 0, // solicitudes de cambio por responder
    };
  });
  const order = { high: 0, moderate: 1, info: 2 };
  rows.sort((a, b) => (order[a.alerts[0]?.level] ?? 3) - (order[b.alerts[0]?.level] ?? 3) || a.user.name.localeCompare(b.user.name));
  return { today, rows };
}

/** Club + grupo + permiso de coach (o responde el error). */
async function coachContext(req, res) {
  const club = await loadClub(req, res);
  if (!club) return null;
  const group = await loadGroup(req, res, club);
  if (!group) return null;
  if (!canCoach(club, group, req.user._id)) { fail(res, 403, 'Solo los coaches del grupo'); return null; }
  return { club, group };
}

/** Atleta del grupo (:uid) o responde 404. */
function athleteOf(req, res, group) {
  const uid = req.params.uid;
  if (!mongoose.isValidObjectId(uid) || !(group.members || []).some((m) => same(m, uid))) {
    fail(res, 404, 'Ese atleta no está en el grupo');
    return null;
  }
  return uid;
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

    const synced = await applyGroupPlan(group, plan.gen, tz);
    res.json({ success: true, plan: planSummary(group.plan), synced });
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
    const ctx = await coachContext(req, res);
    if (!ctx) return;
    const { club, group } = ctx;
    await group.populate('members', USER_FIELDS);
    await group.populate('coaches', USER_FIELDS);
    const { today, rows } = await athleteRows(group, tzOf(req.query.tz));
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

// GET /api/clubs/:id/groups/:gid/report.csv?tz → reporte del grupo (Excel)
router.get('/groups/:gid/report.csv', auth, async (req, res) => {
  try {
    const ctx = await coachContext(req, res);
    if (!ctx) return;
    const { group } = ctx;
    await group.populate('members', USER_FIELDS);
    const { today, rows } = await athleteRows(group, tzOf(req.query.tz));
    const slug = group.name.normalize('NFD').replace(/[̀-ͯ]/g, '').replace(/[^\w]+/g, '-').replace(/^-|-$/g, '').toLowerCase() || 'grupo';
    res.json({ csv: groupReportCsv(group, rows, today), filename: `reporte-${slug}-${today}.csv`, today, summary: groupSummary(rows), athletes: rows });
  } catch (error) {
    fail(res, 500, error.message);
  }
});

// GET /api/clubs/:id/groups/:gid/athletes/:uid?tz → detalle para el coach:
// sesiones de las últimas 3 semanas y las próximas 2 con su origen
// (app, GPX, Strava, a mano), comentarios y ritmos. Pone al día la bitácora
// (carreras de la app y Strava si pasaron 6 h) y marca como leídos los
// comentarios del atleta.
router.get('/groups/:gid/athletes/:uid', auth, async (req, res) => {
  try {
    const ctx = await coachContext(req, res);
    if (!ctx) return;
    const { group } = ctx;
    const uid = athleteOf(req, res, group);
    if (!uid) return;
    const tz = tzOf(req.query.tz);
    const now = new Date();
    const today = localDateStr(now, tz);
    const from = addDays(today, -21);
    const to = addDays(today, 14);
    const month = today.slice(0, 7);
    const [athlete, plan, runs, body, requests, used, nPlan] = await Promise.all([
      User.findById(uid),
      TrainingPlan.findOne({ user: uid, active: true }),
      TrackingSession.find({ runner: uid, status: 'completed', deletedAt: null, sport: { $ne: 'ride' }, startedAt: { $gte: new Date(now - 90 * 86400000) } })
        .select('startedAt endedAt totalDistance avgPace').lean(),
      bodyForCoach(uid, { tz, now }), // null si el atleta no lo compartió (opt-in)
      ChangeRequest.find({ group: group._id, athlete: uid, status: { $ne: 'cancelled' } }).sort({ createdAt: -1 }).limit(20).lean(),
      ChangeRequest.countDocuments({ athlete: uid, month, status: { $in: COUNTED } }),
      NutritionPlan.findOne({ user: uid }).populate('coach', USER_FIELDS).lean(),
    ]);
    if (!athlete) return fail(res, 404, 'Atleta no encontrado');
    if (plan && await freshenPlan(athlete, plan, { now })) {
      plan.markModified('sessions');
      await plan.save();
    }
    await SessionComment.updateMany({ group: group._id, athlete: uid, fromCoach: false, readAt: null }, { $set: { readAt: now } });
    const comments = await SessionComment.find({ group: group._id, athlete: uid, date: { $gte: from, $lte: to } })
      .sort({ createdAt: 1 }).populate('author', USER_FIELDS).lean();
    const paces = pacesOf(group, uid);
    const since = plan?.createdAt ? localDateStr(plan.createdAt, tz) : null;
    const win = athleteWindow(plan, comments.map((c) => commentView(c, req.user._id)), paces, { from, to, today, since });
    res.json({
      today,
      from,
      to,
      user: person(athlete),
      following: !!plan && same(plan.group, group._id),
      planName: plan ? plan.raceName || 'Plan propio' : null,
      hasStrava: hasStrava(athlete),
      stravaSyncedAt: plan?.stravaSyncedAt || null,
      paces: pacesView(paces),
      suggested: suggestPaces(runs, now),
      body,
      changeRequests: requests.map(requestView),
      changeQuota: quota(used, month),
      nutrition: nutritionForCoach(nPlan),
      ...win,
    });
  } catch (error) {
    fail(res, 500, error.message);
  }
});

// POST /api/clubs/:id/groups/:gid/athletes/:uid/comments { date, text } → coach comenta una sesión
router.post('/groups/:gid/athletes/:uid/comments', auth, async (req, res) => {
  try {
    const ctx = await coachContext(req, res);
    if (!ctx) return;
    const uid = athleteOf(req, res, ctx.group);
    if (!uid) return;
    let body;
    try { body = normalizeComment(req.body); } catch (e) { return fail(res, 400, e.message); }
    const c = await SessionComment.create({ group: ctx.group._id, athlete: uid, author: req.user._id, fromCoach: true, ...body });
    await c.populate('author', USER_FIELDS);
    res.status(201).json({ success: true, comment: commentView(c.toObject(), req.user._id) });
  } catch (error) {
    fail(res, 500, error.message);
  }
});

// DELETE /api/clubs/:id/groups/:gid/athletes/:uid/comments/:cid → solo el autor
router.delete('/groups/:gid/athletes/:uid/comments/:cid', auth, async (req, res) => {
  try {
    const ctx = await coachContext(req, res);
    if (!ctx) return;
    if (!mongoose.isValidObjectId(req.params.cid)) return fail(res, 404, 'Comentario no encontrado');
    const r = await SessionComment.deleteOne({ _id: req.params.cid, group: ctx.group._id, author: req.user._id });
    if (!r.deletedCount) return fail(res, 404, 'Comentario no encontrado');
    res.json({ success: true });
  } catch (error) {
    fail(res, 500, error.message);
  }
});

// PUT /api/clubs/:id/groups/:gid/athletes/:uid/paces
//   { easyFrom, easyTo, marathon, threshold, interval, note } ("5:45" o s/km)
//   { suggested: true } → usa los ritmos sugeridos por sus carreras
router.put('/groups/:gid/athletes/:uid/paces', auth, async (req, res) => {
  try {
    const ctx = await coachContext(req, res);
    if (!ctx) return;
    const { group } = ctx;
    const uid = athleteOf(req, res, group);
    if (!uid) return;
    let paces;
    if (req.body?.suggested === true) {
      const runs = await TrackingSession.find({ runner: uid, status: 'completed', deletedAt: null, sport: { $ne: 'ride' }, startedAt: { $gte: new Date(Date.now() - 90 * 86400000) } })
        .select('startedAt totalDistance avgPace').lean();
      const s = suggestPaces(runs);
      if (!s) return fail(res, 400, 'Aún no hay una carrera de 3 km o más en los últimos 90 días para sugerir ritmos');
      paces = { ...s.paces, note: `Sugeridos con su ${s.basedOn.km} km del ${s.basedOn.date} (VDOT ${s.vdot})` };
    } else {
      try { paces = normalizePaces(req.body || {}); } catch (e) { return fail(res, 400, e.message); }
    }
    const entry = { user: uid, ...paces, updatedAt: new Date(), by: req.user._id };
    await TrainingGroup.updateOne({ _id: group._id }, { $pull: { paces: { user: uid } } });
    await TrainingGroup.updateOne({ _id: group._id }, { $push: { paces: entry } });
    res.json({ success: true, paces: pacesView(entry) });
  } catch (error) {
    fail(res, 500, error.message);
  }
});

// DELETE /api/clubs/:id/groups/:gid/athletes/:uid/paces
router.delete('/groups/:gid/athletes/:uid/paces', auth, async (req, res) => {
  try {
    const ctx = await coachContext(req, res);
    if (!ctx) return;
    const uid = athleteOf(req, res, ctx.group);
    if (!uid) return;
    await TrainingGroup.updateOne({ _id: ctx.group._id }, { $pull: { paces: { user: uid } } });
    res.json({ success: true });
  } catch (error) {
    fail(res, 500, error.message);
  }
});

// ───────────── Solicitudes de cambio del atleta ─────────────

// PATCH /api/clubs/:id/groups/:gid/athletes/:uid/change-requests/:rid
//   { status: 'approved' | 'rejected', reply?, session?: { type, title, description, distanceKm, gymRoutine } }
// Al aprobar, `session` reescribe la sesión de ese día solo para este atleta
// (queda `custom`: el plan del grupo ya no la pisa). La respuesta le llega
// también como comentario del coach en ese día.
router.patch('/groups/:gid/athletes/:uid/change-requests/:rid', auth, async (req, res) => {
  try {
    const ctx = await coachContext(req, res);
    if (!ctx) return;
    const { group } = ctx;
    const uid = athleteOf(req, res, group);
    if (!uid) return;
    if (!mongoose.isValidObjectId(req.params.rid)) return fail(res, 404, 'Solicitud no encontrada');
    const status = req.body?.status;
    if (status !== 'approved' && status !== 'rejected') return fail(res, 400, 'status debe ser approved o rejected');
    const reply = String(req.body?.reply || '').replace(/\s+/g, ' ').trim().slice(0, 300);
    let edit = {};
    if (status === 'approved') {
      try { edit = normalizeSessionEdit(req.body?.session); } catch (e) { return fail(res, 400, e.message); }
    }
    const request = await ChangeRequest.findOne({ _id: req.params.rid, group: group._id, athlete: uid, status: 'pending' });
    if (!request) return fail(res, 404, 'Esa solicitud ya fue respondida o retirada');

    let applied = false;
    if (Object.keys(edit).length) {
      const plan = await TrainingPlan.findOne({ user: uid, active: true, group: group._id });
      const session = plan?.sessions.find((s) => s.date === request.date);
      if (!session) return fail(res, 409, 'El atleta ya no tiene esa sesión en su plan: aprueba sin cambios o rechaza');
      applied = applySessionEdit(plan, session, edit);
      plan.markModified('weeks');
      await plan.save();
    }
    request.status = status;
    request.reply = reply;
    request.resolvedBy = req.user._id;
    request.resolvedAt = new Date();
    await request.save();
    const head = status === 'approved' ? (applied ? 'Cambio aprobado: ya está en tu plan.' : 'Cambio aprobado.') : 'Cambio no aprobado.';
    await SessionComment.create({ group: group._id, athlete: uid, author: req.user._id, fromCoach: true, date: request.date, text: `${head}${reply ? ` ${reply}` : ''}`.slice(0, 500) });
    res.json({ success: true, request: requestView(request), applied });
  } catch (error) {
    fail(res, 500, error.message);
  }
});

// ───────────── Nutrición planificada por el coach ─────────────

/** Lo que ve el coach del plan de comidas del atleta: el contenido solo si lo hizo un coach. */
function nutritionForCoach(nPlan) {
  if (!nPlan) return { hasPlan: false, byCoach: false, plan: null };
  const byCoach = nPlan.source === 'coach';
  return { hasPlan: true, byCoach, plan: byCoach ? nutritionView(nPlan) : null };
}

// PUT /api/clubs/:id/groups/:gid/athletes/:uid/nutrition
//   { text } (respuesta de la IA con el prompt de nutrición) o { days, gel, notes }
//   + preview?, replace? → plan de comidas del atleta, hecho por su coach.
// Si el atleta ya tiene uno propio, hace falta `replace: true`.
router.put('/groups/:gid/athletes/:uid/nutrition', auth, async (req, res) => {
  try {
    const ctx = await coachContext(req, res);
    if (!ctx) return;
    const uid = athleteOf(req, res, ctx.group);
    if (!uid) return;
    const b = req.body || {};
    let raw = b;
    if (typeof b.text === 'string') {
      if (b.text.length > 200000) return fail(res, 413, 'El texto es demasiado grande (máx. 200 KB)');
      const json = extractJson(b.text);
      if (!json) return fail(res, 400, 'No se encontró el plan: pega la respuesta completa de tu IA');
      raw = json.nutrition || json.nutricion || json.comidas || json.dieta || json;
    }
    const parsed = normalizeNutritionPlan(raw);
    if (!parsed || !Object.keys(parsed.days).length) return fail(res, 400, 'El plan no trae comidas para ningún tipo de día');
    const current = await NutritionPlan.findOne({ user: uid }).select('source').lean();
    const hasOwn = !!current && current.source !== 'coach';
    const summary = { days: Object.fromEntries(Object.entries(parsed.days).map(([k, v]) => [k, v.length])), gel: parsed.gel, notes: parsed.notes, replacesOwn: hasOwn };
    if (b.preview) return res.json({ preview: true, summary });
    if (hasOwn && b.replace !== true) return res.status(409).json({ error: 'El atleta ya tiene su propio plan de comidas. ¿Reemplazarlo?', code: 'HAS_OWN', summary });
    const days = { rest: [], easy: [], hard: [], long: [], carbLoad: [], race: [], ...parsed.days };
    const doc = await NutritionPlan.findOneAndUpdate(
      { user: uid },
      { $set: { days, gel: parsed.gel || { name: '', carbsG: null }, notes: parsed.notes, source: 'coach', coach: req.user._id, group: ctx.group._id } },
      { upsert: true, new: true },
    ).populate('coach', USER_FIELDS).lean();
    res.json({ success: true, nutrition: nutritionForCoach(doc) });
  } catch (error) {
    fail(res, 500, error.message);
  }
});

// DELETE /api/clubs/:id/groups/:gid/athletes/:uid/nutrition → quita el plan que hizo un coach (no el propio del atleta)
router.delete('/groups/:gid/athletes/:uid/nutrition', auth, async (req, res) => {
  try {
    const ctx = await coachContext(req, res);
    if (!ctx) return;
    const uid = athleteOf(req, res, ctx.group);
    if (!uid) return;
    const r = await NutritionPlan.deleteOne({ user: uid, source: 'coach' });
    if (!r.deletedCount) return fail(res, 404, 'No hay un plan de comidas hecho por el coach');
    res.json({ success: true });
  } catch (error) {
    fail(res, 500, error.message);
  }
});

// POST /api/clubs/:id/groups/:gid/plan/template { name, overwrite? } → guarda el plan del grupo como plantilla mía
router.post('/groups/:gid/plan/template', auth, async (req, res) => {
  try {
    const ctx = await coachContext(req, res);
    if (!ctx) return;
    let tpl;
    try { tpl = templateFromPlan(ctx.group.plan, req.body?.name); } catch (e) { return fail(res, 400, e.message); }
    const existing = await PlanTemplate.findOne({ owner: req.user._id, name: tpl.name });
    if (existing && req.body?.overwrite !== true) return res.status(409).json({ error: `Ya tienes una plantilla «${tpl.name}»`, code: 'EXISTS' });
    if (!existing && (await PlanTemplate.countDocuments({ owner: req.user._id })) >= 50) return fail(res, 400, 'Máximo 50 plantillas');
    const doc = existing ? Object.assign(existing, tpl) : new PlanTemplate({ owner: req.user._id, ...tpl });
    await doc.save();
    res.status(existing ? 200 : 201).json({ success: true, template: templateView(doc) });
  } catch (error) {
    fail(res, 500, error.message);
  }
});

// POST /api/clubs/:id/groups/:gid/plan/from-template { templateId, raceDate | startDate, raceName?, preview?, tzOffsetMin? }
router.post('/groups/:gid/plan/from-template', auth, async (req, res) => {
  try {
    const ctx = await coachContext(req, res);
    if (!ctx) return;
    const { group } = ctx;
    const tid = req.body?.templateId;
    if (!mongoose.isValidObjectId(tid)) return fail(res, 404, 'Plantilla no encontrada');
    const tpl = await PlanTemplate.findOne({ _id: tid, owner: req.user._id }).lean();
    if (!tpl) return fail(res, 404, 'Plantilla no encontrada');
    let gen;
    try { gen = planFromTemplate(tpl, req.body || {}); } catch (e) { return fail(res, 400, e.message); }
    const tz = tzOf(req.body?.tzOffsetMin);
    const today = localDateStr(new Date(), tz);
    if (gen.raceDate < today) return fail(res, 400, 'La carrera quedaría en el pasado: elige otra fecha');
    const followers = await TrainingPlan.countDocuments({ group: group._id, active: true });
    const summary = { ...planSummary({ ...gen, updatedAt: null }), pastSessions: gen.sessions.filter((x) => x.date < today).length };
    if (req.body?.preview) return res.json({ preview: true, plan: summary, followers, replaces: !!group.plan });
    const synced = await applyGroupPlan(group, gen, tz);
    res.json({ success: true, plan: planSummary(group.plan), synced });
  } catch (error) {
    fail(res, 500, error.message);
  }
});

module.exports = router;
