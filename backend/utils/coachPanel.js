// Panel del coach (fase 4): carga y cumplimiento por atleta de un grupo de
// entrenamiento. Funciones puras; la ruta (routes/clubGroups.js) carga las
// carreras y los planes. Ver docs/PANEL.md.

const { assessInjuryRisk, weightedPace } = require('./runStats');
const { weekStart } = require('./clubDashboard');

const DAY_MS = 86400000;
const round1 = (n) => Math.round(n * 10) / 10;

function localDateStr(d, tz) {
  return new Date(new Date(d).getTime() + tz * 60000).toISOString().slice(0, 10);
}

/**
 * Carga de un atleta: km de las últimas `weeks` semanas (lunes local, la
 * actual primero al final), riesgo de lesión (ACWR) y última carrera.
 */
function athleteLoad(runs, { now = new Date(), tzOffsetMin = -300, weeks = 6 } = {}) {
  const thisWeek = weekStart(now, tzOffsetMin);
  const weekly = Array.from({ length: weeks }, (_, i) => ({
    weekStart: localDateStr(thisWeek - (weeks - 1 - i) * 7 * DAY_MS, tzOffsetMin),
    km: 0,
    runs: 0,
  }));
  let last = null;
  for (const r of runs) {
    const t = new Date(r.startedAt).getTime();
    if (!last || t > last) last = t;
    const idx = weeks - 1 - Math.round((thisWeek - weekStart(r.startedAt, tzOffsetMin)) / (7 * DAY_MS));
    if (idx < 0 || idx >= weeks) continue;
    weekly[idx].km = round1(weekly[idx].km + (r.totalDistance || 0));
    weekly[idx].runs += 1;
  }
  const risk = assessInjuryRisk(runs, now);
  const recent = runs.filter((r) => now - new Date(r.startedAt) < 28 * DAY_MS);
  return {
    weekly,
    km28: round1(recent.reduce((a, r) => a + (r.totalDistance || 0), 0)),
    avgPace: weightedPace(recent),
    risk: { level: risk.level, acwr: risk.acwr, acuteKm: risk.acuteKm, baseWeeklyKm: risk.baseWeeklyKm, loadChangePct: risk.loadChangePct },
    lastRunAt: last ? new Date(last).toISOString() : null,
    daysSinceRun: last ? Math.floor((now - last) / DAY_MS) : null,
  };
}

/**
 * Cumplimiento del plan a `today` ('YYYY-MM-DD'): global, de los últimos 14
 * días y de la semana en curso (km planificados vs hechos), más las sesiones
 * seguidas sin hacer al final y la próxima. `since` ('YYYY-MM-DD', el día en
 * que empezó a seguir el plan): lo anterior sin hacer no cuenta como fallado.
 */
function planCompliance(plan, today, { since = null } = {}) {
  if (!plan) return null;
  const sessions = [...(plan.sessions || [])].sort((a, b) => (a.date < b.date ? -1 : 1));
  // Hoy aún puede hacerla; antes de empezar el plan solo cuenta lo que hizo.
  const past = sessions.filter((s) => s.date < today && (!since || s.date >= since || s.done));
  const from14 = new Date(Date.parse(`${today}T00:00:00Z`) - 14 * DAY_MS).toISOString().slice(0, 10);
  const last14 = past.filter((s) => s.date >= from14);
  const pct = (list) => (list.length ? Math.round((list.filter((s) => s.done).length / list.length) * 100) : null);
  const d = new Date(`${today}T00:00:00Z`);
  const monday = new Date(d.getTime() - ((d.getUTCDay() + 6) % 7) * DAY_MS).toISOString().slice(0, 10);
  const sunday = new Date(Date.parse(`${monday}T00:00:00Z`) + 6 * DAY_MS).toISOString().slice(0, 10);
  const week = sessions.filter((s) => s.date >= monday && s.date <= sunday);
  let missedStreak = 0;
  for (let i = past.length - 1; i >= 0 && !past[i].done; i--) missedStreak++;
  return {
    total: sessions.length,
    due: past.length,
    done: past.filter((s) => s.done).length,
    adherence: pct(past),
    adherence14: pct(last14),
    weekPlannedKm: round1(week.reduce((a, s) => a + (s.distanceKm || 0), 0)),
    weekDoneKm: round1(week.filter((s) => s.done).reduce((a, s) => a + (s.doneKm || s.distanceKm || 0), 0)),
    missedStreak,
    next: sessions.find((s) => s.date >= today && !s.done) || null,
    lastMissed: past.filter((s) => !s.done).pop() || null,
  };
}

/**
 * Avisos para el coach, del más urgente al menos. `following` = sigue el
 * plan del grupo.
 */
function athleteAlerts(load, compliance, { following = true } = {}) {
  const out = [];
  if (load.risk.level === 'high') out.push({ level: 'high', text: 'Riesgo de lesión alto: subió la carga y bajó el ritmo' });
  else if (load.risk.level === 'moderate') out.push({ level: 'moderate', text: `Carga en zona de riesgo${load.risk.acwr != null ? ` (ACWR ${load.risk.acwr})` : ''}` });
  if (load.daysSinceRun == null) out.push({ level: 'moderate', text: 'Aún no registra carreras' });
  else if (load.daysSinceRun >= 10) out.push({ level: 'moderate', text: `${load.daysSinceRun} días sin correr` });
  if (!following) out.push({ level: 'info', text: 'No sigue el plan del grupo' });
  else if (compliance) {
    if (compliance.missedStreak >= 3) out.push({ level: 'moderate', text: `${compliance.missedStreak} sesiones seguidas sin hacer` });
    if (compliance.adherence14 != null && compliance.adherence14 < 60) out.push({ level: 'moderate', text: `Cumplimiento ${compliance.adherence14} % en 14 días` });
  }
  return out;
}

/**
 * Sesiones nuevas del plan del grupo para quien ya lo sigue: conserva lo
 * hecho (done, doneKm, sessionCode) en las fechas que siguen existiendo y
 * no toca el pasado que ya marcó aunque el coach lo haya cambiado.
 */
function mergeGroupPlan(oldSessions, newSessions, today) {
  const old = new Map((oldSessions || []).map((s) => [s.date, s]));
  const out = [];
  const seen = new Set();
  for (const s of newSessions) {
    const prev = old.get(s.date);
    seen.add(s.date);
    if (prev?.done && s.date < today) { out.push(prev); continue; } // el pasado hecho no se reescribe
    if (prev?.custom && s.date >= today) { out.push({ ...prev, week: s.week }); continue; } // ajuste del coach para este atleta: se queda
    out.push({ ...s, done: !!prev?.done, ...(prev?.done ? { doneKm: prev.doneKm, sessionCode: prev.sessionCode } : {}) });
  }
  // Sesiones pasadas ya hechas que el coach quitó: se quedan (son historial).
  for (const s of oldSessions || []) if (!seen.has(s.date) && s.done && s.date < today) out.push(s);
  return out.sort((a, b) => (a.date < b.date ? -1 : 1));
}

/** Resumen del grupo para la cabecera del panel. */
function groupSummary(rows) {
  const following = rows.filter((r) => r.following);
  const adh = following.map((r) => r.compliance?.adherence14).filter((v) => v != null);
  return {
    athletes: rows.length,
    following: following.length,
    avgAdherence14: adh.length ? Math.round(adh.reduce((a, b) => a + b, 0) / adh.length) : null,
    weekKm: round1(rows.reduce((a, r) => a + (r.load.weekly[r.load.weekly.length - 1]?.km || 0), 0)),
    atRisk: rows.filter((r) => r.load.risk.level === 'high' || r.load.risk.level === 'moderate').length,
    withAlerts: rows.filter((r) => r.alerts.some((a) => a.level !== 'info')).length,
  };
}

module.exports = { athleteLoad, planCompliance, athleteAlerts, mergeGroupPlan, groupSummary, localDateStr };
