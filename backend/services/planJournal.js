// Bitácora del plan de carrera: registro de entrenos (app, .gpx, Strava o
// manual) y avance hacia la meta. Funciones puras: el plan es el documento
// TrainingPlan (o un objeto con la misma forma). Ver docs/RUN_FEATURES.md.

const { markRunInPlan, parseDate } = require('./planGenerator');

const SOURCES = ['app', 'gpx', 'strava', 'manual'];
const DAY_MS = 86400000;
const round1 = (n) => Math.round(n * 10) / 10;
const round2 = (n) => Math.round(n * 100) / 100;

/** Valida y normaliza una entrada; lanza Error con mensaje en español. */
function normalizeEntry(raw) {
  const date = String(raw?.date || '');
  if (!parseDate(date)) throw new Error('Fecha inválida (usa YYYY-MM-DD)');
  const km = Number(raw?.km);
  if (!Number.isFinite(km) || km < 0.1 || km > 300) throw new Error('Distancia inválida (0,1 a 300 km)');
  const source = SOURCES.includes(raw?.source) ? raw.source : 'manual';
  const dur = Number(raw?.durationSec);
  const durationSec = Number.isFinite(dur) && dur > 0 && dur < 7 * 86400 ? Math.round(dur) : null;
  const externalId = raw?.externalId ? String(raw.externalId).slice(0, 80) : null;
  const name = String(raw?.name || '').trim().slice(0, 80);
  return { date, km: round2(km), durationSec, source, externalId, name };
}

/**
 * Agrega una entrada a `plan.log` (sin duplicar por externalId) e intenta
 * marcar la sesión del plan de ese día. Devuelve { added, duplicate, entry, marked }.
 */
function addLogEntry(plan, raw) {
  const entry = normalizeEntry(raw);
  plan.log = plan.log || [];
  if (entry.externalId && plan.log.some((e) => e.externalId === entry.externalId)) {
    return { added: false, duplicate: true, entry: null, marked: null };
  }
  const code = entry.source === 'app' && entry.externalId ? entry.externalId.replace(/^app:/, '') : null;
  const marked = markRunInPlan(plan, entry.date, entry.km, code);
  if (marked) entry.planSessionId = marked._id ? String(marked._id) : null;
  plan.log.push(entry);
  return { added: true, duplicate: false, entry: plan.log[plan.log.length - 1], marked };
}

/** Quita una entrada y, si había marcado una sesión del plan, la desmarca. */
function removeLogEntry(plan, entryId) {
  const log = plan.log || [];
  const i = log.findIndex((e) => String(e._id) === String(entryId));
  if (i < 0) return null;
  const [entry] = log.splice(i, 1);
  if (entry.planSessionId) {
    const s = (plan.sessions || []).find((x) => String(x._id) === String(entry.planSessionId));
    // Otra entrada del mismo día puede seguir cumpliendo la sesión.
    const other = log.find((e) => e.date === entry.date && s && e.km >= (s.distanceKm || 0) * 0.6);
    if (s && !other) {
      s.done = false;
      s.doneKm = undefined;
      s.sessionCode = undefined;
    } else if (s && other) {
      s.doneKm = other.km;
      other.planSessionId = String(s._id);
    }
  }
  return entry;
}

function daysBetween(a, b) {
  return Math.round((parseDate(b) - parseDate(a)) / DAY_MS);
}

function addDaysStr(str, n) {
  return new Date(parseDate(str).getTime() + n * DAY_MS).toISOString().slice(0, 10);
}

/**
 * Resumen de la bitácora: meta, fechas, semanas que faltan, km hechos vs
 * planificados (total y a la fecha), avance por semana y entradas.
 */
function buildJournal(plan, today) {
  const sessions = plan.sessions || [];
  const log = (plan.log || []).filter((e) => e.date >= plan.startDate && e.date <= plan.raceDate);
  const totalDays = Math.max(1, daysBetween(plan.startDate, plan.raceDate));
  const elapsed = Math.min(totalDays, Math.max(0, daysBetween(plan.startDate, today)));
  const daysLeft = Math.max(0, daysBetween(today, plan.raceDate));

  const plannedKm = sessions.reduce((a, s) => a + (s.distanceKm || 0), 0);
  const plannedToDate = sessions.filter((s) => s.date <= today).reduce((a, s) => a + (s.distanceKm || 0), 0);
  const doneKm = log.reduce((a, e) => a + (e.km || 0), 0);
  const ratio = plannedToDate > 0 ? doneKm / plannedToDate : null;
  let status = 'sin-datos';
  if (ratio != null) status = ratio >= 1.05 ? 'adelantada' : ratio >= 0.85 ? 'al-dia' : 'atrasada';
  if (plannedToDate === 0 && doneKm > 0) status = 'adelantada';

  let plannedCum = 0;
  let doneCum = 0;
  const weeks = (plan.weeks || []).map((w) => {
    const end = addDaysStr(w.weekStart, 6);
    const ws = sessions.filter((s) => s.week === w.index);
    const wl = log.filter((e) => e.date >= w.weekStart && e.date <= end);
    const wDone = wl.reduce((a, e) => a + e.km, 0);
    plannedCum += ws.reduce((a, s) => a + (s.distanceKm || 0), 0);
    const past = end < today;
    const current = w.weekStart <= today && today <= end;
    if (past || current) doneCum += wDone;
    return {
      index: w.index,
      phase: w.phase,
      weekStart: w.weekStart,
      targetKm: w.targetKm,
      doneKm: round1(wDone),
      runs: wl.length,
      sessionsDone: ws.filter((s) => s.done).length,
      sessionsTotal: ws.length,
      plannedCumKm: round1(plannedCum),
      doneCumKm: past || current ? round1(doneCum) : null,
      past,
      current,
    };
  });

  const longest = log.reduce((m, e) => (e.km > (m?.km || 0) ? e : m), null);
  const longTarget = sessions.filter((s) => s.type === 'long').reduce((m, s) => Math.max(m, s.distanceKm || 0), 0);
  const withTime = log.filter((e) => e.durationSec && e.km >= 1);
  const paceSec = withTime.length
    ? withTime.reduce((a, e) => a + e.durationSec, 0) / withTime.reduce((a, e) => a + e.km, 0)
    : null;
  const bySource = {};
  for (const e of log) bySource[e.source] = (bySource[e.source] || 0) + 1;
  const currentWeek = weeks.find((w) => w.current) || null;

  return {
    goal: { km: plan.goalKm, label: plan.goalLabel, raceName: plan.raceName || '', raceDate: plan.raceDate, startDate: plan.startDate },
    today,
    daysLeft,
    weeksLeft: Math.ceil(daysLeft / 7),
    weeksTotal: (plan.weeks || []).length,
    currentWeek: currentWeek ? currentWeek.index : null,
    timePct: Math.round((elapsed / totalDays) * 100),
    km: {
      planned: round1(plannedKm),
      plannedToDate: round1(plannedToDate),
      done: round1(doneKm),
      pct: plannedKm > 0 ? Math.min(100, Math.round((doneKm / plannedKm) * 100)) : 0,
    },
    status,
    runs: log.length,
    longestKm: longest ? longest.km : 0,
    longTargetKm: longTarget,
    avgPaceMinKm: paceSec ? round2(paceSec / 60) : null,
    bySource,
    weeks,
    entries: [...log].sort((a, b) => (a.date < b.date ? 1 : a.date > b.date ? -1 : 0)).slice(0, 60),
    stravaSyncedAt: plan.stravaSyncedAt || null,
  };
}

const STRAVA_RUN_TYPES = new Set(['Run', 'TrailRun', 'VirtualRun']);

/** Convierte una actividad de Strava (lista /athlete/activities) en entrada. */
function entryFromStrava(act) {
  const type = act.sport_type || act.type;
  if (!STRAVA_RUN_TYPES.has(type)) return null;
  const date = String(act.start_date_local || act.start_date || '').slice(0, 10);
  const km = (act.distance || 0) / 1000;
  if (!parseDate(date) || km < 0.1) return null;
  return { date, km, durationSec: act.moving_time || act.elapsed_time || null, source: 'strava', externalId: `strava:${act.id}`, name: act.name || 'Carrera de Strava' };
}

module.exports = { SOURCES, normalizeEntry, addLogEntry, removeLogEntry, buildJournal, entryFromStrava };
