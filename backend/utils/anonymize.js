const crypto = require('crypto');
const { haversine } = require('./geo');

// Anonimización para el data lake (S3 + Glue + Athena). Puro y testeado:
// - ids de usuario/carrera → HMAC-SHA256 con una sal secreta (no reversible
//   sin la sal; estable entre exports para poder hacer joins).
// - coordenadas → redondeadas (0.01° ≈ 1.1 km en resúmenes).
// - "zonas de privacidad": se recortan los primeros/últimos N m de cada
//   recorrido (donde suele estar la casa).
// - nunca se exportan nombres, usuarios, teléfonos ni chats.
// Ver docs/DATA_LAKE.md.

function hashId(id, salt) {
  if (!salt || String(salt).length < 16) throw new Error('DATALAKE_SALT debe tener al menos 16 caracteres');
  return crypto.createHmac('sha256', String(salt)).update(String(id)).digest('hex').slice(0, 24);
}

function coarsen(value, step = 0.01) {
  if (!Number.isFinite(value)) return null;
  const decimals = Math.max(0, Math.round(-Math.log10(step)));
  return Number((Math.round(value / step) * step).toFixed(decimals));
}

/** Quita los primeros y últimos `meters` del recorrido. */
function trimPrivacyZone(points, meters = 300) {
  if (!points.length || meters <= 0) return points.slice();
  const cum = [0];
  for (let i = 1; i < points.length; i++) {
    cum.push(cum[i - 1] + haversine(points[i - 1].latitude, points[i - 1].longitude, points[i].latitude, points[i].longitude));
  }
  const total = cum[cum.length - 1];
  if (total <= meters * 2) return [];
  return points.filter((_, i) => cum[i] >= meters && cum[i] <= total - meters);
}

function localParts(date, tzOffsetMin) {
  const l = new Date(new Date(date).getTime() + tzOffsetMin * 60000);
  return {
    date: l.toISOString().slice(0, 10),
    hour: l.getUTCHours(),
    weekday: (l.getUTCDay() + 6) % 7, // 0 = lunes
    month: l.getUTCMonth() + 1,
    year: l.getUTCFullYear(),
  };
}

/** Fila de la tabla `runs`. */
function runRow(session, points, { salt, tzOffsetMin = -300, gridStep = 0.01, privacyMeters = 300 } = {}) {
  const lp = localParts(session.startedAt, tzOffsetMin);
  const durationS = session.endedAt && session.startedAt
    ? Math.max(0, Math.round((new Date(session.endedAt) - new Date(session.startedAt)) / 1000))
    : null;
  const safe = trimPrivacyZone(points || [], privacyMeters);
  let cellLat = null; let cellLng = null;
  if (safe.length) {
    const mid = safe[Math.floor(safe.length / 2)];
    cellLat = coarsen(mid.latitude, gridStep);
    cellLng = coarsen(mid.longitude, gridStep);
  }
  let gain = 0;
  for (let i = 1; i < (points || []).length; i++) {
    const d = (points[i].altitude || 0) - (points[i - 1].altitude || 0);
    if (points[i].altitude && points[i - 1].altitude && d > 0 && d < 30) gain += d;
  }
  return {
    run_id: hashId(`run:${session.code}`, salt),
    user_id: hashId(`user:${session.runner}`, salt),
    dt: lp.date,
    year: lp.year,
    month: lp.month,
    weekday: lp.weekday,
    start_hour: lp.hour,
    distance_km: Math.round((session.totalDistance || 0) * 1000) / 1000,
    duration_s: durationS,
    avg_pace_min_km: session.avgPace || null,
    max_speed_kmh: session.maxSpeed || null,
    elevation_gain_m: Math.round(gain),
    point_count: session.pointCount || (points || []).length,
    cheers: session.cheersCount || 0,
    cell_lat: cellLat,
    cell_lng: cellLng,
    auto_closed: !!session.autoClosed,
  };
}

/** Filas de la tabla `run_points` (recorte de privacidad + rejilla fina). */
function pointRows(session, points, { salt, pointStep = 0.001, privacyMeters = 300 } = {}) {
  const safe = trimPrivacyZone(points || [], privacyMeters);
  if (!safe.length) return [];
  const t0 = new Date(safe[0].timestamp).getTime();
  const runId = hashId(`run:${session.code}`, salt);
  let lastKey = '';
  const out = [];
  safe.forEach((p, i) => {
    const lat = coarsen(p.latitude, pointStep);
    const lng = coarsen(p.longitude, pointStep);
    const key = `${lat},${lng}`;
    if (key === lastKey) return; // mismo cuadrito: no aporta
    lastKey = key;
    out.push({
      run_id: runId,
      seq: i,
      t_offset_s: Math.round((new Date(p.timestamp).getTime() - t0) / 1000),
      lat,
      lng,
      speed_ms: Number.isFinite(p.speed) ? Math.round(p.speed * 100) / 100 : null,
      altitude_m: Number.isFinite(p.altitude) ? Math.round(p.altitude) : null,
    });
  });
  return out;
}

/** Ruta tipo Hive para Athena: <prefix>/<table>/dt=YYYY-MM-DD/part-<n>.jsonl.gz */
function partitionKey(prefix, table, dt, part = 0) {
  const clean = String(prefix || '').replace(/^\/+|\/+$/g, '');
  return `${clean ? `${clean}/` : ''}${table}/dt=${dt}/part-${String(part).padStart(4, '0')}.jsonl.gz`;
}

module.exports = { hashId, coarsen, trimPrivacyZone, localParts, runRow, pointRows, partitionKey };
