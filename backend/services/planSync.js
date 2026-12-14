// Sincroniza la bitácora del plan con las carreras de la app y con Strava.
// Lo usan la bitácora del atleta (routes/plan.js) y el detalle del atleta en
// el panel del coach (routes/clubGroups.js). Al agregar una entrada se marca
// la sesión del plan de ese día (services/planJournal.js → addLogEntry).

const TrackingSession = require('../models/TrackingSession');
const { localDateStr } = require('./planGenerator');
const { addLogEntry, removeLogEntry, entryFromStrava } = require('./planJournal');
const { getStravaAccessToken, stravaGet, hasStrava } = require('./stravaClient');

/**
 * Agrega a la bitácora las carreras grabadas en la app dentro del plan que
 * aún no estén (planes creados antes de la bitácora) y quita las de
 * carreras eliminadas. Devuelve true si cambió algo.
 */
async function syncAppRuns(plan) {
  const tz = plan.tzOffsetMin ?? -300;
  const from = new Date(Date.parse(`${plan.startDate}T00:00:00Z`) - tz * 60000 - 86400000);
  const to = new Date(Date.parse(`${plan.raceDate}T23:59:59Z`) - tz * 60000 + 86400000);
  const runs = await TrackingSession.find({
    runner: plan.user, status: 'completed', deletedAt: null, startedAt: { $gte: from, $lte: to }, totalDistance: { $gte: 0.1 },
  }).select('code title startedAt endedAt totalDistance').lean();
  const alive = new Set(runs.map((r) => `app:${r.code}`));
  let changed = false;
  for (const e of [...(plan.log || [])]) {
    if (e.source === 'app' && !alive.has(e.externalId)) { removeLogEntry(plan, e._id); changed = true; }
  }
  for (const r of runs) {
    const date = localDateStr(r.startedAt, tz);
    if (date < plan.startDate || date > plan.raceDate) continue;
    const durationSec = r.endedAt ? Math.round((new Date(r.endedAt) - new Date(r.startedAt)) / 1000) : null;
    const res = addLogEntry(plan, { date, km: r.totalDistance, durationSec, source: 'app', externalId: `app:${r.code}`, name: r.title || 'Carrera en la app' });
    if (res.added) changed = true;
  }
  return changed;
}

/**
 * Trae las carreras de Strava desde el inicio del plan (3 páginas como
 * máximo). No guarda: devuelve { added, seen }. Lanza los errores de Strava.
 */
async function syncStrava(user, plan) {
  const token = await getStravaAccessToken(user);
  const tz = plan.tzOffsetMin ?? -300;
  const after = Math.floor((Date.parse(`${plan.startDate}T00:00:00Z`) - tz * 60000) / 1000) - 86400;
  let added = 0;
  let seen = 0;
  for (let page = 1; page <= 3; page++) {
    const acts = await stravaGet(token, '/athlete/activities', { after, page, per_page: 100 });
    for (const act of acts) {
      const entry = entryFromStrava(act);
      if (!entry || entry.date < plan.startDate || entry.date > plan.raceDate) continue;
      seen++;
      if (addLogEntry(plan, entry).added) added++;
    }
    if (acts.length < 100) break;
  }
  plan.stravaSyncedAt = new Date();
  return { added, seen };
}

/**
 * Para el panel del coach: si el atleta tiene Strava y su plan no se
 * sincronizó en `maxAgeH` horas, lo pone al día (en silencio: si Strava
 * falla, se queda como estaba). Devuelve true si cambió algo.
 */
async function freshenPlan(user, plan, { maxAgeH = 6, now = new Date() } = {}) {
  let changed = await syncAppRuns(plan);
  const stale = !plan.stravaSyncedAt || now - new Date(plan.stravaSyncedAt) > maxAgeH * 3600000;
  if (user && hasStrava(user) && stale) {
    try {
      await syncStrava(user, plan);
      changed = true;
    } catch (e) {
      console.warn('[planSync] Strava no disponible:', e.response?.status || e.status || e.name);
    }
  }
  return changed;
}

module.exports = { syncAppRuns, syncStrava, freshenPlan };
