const { haversine } = require('./geo');

// Distancias de récord personal (metros). El orden importa para la UI.
const EFFORT_DISTANCES = [
  { meters: 1000, label: '1K' },
  { meters: 5000, label: '5K' },
  { meters: 10000, label: '10K' },
  { meters: 21097, label: '21K' },
  { meters: 42195, label: '42K' },
];

// Puntos con precisión peor que esto (m) se ignoran: ensucian los parciales.
const MAX_ACCURACY_M = 50;
// Velocidad imposible para un corredor (≈ 43 km/h): salto de GPS.
const MAX_SPEED_MS = 12;

function labelFor(meters) {
  return EFFORT_DISTANCES.find((d) => d.meters === meters)?.label || `${Math.round(meters / 1000)}K`;
}

/**
 * Pasa los puntos crudos (TrackingLocation) a una serie limpia de
 * { t (ms), d (m acumulados), lat, lng }: descarta puntos sin hora, con mala
 * precisión o que implicarían un salto imposible.
 */
function cumulativeTrack(points) {
  const out = [];
  let last = null;
  let dist = 0;
  for (const p of points || []) {
    const lat = Number(p.latitude ?? p.lat);
    const lng = Number(p.longitude ?? p.lng);
    const t = new Date(p.timestamp ?? p.t).getTime();
    if (!Number.isFinite(lat) || !Number.isFinite(lng) || !Number.isFinite(t)) continue;
    if (Number(p.accuracy) > MAX_ACCURACY_M) continue;
    if (last) {
      const dt = (t - last.t) / 1000;
      if (dt <= 0) continue;
      const step = haversine(last.lat, last.lng, lat, lng);
      if (step / dt > MAX_SPEED_MS) continue;
      dist += step;
    }
    last = { t, d: dist, lat, lng };
    // Altitud (m) si el GPS la dio: 0 = desconocida en TrackingLocation.
    const ele = Number(p.altitude ?? p.ele);
    if (Number.isFinite(ele) && ele !== 0) last.ele = ele;
    out.push(last);
  }
  return out;
}

/**
 * Mejor tiempo (s) para cubrir `meters` dentro de la serie: ventana deslizante
 * sobre la distancia acumulada, interpolando el instante exacto de inicio.
 * Devuelve null si la carrera no llega a esa distancia.
 */
function bestEffortFor(track, meters) {
  if (!track.length || track[track.length - 1].d < meters) return null;
  let best = null;
  let i = 0;
  for (let j = 1; j < track.length; j++) {
    const target = track[j].d - meters; // distancia en la que empieza el tramo
    if (target < 0) continue;
    while (i + 1 < j && track[i + 1].d <= target) i++;
    const a = track[i];
    const b = track[i + 1];
    const span = b.d - a.d;
    const startT = span > 0 ? a.t + ((target - a.d) / span) * (b.t - a.t) : a.t;
    const sec = (track[j].t - startT) / 1000;
    if (sec > 0 && (best === null || sec < best)) best = sec;
  }
  return best === null ? null : Math.round(best);
}

/** { 1000: s, 5000: s, ... } solo con las distancias alcanzadas. */
function computeBestEfforts(points, distances = EFFORT_DISTANCES.map((d) => d.meters)) {
  const track = cumulativeTrack(points);
  const out = {};
  for (const m of distances) {
    const sec = bestEffortFor(track, m);
    if (sec) out[m] = sec;
  }
  return out;
}

/**
 * Compara los esfuerzos de esta carrera con los récords previos
 * ({ [meters]: seconds }). Devuelve la lista de nuevos récords.
 */
function diffRecords(efforts, previous = {}) {
  const out = [];
  for (const { meters, label } of EFFORT_DISTANCES) {
    const sec = efforts[meters];
    if (!sec) continue;
    const prev = previous[meters];
    if (!prev || sec < prev) {
      out.push({
        distance: meters,
        label,
        seconds: sec,
        previousSeconds: prev || null,
        improvement: prev ? prev - sec : null,
        first: !prev,
      });
    }
  }
  return out;
}

module.exports = {
  EFFORT_DISTANCES,
  labelFor,
  cumulativeTrack,
  bestEffortFor,
  computeBestEfforts,
  diffRecords,
};
