// Análisis y comparación de carreras (fase 3, docs/PANEL.md). Puro: recibe
// los puntos GPS (TrackingLocation lean) y devuelve series listas para
// graficar: ruta, parciales por km, ritmo y altitud por distancia, y la
// diferencia de tiempo entre dos carreras ("fantasma") en cada punto.

const { cumulativeTrack } = require('./bestEfforts');

const MAX_ROUTE_POINTS = 600;
const MAX_SERIES_POINTS = 200;
// Un tramo más lento que esto (o una pausa larga) no cuenta como "en movimiento".
const MOVING_MIN_SPEED_MS = 0.5;
const MOVING_MAX_GAP_S = 30;

const round = (n, d = 2) => Math.round(n * 10 ** d) / 10 ** d;

/** Segundos desde el inicio en que se alcanzó `m` metros (interpolado), o null. */
function timeAtDistance(track, m) {
  if (!track.length || m < 0 || m > track[track.length - 1].d) return null;
  let lo = 0;
  let hi = track.length - 1;
  while (hi - lo > 1) {
    const mid = (lo + hi) >> 1;
    if (track[mid].d < m) lo = mid; else hi = mid;
  }
  const a = track[lo];
  const b = track[hi];
  const t0 = track[0].t;
  if (b.d === a.d) return (a.t - t0) / 1000;
  const f = Math.min(1, Math.max(0, (m - a.d) / (b.d - a.d)));
  return (a.t + f * (b.t - a.t) - t0) / 1000;
}

/** Altitud interpolada en `m` metros, o null si no hay altitud cerca. */
function eleAtDistance(track, m) {
  let best = null;
  for (let i = 1; i < track.length; i++) {
    if (track[i].d >= m) {
      const a = track[i - 1];
      const b = track[i];
      if (a.ele == null || b.ele == null) return a.ele ?? b.ele ?? null;
      const f = b.d === a.d ? 0 : (m - a.d) / (b.d - a.d);
      best = a.ele + f * (b.ele - a.ele);
      break;
    }
  }
  return best;
}

function sample(list, max) {
  if (list.length <= max) return list;
  const out = [];
  const step = (list.length - 1) / (max - 1);
  for (let i = 0; i < max; i++) out.push(list[Math.round(i * step)]);
  return out;
}

/** Paso de las series según el largo: 100 m en 5K, ~250 m en 21K, 500 m en 42K… */
function seriesStep(totalM) {
  const raw = Math.max(100, totalM / MAX_SERIES_POINTS * 1.5);
  return Math.ceil(raw / 50) * 50;
}

/** Desnivel positivo con histéresis de 3 m (el GPS oscila mucho en altura). */
function elevationGain(eles) {
  let gain = 0;
  let ref = null;
  for (const e of eles) {
    if (e == null) continue;
    if (ref == null) { ref = e; continue; }
    if (e - ref >= 3) { gain += e - ref; ref = e; } else if (e < ref) ref = e;
  }
  return Math.round(gain);
}

/**
 * Resumen + series de una carrera. `points` en orden cronológico.
 * Devuelve null si no hay al menos 100 m válidos.
 */
function analyzeTrack(points) {
  const track = cumulativeTrack(points);
  const total = track.length ? track[track.length - 1].d : 0;
  if (total < 100) return null;

  let moving = 0;
  for (let i = 1; i < track.length; i++) {
    const dt = (track[i].t - track[i - 1].t) / 1000;
    const dd = track[i].d - track[i - 1].d;
    if (dt <= MOVING_MAX_GAP_S && dd / dt >= MOVING_MIN_SPEED_MS) moving += dt;
  }
  const elapsed = (track[track.length - 1].t - track[0].t) / 1000;

  // Parciales por km (el último, parcial, si pasa de 100 m).
  const splits = [];
  for (let k = 1; k * 1000 <= total; k++) {
    splits.push({ km: k, sec: round(timeAtDistance(track, k * 1000) - timeAtDistance(track, (k - 1) * 1000), 1) });
  }
  const rest = total - splits.length * 1000;
  if (rest >= 100) {
    const sec = timeAtDistance(track, total) - timeAtDistance(track, splits.length * 1000);
    splits.push({ km: round(total / 1000), sec: round(sec, 1), partial: true, meters: Math.round(rest) });
  }
  const full = splits.filter((s) => !s.partial);
  const fastest = full.length ? full.reduce((a, b) => (b.sec < a.sec ? b : a)) : null;

  // Ritmo por distancia: ventana móvil de ≥ 400 m para suavizar el GPS.
  const step = seriesStep(total);
  const win = Math.max(step, 400);
  const hasEle = track.filter((p) => p.ele != null).length >= track.length / 2;
  const pace = [];
  const elevation = [];
  for (let d = step; d <= total + 1; d += step) {
    const m = Math.min(d, total);
    const from = Math.max(0, m - win);
    const dt = timeAtDistance(track, m) - timeAtDistance(track, from);
    const p = dt / 60 / ((m - from) / 1000);
    if (p >= 2 && p <= 25) pace.push({ d: round(m / 1000), pace: round(p) });
    if (hasEle) {
      const e = eleAtDistance(track, m);
      if (e != null) elevation.push({ d: round(m / 1000), ele: Math.round(e) });
    }
  }
  if (hasEle && track[0].ele != null) elevation.unshift({ d: 0, ele: Math.round(track[0].ele) });

  return {
    distanceKm: round(total / 1000),
    elapsedSec: Math.round(elapsed),
    movingSec: Math.round(moving),
    avgPace: round(moving / 60 / (total / 1000)),
    fastestKm: fastest && { km: fastest.km, sec: fastest.sec },
    elevationGain: hasEle ? elevationGain(track.map((p) => p.ele)) : null,
    route: sample(track, MAX_ROUTE_POINTS).map((p) => [round(p.lat, 5), round(p.lng, 5)]),
    splits,
    pace,
    elevation,
    // Para gapSeries (no se envía al cliente).
    _track: track,
  };
}

/**
 * Diferencia de tiempo de `b` respecto de `a` en cada distancia común:
 * `sec` > 0 = b va detrás (más lento) de a; < 0 = b va adelante.
 */
function gapSeries(trackA, trackB) {
  const total = Math.min(trackA[trackA.length - 1]?.d || 0, trackB[trackB.length - 1]?.d || 0);
  if (total < 100) return [];
  const step = seriesStep(total);
  const out = [{ d: 0, sec: 0 }];
  for (let d = step; d <= total + 1; d += step) {
    const m = Math.min(d, total);
    out.push({ d: round(m / 1000), sec: round(timeAtDistance(trackB, m) - timeAtDistance(trackA, m), 1) });
  }
  return out;
}

module.exports = { analyzeTrack, gapSeries, timeAtDistance, elevationGain, seriesStep, MAX_ROUTE_POINTS };
