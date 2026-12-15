// Evento en vivo (con base de datos): vincular una inscripción a la carrera de
// la app, mapa público de todos los corredores y tiempos por GPS.
// La lógica pura está en utils/eventLive.js. Ver docs/PANEL.md.

const ClubEvent = require('../models/ClubEvent');
const EventRegistration = require('../models/EventRegistration');
const TrackingSession = require('../models/TrackingSession');
const TrackingLocation = require('../models/TrackingLocation');
const { PACE_WINDOW_MS } = require('../utils/clubLive');
const { trackingBlocker, gpsRaceTime, eventLiveRunner, liveView, DEFAULT_RADIUS_M } = require('../utils/eventLive');
const { fmtTime } = require('../utils/eventResults');

const LOCATION_FIELDS = 'latitude longitude distance accuracy timestamp -_id';
const MAX_LIVE_RUNNERS = 300;

const httpError = (status, msg) => Object.assign(new Error(msg), { status });
const normDoc = (v) => String(v || '').toUpperCase().replace(/[\s.-]/g, '');

/**
 * Valida que `userId` pueda correr el evento con la inscripción {code, doc}
 * (código + documento, como en la página pública). La primera vez la vincula
 * a la cuenta. → { event, registration, title, plannedRoute }.
 */
async function linkRegistration(userId, { code, doc } = {}) {
  const c = String(code || '').toUpperCase().trim();
  const reg = /^[A-Z0-9]{8}$/.test(c) ? await EventRegistration.findOne({ code: c }) : null;
  if (!reg || normDoc(doc) !== reg.data.docNumber) throw httpError(404, 'No encontramos una inscripción con ese código y documento');
  if (reg.user && String(reg.user) !== String(userId)) throw httpError(403, 'Esa inscripción ya está vinculada a otra cuenta');
  if (reg.status !== 'confirmed') throw httpError(400, 'Tu inscripción aún no está confirmada');
  const event = await ClubEvent.findById(reg.event);
  if (!event) throw httpError(404, 'Evento no encontrado');
  const blocker = trackingBlocker(event);
  if (blocker) throw httpError(400, blocker);
  if (!reg.user) {
    reg.user = userId;
    await reg.save();
  }
  const route = event.live?.route?.points?.length ? event.live.route : undefined;
  return {
    event,
    registration: reg,
    title: `${event.title}${reg.bib != null ? ` · #${reg.bib}` : ''}`.slice(0, 100),
    plannedRoute: route ? { name: route.name, points: route.points, totalDistance: route.totalDistance, elevationGain: route.elevationGain } : undefined,
  };
}

/** Tiempo (o estado) que puso el organizador: el GPS no lo toca. Los de antes de esta función no tienen `source`. */
const manualResult = (reg) => reg.result?.source === 'manual' || Boolean(reg.result?.status && reg.result.source !== 'gps');

function raceOptions(event, reg) {
  const cat = (event.categories || []).find((c) => String(c._id) === String(reg.category));
  const l = event.live || {};
  return {
    start: l.start?.lat != null ? l.start : null,
    finish: l.finish?.lat != null ? l.finish : null,
    gunStart: l.startedAt || null,
    distanceKm: cat?.distanceKm || 0,
    radiusM: l.radiusM || DEFAULT_RADIUS_M,
  };
}

/**
 * Tiempo por GPS de una carrera de evento al cerrarla. Nunca pisa un tiempo
 * cargado a mano. → { bib, time, timeSec } o null.
 */
async function applyGpsResult(session, points) {
  if (!session.event || !session.eventRegistration) return null;
  const [event, reg] = await Promise.all([
    ClubEvent.findById(session.event),
    EventRegistration.findById(session.eventRegistration),
  ]);
  if (!event || !reg || reg.status !== 'confirmed') return null;
  if (manualResult(reg)) return null;
  const r = gpsRaceTime(points, raceOptions(event, reg));
  if (!r) return null;
  // Si corrió dos veces (reinició la app), vale el mejor tiempo.
  if (reg.result?.source === 'gps' && reg.result.timeSec && reg.result.timeSec <= r.timeSec) {
    return { bib: reg.bib, timeSec: reg.result.timeSec, time: fmtTime(reg.result.timeSec) };
  }
  reg.result = { status: 'finished', timeSec: r.timeSec, netSec: r.netSec, recordedAt: new Date(), source: 'gps' };
  await reg.save();
  return { bib: reg.bib, timeSec: r.timeSec, time: fmtTime(r.timeSec) };
}

/** Recalcula los tiempos por GPS de todo el evento (p. ej. si la largada se marcó después). */
async function recomputeGpsResults(event) {
  const sessions = await TrackingSession.find({ event: event._id, status: 'completed', deletedAt: null })
    .select('code eventRegistration').lean();
  const byReg = new Map();
  for (const s of sessions) {
    if (!s.eventRegistration) continue;
    const k = String(s.eventRegistration);
    if (!byReg.has(k)) byReg.set(k, []);
    byReg.get(k).push(s.code);
  }
  const regs = await EventRegistration.find({ _id: { $in: [...byReg.keys()] }, status: 'confirmed' });
  let saved = 0;
  let skippedManual = 0;
  let notFinished = 0;
  for (const reg of regs) {
    if (manualResult(reg)) { skippedManual++; continue; }
    let best = null;
    for (const code of byReg.get(String(reg._id))) {
      const points = await TrackingLocation.find({ roomCode: code }).sort({ timestamp: 1 }).select(LOCATION_FIELDS).lean();
      const r = gpsRaceTime(points, raceOptions(event, reg));
      if (r && (!best || r.timeSec < best.timeSec)) best = r;
    }
    if (!best) {
      notFinished++;
      if (reg.result?.source === 'gps') { reg.result = { status: null, timeSec: null }; await reg.save(); }
      continue;
    }
    reg.result = { status: 'finished', timeSec: best.timeSec, netSec: best.netSec, recordedAt: new Date(), source: 'gps' };
    await reg.save();
    saved++;
  }
  return { saved, skippedManual, notFinished, runs: sessions.length };
}

/**
 * Mapa público del evento: corredores en carrera (recorrido incremental como
 * el mapa del club) + los que ya llegaron. Solo nombre corto, dorsal y categoría.
 */
async function eventLiveSnapshot(event, { since = null, known = new Set(), now = new Date() } = {}) {
  const sessions = await TrackingSession.find({ event: event._id, deletedAt: null, status: { $in: ['active', 'completed'] } })
    .select('code title startedAt status eventRegistration').sort({ startedAt: -1 }).limit(MAX_LIVE_RUNNERS * 2).lean();
  // Una carrera por inscripción: la activa o, si no, la última.
  const byReg = new Map();
  for (const s of sessions) {
    const k = String(s.eventRegistration);
    const prev = byReg.get(k);
    if (!prev || (prev.status !== 'active' && s.status === 'active')) byReg.set(k, s);
  }
  const picked = [...byReg.values()].slice(0, MAX_LIVE_RUNNERS);
  const regs = await EventRegistration.find({ _id: { $in: picked.map((s) => s.eventRegistration) } })
    .select('bib category data.fullName result').lean();
  const regById = new Map(regs.map((r) => [String(r._id), r]));

  const runners = await Promise.all(picked.map(async (s) => {
    const reg = regById.get(String(s.eventRegistration));
    const full = !since || !known.has(s.code);
    const filter = { roomCode: s.code };
    if (!full) filter.timestamp = { $gt: new Date(Math.min(since.getTime(), now - PACE_WINDOW_MS)) };
    const points = await TrackingLocation.find(filter).sort({ timestamp: 1 }).select(LOCATION_FIELDS).lean();
    const out = eventLiveRunner(s, points, reg, event, { now, since, full });
    out.active = s.status === 'active';
    if (out.finished) out.finished.time = fmtTime(out.finished.timeSec);
    return out;
  }));
  const live = liveView(event);
  if (since) delete live.route; // la ruta solo en la primera carga
  return { event: { title: event.title, date: event.date, place: event.place, slug: event.slug, live }, now: now.toISOString(), runners };
}

module.exports = { linkRegistration, applyGpsResult, recomputeGpsResults, eventLiveSnapshot, raceOptions };
