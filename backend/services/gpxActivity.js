// Actividad desde un archivo .gpx (Garmin, Coros, Suunto, Strava, Polar,
// relojes Huawei/Amazfit…): distancia, tiempo en movimiento, ritmo, desnivel,
// FC y cadencia si vienen, parciales por km y mejores esfuerzos. Con eso la
// sesión entra en Entrenamiento como una de Strava (carga, VDOT, zonas,
// progreso). Funciones puras. Ver docs/TRAINING.md.

const crypto = require('crypto');

const PT = /<trkpt\b([^>]*?)(\/>|>([\s\S]*?)<\/trkpt>)/gi;
const LAT = /\blat\s*=\s*["']([-+0-9.eE]+)["']/;
const LON = /\blon\s*=\s*["']([-+0-9.eE]+)["']/;
const ELE = /<ele>\s*([-+0-9.eE]+)\s*<\/ele>/i;
const TIME = /<time>\s*([^<]+?)\s*<\/time>/i;
const HR = /<(?:[\w]+:)?(?:hr|heartrate)>\s*(\d+(?:\.\d+)?)\s*<\//i;
const CAD = /<(?:[\w]+:)?(?:cad|cadence|runcadence)>\s*(\d+(?:\.\d+)?)\s*<\//i;

const EFFORTS = [
  [400, '400m'], [1000, '1K'], [1609.34, '1 mile'], [5000, '5K'], [10000, '10K'], [15000, '15K'], [21097.5, 'Half-Marathon'], [42195, 'Marathon'],
];

function haversine(a, b) {
  const R = 6371008.8;
  const r = Math.PI / 180;
  const dLat = (b.lat - a.lat) * r;
  const dLon = (b.lon - a.lon) * r;
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(a.lat * r) * Math.cos(b.lat * r) * Math.sin(dLon / 2) ** 2;
  return 2 * R * Math.asin(Math.min(1, Math.sqrt(h)));
}

function decode(s) {
  return String(s || '').replace(/<!\[CDATA\[([\s\S]*?)\]\]>/g, '$1').replace(/&amp;/g, '&').replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&#39;/g, "'").trim();
}

/** Lee los puntos del track. → {name, type, points[{lat, lon, ele, t, hr, cad}]} */
function parseGpxPoints(xml) {
  const text = String(xml || '');
  const trk = /<trk\b[\s\S]*?<\/trk>/i.exec(text)?.[0] || text;
  const name = decode(/<name>([\s\S]*?)<\/name>/i.exec(trk)?.[1] || /<metadata>[\s\S]*?<name>([\s\S]*?)<\/name>/i.exec(text)?.[1] || '');
  const type = decode(/<type>([\s\S]*?)<\/type>/i.exec(trk)?.[1] || '').toLowerCase();
  const points = [];
  let m;
  PT.lastIndex = 0;
  while ((m = PT.exec(text))) {
    const lat = parseFloat(LAT.exec(m[1])?.[1]);
    const lon = parseFloat(LON.exec(m[1])?.[1]);
    if (!Number.isFinite(lat) || !Number.isFinite(lon) || Math.abs(lat) > 90 || Math.abs(lon) > 180) continue;
    const body = m[3] || '';
    const t = Date.parse(TIME.exec(body)?.[1] || '');
    const ele = parseFloat(ELE.exec(body)?.[1]);
    const hr = parseFloat(HR.exec(body)?.[1]);
    const cad = parseFloat(CAD.exec(body)?.[1]);
    points.push({
      lat, lon,
      ele: Number.isFinite(ele) ? ele : null,
      t: Number.isFinite(t) ? t : null,
      hr: hr >= 30 && hr <= 240 ? hr : null,
      cad: cad > 0 && cad < 300 ? cad : null,
    });
  }
  return { name, type, points };
}

function sportFromType(type, avgSpeed) {
  if (/trail/.test(type)) return 'trail';
  if (/run|correr|carrera|jog/.test(type)) return 'run';
  if (/bik|cycl|ride|bici/.test(type)) return 'ride';
  if (/hik|senderismo/.test(type)) return 'hike';
  if (/walk|camin/.test(type)) return 'walk';
  if (avgSpeed > 7) return 'ride';
  if (avgSpeed > 0 && avgSpeed < 1.6) return 'walk';
  return 'run';
}

/** Suma de subidas con la altitud suavizada y umbral de 2 m (evita el ruido del GPS). */
function elevationGain(eles) {
  const v = eles.filter((e) => e != null);
  if (v.length < 2) return 0;
  const sm = v.map((_, i) => {
    const w = v.slice(Math.max(0, i - 2), i + 3);
    return w.reduce((a, b) => a + b, 0) / w.length;
  });
  let gain = 0;
  let ref = sm[0];
  for (const e of sm) {
    if (e - ref >= 2) { gain += e - ref; ref = e; } else if (e < ref) ref = e;
  }
  return Math.round(gain);
}

/**
 * Convierte el GPX en una sesión de Entrenamiento.
 * → { session: {...campos de TrainingSession}, stats: {points, paused}, hash } o { error }
 */
function gpxToSession(xml, opts = {}) {
  const { name, type, points: raw } = parseGpxPoints(xml);
  if (raw.length < 2) return { error: 'El archivo no tiene un recorrido (trkpt). ¿Es un .gpx de una actividad?' };
  const pts = raw.filter((p) => p.t != null).sort((a, b) => a.t - b.t);
  if (pts.length < 2) return { error: 'El GPX no tiene horas en los puntos: parece una ruta planificada, no una actividad grabada.' };
  return pointsToSession({ name, type, pts }, opts);
}

/** Distancia entre dos puntos: la del reloj si ambos la traen (.fit), si no la del GPS. */
function stepDistance(a, b) {
  if (a.dist != null && b.dist != null) return { d: Math.max(0, b.dist - a.dist), device: true };
  if (a.lat == null || b.lat == null) return { d: 0, device: false };
  return { d: haversine(a, b), device: false };
}

/**
 * Sesión de Entrenamiento a partir de puntos con hora, ya ordenados.
 * Punto: {lat, lon, ele, t, hr, cad, dist?} (dist = metros acumulados del reloj).
 * La usan el .gpx y el .fit (services/fitActivity.js).
 */
function pointsToSession({ name, type, pts }, { sport: forcedSport } = {}) {

  // Recorrido: distancia acumulada, tiempo en movimiento (velocidad ≥ 0,5 m/s y huecos ≤ 2 min).
  const cum = [0];
  const mov = [0];
  let moving = 0;
  let maxSpeed = 0;
  let hrSum = 0;
  let hrTime = 0;
  let hrMax = 0;
  let cadSum = 0;
  let cadTime = 0;
  for (let i = 1; i < pts.length; i++) {
    const a = pts[i - 1];
    const b = pts[i];
    const dt = (b.t - a.t) / 1000;
    const step = stepDistance(a, b);
    let d = step.d;
    if (!step.device && dt > 0 && d / dt > 50) d = 0; // salto del GPS
    cum.push(cum[i - 1] + d);
    const isMoving = dt > 0 && dt <= 120 && d / dt >= 0.5;
    if (isMoving) {
      moving += dt;
      if (b.hr) { hrSum += b.hr * dt; hrTime += dt; }
      if (b.cad) { cadSum += b.cad * dt; cadTime += dt; }
    }
    if (b.hr && b.hr > hrMax) hrMax = b.hr;
    mov.push(moving);
    // Velocidad máxima en ventanas de ~10 s (no un punto suelto).
    let j = i;
    while (j > 0 && (b.t - pts[j - 1].t) / 1000 <= 10) j--;
    const wdt = (b.t - pts[j].t) / 1000;
    if (wdt >= 5) maxSpeed = Math.max(maxSpeed, (cum[i] - cum[j]) / wdt);
  }
  const distance = cum[cum.length - 1];
  if (distance < 50) return { error: 'El recorrido mide menos de 50 m.' };
  const elapsed = (pts[pts.length - 1].t - pts[0].t) / 1000;
  const movingTime = Math.max(1, Math.round(moving));
  const avgSpeed = distance / movingTime;
  const sport = forcedSport || sportFromType(type, avgSpeed);
  const isRun = sport === 'run' || sport === 'trail';
  let cadence = cadTime ? cadSum / cadTime : 0;
  // Garmin y otros guardan la cadencia de carrera por pierna (~85): a pasos/min.
  if (isRun && cadence > 0 && cadence < 120) cadence *= 2;

  // Parciales por km.
  const splits = [];
  let k = 1;
  let startIdx = 0;
  const pushSplit = (endIdx, endDist, endMov) => {
    const seg = pts.slice(startIdx, endIdx + 1);
    const segMov = endMov - mov[startIdx];
    const hrs = seg.filter((p) => p.hr);
    const eleA = seg.find((p) => p.ele != null)?.ele;
    const eleB = [...seg].reverse().find((p) => p.ele != null)?.ele;
    const dist = endDist - cum[startIdx];
    splits.push({
      index: splits.length + 1,
      distance: Math.round(dist),
      movingTime: Math.round(segMov),
      elevationDiff: eleA != null && eleB != null ? Math.round(eleB - eleA) : 0,
      averageHeartRate: hrs.length ? Math.round(hrs.reduce((a, p) => a + p.hr, 0) / hrs.length) : 0,
      averageSpeed: segMov > 0 ? dist / segMov : 0,
    });
  };
  for (let i = 1; i < pts.length; i++) {
    if (cum[i] >= k * 1000) {
      pushSplit(i, cum[i], mov[i]);
      startIdx = i;
      k++;
    }
  }
  if (distance - cum[startIdx] >= 100) pushSplit(pts.length - 1, distance, mov[mov.length - 1]);

  // Mejores esfuerzos: el menor tiempo para cubrir cada distancia (ventana deslizante).
  const bestEfforts = [];
  for (const [target, label] of EFFORTS) {
    if (distance < target) break;
    let best = Infinity;
    let j = 0;
    for (let i = 0; i < pts.length; i++) {
      while (j < pts.length && cum[j] - cum[i] < target) j++;
      if (j >= pts.length) break;
      // Interpola el punto exacto donde se completa la distancia.
      const over = cum[j] - cum[i] - target;
      const segD = cum[j] - cum[j - 1] || 1;
      const t = (pts[j].t - (over / segD) * (pts[j].t - pts[j - 1].t) - pts[i].t) / 1000;
      if (t > 0 && t < best) best = t;
    }
    if (Number.isFinite(best)) bestEfforts.push({ name: label, distance: target, elapsedTime: Math.round(best) });
  }

  const start = new Date(pts[0].t);
  const hash = crypto.createHash('sha1').update(`${pts[0].t}|${Math.round(distance)}|${pts.length}`).digest('hex').slice(0, 24);
  const hour = new Date(pts[0].t - 5 * 3600000).getUTCHours();
  const label = { run: 'Carrera', trail: 'Trail', ride: 'Bici', walk: 'Caminata', hike: 'Senderismo' }[sport] || 'Actividad';
  const fallbackTitle = `${label} ${hour < 12 ? 'matutina' : hour < 19 ? 'por la tarde' : 'nocturna'}`;
  return {
    hash,
    stats: { points: pts.length, pausedSec: Math.max(0, Math.round(elapsed - movingTime)), hasHr: hrTime > 0, hasCadence: cadTime > 0, hasElevation: pts.some((p) => p.ele != null) },
    session: {
      source: 'gpx',
      gpxHash: hash,
      title: (name || fallbackTitle).slice(0, 120),
      sport,
      startDate: start,
      distance: Math.round(distance),
      movingTime,
      elapsedTime: Math.round(elapsed),
      elevationGain: elevationGain(pts.map((p) => p.ele)),
      averageSpeed: avgSpeed,
      maxSpeed: Math.round(maxSpeed * 100) / 100,
      averageHeartRate: hrTime ? Math.round(hrSum / hrTime) : 0,
      maxHeartRate: Math.round(hrMax),
      averageCadence: Math.round(cadence),
      splits,
      bestEfforts: isRun ? bestEfforts : [],
    },
  };
}

module.exports = { gpxToSession, pointsToSession, parseGpxPoints, haversine, elevationGain, sportFromType };
