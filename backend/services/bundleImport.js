// Importación unificada: el usuario copia un prompt, se lo da a su IA
// (ChatGPT, Claude, Gemini…) junto con su plan / rutina tal como la tenga
// (foto, PDF, hoja, texto) y pega aquí la respuesta: un JSON con tres partes
// opcionales que se separan solas:
//   plan → plan de carrera día a día (un día puede llevar también "gym")
//   gym  → rutinas de gimnasio (pasan por el emparejado con el catálogo)
//   runs → rutinas de resistencia reutilizables: correr, trail, bici, natación
//   nutrition → plan de comidas por tipo de día + gel (Sprint 9, docs/NUTRITION.md)
// Si lo pegado no es JSON se intenta como antes: filas de hoja (plan) o CSV
// de rutinas. Funciones puras; la ruta (routes/importBundle.js) guarda.
// Ver docs/PANEL.md.

const { parsePlanTable, findDate, typeOf, buildImportedPlan } = require('./planImport');
const routineCsv = require('./routineCsv');
const { sanitizeWorkout } = require('./runWorkouts');
const { normalizeNutritionPlan } = require('../utils/nutritionStats');

const PLAN_TYPES = ['easy', 'long', 'tempo', 'intervals', 'quality', 'technique', 'recovery', 'race'];
const TYPE_ALIASES = {
  suave: 'easy', rodaje: 'easy', fondo: 'long', largo: 'long', series: 'quality', intervalos: 'intervals',
  calidad: 'quality', cuestas: 'quality', fartlek: 'quality', hills: 'quality', tecnica: 'technique',
  regenerativo: 'recovery', recuperacion: 'recovery', carrera: 'race', competencia: 'race',
};
const TITLE = { race: 'Carrera', long: 'Fondo', tempo: 'Tempo', quality: 'Calidad', intervals: 'Series', technique: 'Técnica + suave', recovery: 'Regenerativo', easy: 'Rodaje suave' };
const MAX_SESSIONS = 400;
const MAX_RUNS = 30;

const str = (v, max) => (v == null ? '' : String(v).trim().slice(0, max));
function num(v, lo, hi) {
  if (v == null || v === '') return null;
  const n = typeof v === 'number' ? v : parseFloat(String(v).replace(',', '.'));
  return Number.isFinite(n) && n >= lo && n <= hi ? n : null;
}
const norm = (s) => routineCsv.norm(s);

// ───── Prompt ─────

const PROMPT_PARTS = {
  plan: `- "plan": mi plan de carrera día a día. Solo los días en que corro; si ese día además hay gimnasio, pon el nombre de la rutina en "gym". Omite los días de descanso.
  type: easy (rodaje suave), long (fondo), tempo, intervals (series), quality (cuestas, fartlek, calidad), technique, recovery (regenerativo), race (la carrera objetivo). km es un número.`,
  gym: `- "gym": cada rutina de gimnasio con sus ejercicios en orden. reps puede ser "8-10", "12", "al fallo" o "30s". weightKg es el peso que uso ahora (número) o null si es con peso corporal o no lo sé. restSec es el descanso en segundos.`,
  runs: `- "runs": rutinas de resistencia que repito (series, tempo, cuestas). sport = run | trail | ride (bici) | swim (natación), por defecto run. Cada paso: kind = warmup | run | interval | cooldown | drill (técnica); usa km o min (al nadar puedes usar m, metros); en interval pon repeat y la recuperación en restKm o restMin; target es el ritmo o zona ("4:30" por km; al nadar "1:45" por 100 m; en bici "28 km/h" o "Z2"). Trail y bici: gain = desnivel positivo en m. Natación: poolM (25 o 50), stroke = free | back | breast | fly | im | kick | choice, equipment = [pull, board, fins, paddles, snorkel] y sendOff = "sales cada" en segundos.`,
  nutrition: `- "nutrition": mi plan de comidas por tipo de día en "days": rest (descanso), easy (día suave), hard (series, tempo, calidad), long (fondo), carbLoad (carga de carbohidratos antes de la carrera), race (día de carrera). Cada comida: meal (desayuno, media mañana, almuerzo, merienda, cena, pre, post), time "HH:MM", food (qué como y cuánto), y kcal, carbsG, proteinG, fatG en números si los sé o null. Pon solo los tipos de día que tenga. "gel": el gel o carbohidrato que tomo corriendo y sus gramos de carbohidratos.`,
};
const PROMPT_EXAMPLE = {
  plan: `"plan": { "raceName": "Maratón de Lima", "raceDate": "2027-05-16", "goalKm": 42.2,
    "sessions": [
      { "date": "2027-01-05", "type": "easy", "km": 8, "title": "Rodaje suave", "notes": "Z2", "gym": "Pierna" },
      { "date": "2027-01-07", "type": "intervals", "km": 10, "title": "6x800", "notes": "a 4:30, rec 2'" }
    ] }`,
  gym: `"gym": [
    { "name": "Pierna", "exercises": [
      { "name": "Sentadilla", "sets": 4, "reps": "8-10", "weightKg": 60, "restSec": 120 },
      { "name": "Plancha", "sets": 3, "reps": "45s", "weightKg": null, "restSec": 60 }
    ] }
  ]`,
  runs: `"runs": [
    { "name": "6x800", "type": "intervals", "steps": [
      { "kind": "warmup", "min": 15, "target": "suave" },
      { "kind": "interval", "repeat": 6, "km": 0.8, "target": "4:30", "restMin": 2 },
      { "kind": "cooldown", "min": 10 }
    ] },
    { "name": "Nado 8x100", "sport": "swim", "poolM": 25, "type": "intervals", "steps": [
      { "kind": "warmup", "m": 300, "stroke": "free" },
      { "kind": "interval", "repeat": 8, "m": 100, "stroke": "free", "target": "1:45", "sendOff": 120 },
      { "kind": "cooldown", "m": 200, "stroke": "choice" }
    ] }
  ]`,
  nutrition: `"nutrition": {
    "days": {
      "easy": [
        { "meal": "desayuno", "time": "07:00", "food": "Avena 60 g con plátano y yogur", "kcal": 450, "carbsG": 75, "proteinG": 18, "fatG": 8 },
        { "meal": "almuerzo", "time": "13:00", "food": "Arroz 1 taza, pollo 150 g, ensalada", "kcal": 650, "carbsG": 80, "proteinG": 45, "fatG": 15 }
      ],
      "long": [
        { "meal": "pre", "time": "06:00", "food": "Pan con mermelada y café", "kcal": 300, "carbsG": 60, "proteinG": 6, "fatG": 3 }
      ]
    },
    "gel": { "name": "Gel 25 g", "carbsG": 25 },
    "notes": "Sin lactosa"
  }`,
};

/**
 * Prompt para pegar en cualquier IA. `only`: 'plan' | 'gym' | 'runs' para
 * pedir una sola parte (p. ej. el plan de un grupo); por defecto, las tres.
 */
function buildPrompt({ only = null, today = new Date().toISOString().slice(0, 10) } = {}) {
  const parts = only && PROMPT_PARTS[only] ? [only] : ['plan', 'gym', 'runs', 'nutrition'];
  const what = { plan: 'plan de carrera', gym: 'rutina de gimnasio', runs: 'rutinas de correr, bici o natación', nutrition: 'plan de comidas' };
  return `Convierte mi entrenamiento al formato JSON de la app HybridPace. Responde SOLO con el JSON, sin explicaciones ni texto antes o después.

Reglas:
- Hoy es ${today}. Fechas en formato AAAA-MM-DD; si mi ${what[parts[0]]} dice "semana 1, lunes" y no trae fechas, empieza el próximo lunes.
${parts.map((p) => PROMPT_PARTS[p]).join('\n')}
- Si algo de mi entrenamiento no tiene parte, pon esa parte vacía (null o []). Mantén mis nombres y números; no inventes datos.

Formato:
{
  ${parts.map((p) => PROMPT_EXAMPLE[p]).join(',\n  ')}
}

Mi entrenamiento:
`;
}

// ───── JSON ─────

/** Saca el JSON de la respuesta de la IA (con ```json, comillas “”, comas finales…). */
function extractJson(text) {
  let t = String(text || '').trim();
  const fence = /```(?:json)?\s*([\s\S]*?)```/i.exec(t);
  if (fence) t = fence[1].trim();
  const a = t.indexOf('{');
  const b = t.lastIndexOf('}');
  if (a < 0 || b <= a) return null;
  t = t.slice(a, b + 1);
  for (const candidate of [t, t.replace(/[“”]/g, '"').replace(/,\s*([}\]])/g, '$1')]) {
    try {
      const v = JSON.parse(candidate);
      if (v && typeof v === 'object' && !Array.isArray(v)) return v;
    } catch (_) { /* siguiente intento */ }
  }
  return null;
}

const pick = (o, keys) => { for (const k of keys) if (o?.[k] != null) return o[k]; return undefined; };

function planType(raw, text) {
  const t = norm(raw);
  if (PLAN_TYPES.includes(t)) return t;
  if (TYPE_ALIASES[t]) return TYPE_ALIASES[t];
  if (/^(rest|descanso|libre)$/.test(t)) return 'rest';
  if (/^(gym|gimnasio|fuerza)$/.test(t)) return 'gym';
  return typeOf(text);
}

function isoFrom(raw, state) {
  const f = findDate(String(raw ?? ''));
  if (!f) return null;
  if (f.y) state.year = f.y;
  else if (state.lastMonth && f.m < state.lastMonth) state.year += 1;
  state.lastMonth = f.m;
  const y = f.y || state.year;
  const d = new Date(Date.UTC(y, f.m - 1, f.d));
  if (d.getUTCMonth() !== f.m - 1 || d.getUTCDate() !== f.d) return null;
  return d.toISOString().slice(0, 10);
}

/** Une las sesiones del mismo día (suma km, junta notas y gimnasio). */
function mergeByDate(sessions) {
  const byDate = new Map();
  for (const s of sessions) {
    const prev = byDate.get(s.date);
    if (!prev) { byDate.set(s.date, { ...s }); continue; }
    prev.distanceKm = Math.round((prev.distanceKm + s.distanceKm) * 10) / 10;
    prev.description = [prev.description, s.description].filter(Boolean).join(' + ').slice(0, 200);
    prev.gymRoutine = [...new Set([prev.gymRoutine, s.gymRoutine].filter(Boolean))].join(' + ').slice(0, 60) || undefined;
    if (s.type === 'long' || s.type === 'race') { prev.type = s.type; prev.title = s.title; }
  }
  return [...byDate.values()].sort((a, b) => (a.date < b.date ? -1 : 1));
}

/**
 * Sesiones del plan del JSON → { sessions, skipped, gymOnlyDays }.
 * Los días solo de gimnasio no entran al plan de km (quedan como rutinas);
 * los días de correr + gimnasio llevan `gymRoutine`.
 */
function normalizePlanSessions(list, { defaultYear }) {
  const state = { year: defaultYear, lastMonth: null };
  const sessions = [];
  const skipped = [];
  const gymOnly = [];
  (Array.isArray(list) ? list : []).slice(0, MAX_SESSIONS).forEach((s, i) => {
    if (!s || typeof s !== 'object') return;
    const date = isoFrom(pick(s, ['date', 'fecha', 'dia', 'day']), state);
    const title = str(pick(s, ['title', 'titulo', 'name', 'sesion']), 60);
    const notes = str(pick(s, ['notes', 'notas', 'description', 'descripcion', 'detalle']), 200);
    const gym = str(pick(s, ['gym', 'gimnasio', 'gymRoutine']), 60);
    const label = `${title} ${notes}`.trim() || `sesión ${i + 1}`;
    if (!date) { skipped.push({ line: i + 1, text: label.slice(0, 80), reason: 'sin fecha' }); return; }
    const type = planType(pick(s, ['type', 'tipo']), `${title} ${notes}`);
    if (type === 'rest') return;
    const km = num(pick(s, ['km', 'distanceKm', 'distancia', 'distance']), 0.1, 100);
    if (type === 'gym' || !km) {
      if (gym || type === 'gym') gymOnly.push({ date, gym: gym || title || 'Gimnasio' });
      else skipped.push({ line: i + 1, text: `${date} ${label}`.slice(0, 80), reason: 'sin km' });
      return;
    }
    sessions.push({
      date,
      type,
      distanceKm: Math.round(km * 10) / 10,
      title: title || TITLE[type],
      description: notes,
      ...(gym ? { gymRoutine: gym } : {}),
    });
  });
  return { sessions: mergeByDate(sessions), skipped, gymOnlyDays: gymOnly };
}

const CSV_HEADER = 'Rutina;Ejercicio;Series;Repeticiones;Peso (kg);Descanso (s);Notas';
function csvCell(v) {
  const s = String(v ?? '');
  return /[;"\n,]/.test(s) ? `"${s.replace(/"/g, '""')}"` : s;
}

/** Rutinas de gimnasio del JSON → CSV que entiende la importación de rutinas. */
function gymToCsv(list) {
  const lines = [CSV_HEADER];
  for (const r of (Array.isArray(list) ? list : []).slice(0, 20)) {
    const name = str(pick(r, ['name', 'nombre', 'rutina']), 60) || 'Rutina importada';
    for (const e of (Array.isArray(pick(r, ['exercises', 'ejercicios'])) ? pick(r, ['exercises', 'ejercicios']) : []).slice(0, 50)) {
      const ex = typeof e === 'string' ? { name: e } : e;
      const exName = str(pick(ex, ['name', 'nombre', 'ejercicio']), 120);
      if (!exName) continue;
      const w = pick(ex, ['weightKg', 'peso', 'weight', 'kg']);
      lines.push([
        name, exName,
        pick(ex, ['sets', 'series']) ?? '',
        pick(ex, ['reps', 'repeticiones']) ?? '',
        w == null ? '' : String(w).replace('.', ','),
        pick(ex, ['restSec', 'descanso', 'rest']) ?? '',
        str(pick(ex, ['notes', 'notas']), 200),
      ].map(csvCell).join(';'));
    }
  }
  return lines.length > 1 ? `${lines.join('\n')}\n` : '';
}

const SPORT_ALIASES = {
  run: 'run', correr: 'run', running: 'run', carrera: 'run',
  trail: 'trail', trailrunning: 'trail', montana: 'trail',
  ride: 'ride', bici: 'ride', bicicleta: 'ride', ciclismo: 'ride', bike: 'ride', cycling: 'ride',
  swim: 'swim', natacion: 'swim', nadar: 'swim', swimming: 'swim', piscina: 'swim',
};
const STROKE_ALIASES = {
  free: 'free', libre: 'free', crol: 'free', crawl: 'free', back: 'back', espalda: 'back',
  breast: 'breast', pecho: 'breast', braza: 'breast', fly: 'fly', mariposa: 'fly',
  im: 'im', combinado: 'im', estilos: 'im', kick: 'kick', patada: 'kick', choice: 'choice', eleccion: 'choice',
};
const KIND_ALIASES = { tecnica: 'drill', drills: 'drill', calentamiento: 'warmup', enfriamiento: 'cooldown', series: 'interval' };
const meters = (v) => (v == null || v === '' || !Number.isFinite(Number(v)) ? null : Number(v) / 1000);

/** Rutinas de resistencia del JSON → [{ name, value } | { name, error }]. */
function normalizeRuns(list) {
  return (Array.isArray(list) ? list : []).slice(0, MAX_RUNS).map((r) => {
    const sport = SPORT_ALIASES[norm(pick(r, ['sport', 'deporte'])).replace(/ /g, '')] || 'run';
    const steps = (Array.isArray(pick(r, ['steps', 'pasos'])) ? pick(r, ['steps', 'pasos']) : []).map((s) => ({
      kind: ((k) => KIND_ALIASES[k] || k)(norm(s?.kind || s?.tipo).replace(/ /g, '')),
      repeat: pick(s, ['repeat', 'repeticiones', 'reps']),
      distanceKm: pick(s, ['km', 'distanceKm']) ?? meters(pick(s, ['m', 'metros', 'meters'])),
      elevationGainM: pick(s, ['gain', 'desnivel', 'elevationGainM']),
      stroke: STROKE_ALIASES[norm(pick(s, ['stroke', 'estilo'])).replace(/ /g, '')] || '',
      equipment: Array.isArray(pick(s, ['equipment', 'material'])) ? pick(s, ['equipment', 'material']) : [],
      sendOffSec: pick(s, ['sendOff', 'sendOffSec', 'salida']),
      durationMin: pick(s, ['min', 'durationMin', 'minutos']),
      target: pick(s, ['target', 'ritmo', 'zona']),
      restDistanceKm: pick(s, ['restKm', 'restDistanceKm']),
      restDurationMin: pick(s, ['restMin', 'restDurationMin']),
      restTarget: pick(s, ['restTarget']),
      note: pick(s, ['note', 'nota', 'notes']),
    }));
    const type = norm(pick(r, ['type', 'tipo'])) === 'series' ? 'intervals' : norm(pick(r, ['type', 'tipo']));
    const out = sanitizeWorkout({ name: pick(r, ['name', 'nombre']), type, sport, poolLengthM: pick(r, ['poolM', 'piscina', 'poolLengthM']), steps, notes: pick(r, ['notes', 'notas']) });
    return out.error ? { name: str(pick(r, ['name', 'nombre']), 60) || 'Sin nombre', error: out.error } : { name: out.value.name, value: out.value };
  });
}

/** ¿El texto parece una tabla de rutina (separadores y series/reps/peso)? */
function looksLikeRoutineTable(text, parsed) {
  const lines = String(text).split(/\r?\n/).filter((l) => l.trim());
  const withSep = lines.filter((l) => /[;\t,|]|\s[-–]\s/.test(l)).length;
  const rows = parsed.routines.flatMap((r) => r.rows);
  const informative = rows.filter((r) => r.weightKg != null || r.repsMin != null || r.reps !== '10').length;
  return rows.length > 0 && withSep >= lines.length / 2 && informative >= rows.length / 2;
}

/**
 * Lee lo pegado y lo separa en sus partes.
 * → { format: 'json'|'plan-table'|'gym-csv', plan: {meta, sessions, skipped, gymOnlyDays} | null,
 *     gymCsv: string, runs: [...], nutrition: {days, gel, notes} | null, empty: bool }
 */
function parseBundle(text, { defaultYear = new Date().getUTCFullYear() } = {}) {
  const json = extractJson(text);
  if (json) {
    const p = pick(json, ['plan', 'planCarrera', 'plan_carrera']);
    let plan = null;
    if (p && typeof p === 'object') {
      const raceDate = isoFrom(pick(p, ['raceDate', 'fechaCarrera']), { year: defaultYear, lastMonth: null });
      const year = raceDate ? +raceDate.slice(0, 4) : defaultYear;
      const sessionsRaw = Array.isArray(p) ? p : pick(p, ['sessions', 'sesiones', 'dias']);
      // Si la carrera es a inicios de año, el plan suele empezar el año anterior.
      const firstHasYear = Array.isArray(sessionsRaw) && /\d{4}/.test(String(sessionsRaw[0]?.date ?? sessionsRaw[0]?.fecha ?? ''));
      const norm2 = normalizePlanSessions(sessionsRaw, { defaultYear: firstHasYear ? year : defaultYear });
      plan = {
        meta: {
          raceName: str(pick(p, ['raceName', 'carrera', 'nombre']), 80),
          raceDate,
          goalKm: num(pick(p, ['goalKm', 'distancia', 'km']), 1, 250),
        },
        ...norm2,
      };
      if (!plan.sessions.length && !plan.gymOnlyDays.length && !plan.skipped.length) plan = null;
    }
    const gymCsv = gymToCsv(pick(json, ['gym', 'gimnasio', 'rutinasGym', 'routines']));
    const runs = normalizeRuns(pick(json, ['runs', 'correr', 'runWorkouts', 'rutinasCorrer']));
    const nutrition = normalizeNutritionPlan(pick(json, ['nutrition', 'nutricion', 'comidas', 'dieta']));
    return { format: 'json', plan, gymCsv, runs, nutrition, empty: !plan && !gymCsv && !runs.length && !nutrition };
  }
  const table = parsePlanTable(text, { defaultYear });
  if (table.sessions.length >= 2) {
    return { format: 'plan-table', plan: { meta: {}, sessions: table.sessions, skipped: table.skipped, gymOnlyDays: (table.gymDays || []).map((g) => ({ date: g.date, gym: g.routine })) }, gymCsv: '', runs: [], nutrition: null, empty: false };
  }
  const csv = routineCsv.parseRoutineCsv(text);
  if (looksLikeRoutineTable(text, csv)) return { format: 'gym-csv', plan: null, gymCsv: String(text), runs: [], nutrition: null, empty: false };
  return { format: 'unknown', plan: null, gymCsv: '', runs: [], nutrition: null, empty: true };
}

/**
 * Plan de la parte `plan` del paquete → { gen, summary } o { error }.
 * `overrides` (de la pantalla) manda sobre lo que trajo la IA.
 */
function planFromBundle(plan, overrides = {}) {
  if (!plan || !plan.sessions.length) return { error: 'No encontré días de correr con fecha y km en el plan' };
  const raceDate = overrides.raceDate || plan.meta.raceDate || undefined;
  const goalKm = Number(overrides.goalKm) || plan.meta.goalKm || undefined;
  let gen;
  try {
    // Los días solo de gimnasio se guardan para que el coach no los tome como descanso.
    gen = buildImportedPlan(plan.sessions, { raceDate, goalKm, gymDays: plan.gymOnlyDays.map((g) => ({ date: g.date, routine: g.gym })) });
  } catch (e) {
    return { error: e.message };
  }
  const raceName = str(overrides.raceName, 80) || plan.meta.raceName || '';
  return {
    gen: { ...gen, raceName },
    summary: {
      raceName,
      goalKm: gen.goalKm,
      goalLabel: gen.goalLabel,
      startDate: gen.startDate,
      raceDate: gen.raceDate,
      count: gen.sessions.length,
      totalKm: Math.round(gen.sessions.reduce((a, x) => a + x.distanceKm, 0)),
      weeks: gen.weeks,
      combinedDays: gen.sessions.filter((x) => x.gymRoutine).length,
      gymOnlyDays: gen.gymDays.length,
      skipped: plan.skipped,
      firstSessions: gen.sessions.slice(0, 7),
    },
  };
}

module.exports = { planFromBundle, buildPrompt, extractJson, parseBundle, normalizePlanSessions, gymToCsv, normalizeRuns, mergeByDate };
