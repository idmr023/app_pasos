// Dashboard del club (fase 3, docs/PANEL.md). Puro: recibe los miembros y
// sus carreras completadas y devuelve agregados listos para graficar:
// km por semana, periodo actual vs anterior, tabla por miembro, distancias
// típicas, a qué hora/día corre el club y quién dejó de correr.

const { weightedPace } = require('./runStats');

const DAY_MS = 86400000;
const PERIOD_DAYS = 28;

/** Franjas horarias (hora local) del mapa de calor. */
const HOUR_BUCKETS = [
  { from: 0, to: 5, label: '0–5' },
  { from: 5, to: 7, label: '5–7' },
  { from: 7, to: 9, label: '7–9' },
  { from: 9, to: 12, label: '9–12' },
  { from: 12, to: 17, label: '12–17' },
  { from: 17, to: 20, label: '17–20' },
  { from: 20, to: 24, label: '20–24' },
];

const DISTANCE_BUCKETS = [
  { max: 5, label: '< 5 km' },
  { max: 10, label: '5–10 km' },
  { max: 21, label: '10–21 km' },
  { max: Infinity, label: '21 km +' },
];

const round = (n, d = 2) => Math.round(n * 10 ** d) / 10 ** d;
const km = (runs) => round(runs.reduce((a, r) => a + (r.totalDistance || 0), 0));

/** Lunes 00:00 local (como instante UTC) de la semana de `d`. */
function weekStart(d, tz) {
  const l = new Date(new Date(d).getTime() + tz * 60000);
  const dow = (l.getUTCDay() + 6) % 7;
  return Date.UTC(l.getUTCFullYear(), l.getUTCMonth(), l.getUTCDate() - dow) - tz * 60000;
}

function periodSummary(runs) {
  return {
    km: km(runs),
    runs: runs.length,
    activeRunners: new Set(runs.map((r) => String(r.runner))).size,
    avgPace: weightedPace(runs),
  };
}

function trendOf(last, prev) {
  if (prev <= 0) return last > 0 ? 'new' : 'flat';
  const ch = (last - prev) / prev;
  return ch > 0.15 ? 'up' : ch < -0.15 ? 'down' : 'flat';
}

/**
 * `members` = [{ _id, displayName, username, avatar }]; `runs` = carreras
 * completadas ({ runner, startedAt, endedAt, totalDistance, avgPace }) de al
 * menos `weeks` semanas + 28 días atrás.
 */
function clubDashboard({ members, runs, weeks = 12, tzOffsetMin = -300, now = new Date(), inactiveDays = 21 }) {
  const tz = tzOffsetMin;
  const t = now.getTime();
  const ids = new Set(members.map((m) => String(m._id)));
  const mine = runs.filter((r) => ids.has(String(r.runner)) && (r.totalDistance || 0) > 0);

  // Semanas (lunes a domingo, hora local), la actual al final.
  const thisWeek = weekStart(now, tz);
  const firstWeek = thisWeek - (weeks - 1) * 7 * DAY_MS;
  const weekly = Array.from({ length: weeks }, (_, i) => ({ start: firstWeek + i * 7 * DAY_MS, runs: [] }));
  for (const r of mine) {
    const ws = weekStart(r.startedAt, tz);
    const i = Math.round((ws - firstWeek) / (7 * DAY_MS));
    if (i >= 0 && i < weeks) weekly[i].runs.push(r);
  }

  // Periodo actual (28 días) vs anterior.
  const cur = mine.filter((r) => t - new Date(r.startedAt) < PERIOD_DAYS * DAY_MS);
  const prev = mine.filter((r) => {
    const age = t - new Date(r.startedAt);
    return age >= PERIOD_DAYS * DAY_MS && age < 2 * PERIOD_DAYS * DAY_MS;
  });

  const inWindow = mine.filter((r) => new Date(r.startedAt) >= firstWeek);

  // Por miembro.
  const byMember = new Map(members.map((m) => [String(m._id), []]));
  for (const r of mine) byMember.get(String(r.runner)).push(r);
  const memberRows = members.map((m) => {
    const rs = byMember.get(String(m._id));
    const win = rs.filter((r) => new Date(r.startedAt) >= firstWeek);
    const last = rs.reduce((a, r) => (!a || new Date(r.startedAt) > a ? new Date(r.startedAt) : a), null);
    const curKm = km(rs.filter((r) => cur.includes(r)));
    const prevKm = km(rs.filter((r) => prev.includes(r)));
    return {
      user: { _id: m._id, name: m.displayName || m.username, avatar: m.avatar },
      km: km(win),
      runs: win.length,
      weeksActive: new Set(win.map((r) => weekStart(r.startedAt, tz))).size,
      avgPace: weightedPace(win),
      longestKm: win.length ? round(Math.max(...win.map((r) => r.totalDistance || 0))) : 0,
      lastRunAt: last,
      periodKm: curKm,
      prevPeriodKm: prevKm,
      trend: trendOf(curKm, prevKm),
    };
  }).sort((a, b) => b.km - a.km || a.user.name.localeCompare(b.user.name));

  // ¿Cuándo corre el club? (día × franja horaria, hora local).
  const heatmap = Array.from({ length: 7 }, () => HOUR_BUCKETS.map(() => 0));
  for (const r of inWindow) {
    const l = new Date(new Date(r.startedAt).getTime() + tz * 60000);
    const h = l.getUTCHours();
    const b = HOUR_BUCKETS.findIndex((x) => h >= x.from && h < x.to);
    heatmap[(l.getUTCDay() + 6) % 7][b]++;
  }

  const distances = DISTANCE_BUCKETS.map((b) => ({ label: b.label, runs: 0 }));
  for (const r of inWindow) distances[DISTANCE_BUCKETS.findIndex((b) => (r.totalDistance || 0) < b.max)].runs++;

  const inactive = memberRows
    .filter((m) => !m.lastRunAt || t - m.lastRunAt > inactiveDays * DAY_MS)
    .map((m) => ({ user: m.user, lastRunAt: m.lastRunAt }))
    .sort((a, b) => (a.lastRunAt ? a.lastRunAt.getTime() : 0) - (b.lastRunAt ? b.lastRunAt.getTime() : 0));

  return {
    weeks,
    weekly: weekly.map((w) => ({
      weekStart: new Date(w.start).toISOString(),
      km: km(w.runs),
      runs: w.runs.length,
      runners: new Set(w.runs.map((r) => String(r.runner))).size,
    })),
    period: { days: PERIOD_DAYS, current: periodSummary(cur), previous: periodSummary(prev) },
    totals: { ...periodSummary(inWindow), members: members.length },
    members: memberRows,
    heatmap: { hours: HOUR_BUCKETS.map((b) => b.label), days: ['Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb', 'Dom'], counts: heatmap },
    distances,
    inactive,
    inactiveDays,
  };
}

module.exports = { clubDashboard, weekStart, HOUR_BUCKETS, DISTANCE_BUCKETS };
