// Nutrición (Sprint 9, fase 5b). Lógica pura, sin base de datos: tipo de
// día según el plan, objetivos del día por kg de peso, suma de lo comido,
// plan de carrera (carga de carbohidratos, desayuno, geles, líquidos) y
// limpieza del plan de comidas que trae la IA. Ver docs/NUTRITION.md.
//
// Rangos de referencia (ACSM / IOC para deportes de resistencia):
//   carbohidratos g/kg/día: descanso 3–5, suave 5–7, calidad 6–8, fondo 7–10,
//   carga 8–10; proteína 1,4–1,8 g/kg; en carrera 30–60 g/h (1–2,5 h) o
//   60–90 g/h (> 2,5 h); líquidos 400–800 ml/h.

const DAY_MS = 86400000;

const DAY_KINDS = ['rest', 'easy', 'hard', 'long', 'carbLoad', 'race'];
const KIND_LABEL = {
  rest: 'Descanso',
  easy: 'Día suave',
  hard: 'Día de calidad',
  long: 'Fondo',
  carbLoad: 'Carga de carbohidratos',
  race: 'Día de carrera',
};
const KIND_ALIASES = {
  descanso: 'rest', rest: 'rest', libre: 'rest', off: 'rest',
  suave: 'easy', easy: 'easy', rodaje: 'easy', recuperacion: 'easy', regenerativo: 'easy',
  calidad: 'hard', hard: 'hard', series: 'hard', tempo: 'hard', intenso: 'hard', intervalos: 'hard', quality: 'hard',
  fondo: 'long', long: 'long', largo: 'long', tirada: 'long',
  carga: 'carbLoad', carbload: 'carbLoad', 'carga de carbohidratos': 'carbLoad', precarrera: 'carbLoad',
  carrera: 'race', race: 'race', competencia: 'race',
};

// [min, max] g/kg de carbohidratos por tipo de día.
const CARBS_G_KG = { rest: [3, 5], easy: [5, 7], hard: [6, 8], long: [7, 10], carbLoad: [8, 10], race: [7, 10] };
const PROTEIN_G_KG = [1.4, 1.8];
const FAT_G_KG = { carbLoad: 0.7, default: 1.0 };

const TIPS = {
  rest: 'Descanso: carbohidratos moderados; prioriza proteína, verduras y dormir bien.',
  easy: 'Día suave: come normal. Proteína en cada comida para recuperar.',
  hard: 'Calidad: carbohidratos 2–3 h antes y carbohidratos + proteína dentro de la hora siguiente.',
  long: 'Fondo: si pasa de 90 min, lleva 30–60 g de carbohidratos por hora y practica tus geles.',
  carbLoad: 'Carga: 8–10 g/kg de carbohidratos, poca fibra y poca grasa. Nada nuevo: solo lo que ya probaste.',
  race: 'Carrera: desayuno conocido 3 h antes, bajo en fibra. Sigue tu plan de geles desde el principio.',
};

const str = (v, max) => (v == null ? '' : String(v).trim().slice(0, max));
function num(v, lo, hi) {
  if (v == null || v === '') return null;
  const n = typeof v === 'number' ? v : parseFloat(String(v).replace(',', '.'));
  return Number.isFinite(n) && n >= lo && n <= hi ? Math.round(n * 10) / 10 : null;
}
const pick = (o, keys) => { for (const k of keys) if (o?.[k] != null) return o[k]; return undefined; };
const norm = (s) => String(s || '').toLowerCase().normalize('NFD').replace(/[̀-ͯ]/g, '').trim();

function addDays(s, n) {
  return new Date(new Date(`${s}T00:00:00Z`).getTime() + n * DAY_MS).toISOString().slice(0, 10);
}
function daysBetween(a, b) {
  return Math.round((new Date(`${b}T00:00:00Z`) - new Date(`${a}T00:00:00Z`)) / DAY_MS);
}

function kindOf(raw) {
  return KIND_ALIASES[norm(raw)] || null;
}

/**
 * Tipo de día según la sesión del plan. Los 2 días antes de una carrera
 * larga (≥ 21 km) son de carga de carbohidratos.
 */
function dayKindFor(session, { date, raceDate, goalKm } = {}) {
  if (raceDate && date === raceDate) return 'race';
  if (raceDate && date && goalKm >= 21) {
    const d = daysBetween(date, raceDate);
    if (d >= 1 && d <= 2) return 'carbLoad';
  }
  switch (session?.type) {
    case 'race': return 'race';
    case 'long': return 'long';
    case 'tempo':
    case 'intervals':
    case 'quality': return 'hard';
    case 'easy':
    case 'technique':
    case 'recovery': return 'easy';
    default: return 'rest';
  }
}

const round = (n, step = 1) => Math.round(n / step) * step;

/**
 * Objetivos del día. `runMin`: minutos de carrera previstos (suma líquidos).
 * → null sin peso.
 */
function dailyTargets({ weightKg, kind = 'rest', runMin = 0 } = {}) {
  if (!Number.isFinite(weightKg) || weightKg < 25) return null;
  const [cMin, cMax] = CARBS_G_KG[kind] || CARBS_G_KG.rest;
  const carbs = { min: round(cMin * weightKg, 5), max: round(cMax * weightKg, 5), target: round(((cMin + cMax) / 2) * weightKg, 5) };
  const protein = {
    min: round(PROTEIN_G_KG[0] * weightKg, 5),
    max: round(PROTEIN_G_KG[1] * weightKg, 5),
    target: round(1.6 * weightKg, 5),
  };
  const fat = { target: round((FAT_G_KG[kind] ?? FAT_G_KG.default) * weightKg, 5) };
  const kcal = { target: round(carbs.target * 4 + protein.target * 4 + fat.target * 9, 50) };
  const waterMl = { target: round(35 * weightKg + Math.max(0, runMin) * 10, 50) };
  return { kind, label: KIND_LABEL[kind], carbsG: carbs, proteinG: protein, fatG: fat, kcal, waterMl, carbsPerKg: [cMin, cMax], tip: TIPS[kind] };
}

/** Totales de lo comido; `withoutMacros` = comidas sin ningún dato. */
function sumMeals(meals = []) {
  const t = { kcal: 0, carbsG: 0, proteinG: 0, fatG: 0, withoutMacros: 0 };
  for (const m of meals) {
    let any = false;
    for (const k of ['kcal', 'carbsG', 'proteinG', 'fatG']) {
      if (Number.isFinite(m?.[k])) { t[k] += m[k]; any = true; }
    }
    if (!any) t.withoutMacros++;
  }
  for (const k of ['kcal', 'carbsG', 'proteinG', 'fatG']) t[k] = Math.round(t[k]);
  return t;
}

const TIME_RE = /^([01]?\d|2[0-3])[:.h]([0-5]\d)$/;

/** Una comida (de la IA, del plan o escrita a mano). null si no hay texto. */
function normalizeMeal(raw) {
  if (!raw || typeof raw !== 'object') return null;
  const text = str(pick(raw, ['text', 'food', 'alimentos', 'descripcion', 'description', 'name']), 200);
  if (!text) return null;
  const t = TIME_RE.exec(str(pick(raw, ['time', 'hora']), 8));
  return {
    kind: str(pick(raw, ['kind', 'meal', 'comida', 'tipo', 'momento']), 30), // "comida" = desayuno/almuerzo…, no el alimento
    time: t ? `${t[1].padStart(2, '0')}:${t[2]}` : '',
    text,
    kcal: num(pick(raw, ['kcal', 'calorias', 'calories']), 0, 3000),
    carbsG: num(pick(raw, ['carbsG', 'carbs', 'carbohidratos', 'hc']), 0, 600),
    proteinG: num(pick(raw, ['proteinG', 'protein', 'proteina', 'proteinas']), 0, 300),
    fatG: num(pick(raw, ['fatG', 'fat', 'grasa', 'grasas']), 0, 300),
  };
}

function normalizeMeals(list, max = 12) {
  return (Array.isArray(list) ? list : []).map(normalizeMeal).filter(Boolean).slice(0, max);
}

/**
 * Plan de comidas que trae la IA → { days: {kind: [meals]}, gel, notes } o
 * null si no trae nada. `days` puede venir como objeto {suave: [...]} o
 * como lista [{type, meals}].
 */
function normalizeNutritionPlan(raw) {
  if (!raw || typeof raw !== 'object') return null;
  const days = {};
  const src = pick(raw, ['days', 'dias', 'tiposDeDia', 'plan']);
  const add = (k, meals) => {
    const kind = kindOf(k);
    if (!kind) return;
    const list = normalizeMeals(meals);
    if (list.length) days[kind] = list;
  };
  if (Array.isArray(src)) {
    for (const d of src) add(pick(d, ['type', 'kind', 'tipo', 'day', 'dia']), pick(d, ['meals', 'comidas']));
  } else if (src && typeof src === 'object') {
    for (const [k, v] of Object.entries(src)) add(k, Array.isArray(v) ? v : pick(v, ['meals', 'comidas']));
  }
  const g = pick(raw, ['gel', 'geles']);
  const gelObj = Array.isArray(g) ? g[0] : g;
  const gel = gelObj && typeof gelObj === 'object'
    ? { name: str(pick(gelObj, ['name', 'nombre', 'marca']), 60), carbsG: num(pick(gelObj, ['carbsG', 'carbs', 'carbohidratos']), 5, 100) }
    : null;
  const notes = str(pick(raw, ['notes', 'notas']), 500);
  const hasGel = gel && (gel.name || gel.carbsG);
  if (!Object.keys(days).length && !hasGel && !notes) return null;
  return { days, gel: hasGel ? gel : null, notes };
}

/** Comidas del plan para un tipo de día, con los más parecidos de respaldo. */
const FALLBACK = { carbLoad: ['long', 'hard'], race: ['carbLoad', 'long'], long: ['hard', 'easy'], hard: ['easy', 'long'], easy: ['rest', 'hard'], rest: ['easy'] };
function templateFor(days = {}, kind) {
  if (days[kind]?.length) return { kind, meals: days[kind] };
  for (const k of FALLBACK[kind] || []) if (days[k]?.length) return { kind: k, meals: days[k] };
  return null;
}

function fmtClock(min) {
  const h = Math.floor(min / 60);
  const m = Math.round(min % 60);
  return h ? `${h}:${String(m).padStart(2, '0')} h` : `${m} min`;
}

/**
 * Plan de carrera: carga de carbohidratos, desayuno, geles con su minuto y
 * km, líquidos y recuperación. `weightKg` opcional (sin él, solo g/kg).
 */
function raceFuelPlan({ weightKg, distanceKm, targetMin, gelCarbsG = 25, raceDate = null } = {}) {
  if (!Number.isFinite(distanceKm) || distanceKm <= 0 || !Number.isFinite(targetMin) || targetMin <= 0) return null;
  const w = Number.isFinite(weightKg) && weightKg >= 25 ? weightKg : null;
  const gel = Number.isFinite(gelCarbsG) && gelCarbsG >= 5 ? gelCarbsG : 25;

  const loadNeeded = targetMin >= 90;
  const carbLoad = loadNeeded
    ? {
        days: 2,
        gPerKg: [8, 10],
        gramsPerDay: w ? round(9 * w, 10) : null,
        dates: raceDate ? [addDays(raceDate, -2), addDays(raceDate, -1)] : [],
        tip: 'Arroz, pasta, papa, pan blanco, plátano y jugos. Baja la fibra y la grasa; no comas más volumen, cambia la proporción.',
      }
    : null;

  const breakfast = {
    hoursBefore: 3,
    gPerKg: [1, 4],
    carbsG: w ? round(2 * w, 5) : null,
    tip: 'Lo que ya probaste antes de un fondo: pan con mermelada, avena, plátano. Poca fibra y grasa.',
  };

  let carbsPerHour = 0;
  if (targetMin > 150) carbsPerHour = 75;
  else if (targetMin >= 60) carbsPerHour = 45;
  const gels = [];
  let every = null;
  if (carbsPerHour) {
    every = Math.max(15, Math.round(60 / (carbsPerHour / gel)));
    const first = Math.min(45, Math.max(20, every));
    for (let t = first; t <= targetMin - 10; t += every) {
      gels.push({ min: t, clock: fmtClock(t), km: Math.round((distanceKm * t / targetMin) * 10) / 10 });
    }
  }
  const during = {
    carbsPerHour,
    range: targetMin > 150 ? '60–90 g/h' : targetMin >= 60 ? '30–60 g/h' : 'no hace falta',
    gelCarbsG: gel,
    everyMin: every,
    gels,
    totalCarbsG: gels.length * gel,
    tip: carbsPerHour
      ? 'Toma cada gel con unos sorbos de agua. Pruébalo en tus fondos antes de la carrera.'
      : 'En menos de 1 h basta con agua; un enjuague con bebida deportiva puede ayudar.',
  };

  const fluids = {
    mlPerHour: 500,
    range: '400–800 ml/h',
    totalMl: round((500 * targetMin) / 60, 50),
    sodium: targetMin > 120 ? '300–600 mg de sodio por hora (bebida o pastillas de sal)' : null,
    tip: 'Bebe según la sed, en sorbos, sin pasarte: no hace falta terminar con el mismo peso.',
  };

  const recovery = {
    withinMin: 60,
    carbsG: w ? round(1.2 * w, 5) : null,
    proteinG: w ? round(0.3 * w, 5) : null,
    tip: 'Dentro de la primera hora: carbohidratos + proteína (leche chocolatada, sándwich, arroz con pollo).',
  };

  return {
    distanceKm,
    targetMin,
    targetLabel: fmtClock(targetMin),
    raceDate,
    weightKg: w,
    carbLoad,
    breakfast,
    during,
    fluids,
    recovery,
  };
}

module.exports = {
  DAY_KINDS,
  KIND_LABEL,
  kindOf,
  dayKindFor,
  dailyTargets,
  sumMeals,
  normalizeMeal,
  normalizeMeals,
  normalizeNutritionPlan,
  templateFor,
  raceFuelPlan,
  addDays,
  daysBetween,
};
