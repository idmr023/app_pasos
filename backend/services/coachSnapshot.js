// Junta los datos automáticos de una semana para el coach semanal: lo que
// el corredor le pasaría el domingo desde la app (Entrenamiento, sesiones,
// Mi progreso, km vs plan, zapatillas, plan de la semana siguiente).
// Si falta algo, queda en null: el coach trabaja con lo que haya.

const TrainingSession = require('../models/TrainingSession');
const TrainingProfile = require('../models/TrainingProfile');
const TrackingSession = require('../models/TrackingSession');
const TrainingPlan = require('../models/TrainingPlan');
const Shoe = require('../models/Shoe');
const analysis = require('./trainingAnalysisService');
const { buildRunStats } = require('../utils/runStats');
const { localDateStr } = require('./planGenerator');
const { mondayOf, addDays } = require('./weeklyCoach');

const DAY_MS = 86400000;
const r1 = (n) => Math.round(n * 10) / 10;

/** Inicio (UTC) del día local `dateStr`. */
function localStart(dateStr, tz) {
  return new Date(Date.parse(`${dateStr}T00:00:00Z`) - tz * 60000);
}

/** Lunes de la semana que se revisa: el domingo (o antes) es la semana en curso. */
function defaultWeekStart(now, tz) {
  return mondayOf(localDateStr(now, tz));
}

/**
 * Tipo de una sesión con la FC suave personal: la app usa % de FC máx, pero
 * si el corredor dice que su suave es hasta 155 ppm, un rodaje a 152 es suave.
 */
function personalType(type, s, runner) {
  if (!runner?.easyHrMax || !s.averageHeartRate) return type;
  if (type === 'tempo' && s.averageHeartRate <= runner.easyHrMax && !(s.rpe >= 7) && s.sessionType === 'auto') return 'easy';
  return type;
}

function sessionRow(s, a, runner, tz) {
  const km = (s.distance || 0) / 1000;
  return {
    date: localDateStr(new Date(s.startDate), tz),
    title: s.title,
    sport: s.sport,
    type: personalType(a.type, s, runner),
    km: r1(km),
    paceMinKm: km > 0 && s.movingTime ? Math.round((s.movingTime / 60 / km) * 100) / 100 : null,
    avgHr: s.averageHeartRate || null,
    rpe: s.rpe ?? null,
    feeling: s.feeling ?? null,
    elevation: Math.round(s.elevationGain || 0),
  };
}

/**
 * @returns snapshot { weekStart, weekEnd, nextWeekStart, training, weekSessions,
 *   appRuns, kmDone, kmTraining, kmApp, kmPlanned, injuryRisk, shoes, nextWeekPlan,
 *   weekPlan, plan, goal }
 */
async function buildSnapshot(userId, { weekStart, tz = -300, runner = null, now = new Date() } = {}) {
  const ws = weekStart || defaultWeekStart(now, tz);
  const weekEnd = addDays(ws, 6);
  const nextWeekStart = addDays(ws, 7);
  const from = localStart(ws, tz);
  const to = localStart(nextWeekStart, tz);
  // Para semanas pasadas, la carga se calcula al cierre de esa semana.
  const asOf = new Date(Math.min(now.getTime(), to.getTime() - 1));

  const [sessions, tProfile, appRuns, plan, shoes] = await Promise.all([
    TrainingSession.find({ user: userId, startDate: { $gte: new Date(asOf.getTime() - 180 * DAY_MS), $lte: asOf } }).select('-laps').lean(),
    TrainingProfile.findOne({ user: userId }).lean(),
    TrackingSession.find({ runner: userId, status: 'completed', deletedAt: null, sport: { $ne: 'ride' }, startedAt: { $gte: new Date(asOf.getTime() - 400 * DAY_MS), $lte: asOf } })
      .select('code title startedAt endedAt totalDistance avgPace').lean(),
    TrainingPlan.findOne({ user: userId, active: true }).lean(),
    Shoe.find({ user: userId, retired: { $ne: true } }).lean(),
  ]);

  // 1. Entrenamiento (Strava/manual)
  let training = null;
  let weekSessions = [];
  if (sessions.length) {
    const profile = tProfile || (runner?.hrMax ? { maxHR: runner.hrMax } : null);
    const summary = analysis.buildTrainingSummary(sessions, profile, asOf);
    const load = summary.load || {};
    const fit = summary.fitness;
    training = {
      acwr: load.acwr ?? null,
      tsb: load.tsb ?? null,
      ctl: load.ctl ?? null,
      atl: load.atl ?? null,
      status: load.status || null,
      form: load.form || null,
      vdot: fit?.vdot ?? null,
      predictions: fit ? fit.predictions.map((p) => ({ label: p.label, timeSec: p.timeSec })) : [],
      recommendation: summary.recommendation
        ? { mode: summary.recommendation.mode, targetKm: summary.recommendation.targetKm, reasons: summary.recommendation.reasons }
        : null,
    };
    const hr = analysis.heartRateContext(profile, sessions);
    weekSessions = sessions
      .filter((s) => new Date(s.startDate) >= from && new Date(s.startDate) < to)
      .sort((a, b) => new Date(a.startDate) - new Date(b.startDate))
      .map((s) => sessionRow(s, analysis.analyzeSession(s, hr), runner, tz));
  }

  // 2. Mi progreso (solo lo grabado con la app)
  const stats = buildRunStats(appRuns, { now: asOf, tzOffsetMin: tz });
  const appWeek = appRuns.filter((r) => new Date(r.startedAt) >= from && new Date(r.startedAt) < to);
  const kmApp = r1(appWeek.reduce((a, r) => a + (r.totalDistance || 0), 0));
  const kmTraining = r1(weekSessions.filter((s) => ['run', 'trail'].includes(s.sport)).reduce((a, s) => a + s.km, 0));
  // Si hay diferencia, vale más Entrenamiento.
  const kmDone = weekSessions.length ? kmTraining : kmApp;

  // 3. Plan: lo de esta semana y lo de la siguiente
  const inRange = (s, a, b) => s.date >= a && s.date <= b;
  const weekPlan = plan ? plan.sessions.filter((s) => inRange(s, ws, weekEnd)) : [];
  const nextWeekPlan = plan
    ? plan.sessions.filter((s) => inRange(s, nextWeekStart, addDays(nextWeekStart, 6)))
      .map((s) => ({ date: s.date, type: s.type, distanceKm: s.distanceKm, title: s.title }))
    : [];
  const kmPlanned = plan ? r1(weekPlan.reduce((a, s) => a + (s.distanceKm || 0), 0)) : null;

  const goalDate = runner?.goal?.raceDate || plan?.raceDate || null;
  const weeksToRace = goalDate ? Math.max(0, Math.ceil((Date.parse(goalDate) - Date.parse(ws)) / (7 * DAY_MS))) : null;

  return {
    weekStart: ws,
    weekEnd,
    nextWeekStart,
    training,
    weekSessions,
    appRuns: appWeek.map((r) => ({ date: localDateStr(new Date(r.startedAt), tz), km: r1(r.totalDistance || 0), code: r.code })),
    kmDone,
    kmTraining: weekSessions.length ? kmTraining : null,
    kmApp,
    kmPlanned,
    injuryRisk: stats.injuryRisk ? { level: stats.injuryRisk.level, message: stats.injuryRisk.message || '' } : null,
    shoes: shoes.map((s) => ({ name: s.name, km: r1(s.km || 0), warnKm: s.warnKm || 600, limitKm: s.limitKm || 800 })),
    nextWeekPlan,
    plan: plan ? { source: plan.source || 'generated', raceName: plan.raceName, raceDate: plan.raceDate } : null,
    goal: { raceDate: goalDate, weeksToRace, raceName: runner?.goal?.raceName || plan?.raceName || null },
  };
}

module.exports = { buildSnapshot, defaultWeekStart, personalType };
