// Dashboard de progreso y detector de riesgo de lesión. Puro: recibe las
// carreras (TrackingSession lean) y devuelve agregados listos para graficar.

const DAY_MS = 86400000;

function runSeconds(r) {
  if (r.endedAt && r.startedAt) {
    const s = (new Date(r.endedAt) - new Date(r.startedAt)) / 1000;
    if (s > 0) return s;
  }
  return (r.avgPace || 0) * 60 * (r.totalDistance || 0);
}

/** Ritmo medio ponderado por distancia (min/km) o null. */
function weightedPace(runs) {
  let km = 0; let sec = 0;
  for (const r of runs) {
    const d = r.totalDistance || 0;
    const s = runSeconds(r);
    // Ritmos absurdos (pausas largas, GPS) no cuentan.
    if (d >= 0.5 && s > 0 && s / 60 / d > 2.5 && s / 60 / d < 20) { km += d; sec += s; }
  }
  return km > 0 ? Math.round((sec / 60 / km) * 100) / 100 : null;
}

const sumKm = (runs) => Math.round(runs.reduce((a, r) => a + (r.totalDistance || 0), 0) * 100) / 100;

function localDate(d, tz) {
  return new Date(new Date(d).getTime() + tz * 60000); // usar getUTC* sobre esto
}

/**
 * Riesgo de lesión: sube > 30 % la carga de los últimos 7 días frente a la
 * media semanal de las 4 semanas previas Y además el ritmo es más lento
 * (fatiga) → alto. Solo uno de los dos (o ACWR > 1.5) → moderado.
 */
function assessInjuryRisk(runs, now = new Date()) {
  const t = now.getTime();
  const inWin = (r, fromDays, toDays) => {
    const age = (t - new Date(r.startedAt).getTime()) / DAY_MS;
    return age >= fromDays && age < toDays;
  };
  const acute = runs.filter((r) => inWin(r, 0, 7));
  const base = runs.filter((r) => inWin(r, 7, 35));
  const last28 = runs.filter((r) => inWin(r, 0, 28));
  const acuteKm = sumKm(acute);
  const baseWeekly = sumKm(base) / 4;
  const chronicWeekly = sumKm(last28) / 4;
  const acwr = chronicWeekly > 0 ? Math.round((acuteKm / chronicWeekly) * 100) / 100 : null;
  const jump = baseWeekly > 0 ? (acuteKm - baseWeekly) / baseWeekly : null;
  const paceNow = weightedPace(acute);
  const paceBase = weightedPace(base);
  const slower = paceNow != null && paceBase != null && paceNow > paceBase * 1.03;

  const out = {
    level: 'low',
    acuteKm,
    baseWeeklyKm: Math.round(baseWeekly * 100) / 100,
    loadChangePct: jump == null ? null : Math.round(jump * 100),
    acwr,
    paceNow,
    paceBase,
    slowerPace: slower,
    message: '',
    tips: [],
  };

  if (baseWeekly < 3) {
    out.level = 'unknown';
    out.message = 'Aún no hay suficiente historial (4 semanas) para estimar tu riesgo. ¡Sigue grabando tus carreras!';
    return out;
  }
  const bigJump = jump > 0.3;
  if (bigJump && slower) {
    out.level = 'high';
    out.message = `⚠️ Subiste tu carga ${out.loadChangePct} % esta semana y tu ritmo empeoró: señal de fatiga. Riesgo de lesión ALTO.`;
    out.tips = ['Haz 2–3 días suaves o descansa.', 'Duerme 8 h y revisa molestias (rodilla, tibia, Aquiles).', 'La próxima semana no subas más de 10 %.'];
  } else if (bigJump || (acwr != null && acwr > 1.5)) {
    out.level = 'moderate';
    out.message = bigJump
      ? `Subiste tu carga ${out.loadChangePct} % frente a tu media. Ojo: la regla segura es +10 % por semana.`
      : `Tu carga aguda/crónica (ACWR ${acwr}) está sobre 1.5: estás en zona de riesgo.`;
    out.tips = ['Mantén los rodajes realmente suaves.', 'Evita meter series y fondo largo en días seguidos.'];
  } else {
    out.message = acwr != null && acwr < 0.8
      ? 'Carga baja: estás perdiendo forma poco a poco. Puedes subir hasta +10 %.'
      : 'Carga equilibrada. ¡Buen trabajo! 💪';
  }
  return out;
}

/** Pendiente (min/km por semana) de una regresión lineal simple. */
function slope(points) {
  const n = points.length;
  if (n < 3) return null;
  const mx = points.reduce((a, p) => a + p.x, 0) / n;
  const my = points.reduce((a, p) => a + p.y, 0) / n;
  let num = 0; let den = 0;
  for (const p of points) { num += (p.x - mx) * (p.y - my); den += (p.x - mx) ** 2; }
  return den > 0 ? num / den : null;
}

/**
 * Agregados del dashboard. `tzOffsetMin` = desfase local (Lima = -300) para
 * agrupar por semana/hora local.
 */
function buildRunStats(runs, { now = new Date(), weeks = 12, tzOffsetMin = 0 } = {}) {
  const valid = runs.filter((r) => r.startedAt && (r.totalDistance || 0) > 0.05);
  const nowLocal = localDate(now, tzOffsetMin);
  const dow = (nowLocal.getUTCDay() + 6) % 7;
  const thisMonday = Date.UTC(nowLocal.getUTCFullYear(), nowLocal.getUTCMonth(), nowLocal.getUTCDate() - dow);

  const weekly = [];
  for (let w = weeks - 1; w >= 0; w--) {
    const startMs = thisMonday - w * 7 * DAY_MS;
    const inWeek = valid.filter((r) => {
      const l = localDate(r.startedAt, tzOffsetMin).getTime();
      return l >= startMs && l < startMs + 7 * DAY_MS;
    });
    weekly.push({
      weekStart: new Date(startMs).toISOString().slice(0, 10),
      km: sumKm(inWeek),
      runs: inWeek.length,
      avgPace: weightedPace(inWeek),
    });
  }

  const pacePts = weekly
    .map((w, i) => ({ x: i, y: w.avgPace }))
    .filter((p) => p.y != null);
  const s = slope(pacePts);
  const paceTrend = {
    minPerKmPerWeek: s == null ? null : Math.round(s * 1000) / 1000,
    // Bajar el ritmo (min/km) = mejorar.
    direction: s == null ? 'unknown' : s < -0.02 ? 'improving' : s > 0.02 ? 'worsening' : 'stable',
  };

  const byMonth = Array.from({ length: 12 }, () => ({ km: 0, runs: 0 }));
  const byHour = Array.from({ length: 24 }, () => 0);
  const byWeekday = Array.from({ length: 7 }, () => 0);
  for (const r of valid) {
    const l = localDate(r.startedAt, tzOffsetMin);
    byMonth[l.getUTCMonth()].km += r.totalDistance;
    byMonth[l.getUTCMonth()].runs++;
    byHour[l.getUTCHours()]++;
    byWeekday[(l.getUTCDay() + 6) % 7]++;
  }
  for (const m of byMonth) m.km = Math.round(m.km * 10) / 10;

  const favHour = byHour.indexOf(Math.max(...byHour));
  const risk = assessInjuryRisk(valid, now);

  return {
    totals: {
      runs: valid.length,
      km: sumKm(valid),
      hours: Math.round(valid.reduce((a, r) => a + runSeconds(r), 0) / 360) / 10,
      avgPace: weightedPace(valid),
    },
    weekly,
    paceTrend,
    acwr: risk.acwr,
    byMonth,
    byHour,
    byWeekday,
    favoriteHour: valid.length ? favHour : null,
    injuryRisk: risk,
  };
}

module.exports = { buildRunStats, assessInjuryRisk, weightedPace, runSeconds };
