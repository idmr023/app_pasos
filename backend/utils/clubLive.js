// Mapa en vivo del club (fase 3, docs/PANEL.md): resumen de cada miembro que
// está corriendo ahora (posición, km, ritmo de los últimos minutos y su
// recorrido). Puro: recibe la sesión y sus puntos GPS en orden cronológico.

const PACE_WINDOW_MS = 5 * 60000; // ritmo "actual" = últimos 5 min
const STALE_MS = 2 * 60000; // sin puntos hace 2 min = señal perdida / pausa
const MAX_TRAIL = 400;
const MAX_ACCURACY_M = 50;

const round = (n, d = 2) => Math.round(n * 10 ** d) / 10 ** d;

function sample(list, max) {
  if (list.length <= max) return list;
  const out = [];
  const step = (list.length - 1) / (max - 1);
  for (let i = 0; i < max; i++) out.push(list[Math.round(i * step)]);
  return out;
}

/** Ritmo (min/km) entre el primer y el último punto de los últimos 5 min. */
function recentPace(points) {
  if (points.length < 2) return null;
  const last = points[points.length - 1];
  const lastT = new Date(last.timestamp).getTime();
  const first = points.find((p) => new Date(p.timestamp).getTime() >= lastT - PACE_WINDOW_MS);
  if (!first || first === last) return null;
  const km = (last.distance || 0) - (first.distance || 0);
  const min = (lastT - new Date(first.timestamp).getTime()) / 60000;
  if (km < 0.05 || min <= 0) return null;
  const pace = min / km;
  return pace >= 2 && pace <= 30 ? round(pace) : null;
}

/**
 * `points`: { latitude, longitude, distance (km acumulados), timestamp, accuracy }.
 * Con `full`, `trail` es el recorrido completo (muestreado); si no, solo los
 * puntos posteriores a `since` (el cliente los agrega a lo que ya tiene).
 */
function liveRunner(session, points, { now = new Date(), since = null, full = true } = {}) {
  const good = points.filter((p) => !(Number(p.accuracy) > MAX_ACCURACY_M));
  const last = good[good.length - 1] || null;
  const lastAt = last ? new Date(last.timestamp) : null;
  const sinceMs = since ? new Date(since).getTime() : 0;
  const trailPts = full ? sample(good, MAX_TRAIL) : good.filter((p) => new Date(p.timestamp).getTime() > sinceMs).slice(-MAX_TRAIL);
  const runner = session.runner || {};
  return {
    code: session.code,
    title: session.title,
    runner: { _id: runner._id, name: runner.displayName || runner.username || 'Corredor', avatar: runner.avatar },
    startedAt: session.startedAt,
    elapsedSec: Math.max(0, Math.round((now - new Date(session.startedAt)) / 1000)),
    distanceKm: round(Math.max(last?.distance || 0, 0)),
    pace: recentPace(good),
    lastAt,
    stale: !lastAt || now - lastAt > STALE_MS,
    position: last ? [round(last.latitude, 6), round(last.longitude, 6)] : null,
    full,
    trail: trailPts.map((p) => [round(p.latitude, 5), round(p.longitude, 5)]),
  };
}

module.exports = { liveRunner, recentPace, PACE_WINDOW_MS, STALE_MS, MAX_TRAIL };
