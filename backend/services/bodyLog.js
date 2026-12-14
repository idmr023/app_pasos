const BodyEntry = require('../models/BodyEntry');
const BodyProfile = require('../models/BodyProfile');
const User = require('../models/User');
const { bodySummary, trendSeries, addDays } = require('../utils/bodyStats');
const { localDateStr } = require('./planGenerator');

// Lectura del peso y medidas de un usuario (Sprint 8). La usan /api/body y el
// detalle del atleta en el panel del coach. Ver docs/BODY.md.

const ENTRY_FIELDS = 'date weightKg bodyFatPct waistCm hipCm chestCm armCm thighCm note';

function profileView(profile, heightCm) {
  return {
    heightCm: heightCm > 0 ? heightCm : null,
    goalWeightKg: profile?.goalWeightKg ?? null,
    goalDate: profile?.goalDate ?? null,
    shareWithCoach: profile?.shareWithCoach === true,
  };
}

/**
 * Perfil + registros de los últimos `days` días (con tendencia) + resumen.
 * La tendencia se calcula con 60 días extra para que arranque asentada.
 */
async function loadBody(userId, { tz = -300, days = 180, now = new Date() } = {}) {
  const today = localDateStr(now, tz);
  const from = addDays(today, -days);
  const warm = addDays(from, -60);
  const [user, profile, docs] = await Promise.all([
    User.findById(userId).select('height').lean(),
    BodyProfile.findOne({ user: userId }).lean(),
    BodyEntry.find({ user: userId, date: { $gte: warm } }).select(ENTRY_FIELDS).sort({ date: 1 }).lean(),
  ]);
  const heightCm = user?.height || 0;
  const entries = docs.map(({ _id, ...e }) => e);
  const trendBy = new Map(trendSeries(entries).map((p) => [p.date, p.trend]));
  const summary = bodySummary(entries, { ...profile, heightCm }, today);
  return {
    today,
    from,
    profile: profileView(profile, heightCm),
    summary,
    entries: entries.filter((e) => e.date >= from).map((e) => ({ ...e, trend: trendBy.get(e.date) ?? null })),
  };
}

/** Para el coach: null si el atleta no lo compartió. Sin notas personales. */
async function bodyForCoach(userId, opts = {}) {
  const profile = await BodyProfile.findOne({ user: userId }).select('shareWithCoach').lean();
  if (profile?.shareWithCoach !== true) return null;
  const view = await loadBody(userId, { days: 90, ...opts });
  return {
    profile: { heightCm: view.profile.heightCm, goalWeightKg: view.profile.goalWeightKg, goalDate: view.profile.goalDate },
    summary: view.summary,
    entries: view.entries.map(({ note, ...e }) => e),
  };
}

module.exports = { loadBody, bodyForCoach, profileView };
