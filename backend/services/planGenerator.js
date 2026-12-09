// Generador determinista de planes de entrenamiento (sin IA): carrera objetivo
// + fecha + días por semana → sesiones día a día. Las fechas son 'YYYY-MM-DD'
// en la hora LOCAL del corredor (la app manda su desfase), así "hoy toca"
// no depende de la zona horaria del servidor. Ver docs/RUN_FEATURES.md.

const DAY_MS = 86400000;

const GOALS = {
  5: { label: '5K', peakKm: 22, longPeak: 8, taperWeeks: 1 },
  10: { label: '10K', peakKm: 32, longPeak: 13, taperWeeks: 1 },
  21.1: { label: 'Media maratón', peakKm: 45, longPeak: 19, taperWeeks: 2 },
  42.2: { label: 'Maratón', peakKm: 62, longPeak: 32, taperWeeks: 3 },
};

const MIN_WEEKS = 2;
const MAX_WEEKS = 24;

// Días de la semana con sesión (0 = lunes … 6 = domingo). El largo va el
// domingo y la calidad el jueves.
const DAY_PATTERNS = {
  3: [1, 3, 6],
  4: [1, 3, 5, 6],
  5: [0, 1, 3, 5, 6],
  6: [0, 1, 2, 3, 5, 6],
};

const LONG_DAY = 6;
const QUALITY_DAY = 3;

function parseDate(str) {
  const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(String(str || ''));
  if (!m) return null;
  const d = new Date(Date.UTC(+m[1], +m[2] - 1, +m[3]));
  // Rechaza fechas que se desbordan (2026-13-40 → 2027-02-09).
  return Number.isNaN(d.getTime()) || d.toISOString().slice(0, 10) !== m[0] ? null : d;
}

function fmtDate(d) {
  return d.toISOString().slice(0, 10);
}

function addDays(d, n) {
  return new Date(d.getTime() + n * DAY_MS);
}

/** Lunes de la semana de `d` (UTC). */
function mondayOf(d) {
  const dow = (d.getUTCDay() + 6) % 7; // 0 = lunes
  return addDays(d, -dow);
}

/** Fecha local 'YYYY-MM-DD' para un instante y desfase (min, como Date#getTimezoneOffset con signo invertido: Lima = -300). */
function localDateStr(date, tzOffsetMin = 0) {
  return fmtDate(new Date(new Date(date).getTime() + tzOffsetMin * 60000));
}

function normalizeGoal(km) {
  const n = Number(km);
  const keys = Object.keys(GOALS).map(Number);
  return keys.reduce((best, k) => (Math.abs(k - n) < Math.abs(best - n) ? k : best), keys[0]);
}

const r1 = (n) => Math.round(n * 2) / 2; // a medio km

function qualitySession(weekIdx, km, phase) {
  if (phase === 'taper') {
    return { type: 'tempo', title: 'Tempo corto', description: `${km} km: 10 min suave + ${Math.max(2, Math.round(km / 3))} km a ritmo de carrera + suave. Piernas frescas.` };
  }
  if (weekIdx % 2 === 0) {
    const reps = Math.min(10, Math.max(4, Math.round(km * 1.2)));
    return { type: 'intervals', title: 'Intervalos', description: `${km} km en total: calienta 15 min, ${reps}×400 m rápidos (RPE 8/10) con 90 s trotando, enfría 10 min.` };
  }
  const tempoKm = Math.max(2, Math.round(km * 0.5));
  return { type: 'tempo', title: 'Tempo', description: `${km} km: calienta, ${tempoKm} km a ritmo "cómodamente duro" (puedes decir frases cortas), enfría.` };
}

/**
 * Genera el plan. Lanza Error con mensaje para el usuario si los datos no
 * sirven. Devuelve { goalKm, goalLabel, startDate, raceDate, daysPerWeek, weeks, sessions }.
 */
/**
 * Días de carrera a partir de la semana tipo del perfil (7 días, lunes
 * primero): { runDays, longDay, qualityDay } o null si no sirve.
 */
function patternFromTemplate(template) {
  if (!Array.isArray(template) || template.length !== 7) return null;
  const runKinds = new Set(['easy', 'quality', 'long', 'technique']);
  const runDays = template.map((d, i) => (d && runKinds.has(d.kind) ? i : -1)).filter((i) => i >= 0);
  if (runDays.length < 2) return null;
  const longDay = template.findIndex((d) => d && d.kind === 'long');
  const qualityDay = template.findIndex((d) => d && d.kind === 'quality');
  return { runDays, longDay: longDay >= 0 ? longDay : runDays[runDays.length - 1], qualityDay };
}

function generatePlan({ goalKm, raceDate, startDate, daysPerWeek = 4, currentWeeklyKm = 0, pattern: custom = null }) {
  const goal = normalizeGoal(goalKm);
  const cfg = GOALS[goal];
  const race = parseDate(raceDate);
  let start = parseDate(startDate);
  if (!race || !start) throw new Error('Fechas inválidas');
  const days = custom ? custom.runDays.length : Math.max(3, Math.min(6, Math.round(Number(daysPerWeek) || 4)));

  const totalDays = Math.round((race - start) / DAY_MS);
  if (totalDays < 7 * MIN_WEEKS - 1) throw new Error(`La carrera debe ser en al menos ${MIN_WEEKS} semanas`);
  // Planes muy largos: empieza MAX_WEEKS antes de la carrera.
  if (totalDays > MAX_WEEKS * 7) start = addDays(mondayOf(race), -(MAX_WEEKS - 1) * 7);

  const firstMonday = mondayOf(start);
  const raceMonday = mondayOf(race);
  const nWeeks = Math.round((raceMonday - firstMonday) / (7 * DAY_MS)) + 1;
  const taper = nWeeks >= 6 ? cfg.taperWeeks : 1;
  const buildWeeks = Math.max(1, nWeeks - taper);

  const startVol = Math.min(cfg.peakKm * 0.9, Math.max(Number(currentWeeklyKm) || 0, cfg.peakKm * 0.45));
  // Semana tipo del corredor si la tiene; si no, la estándar (fondo domingo, calidad jueves).
  const pattern = custom ? custom.runDays : DAY_PATTERNS[days];
  const LONG = custom ? custom.longDay : LONG_DAY;
  const QUALITY = custom ? custom.qualityDay : QUALITY_DAY;
  const weeks = [];

  for (let w = 0; w < nWeeks; w++) {
    const isTaper = w >= buildWeeks;
    const isRaceWeek = w === nWeeks - 1;
    let phase;
    let volume;
    if (isTaper) {
      phase = isRaceWeek ? 'race' : 'taper';
      const k = nWeeks - 1 - w; // semanas que faltan
      volume = cfg.peakKm * (isRaceWeek ? 0.45 : 0.85 - 0.15 * (taper - 1 - k));
    } else {
      const progress = buildWeeks > 1 ? w / (buildWeeks - 1) : 1;
      volume = startVol + (cfg.peakKm - startVol) * progress;
      const cutback = w % 4 === 3 && w !== buildWeeks - 1;
      if (cutback) volume *= 0.75;
      phase = cutback ? 'recovery' : progress < 0.5 ? 'base' : 'build';
    }

    const monday = addDays(firstMonday, w * 7);
    const sessions = [];

    if (isRaceWeek) {
      // Semana de carrera: dos rodajes cortos y la carrera.
      const raceDow = (race.getUTCDay() + 6) % 7;
      const easyDays = pattern.filter((d) => d < raceDow - 1).slice(-2);
      for (const d of easyDays) {
        sessions.push({ date: fmtDate(addDays(monday, d)), type: 'easy', distanceKm: r1(Math.min(6, cfg.peakKm * 0.12)), title: 'Rodaje suave', description: 'Suave y corto, con 4 aceleraciones de 20 s al final. Duerme bien.' });
      }
      sessions.push({ date: fmtDate(race), type: 'race', distanceKm: goal, title: `¡Carrera ${cfg.label}!`, description: 'Sal controlado el primer km, hidrátate y disfruta. ¡A por ello! 🏁' });
    } else {
      const longKm = r1(Math.min(cfg.longPeak * (isTaper ? 0.65 : 1), Math.max(3, volume * 0.33)));
      const qualityKm = days >= 3 && pattern.includes(QUALITY) ? r1(Math.max(4, volume * 0.2)) : 0;
      const easyDays = pattern.filter((d) => d !== LONG && d !== QUALITY);
      const easyKm = r1(Math.max(3, (volume - longKm - qualityKm) / Math.max(1, easyDays.length)));
      for (const d of pattern) {
        const date = fmtDate(addDays(monday, d));
        if (d === LONG) {
          sessions.push({ date, type: 'long', distanceKm: longKm, title: 'Fondo', description: `${longKm} km a ritmo conversacional. Practica tu hidratación.` });
        } else if (d === QUALITY) {
          sessions.push({ date, distanceKm: qualityKm, ...qualitySession(w, qualityKm, phase) });
        } else {
          sessions.push({ date, type: 'easy', distanceKm: easyKm, title: 'Rodaje suave', description: `${easyKm} km suaves: debes poder conversar.` });
        }
      }
    }

    const inRange = sessions.filter((s) => s.date >= fmtDate(start) && s.date <= fmtDate(race));
    weeks.push({
      index: w + 1,
      phase,
      weekStart: fmtDate(monday),
      targetKm: r1(inRange.reduce((a, s) => a + s.distanceKm, 0)),
      sessions: inRange,
    });
  }

  return {
    goalKm: goal,
    goalLabel: cfg.label,
    startDate: fmtDate(start),
    raceDate: fmtDate(race),
    daysPerWeek: days,
    weeks: weeks.map(({ sessions, ...w }) => w),
    sessions: weeks.flatMap((w) => w.sessions.map((s) => ({ ...s, week: w.index, done: false }))),
  };
}

/** Sesión planificada para una fecha local, o null. */
function sessionForDate(plan, dateStr) {
  return (plan?.sessions || []).find((s) => s.date === dateStr) || null;
}

/**
 * Marca como hecha la sesión de ese día si la carrera cubre al menos el 60 %
 * de lo planificado. Devuelve la sesión marcada o null. Muta `plan.sessions`.
 */
function markRunInPlan(plan, dateStr, km, sessionCode) {
  const s = sessionForDate(plan, dateStr);
  if (!s || s.done) return null;
  if (!(km >= s.distanceKm * 0.6)) return null;
  s.done = true;
  s.doneKm = Math.round(km * 100) / 100;
  s.sessionCode = sessionCode || null;
  return s;
}

function planProgress(plan, todayStr) {
  const all = plan?.sessions || [];
  const past = all.filter((s) => s.date <= todayStr);
  const done = all.filter((s) => s.done).length;
  return {
    total: all.length,
    done,
    due: past.length,
    adherence: past.length ? Math.round((past.filter((s) => s.done).length / past.length) * 100) : null,
    next: all.find((s) => s.date >= todayStr && !s.done) || null,
  };
}

module.exports = {
  GOALS,
  generatePlan,
  patternFromTemplate,
  sessionForDate,
  markRunInPlan,
  planProgress,
  localDateStr,
  parseDate,
  mondayOf,
  fmtDate,
};
