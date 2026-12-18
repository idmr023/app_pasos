// Solicitudes de cambio de sesión (atleta → coach). Lógica pura; las rutas
// están en routes/plan.js (atleta) y routes/clubGroups.js (coach).
// Ver docs/PANEL.md.

const MONTHLY_LIMIT = 5;
/** Estados que gastan un cambio del mes (rechazadas y canceladas no). */
const COUNTED = ['pending', 'approved'];
const SESSION_TYPES = ['easy', 'long', 'tempo', 'intervals', 'quality', 'technique', 'recovery', 'race', 'rest'];

const isDate = (v) => /^\d{4}-\d{2}-\d{2}$/.test(String(v || '')) && !Number.isNaN(Date.parse(`${v}T00:00:00Z`));
const str = (v, max) => String(v ?? '').replace(/\s+/g, ' ').trim().slice(0, max);

/** Cupo del mes: { limit, used, left, month } */
function quota(used, month) {
  const u = Math.max(0, used || 0);
  return { limit: MONTHLY_LIMIT, used: u, left: Math.max(0, MONTHLY_LIMIT - u), month };
}

/** { date, reason, wanted } o lanza Error con el mensaje para el usuario. */
function normalizeRequest(body = {}) {
  if (!isDate(body.date)) throw new Error('Fecha inválida');
  const reason = str(body.reason, 300);
  if (reason.length < 5) throw new Error('Cuéntale a tu coach el motivo del cambio');
  return { date: body.date, reason, wanted: str(body.wanted, 200) };
}

/**
 * Cambios que el coach aplica a la sesión al aprobar. Solo los campos que
 * vienen; {} si no cambia nada. Lanza Error si un valor no es válido.
 */
function normalizeSessionEdit(body) {
  if (!body || typeof body !== 'object') return {};
  const out = {};
  if (body.type != null && body.type !== '') {
    if (!SESSION_TYPES.includes(body.type)) throw new Error('Tipo de sesión inválido');
    out.type = body.type;
  }
  if (body.title != null) {
    const t = str(body.title, 80);
    if (!t) throw new Error('Ponle título a la sesión');
    out.title = t;
  }
  if (body.description != null) out.description = str(body.description, 400);
  if (body.distanceKm != null && body.distanceKm !== '') {
    const km = Number(String(body.distanceKm).replace(',', '.'));
    if (!Number.isFinite(km) || km < 0 || km > 300) throw new Error('Kilómetros entre 0 y 300');
    out.distanceKm = Math.round(km * 10) / 10;
  }
  if (body.gymRoutine != null) out.gymRoutine = str(body.gymRoutine, 60);
  return out;
}

/** Aplica `edit` a la sesión (y ajusta los km de su semana). Devuelve si cambió algo. */
function applySessionEdit(plan, session, edit) {
  const keys = Object.keys(edit);
  if (!keys.length) return false;
  if (edit.distanceKm != null) {
    const week = (plan.weeks || []).find((w) => w.index === session.week);
    if (week) week.targetKm = Math.max(0, Math.round(((week.targetKm || 0) - (session.distanceKm || 0) + edit.distanceKm) * 10) / 10);
  }
  for (const k of keys) session[k] = edit[k];
  session.custom = true;
  return true;
}

function requestView(r) {
  return {
    _id: r._id,
    date: r.date,
    sessionTitle: r.sessionTitle || '',
    reason: r.reason,
    wanted: r.wanted || '',
    status: r.status,
    reply: r.reply || '',
    createdAt: r.createdAt,
    resolvedAt: r.resolvedAt || null,
  };
}

module.exports = { MONTHLY_LIMIT, COUNTED, SESSION_TYPES, quota, normalizeRequest, normalizeSessionEdit, applySessionEdit, requestView };
