// Herramientas del coach (Sprint 7): ritmos por atleta, plantillas de plan,
// ventana de sesiones del atleta con su origen y comentarios, y el reporte
// del grupo en CSV. Funciones puras. Ver docs/PANEL.md.

const { vdotFromPerformance, trainingPaces } = require('../services/trainingAnalysisService');

const DAY_MS = 86400000;
const round1 = (n) => Math.round(n * 10) / 10;
const addDays = (date, n) => new Date(Date.parse(`${date}T00:00:00Z`) + n * DAY_MS).toISOString().slice(0, 10);
const daysBetween = (a, b) => Math.round((Date.parse(`${b}T00:00:00Z`) - Date.parse(`${a}T00:00:00Z`)) / DAY_MS);

// ───────────── Ritmos (s/km) ─────────────

const PACE_KEYS = ['easyFrom', 'easyTo', 'marathon', 'threshold', 'interval'];
const PACE_MIN = 150; // 2:30/km
const PACE_MAX = 1200; // 20:00/km

/** 345 → "5:45". */
function fmtPace(sec) {
  if (!Number.isFinite(sec) || sec <= 0) return null;
  const s = Math.round(sec);
  return `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}`;
}

/** "5:45" | "5.45" | 345 → 345 s/km; null si vacío; NaN si inválido. */
function parsePace(v) {
  if (v === null || v === undefined || v === '') return null;
  if (typeof v === 'number') return v >= PACE_MIN && v <= PACE_MAX ? Math.round(v) : NaN;
  const m = String(v).trim().match(/^(\d{1,2})[:.,'](\d{2})$/);
  if (!m || Number(m[2]) >= 60) return NaN;
  const sec = Number(m[1]) * 60 + Number(m[2]);
  return sec >= PACE_MIN && sec <= PACE_MAX ? sec : NaN;
}

/**
 * Ritmos sugeridos (VDOT de Daniels) con la mejor carrera de los últimos 90
 * días de ≥ 3 km. `runs`: TrackingSession lean (totalDistance en km, avgPace
 * en min/km). null si no hay carreras válidas.
 */
function suggestPaces(runs, now = new Date()) {
  let best = null;
  for (const r of runs || []) {
    if (now - new Date(r.startedAt) > 90 * DAY_MS) continue;
    const km = r.totalDistance || 0;
    const pace = r.avgPace || 0; // min/km en movimiento
    if (km < 3 || pace < 2.5 || pace > 15) continue;
    const sec = pace * 60 * km;
    const vdot = vdotFromPerformance(km * 1000, sec);
    if (vdot > 20 && vdot < 90 && (!best || vdot > best.vdot)) {
      best = { vdot, km: round1(km), timeSec: Math.round(sec), date: new Date(r.startedAt).toISOString().slice(0, 10) };
    }
  }
  if (!best) return null;
  const p = trainingPaces(best.vdot);
  return {
    paces: { easyFrom: p.easy.from, easyTo: p.easy.to, marathon: p.marathon, threshold: p.threshold, interval: p.interval },
    vdot: round1(best.vdot),
    basedOn: { km: best.km, timeSec: best.timeSec, date: best.date },
  };
}

/** Valida los ritmos que envía el coach. Lanza Error en español. */
function normalizePaces(body = {}) {
  const out = {};
  for (const k of PACE_KEYS) {
    const v = parsePace(body[k]);
    if (Number.isNaN(v)) throw new Error('Ritmo inválido: usa min:seg por km, entre 2:30 y 20:00 (ej. 5:45)');
    if (v != null) out[k] = v;
  }
  if (out.easyFrom && out.easyTo && out.easyFrom > out.easyTo) [out.easyFrom, out.easyTo] = [out.easyTo, out.easyFrom];
  if (!Object.keys(out).length) throw new Error('Escribe al menos un ritmo');
  out.note = String(body.note || '').trim().slice(0, 200);
  return out;
}

/** Ritmos listos para mostrar: { easy: "5:40–6:10", tempo: "4:50", … }. */
function pacesView(p) {
  if (!p) return null;
  const easy = p.easyFrom && p.easyTo ? `${fmtPace(p.easyFrom)}–${fmtPace(p.easyTo)}` : fmtPace(p.easyFrom || p.easyTo);
  return {
    easyFrom: p.easyFrom ?? null,
    easyTo: p.easyTo ?? null,
    marathon: p.marathon ?? null,
    threshold: p.threshold ?? null,
    interval: p.interval ?? null,
    note: p.note || '',
    updatedAt: p.updatedAt || null,
    labels: {
      easy,
      marathon: fmtPace(p.marathon),
      threshold: fmtPace(p.threshold),
      interval: fmtPace(p.interval),
    },
  };
}

/** Ritmo objetivo de una sesión según su tipo ("5:40–6:10/km") o null. */
function paceForSession(type, p) {
  const v = pacesView(p);
  if (!v) return null;
  const l = v.labels;
  const pick = {
    easy: l.easy, recovery: l.easy, long: l.easy, technique: l.easy,
    tempo: l.threshold, quality: l.threshold,
    intervals: l.interval,
    race: l.marathon,
  }[type];
  return pick ? `${pick}/km` : null;
}

// ───────────── Plantillas ─────────────

const TEMPLATE_FIELDS = ['type', 'distanceKm', 'title', 'description', 'gymRoutine'];

/** Plan del grupo → plantilla: cada sesión con su día relativo al inicio. */
function templateFromPlan(plan, name) {
  const sessions = [...(plan?.sessions || [])].sort((a, b) => (a.date < b.date ? -1 : 1));
  if (!sessions.length) throw new Error('El grupo aún no tiene plan para guardar');
  const start = plan.startDate && plan.startDate <= sessions[0].date ? plan.startDate : sessions[0].date;
  const end = plan.raceDate && plan.raceDate >= sessions[sessions.length - 1].date ? plan.raceDate : sessions[sessions.length - 1].date;
  const clean = String(name || '').trim().slice(0, 60);
  if (clean.length < 3) throw new Error('Ponle un nombre a la plantilla (mín. 3 letras)');
  return {
    name: clean,
    raceName: plan.raceName || '',
    goalKm: plan.goalKm,
    goalLabel: plan.goalLabel,
    days: daysBetween(start, end),
    sessions: sessions.map((s) => {
      const o = { day: daysBetween(start, s.date) };
      for (const k of TEMPLATE_FIELDS) if (s[k] != null && s[k] !== '') o[k] = s[k];
      return o;
    }),
  };
}

/**
 * Plantilla → plan del grupo con la fecha de la carrera (la última sesión
 * cae ese día) o con la fecha de inicio. Devuelve { raceName, goalKm,
 * goalLabel, startDate, raceDate, sessions } o lanza Error.
 */
function planFromTemplate(tpl, { raceDate, startDate, raceName } = {}) {
  const valid = (d) => typeof d === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(d) && !Number.isNaN(Date.parse(d));
  let start;
  if (valid(raceDate)) start = addDays(raceDate, -tpl.days);
  else if (valid(startDate)) start = startDate;
  else throw new Error('Elige la fecha de la carrera o la de inicio');
  const sessions = (tpl.sessions || []).map((s) => {
    const o = { date: addDays(start, s.day) };
    for (const k of TEMPLATE_FIELDS) if (s[k] != null) o[k] = s[k];
    if (!o.type) o.type = 'easy';
    return o;
  });
  return {
    raceName: String(raceName || tpl.raceName || '').slice(0, 80),
    goalKm: tpl.goalKm,
    goalLabel: tpl.goalLabel,
    startDate: start,
    raceDate: addDays(start, tpl.days),
    sessions,
  };
}

function templateView(t) {
  const s = t.sessions || [];
  return {
    _id: t._id,
    name: t.name,
    raceName: t.raceName || '',
    goalKm: t.goalKm ?? null,
    weeks: Math.ceil((t.days + 1) / 7),
    count: s.length,
    totalKm: Math.round(s.reduce((a, x) => a + (x.distanceKm || 0), 0)),
    updatedAt: t.updatedAt || null,
  };
}

// ───────────── Detalle del atleta ─────────────

const SOURCE_LABEL = { app: 'App', gpx: 'GPX', strava: 'Strava', manual: 'Manual' };

/**
 * Sesiones del plan de `from` a `to` (inclusive) con: hecho/no, km, origen
 * (de la bitácora: app, GPX, Strava o manual; "a mano" si se marcó sin
 * entrada), ritmo objetivo y comentarios del día. También los entrenos de la
 * bitácora sin sesión (días libres).
 */
function athleteWindow(plan, comments, paces, { from, to, today, since = null }) {
  const log = (plan?.log || []).filter((e) => e.date >= from && e.date <= to);
  const byDate = new Map();
  for (const c of comments || []) {
    if (!byDate.has(c.date)) byDate.set(c.date, []);
    byDate.get(c.date).push(c);
  }
  const used = new Set();
  const sessions = (plan?.sessions || [])
    .filter((s) => s.date >= from && s.date <= to)
    .sort((a, b) => (a.date < b.date ? -1 : 1))
    .map((s) => {
      const entry = log.find((e) => e.planSessionId && String(e.planSessionId) === String(s._id))
        || (s.done ? log.find((e) => e.date === s.date) : null);
      if (entry) used.add(String(entry._id));
      return {
        _id: s._id,
        date: s.date,
        type: s.type,
        title: s.title || '',
        description: s.description || '',
        distanceKm: s.distanceKm ?? null,
        gymRoutine: s.gymRoutine || null,
        done: !!s.done,
        doneKm: s.doneKm ?? null,
        source: s.done ? (entry ? entry.source : 'mark') : null,
        sourceLabel: s.done ? (entry ? SOURCE_LABEL[entry.source] || entry.source : 'Marcada a mano') : null,
        durationSec: entry?.durationSec ?? null,
        // Antes de empezar a seguir el plan no cuenta como fallada (igual que planCompliance).
        status: s.done ? 'done' : s.date < today ? (since && s.date < since ? 'before' : 'missed') : s.date === today ? 'today' : 'upcoming',
        pace: paceForSession(s.type, paces),
        comments: byDate.get(s.date) || [],
      };
    });
  const sessionDates = new Set(sessions.map((s) => s.date));
  const extra = log
    .filter((e) => !used.has(String(e._id)))
    .map((e) => ({ date: e.date, km: e.km, durationSec: e.durationSec ?? null, source: e.source, sourceLabel: SOURCE_LABEL[e.source] || e.source, name: e.name || '' }));
  // Comentarios en días sin sesión (p. ej. sobre un entreno libre).
  const loose = [...byDate.entries()].filter(([d]) => !sessionDates.has(d)).flatMap(([, list]) => list);
  return { sessions, extra, looseComments: loose };
}

function commentView(c, viewerId) {
  return {
    _id: c._id,
    date: c.date,
    text: c.text,
    fromCoach: !!c.fromCoach,
    author: c.author?.displayName || c.author?.username ? { _id: c.author._id, name: c.author.displayName || c.author.username } : { _id: c.author },
    mine: String(c.author?._id ?? c.author) === String(viewerId),
    createdAt: c.createdAt,
    read: !!c.readAt,
  };
}

/** Valida un comentario. Lanza Error en español. */
function normalizeComment(body = {}) {
  const date = String(body.date || '');
  if (!/^\d{4}-\d{2}-\d{2}$/.test(date) || Number.isNaN(Date.parse(date))) throw new Error('Fecha inválida');
  const text = String(body.text || '').trim().replace(/\s+\n/g, '\n').slice(0, 500);
  if (!text) throw new Error('Escribe el comentario');
  return { date, text };
}

// ───────────── Reporte del grupo ─────────────

function csvCell(v) {
  if (v === null || v === undefined) return '';
  const s = String(v);
  return /[",\r\n;]/.test(s) ? `"${s.replace(/"/g, '""')}"` : s;
}

const RISK_LABEL = { high: 'Alto', moderate: 'Moderado', low: 'Bajo', insufficient: 'Sin datos' };

/** Filas del panel (GET …/athletes) → CSV para Excel (UTF-8 con BOM). */
function groupReportCsv(group, rows, today) {
  const head = ['Atleta', 'Sigue el plan', 'Cumplimiento total %', 'Cumplimiento 14 d %', 'Sesiones hechas', 'Sesiones a la fecha',
    'Km plan semana', 'Km hechos semana', 'Km semana (todas)', 'Km 28 días', 'Ritmo medio', 'Riesgo', 'ACWR', 'Días sin correr',
    'Ritmo suave', 'Ritmo umbral', 'Ritmo series', 'Avisos'];
  const lines = rows.map((r) => {
    const c = r.compliance || {};
    const l = r.load;
    const p = r.paces?.labels || {};
    return [
      r.user.name, r.following ? 'Sí' : 'No', c.adherence, c.adherence14, c.done, c.due,
      c.weekPlannedKm, c.weekDoneKm, l.weekly[l.weekly.length - 1]?.km ?? 0, l.km28,
      l.avgPace ? fmtPace(l.avgPace * 60) : '', RISK_LABEL[l.risk.level] || l.risk.level || '', l.risk.acwr,
      l.daysSinceRun, p.easy, p.threshold, p.interval, (r.alerts || []).map((a) => a.text).join(' · '),
    ];
  });
  const title = [[`Reporte del grupo ${group.name}`], [`Generado ${today}`], []];
  return '﻿' + [...title, head, ...lines].map((row) => row.map(csvCell).join(',')).join('\r\n') + '\r\n';
}

module.exports = {
  PACE_KEYS, fmtPace, parsePace, suggestPaces, normalizePaces, pacesView, paceForSession,
  templateFromPlan, planFromTemplate, templateView,
  athleteWindow, commentView, normalizeComment, groupReportCsv, addDays,
};
