// Seguimiento en vivo de un evento del club (docs/PANEL.md, "Evento en vivo"):
// los inscritos corren con la app vinculando su inscripción, el público los
// ve a todos en /e/:slug/vivo y los tiempos salen del GPS (sin chip).
// Funciones puras: sin base de datos.

const { haversine } = require('./geo');
const { normalizePlannedRoute, samplePoints } = require('./plannedRoute');
const { liveRunner } = require('./clubLive');

const DEFAULT_RADIUS_M = 60;
const MAX_ACCURACY_M = 50;
// Ventana para correr el evento con la app: desde 12 h antes hasta 24 h después de la hora del evento.
const WINDOW_BEFORE_MS = 12 * 3600000;
const WINDOW_AFTER_MS = 24 * 3600000;

const badRequest = (msg) => Object.assign(new Error(msg), { status: 400 });

function point(v) {
  if (v == null) return null;
  const lat = Number(v.lat);
  const lng = Number(v.lng);
  if (!Number.isFinite(lat) || !Number.isFinite(lng) || Math.abs(lat) > 90 || Math.abs(lng) > 180) {
    throw badRequest('Coordenadas inválidas');
  }
  return { lat: Math.round(lat * 1e6) / 1e6, lng: Math.round(lng * 1e6) / 1e6 };
}

/**
 * Cambios parciales de la configuración en vivo que manda el organizador:
 * { enabled?, start?, finish?, route? ({name, points} | null), radiusM?, startedAt? ('now' | ISO | null) }.
 * Una ruta .gpx fija también la salida y la meta (primer y último punto).
 */
function normalizeLiveInput(body = {}, now = new Date()) {
  const out = {};
  if (body.enabled !== undefined) out.enabled = Boolean(body.enabled);
  if (body.start !== undefined) out.start = point(body.start);
  if (body.finish !== undefined) out.finish = point(body.finish);
  if (body.radiusM !== undefined) {
    const r = Math.round(Number(body.radiusM));
    if (!Number.isFinite(r) || r < 20 || r > 300) throw badRequest('El radio de salida y meta va de 20 a 300 m');
    out.radiusM = r;
  }
  if (body.route !== undefined) {
    if (body.route === null) {
      out.route = null;
    } else {
      const r = normalizePlannedRoute(body.route);
      if (r.error) throw badRequest(r.error);
      out.route = r.route;
      const pts = r.route.points;
      if (body.start === undefined) out.start = { lat: pts[0][0], lng: pts[0][1] };
      if (body.finish === undefined) out.finish = { lat: pts[pts.length - 1][0], lng: pts[pts.length - 1][1] };
    }
  }
  if (body.startedAt !== undefined) {
    if (body.startedAt === null) out.startedAt = null;
    else if (body.startedAt === 'now') out.startedAt = now;
    else {
      const d = new Date(body.startedAt);
      if (Number.isNaN(d.getTime())) throw badRequest('Hora de largada inválida');
      out.startedAt = d;
    }
  }
  return out;
}

/** Configuración en vivo para el organizador y la página pública. */
function liveView(event, { routePoints = 600 } = {}) {
  const l = event.live || {};
  const route = l.route?.points?.length ? l.route : null;
  return {
    enabled: Boolean(l.enabled),
    start: l.start?.lat != null ? { lat: l.start.lat, lng: l.start.lng } : null,
    finish: l.finish?.lat != null ? { lat: l.finish.lat, lng: l.finish.lng } : null,
    radiusM: l.radiusM || DEFAULT_RADIUS_M,
    startedAt: l.startedAt || null,
    route: route ? { name: route.name, totalDistance: route.totalDistance, points: samplePoints(route.points, routePoints).map((p) => [p[0], p[1]]) } : null,
  };
}

/** ¿Se puede empezar a correr el evento con la app ahora? → null o el motivo. */
function trackingBlocker(event, now = new Date()) {
  if (!event.live?.enabled) return 'Este evento no tiene seguimiento en vivo';
  if (event.status === 'cancelled') return 'El evento fue cancelado';
  const t = new Date(event.date).getTime();
  if (now.getTime() < t - WINDOW_BEFORE_MS) return 'El seguimiento se abre el día del evento';
  if (now.getTime() > t + WINDOW_AFTER_MS) return 'El evento ya terminó';
  return null;
}

/** Nombre que se muestra en público: "Ana P." (nunca el nombre completo). */
function publicRunnerName(fullName) {
  const parts = String(fullName || '').trim().split(/\s+/).filter(Boolean);
  if (!parts.length) return 'Corredor';
  const first = parts[0].slice(0, 20);
  return parts.length > 1 ? `${first} ${parts[parts.length - 1][0].toUpperCase()}.` : first;
}

const tOf = (p) => new Date(p.timestamp).getTime();
const near = (p, target, radiusM) => target && haversine(p.latitude, p.longitude, target.lat, target.lng) <= radiusM;

/**
 * Tiempo de carrera por GPS.
 * `points`: { latitude, longitude, distance (km acumulados), timestamp, accuracy } en orden.
 * - Salida neta: el último punto dentro del radio de salida antes de dejarla
 *   (si nunca estuvo dentro: la largada o el primer punto).
 * - Llegada: el primer punto dentro del radio de meta tras cubrir ≥ 80 % de la
 *   distancia de la categoría. Sin meta marcada: cuando completa la distancia.
 * - Oficial: desde la largada (tiempo de pistola) si el organizador la dio; si no, el neto.
 * → { timeSec, netSec, gunSec, finishedAt } o null si no llegó.
 */
function gpsRaceTime(points, { start = null, finish = null, gunStart = null, distanceKm = 0, radiusM = DEFAULT_RADIUS_M } = {}) {
  const gunMs = gunStart ? new Date(gunStart).getTime() : null;
  const pts = points.filter((p) => !(Number(p.accuracy) > MAX_ACCURACY_M) && Number.isFinite(tOf(p))
    && (gunMs == null || tOf(p) >= gunMs - 10 * 60000));
  if (pts.length < 2) return null;

  let startIdx = 0;
  let startMs = gunMs ?? tOf(pts[0]);
  if (start) {
    let lastInside = -1;
    const km0 = pts[0].distance || 0;
    // Solo el primer km: en un circuito la meta (= salida) no cuenta como salida.
    for (let i = 0; i < pts.length && (pts[i].distance || 0) - km0 < 1; i++) {
      if (near(pts[i], start, radiusM)) lastInside = i;
      else if (lastInside >= 0) break;
    }
    if (lastInside >= 0) {
      startIdx = lastInside;
      startMs = Math.max(tOf(pts[lastInside]), gunMs ?? -Infinity);
    }
  }
  const startKm = pts[startIdx].distance || 0;
  const covered = (p) => (p.distance || 0) - startKm;

  let finishMs = null;
  if (finish) {
    const minKm = distanceKm > 0 ? distanceKm * 0.8 : 0.3;
    const hit = pts.slice(startIdx + 1).find((p) => covered(p) >= minKm && near(p, finish, radiusM));
    if (hit) finishMs = tOf(hit);
  } else if (distanceKm > 0) {
    for (let i = startIdx + 1; i < pts.length; i++) {
      if (covered(pts[i]) >= distanceKm) {
        // Interpola el momento exacto en que completa la distancia.
        const a = pts[i - 1];
        const b = pts[i];
        const span = covered(b) - covered(a);
        const frac = span > 0 ? (distanceKm - covered(a)) / span : 1;
        finishMs = tOf(a) + Math.max(0, Math.min(1, frac)) * (tOf(b) - tOf(a));
        break;
      }
    }
  }
  if (finishMs == null) return null;

  const netSec = Math.round((finishMs - startMs) / 1000);
  const gunSec = gunMs != null ? Math.round((finishMs - gunMs) / 1000) : null;
  const gunOk = gunSec != null && gunSec >= netSec && gunSec < 24 * 3600;
  if (!(netSec > 0)) return null;
  return { timeSec: gunOk ? gunSec : netSec, netSec, gunSec: gunOk ? gunSec : null, finishedAt: new Date(finishMs) };
}

/**
 * Corredor del mapa en vivo del evento: lo del mapa del club + dorsal, nombre
 * público, categoría y tiempo desde la largada. `reg` = inscripción (lean).
 */
function eventLiveRunner(session, points, reg, event, opts = {}) {
  const base = liveRunner({ ...session, runner: {} }, points, opts);
  const cat = (event.categories || []).find((c) => String(c._id) === String(reg?.category));
  const gun = event.live?.startedAt ? new Date(event.live.startedAt) : null;
  const now = opts.now || new Date();
  delete base.runner;
  return {
    ...base,
    bib: reg?.bib ?? null,
    name: publicRunnerName(reg?.data?.fullName),
    category: cat?.name || '',
    categoryKm: cat?.distanceKm || 0,
    raceSec: gun && now >= gun ? Math.round((now - gun) / 1000) : base.elapsedSec,
    finished: reg?.result?.status === 'finished' ? { timeSec: reg.result.timeSec } : null,
  };
}

module.exports = {
  DEFAULT_RADIUS_M, normalizeLiveInput, liveView, trackingBlocker, publicRunnerName, gpsRaceTime, eventLiveRunner,
};
