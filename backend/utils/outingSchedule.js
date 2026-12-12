// Salidas grupales de clubes: recurrencia, inscripción, check-in y asistencia.
// Funciones puras (sin base de datos). Ver docs/PANEL.md (fase 1).

const { haversine, polylineLength } = require('./geo');

const LIMA_TZ = -300; // minutos respecto de UTC (Perú no tiene horario de verano)
const MATERIALIZE_DAYS = 14; // salidas recurrentes generadas por adelantado
const CHECKIN_OPENS_MIN = 60; // check-in propio desde 1 h antes…
const CHECKIN_CLOSES_MIN = 180; // …hasta 3 h después de la hora de salida
const MANAGER_CHECKIN_DAYS = 7; // el organizador puede pasar lista hasta 7 días después
const CHECKIN_RADIUS_M = 300; // distancia máxima al punto de encuentro
const MAX_PACE_GROUPS = 6;
const MAX_ROUTE_POINTS = 1500;

const DAY_MS = 86400000;
const MIN_MS = 60000;

function badRequest(msg) {
  return Object.assign(new Error(msg), { status: 400 });
}

/** "6:30" / "06:30" → { h, m } válido o null. */
function parseTime(t) {
  const m = /^(\d{1,2}):(\d{2})$/.exec(String(t || '').trim());
  if (!m) return null;
  const h = Number(m[1]);
  const min = Number(m[2]);
  return h <= 23 && min <= 59 ? { h, m: min } : null;
}

/**
 * Valida y limpia una recurrencia { weekdays: [0-6] (0 = domingo), time: "HH:MM",
 * until? }. Lanza 400 si no es válida.
 */
function normalizeRecurrence(r = {}) {
  const weekdays = [...new Set((Array.isArray(r.weekdays) ? r.weekdays : []).map(Number))]
    .filter((d) => Number.isInteger(d) && d >= 0 && d <= 6)
    .sort();
  if (!weekdays.length) throw badRequest('Elige al menos un día de la semana');
  const t = parseTime(r.time);
  if (!t) throw badRequest('Hora inválida (usa HH:MM)');
  const until = r.until && !Number.isNaN(Date.parse(r.until)) ? new Date(r.until) : null;
  const tz = Number.isFinite(Number(r.tzOffsetMin)) && Math.abs(Number(r.tzOffsetMin)) <= 840
    ? Number(r.tzOffsetMin) : LIMA_TZ;
  return {
    weekdays,
    time: `${String(t.h).padStart(2, '0')}:${String(t.m).padStart(2, '0')}`,
    until,
    tzOffsetMin: tz,
  };
}

/**
 * Fechas (UTC) de una serie entre `from` y `to`. `series` = { weekdays, time,
 * tzOffsetMin, startDate?, until? }. La hora es local a `tzOffsetMin`.
 */
function occurrences(series, from, to) {
  const t = parseTime(series.time);
  if (!t || !series.weekdays?.length) return [];
  const tz = Number.isFinite(series.tzOffsetMin) ? series.tzOffsetMin : LIMA_TZ;
  const start = new Date(Math.max(from.getTime(), series.startDate ? new Date(series.startDate).getTime() : 0));
  const end = new Date(Math.min(to.getTime(), series.until ? new Date(series.until).getTime() : Infinity));
  if (start > end) return [];
  const out = [];
  // Recorre días locales desde el día local de `start`.
  const local0 = new Date(start.getTime() + tz * MIN_MS);
  let day = Date.UTC(local0.getUTCFullYear(), local0.getUTCMonth(), local0.getUTCDate());
  for (let i = 0; i < 400; i++, day += DAY_MS) {
    const d = new Date(day);
    const at = new Date(day + (t.h * 60 + t.m) * MIN_MS - tz * MIN_MS);
    if (at > end) break;
    if (at >= start && series.weekdays.includes(d.getUTCDay())) out.push(at);
  }
  return out;
}

/** Grupos de ritmo: hasta 6 textos cortos ("5:30", "Principiantes"), sin repetir. */
function normalizePaceGroups(list) {
  if (!Array.isArray(list)) return [];
  const seen = new Set();
  const out = [];
  for (const g of list) {
    const s = String(g || '').trim().slice(0, 20);
    if (!s || seen.has(s.toLowerCase())) continue;
    seen.add(s.toLowerCase());
    out.push(s);
    if (out.length >= MAX_PACE_GROUPS) break;
  }
  return out;
}

/** { lat, lng } válido o null. */
function normalizeLocation(loc) {
  const lat = Number(loc?.lat);
  const lng = Number(loc?.lng);
  if (!Number.isFinite(lat) || !Number.isFinite(lng) || Math.abs(lat) > 90 || Math.abs(lng) > 180) return null;
  if (lat === 0 && lng === 0) return null;
  return { lat, lng };
}

/**
 * Ruta [[lat, lng], ...] o [{lat, lng}] → [[lat, lng]] (≤ 1500 puntos, muestreo
 * uniforme) + distancia en km.
 */
function normalizeRoute(route) {
  if (!Array.isArray(route)) return { route: [], distanceKm: 0 };
  let pts = route
    .map((p) => (Array.isArray(p) ? normalizeLocation({ lat: p[0], lng: p[1] }) : normalizeLocation(p)))
    .filter(Boolean)
    .map((p) => [p.lat, p.lng]);
  if (pts.length < 2) return { route: [], distanceKm: 0 };
  if (pts.length > MAX_ROUTE_POINTS) {
    const step = (pts.length - 1) / (MAX_ROUTE_POINTS - 1);
    pts = Array.from({ length: MAX_ROUTE_POINTS }, (_, i) => pts[Math.round(i * step)]);
  }
  return { route: pts, distanceKm: Math.round(polylineLength(pts) / 10) / 100 };
}

const same = (a, b) => String(a?._id ?? a) === String(b?._id ?? b);

/**
 * Nueva lista de inscritos tras "voy" / "ya no voy". `going` undefined = alternar
 * (compatibilidad con la app anterior). Lanza 400 si no hay cupo o el grupo no existe.
 */
function applyRsvp(outing, userId, { going, paceGroup } = {}) {
  const rsvps = [...(outing.rsvps || [])];
  const i = rsvps.findIndex((r) => same(r.user, userId));
  const want = going === undefined ? i < 0 : Boolean(going);
  if (!want) {
    if (i >= 0) rsvps.splice(i, 1);
    return { rsvps, going: false };
  }
  const groups = outing.paceGroups || [];
  let group = paceGroup == null || paceGroup === '' ? null : String(paceGroup);
  if (group && !groups.includes(group)) throw badRequest('Ese grupo de ritmo no existe en esta salida');
  if (!group && i >= 0) group = rsvps[i].paceGroup ?? null;
  if (i >= 0) {
    rsvps[i] = { ...(rsvps[i].toObject?.() ?? rsvps[i]), paceGroup: group };
    return { rsvps, going: true };
  }
  if (outing.capacity > 0 && rsvps.length >= outing.capacity) throw badRequest('Cupo lleno');
  rsvps.push({ user: userId, paceGroup: group, at: new Date() });
  return { rsvps, going: true };
}

/**
 * ¿Se puede marcar asistencia ahora? Devuelve null si sí, o el motivo.
 * - Corredor (self): de 1 h antes a 3 h después, y a ≤ 300 m del punto de
 *   encuentro si la salida tiene coordenadas (`pos` = { lat, lng }).
 * - Organizador (pasar lista): de 1 h antes a 7 días después, sin GPS.
 */
function checkinBlocker(outing, now, { asManager = false, pos = null } = {}) {
  if (outing.cancelled) return 'La salida fue cancelada';
  const start = new Date(outing.date).getTime();
  const t = now.getTime();
  if (t < start - CHECKIN_OPENS_MIN * MIN_MS) return 'El check-in abre 1 hora antes de la salida';
  const closes = asManager ? MANAGER_CHECKIN_DAYS * DAY_MS : CHECKIN_CLOSES_MIN * MIN_MS;
  if (t > start + closes) return 'El check-in de esta salida ya cerró';
  if (asManager) return null;
  const loc = normalizeLocation(outing.location);
  if (loc) {
    const p = normalizeLocation(pos);
    if (!p) return 'Activa tu ubicación para marcar que llegaste';
    if (haversine(loc.lat, loc.lng, p.lat, p.lng) > CHECKIN_RADIUS_M) {
      return 'Estás lejos del punto de encuentro (más de 300 m)';
    }
  }
  return null;
}

/**
 * Asistencia por miembro en las salidas pasadas. `members` = [{ _id, ... }],
 * `outings` = [{ date, cancelled, rsvps: [{user}], checkins: [{user}] }].
 * Las faltas (se inscribió y no llegó) solo cuentan en salidas donde se pasó
 * lista (≥ 1 check-in): si nadie marcó asistencia, no se sabe quién fue.
 */
function attendanceSummary(members, outings, now = new Date()) {
  const past = outings.filter((o) => !o.cancelled && new Date(o.date) <= now);
  const taken = past.filter((o) => (o.checkins || []).length > 0);
  const rows = members.map((m) => {
    let attended = 0;
    let signedUp = 0;
    let noShows = 0;
    let last = null;
    for (const o of past) {
      const went = (o.checkins || []).some((c) => same(c.user, m._id));
      const rsvp = (o.rsvps || []).some((r) => same(r.user, m._id));
      if (rsvp) signedUp++;
      if (went) {
        attended++;
        if (!last || new Date(o.date) > last) last = new Date(o.date);
      } else if (rsvp && (o.checkins || []).length > 0) {
        noShows++;
      }
    }
    return {
      member: m,
      attended,
      signedUp,
      noShows,
      rate: taken.length ? Math.round((attended / taken.length) * 100) : 0,
      lastAttended: last,
    };
  });
  rows.sort((a, b) => b.attended - a.attended || a.noShows - b.noShows);
  return { outings: past.length, withAttendance: taken.length, rows };
}

module.exports = {
  LIMA_TZ,
  MATERIALIZE_DAYS,
  CHECKIN_RADIUS_M,
  MAX_PACE_GROUPS,
  parseTime,
  normalizeRecurrence,
  occurrences,
  normalizePaceGroups,
  normalizeLocation,
  normalizeRoute,
  applyRsvp,
  checkinBlocker,
  attendanceSummary,
};
