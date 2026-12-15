const RunRecord = require('../models/RunRecord');
const Shoe = require('../models/Shoe');
const Segment = require('../models/Segment');
const SegmentEffort = require('../models/SegmentEffort');
const TrainingPlan = require('../models/TrainingPlan');
const { computeBestEfforts, cumulativeTrack, diffRecords } = require('../utils/bestEfforts');
const { matchSegment } = require('../utils/segments');
const { bbox } = require('../utils/geo');
const { localDateStr } = require('./planGenerator');
const { addLogEntry } = require('./planJournal');

// Tras cerrar una carrera: récords personales, segmentos, km de zapatilla y
// sesión del plan. Cada parte es best-effort (un fallo no rompe el cierre) e
// idempotente (una carrera auto-cerrada que se reabre se procesa de nuevo).

async function processRecords(session, points) {
  const efforts = computeBestEfforts(points);
  const distances = Object.keys(efforts).map(Number);
  if (!distances.length) return [];
  const existing = await RunRecord.find({ user: session.runner, distance: { $in: distances } });
  const byDist = new Map(existing.map((r) => [r.distance, r]));
  const previous = {};
  for (const [d, r] of byDist) {
    // Si el récord ya es de ESTA carrera (reproceso), se compara con el anterior.
    previous[d] = r.sessionCode === session.code ? r.history.at(-1)?.seconds || null : r.seconds;
    if (!previous[d]) delete previous[d];
  }
  const newRecords = diffRecords(efforts, previous);
  for (const rec of newRecords) {
    const cur = byDist.get(rec.distance);
    if (!cur) {
      await RunRecord.create({ user: session.runner, distance: rec.distance, seconds: rec.seconds, sessionCode: session.code, achievedAt: session.startedAt });
    } else if (cur.sessionCode === session.code) {
      if (rec.seconds < cur.seconds) { cur.seconds = rec.seconds; await cur.save(); }
    } else {
      cur.history.push({ seconds: cur.seconds, sessionCode: cur.sessionCode, achievedAt: cur.achievedAt });
      if (cur.history.length > 20) cur.history.shift();
      cur.seconds = rec.seconds;
      cur.sessionCode = session.code;
      cur.achievedAt = session.startedAt;
      await cur.save();
    }
  }
  return newRecords;
}

async function processSegments(session, points) {
  const track = cumulativeTrack(points);
  if (track.length < 5) return [];
  const box = bbox(track.map((p) => [p.lat, p.lng]));
  const m = 0.001; // ~100 m
  const candidates = await Segment.find({
    minLat: { $lte: box.maxLat + m }, maxLat: { $gte: box.minLat - m },
    minLng: { $lte: box.maxLng + m }, maxLng: { $gte: box.minLng - m },
  }).limit(200).lean();

  const out = [];
  for (const seg of candidates) {
    const match = matchSegment(track, seg.points, { distance: seg.distance });
    if (!match) continue;
    const prevBest = await SegmentEffort.findOne({ segment: seg._id, user: session.runner, sessionCode: { $ne: session.code } })
      .sort({ elapsedSec: 1 }).lean();
    const existing = await SegmentEffort.findOne({ segment: seg._id, sessionCode: session.code });
    if (existing) {
      if (match.elapsedSec < existing.elapsedSec) { existing.elapsedSec = match.elapsedSec; await existing.save(); }
    } else {
      await SegmentEffort.create({ segment: seg._id, user: session.runner, sessionCode: session.code, elapsedSec: match.elapsedSec, date: session.startedAt });
      await Segment.updateOne({ _id: seg._id }, { $inc: { effortCount: 1 } });
    }
    const myBest = Math.min(match.elapsedSec, prevBest?.elapsedSec ?? Infinity);
    const better = await SegmentEffort.aggregate([
      { $match: { segment: seg._id } },
      { $group: { _id: '$user', best: { $min: '$elapsedSec' } } },
      { $match: { best: { $lt: myBest } } },
      { $count: 'n' },
    ]);
    out.push({
      segment: seg._id,
      name: seg.name,
      elapsedSec: match.elapsedSec,
      rank: (better[0]?.n || 0) + 1,
      isPR: !prevBest || match.elapsedSec < prevBest.elapsedSec,
    });
  }
  return out;
}

async function processShoe(session) {
  const shoe = session.shoe
    ? await Shoe.findOne({ _id: session.shoe, user: session.runner })
    : await Shoe.findOne({ user: session.runner, active: true, retired: false });
  if (!shoe) return null;
  const delta = Math.max(0, (session.totalDistance || 0) - (session.shoeKmApplied || 0));
  const firstTime = !session.shoe || !session.shoeKmApplied;
  if (delta > 0) {
    shoe.km = Math.round((shoe.km + delta) * 1000) / 1000;
    if (firstTime) shoe.runs += 1;
    await shoe.save();
    session.shoe = shoe._id;
    session.shoeKmApplied = session.totalDistance;
  }
  const total = shoe.initialKm + shoe.km;
  return {
    id: shoe._id,
    name: shoe.name,
    totalKm: Math.round(total * 10) / 10,
    status: total >= shoe.limitKm ? 'replace' : total >= shoe.warnKm ? 'warn' : 'ok',
    limitKm: shoe.limitKm,
  };
}

async function processPlan(session) {
  const plan = await TrainingPlan.findOne({ user: session.runner, active: true });
  if (!plan) return null;
  const date = localDateStr(session.startedAt, plan.tzOffsetMin);
  if (date < plan.startDate || date > plan.raceDate || !(session.totalDistance >= 0.1)) return null;
  // Entra a la bitácora (idempotente por código) y marca la sesión del día.
  const durationSec = session.endedAt ? Math.round((new Date(session.endedAt) - new Date(session.startedAt)) / 1000) : null;
  const { added, marked } = addLogEntry(plan, {
    date, km: session.totalDistance, durationSec, source: 'app', externalId: `app:${session.code}`, name: session.title || 'Carrera en la app',
  });
  if (!added) return null;
  plan.markModified('sessions');
  await plan.save();
  if (!marked) return null;
  return { date, title: marked.title, distanceKm: marked.distanceKm, doneKm: marked.doneKm };
}

/** Carrera de un evento con seguimiento en vivo: tiempo oficial por GPS. */
async function processEvent(session, points) {
  if (!session.event) return null;
  const { applyGpsResult } = require('./eventLive');
  return applyGpsResult(session, points);
}

async function safe(label, fn) {
  try {
    return await fn();
  } catch (e) {
    console.error(`[PostProcess] ${label}:`, e.message);
    return null;
  }
}

/**
 * Devuelve { newRecords, segments, shoe, plan, event } y guarda en la sesión los
 * logros (para el feed y el detalle).
 */
async function runPostProcess(session, points) {
  if (!session || !(session.totalDistance > 0.05)) {
    return { newRecords: [], segments: [], shoe: null, plan: null, event: null };
  }
  // En bici no hay récords de carrera, zapatilla, plan de carrera ni segmentos de correr.
  const ride = session.sport === 'ride';
  const newRecords = ride ? [] : (await safe('records', () => processRecords(session, points))) || [];
  const segments = ride ? [] : (await safe('segments', () => processSegments(session, points))) || [];
  const shoe = ride ? null : await safe('shoe', () => processShoe(session));
  const plan = ride ? null : await safe('plan', () => processPlan(session));
  const event = await safe('event', () => processEvent(session, points));

  await safe('save', async () => {
    session.achievements = {
      records: newRecords.map(({ distance, label, seconds, previousSeconds, first }) => ({ distance, label, seconds, previousSeconds, first })),
      segments,
    };
    await session.save();
  });
  return { newRecords, segments, shoe, plan, event };
}

module.exports = { runPostProcess };
