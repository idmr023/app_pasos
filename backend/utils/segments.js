const { haversine, polylineLength } = require('./geo');

// Segmentos ("rey de la montaña"): tramos fijos [[lat, lng], ...] que se
// detectan solos al terminar cada carrera. Puro: sin base de datos.

const MATCH_RADIUS_M = 35;      // cuánto puede desviarse el GPS del segmento
const CHECKPOINT_EVERY_M = 50;  // separación de los puntos de control
const MIN_SEGMENT_M = 200;
const MAX_SEGMENT_M = 50000;
const MAX_SEGMENT_POINTS = 400;

/** Valida y limpia los puntos de un segmento nuevo. Lanza Error si no sirve. */
function normalizeSegmentPoints(raw) {
  if (!Array.isArray(raw)) throw new Error('Puntos inválidos');
  const pts = [];
  for (const p of raw) {
    const lat = Number(Array.isArray(p) ? p[0] : p?.lat);
    const lng = Number(Array.isArray(p) ? p[1] : p?.lng);
    if (!Number.isFinite(lat) || !Number.isFinite(lng) || Math.abs(lat) > 90 || Math.abs(lng) > 180) continue;
    const prev = pts[pts.length - 1];
    if (prev && haversine(prev[0], prev[1], lat, lng) < 3) continue; // duplicados
    pts.push([Math.round(lat * 1e6) / 1e6, Math.round(lng * 1e6) / 1e6]);
  }
  if (pts.length < 2) throw new Error('El segmento necesita al menos 2 puntos');
  const length = polylineLength(pts);
  if (length < MIN_SEGMENT_M) throw new Error(`El segmento debe medir al menos ${MIN_SEGMENT_M} m`);
  if (length > MAX_SEGMENT_M) throw new Error('El segmento es demasiado largo (máx. 50 km)');
  // Submuestreo uniforme si viene muy denso.
  let out = pts;
  if (pts.length > MAX_SEGMENT_POINTS) {
    const step = (pts.length - 1) / (MAX_SEGMENT_POINTS - 1);
    out = Array.from({ length: MAX_SEGMENT_POINTS }, (_, i) => pts[Math.round(i * step)]);
  }
  return { points: out, distance: Math.round(length) };
}

/** Distancia (m) del punto c=[lat,lng] al tramo a→b ({lat,lng}), proyección local. */
function distToSegment(c, a, b) {
  const kx = 111320 * Math.cos((c[0] * Math.PI) / 180);
  const ky = 110540;
  const ax = (a.lng - c[1]) * kx; const ay = (a.lat - c[0]) * ky;
  const bx = (b.lng - c[1]) * kx; const by = (b.lat - c[0]) * ky;
  const dx = bx - ax; const dy = by - ay;
  const len2 = dx * dx + dy * dy;
  const t = len2 > 0 ? Math.max(0, Math.min(1, -(ax * dx + ay * dy) / len2)) : 0;
  return Math.hypot(ax + t * dx, ay + t * dy);
}

/** Puntos de control equiespaciados a lo largo del segmento (incluye fin). */
function checkpoints(segPts, every = CHECKPOINT_EVERY_M) {
  const out = [segPts[0]];
  let acc = 0;
  for (let i = 1; i < segPts.length; i++) {
    acc += haversine(segPts[i - 1][0], segPts[i - 1][1], segPts[i][0], segPts[i][1]);
    if (acc >= every) {
      out.push(segPts[i]);
      acc = 0;
    }
  }
  const last = segPts[segPts.length - 1];
  if (out[out.length - 1] !== last) out.push(last);
  return out;
}

/**
 * Busca el segmento dentro de la carrera. `track` = serie limpia de
 * cumulativeTrack() ({ t, d, lat, lng }). Exige pasar por todos los puntos de
 * control EN ORDEN y que la distancia recorrida entre inicio y fin sea
 * parecida al largo del segmento (±25 %). Si se pasó varias veces, devuelve
 * el mejor tiempo: { elapsedSec, startIndex, endIndex } o null.
 */
function matchSegment(track, segPts, { radius = MATCH_RADIUS_M, distance } = {}) {
  if (!track?.length || !segPts?.length) return null;
  const cps = checkpoints(segPts);
  const segLen = distance || polylineLength(segPts);
  const near = (p, c) => haversine(p.lat, p.lng, c[0], c[1]) <= radius;
  // Con muestreo GPS espaciado el punto de control puede quedar ENTRE dos
  // muestras: se mide contra el tramo que las une.
  const passes = (a, b, c) => near(b, c) || (a && distToSegment(c, a, b) <= radius);

  let best = null;
  let i = 0;
  while (i < track.length) {
    if (!near(track[i], cps[0])) { i++; continue; }
    // Dentro del radio de salida, tomamos el último punto antes de alejarse
    // (el corredor "cruza" la línea de salida ahí).
    let start = i;
    while (start + 1 < track.length && near(track[start + 1], cps[0])) start++;

    let c = 1;
    let j = start + 1;
    let end = -1;
    for (; j < track.length; j++) {
      if (track[j].d - track[start].d > segLen * 1.6 + 2 * radius) break; // se desvió
      while (c < cps.length && passes(track[j - 1], track[j], cps[c])) {
        if (c === cps.length - 1) { end = j; break; }
        c++;
      }
      if (end > 0) break;
    }
    if (end > 0) {
      const covered = track[end].d - track[start].d;
      if (covered >= segLen * 0.75 - radius && covered <= segLen * 1.25 + 2 * radius) {
        const elapsedSec = Math.round((track[end].t - track[start].t) / 1000);
        if (elapsedSec > 0 && (!best || elapsedSec < best.elapsedSec)) {
          best = { elapsedSec, startIndex: start, endIndex: end };
        }
      }
      i = end + 1;
    } else {
      i = start + 1;
    }
  }
  return best;
}

/** Ranking: mejor intento por usuario, ordenado por tiempo. */
function leaderboard(efforts, limit = 20) {
  const bestByUser = new Map();
  for (const e of efforts) {
    const key = String(e.user?._id || e.user);
    const cur = bestByUser.get(key);
    if (!cur || e.elapsedSec < cur.elapsedSec) bestByUser.set(key, e);
  }
  return [...bestByUser.values()]
    .sort((a, b) => a.elapsedSec - b.elapsedSec || new Date(a.date) - new Date(b.date))
    .slice(0, limit)
    .map((e, idx) => ({ ...e, rank: idx + 1 }));
}

module.exports = {
  MATCH_RADIUS_M,
  normalizeSegmentPoints,
  checkpoints,
  distToSegment,
  matchSegment,
  leaderboard,
};
