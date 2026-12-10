// Importar / exportar rutinas de gimnasio en CSV (Excel, Google Sheets…).
//
// Formato recomendado (separador ; o , o tabulador; con o sin encabezado):
//   Rutina;Ejercicio;Series;Repeticiones;Peso (kg);Descanso (s);Notas
//   Pierna;Sentadilla;4;8-10;60;120;
//   Pierna;Prensa;3;12;140;90;
// Mínimo: Ejercicio;Repeticiones;Peso  ("Nombre - Repeticiones - Peso actual"
// también vale, separado con " - "). Sin columna Rutina, una línea "# Pierna"
// o "Rutina: Pierna" abre una rutina nueva.
//
// Cada ejercicio se empareja con el catálogo (que tiene imagen) por nombre en
// español o inglés: "press banca con mancuernas" → "dumbbell bench press".
// Funciones puras; la ruta (routes/gym.js) pone el catálogo y guarda.
// Ver docs/GYM_MODULE.md.

const MAX_ROWS = 300;

// ───── Texto ─────

function norm(s) {
  return String(s ?? '')
    .normalize('NFD').replace(/[̀-ͯ]/g, '')
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, ' ')
    .trim();
}

/** Divide una línea CSV respetando comillas ("a;b" se queda junto). */
function splitCsvLine(line, sep) {
  const out = [];
  let cur = '';
  let q = false;
  for (let i = 0; i < line.length; i++) {
    const c = line[i];
    if (q) {
      if (c === '"' && line[i + 1] === '"') { cur += '"'; i++; } else if (c === '"') q = false; else cur += c;
    } else if (c === '"') q = true;
    else if (c === sep) { out.push(cur.trim()); cur = ''; } else cur += c;
  }
  out.push(cur.trim());
  return out;
}

function detectSep(lines) {
  const sample = lines.slice(0, 10);
  let best = null;
  let bestScore = 0;
  for (const sep of ['\t', ';', ',', '|']) {
    const counts = sample.map((l) => splitCsvLine(l, sep).length - 1);
    const score = counts.filter((c) => c > 0).length * 10 + Math.min(...counts.filter((c) => c > 0), 9);
    if (counts.some((c) => c > 0) && score > bestScore) { best = sep; bestScore = score; }
  }
  return best;
}

// ───── Columnas ─────

const HEADER_ALIASES = {
  routine: ['rutina', 'routine', 'dia', 'sesion', 'entrenamiento', 'workout', 'day'],
  name: ['ejercicio', 'nombre', 'exercise', 'name', 'movimiento', 'nombre del ejercicio'],
  sets: ['series', 'sets', 'set', 'serie'],
  reps: ['repeticiones', 'reps', 'rep', 'repeticion', 'repetitions'],
  weight: ['peso', 'peso actual', 'peso kg', 'kg', 'weight', 'carga', 'peso actual kg', 'weight kg', 'lb', 'peso lb'],
  rest: ['descanso', 'rest', 'descanso s', 'descanso seg', 'rest s', 'pausa'],
  notes: ['notas', 'nota', 'notes', 'observaciones', 'comentario'],
};

function headerKey(cell) {
  const n = norm(cell);
  for (const [k, list] of Object.entries(HEADER_ALIASES)) if (list.includes(n)) return k;
  return null;
}

// ───── Valores ─────

/** "8-12" | "10" | "45s" | "al fallo" | "4x10" → {reps, repsMin, repsMax, sets?} o null. */
function parseReps(raw) {
  const s = norm(raw).replace(/\s+/g, ' ');
  if (!s) return null;
  if (/^(al fallo|fallo|amrap|max|maximo)$/.test(s)) return { reps: 'Al fallo', repsMin: null, repsMax: null };
  let m = /^(\d{1,3}) ?(?:s|seg|segundos|sec|secs|seconds)$/.exec(s);
  if (m) return { reps: `${+m[1]}s`, repsMin: null, repsMax: null };
  m = /^(\d{1,2}) ?x ?(\d{1,3})(?: ?(?:a|-) ?(\d{1,3}))?$/.exec(s);
  if (m) {
    const lo = +m[2];
    const hi = m[3] ? +m[3] : null;
    return hi && hi >= lo ? { sets: +m[1], reps: `${lo}-${hi}`, repsMin: lo, repsMax: hi } : { sets: +m[1], reps: `${lo}`, repsMin: null, repsMax: null };
  }
  m = /^(\d{1,3}) ?(?:a|-|–) ?(\d{1,3})$/.exec(String(raw).trim().toLowerCase().replace('–', '-')) || /^(\d{1,3}) (?:a) (\d{1,3})$/.exec(s);
  if (m) {
    const lo = +m[1];
    const hi = +m[2];
    if (lo >= 1 && hi >= lo && hi <= 100) return { reps: `${lo}-${hi}`, repsMin: lo, repsMax: hi };
  }
  m = /^(\d{1,3})(?: reps?| repeticiones)?$/.exec(s);
  if (m && +m[1] >= 1 && +m[1] <= 200) return { reps: `${+m[1]}`, repsMin: null, repsMax: null };
  return null;
}

/** "40" | "40 kg" | "42,5" | "90 lb" | "corporal" → {kg, unit, note} | null. */
function parseWeight(raw, defaultUnit = 'kg') {
  const t = String(raw ?? '').trim().toLowerCase();
  if (!t || t === '-' || t === '—') return null;
  if (/corporal|bodyweight|\bbw\b|sin peso/.test(norm(t))) return { kg: 0, unit: 'kg', note: 'peso corporal' };
  const m = /(-?\d+(?:[.,]\d+)?)\s*(kg|kgs|kilos?|lb|lbs|libras?)?/.exec(t);
  if (!m) return null;
  const n = parseFloat(m[1].replace(',', '.'));
  if (!Number.isFinite(n) || n < 0 || n > 1000) return null;
  const unit = m[2] ? (/^l/.test(m[2]) ? 'lb' : 'kg') : defaultUnit;
  const kg = unit === 'lb' ? Math.round(n * 0.45359237 * 4) / 4 : Math.round(n * 100) / 100;
  if (kg > 500) return null;
  let note = '';
  if (/por lado|c\/lado|cada lado/.test(t)) note = 'por lado';
  else if (/por mancuerna|c\/u|cada una/.test(t)) note = 'por mancuerna';
  return { kg, unit, note };
}

function parseIntIn(raw, lo, hi) {
  const n = parseInt(String(raw ?? '').replace(/[^\d]/g, ''), 10);
  return Number.isFinite(n) && n >= lo && n <= hi ? n : null;
}

/**
 * Lee el texto del CSV. → { routines: [{name, rows: [{line, input, sets, reps,
 * repsMin, repsMax, weightKg, unit, loadNote, restTime, notes}]}], skipped: [{line, text, reason}] }
 */
function parseRoutineCsv(text, { defaultName = 'Rutina importada', defaultUnit = 'kg' } = {}) {
  const lines = String(text || '').replace(/^﻿/, '').split(/\r?\n/);
  const skipped = [];
  const routines = [];
  const byName = new Map();
  const routineFor = (name) => {
    const n = String(name || defaultName).trim().slice(0, 60) || defaultName;
    const key = n.toLowerCase();
    if (!byName.has(key)) {
      const r = { name: n, rows: [] };
      byName.set(key, r);
      routines.push(r);
    }
    return byName.get(key);
  };

  const content = lines.map((l, i) => ({ l: l.trim(), i: i + 1 })).filter((x) => x.l);
  let sep = detectSep(content.map((x) => x.l));
  const dash = !sep && content.some((x) => /\s[-–]\s/.test(x.l));
  const split = (l) => (sep ? splitCsvLine(l, sep) : dash ? l.split(/\s+[-–]\s+/).map((c) => c.trim()) : [l]);
  if (!sep && !dash) sep = null;

  let cols = null; // índice por clave
  let section = null;
  let total = 0;
  for (const { l, i } of content) {
    const cells = split(l);
    // Encabezado (puede repetirse por bloque).
    const keys = cells.map(headerKey);
    if (keys.includes('name') && keys.filter(Boolean).length >= 2) {
      cols = {};
      keys.forEach((k, idx) => { if (k && cols[k] == null) cols[k] = idx; });
      continue;
    }
    // Línea de sección: "# Pierna", "Rutina: Pierna", o una sola celda en mayúsculas/termina en ':'.
    const nonEmpty = cells.filter((c) => c !== '');
    const sec = /^#+\s*(.+)$/.exec(l) || /^(?:rutina|routine|dia|día)\s*[:\-–]\s*(.+)$/i.exec(l);
    if (sec || (nonEmpty.length === 1 && /:$/.test(nonEmpty[0]))) {
      section = (sec ? sec[1] : nonEmpty[0].replace(/:$/, '')).replace(/[;,|\t]+$/, '').trim();
      routineFor(section);
      continue;
    }
    const c = cols || { name: 0, reps: 1, weight: 2, sets: 3, rest: 4 };
    const get = (k) => (c[k] != null ? (cells[c[k]] ?? '').trim() : '');
    const input = get('name').replace(/^\d+[.)]\s*/, '');
    if (!input || /^\d+([.,]\d+)?$/.test(input)) {
      skipped.push({ line: i, text: l.slice(0, 80), reason: 'sin nombre de ejercicio' });
      continue;
    }
    if (++total > MAX_ROWS) {
      skipped.push({ line: i, text: l.slice(0, 80), reason: `máximo ${MAX_ROWS} filas` });
      continue;
    }
    const repsRaw = get('reps');
    const reps = parseReps(repsRaw);
    const weight = parseWeight(get('weight'), defaultUnit);
    const sets = parseIntIn(get('sets'), 1, 20) ?? reps?.sets ?? 3;
    const row = {
      line: i,
      input: input.slice(0, 120),
      sets,
      reps: reps?.reps || '10',
      repsMin: reps?.repsMin ?? null,
      repsMax: reps?.repsMax ?? null,
      weightKg: weight ? weight.kg : null,
      unit: weight?.unit || defaultUnit,
      loadNote: weight?.note || '',
      restTime: parseIntIn(get('rest'), 0, 3600) ?? 90,
      notes: get('notes').slice(0, 200),
      warnings: [],
    };
    if (repsRaw && !reps) row.warnings.push(`repeticiones "${repsRaw}" no entendidas: puse 10`);
    if (get('weight') && !weight) row.warnings.push(`peso "${get('weight')}" no entendido`);
    routineFor(get('routine') || section).rows.push(row);
  }
  return { routines: routines.filter((r) => r.rows.length), skipped };
}

// ───── Emparejar con el catálogo ─────

// Español de gimnasio → inglés del catálogo (frases largas primero).
const ES_EN = [
  ['press de banca inclinado', 'incline bench press'], ['press banca inclinado', 'incline bench press'], ['press inclinado', 'incline press'],
  ['press de banca declinado', 'decline bench press'], ['press declinado', 'decline press'],
  ['press de banca', 'bench press'], ['press en banca', 'bench press'], ['press banca', 'bench press'], ['press plano', 'bench press'],
  ['press militar', 'military press'], ['press de hombros', 'shoulder press'], ['press de hombro', 'shoulder press'], ['press hombro', 'shoulder press'],
  ['press arnold', 'arnold press'], ['press frances', 'skull crusher'], ['rompecraneos', 'skull crusher'],
  ['sentadilla bulgara', 'bulgarian split squat'], ['sentadilla frontal', 'front squat'], ['sentadilla goblet', 'goblet squat'],
  ['sentadilla hack', 'hack squat'], ['sentadillas', 'squat'], ['sentadilla', 'squat'],
  ['peso muerto rumano', 'romanian deadlift'], ['peso muerto sumo', 'sumo deadlift'], ['peso muerto', 'deadlift'],
  ['dominadas', 'pull up'], ['dominada', 'pull up'], ['jalon al pecho', 'lat pulldown'], ['jalon dorsal', 'lat pulldown'],
  ['polea al pecho', 'lat pulldown'], ['jalon de triceps', 'triceps pushdown'], ['triceps en polea', 'triceps pushdown'],
  ['extension de triceps', 'triceps extension'], ['extensiones de triceps', 'triceps extension'], ['jalon', 'pulldown'],
  ['remo al menton', 'upright row'], ['remo con barra', 'barbell row'], ['remo con mancuerna', 'dumbbell row'], ['remo', 'row'],
  ['curl de biceps', 'biceps curl'], ['curl biceps', 'biceps curl'], ['curl martillo', 'hammer curl'], ['curl femoral', 'leg curl'],
  ['curl de pierna', 'leg curl'], ['femoral acostado', 'lying leg curl'], ['femoral', 'leg curl'],
  ['extension de cuadriceps', 'leg extension'], ['extensiones de cuadriceps', 'leg extension'], ['extension de piernas', 'leg extension'],
  ['extension de pierna', 'leg extension'], ['cuadriceps', 'leg extension'],
  ['prensa de piernas', 'leg press'], ['prensa de pierna', 'leg press'], ['prensa', 'leg press'],
  ['empuje de cadera', 'hip thrust'], ['puente de gluteo', 'glute bridge'], ['patada de gluteo', 'glute kickback'],
  ['elevaciones laterales', 'lateral raise'], ['elevacion lateral', 'lateral raise'], ['vuelos laterales', 'lateral raise'],
  ['laterales', 'lateral raise'], ['elevaciones frontales', 'front raise'], ['elevacion frontal', 'front raise'],
  ['vuelos posteriores', 'reverse fly'], ['pajaros', 'reverse fly'], ['pajaro', 'reverse fly'],
  ['aperturas', 'fly'], ['apertura', 'fly'], ['contractor', 'pec deck'], ['cruces en polea', 'cable crossover'], ['cruce de poleas', 'cable crossover'],
  ['elevacion de talones', 'calf raise'], ['elevaciones de talones', 'calf raise'], ['pantorrillas', 'calf raise'], ['pantorrilla', 'calf raise'],
  ['gemelos', 'calf raise'], ['encogimientos de hombros', 'shrug'], ['encogimientos', 'crunch'], ['abdominales', 'crunch'],
  ['elevacion de piernas', 'leg raise'], ['elevaciones de piernas', 'leg raise'], ['plancha lateral', 'side plank'], ['plancha', 'plank'],
  ['flexiones', 'push up'], ['flexion', 'push up'], ['lagartijas', 'push up'], ['fondos', 'dips'], ['fondo', 'dips'],
  ['zancadas', 'lunge'], ['zancada', 'lunge'], ['estocadas', 'lunge'], ['estocada', 'lunge'], ['desplantes', 'lunge'],
  ['buenos dias', 'good morning'], ['subidas al cajon', 'step up'], ['subida al cajon', 'step up'], ['escaladores', 'mountain climber'],
  ['aductores', 'adduction'], ['abductores', 'abduction'], ['saltos', 'jump'], ['salto', 'jump'], ['soga', 'jump rope'],
  ['mancuernas', 'dumbbell'], ['mancuerna', 'dumbbell'], ['barra z', 'ez barbell'], ['barra', 'barbell'], ['poleas', 'cable'], ['polea', 'cable'],
  ['maquina', 'machine'], ['pesa rusa', 'kettlebell'], ['inclinado', 'incline'], ['inclinada', 'incline'], ['declinado', 'decline'],
  ['sentado', 'seated'], ['de pie', 'standing'], ['acostado', 'lying'], ['agarre cerrado', 'close grip'], ['agarre abierto', 'wide grip'],
  ['unilateral', 'one arm'], ['hombro', 'shoulder'], ['pecho', 'chest'], ['espalda', 'back'], ['pierna', 'leg'], ['gluteo', 'glute'], ['biceps', 'biceps'],
];
// Nombres equivalentes en los catálogos (ExerciseDB / wger).
const ALT = [
  ['military press', ['shoulder press', 'overhead press']],
  ['shoulder press', ['overhead press', 'military press']],
  ['pull up', ['chin up', 'pullup']],
  ['push up', ['pushup', 'press up']],
  ['dips', ['dip']],
  ['skull crusher', ['lying triceps extension']],
  ['triceps pushdown', ['pushdown', 'triceps extension']],
  ['lunge', ['split squat']],
  ['crunch', ['sit up']],
  ['fly', ['flye']],
  ['hip thrust', ['glute bridge']],
];
const STOP = new Set(['de', 'con', 'en', 'la', 'el', 'a', 'al', 'del', 'y', 'los', 'las', 'para', 'sobre', 'the', 'with', 'on', 'of', 'en', 'un', 'una']);

function stem(t) {
  if (t.length > 4 && t.endsWith('es')) return t.slice(0, -2);
  if (t.length > 3 && t.endsWith('s')) return t.slice(0, -1);
  return t;
}
const tokens = (s) => norm(s).split(' ').filter((t) => t && !STOP.has(t)).map(stem);

function toEnglish(s) {
  let n = ` ${norm(s)} `;
  for (const [es, en] of ES_EN) n = n.replace(new RegExp(` ${es} `, 'g'), ` ${en} `);
  return n.trim();
}

function dice(a, b) {
  if (!a.length || !b.length) return 0;
  const B = new Set(b);
  const inter = new Set(a.filter((t) => B.has(t))).size;
  return (2 * inter) / (new Set(a).size + B.size);
}

/** Prepara el catálogo: [{id, name, nameSpanish, imageUrl, category}] → con tokens. */
function indexCatalog(list) {
  return list.map((e) => ({ ...e, _en: tokens(e.name), _es: tokens(e.nameSpanish || '') }));
}

/**
 * Busca el ejercicio del catálogo. → { best: {…, score} | null, confidence:
 * 'high' | 'low' | 'none', suggestions: [hasta 4] }
 */
function matchExercise(query, catalog) {
  const qEs = tokens(query);
  const en = toEnglish(query);
  const alts = [en];
  for (const [k, list] of ALT) if (` ${en} `.includes(` ${k} `)) for (const a of list) alts.push(` ${en} `.replace(` ${k} `, ` ${a} `).trim());
  const qEns = alts.map(tokens);
  const qn = norm(query);
  const scored = [];
  for (const c of catalog) {
    let s = dice(qEs, c._es);
    for (const qEn of qEns) {
      let v = Math.max(dice(qEn, c._en), dice(qEn, c._es));
      // Todas las palabras de la búsqueda están en el nombre: bonus.
      if (qEn.length && qEn.every((t) => c._en.includes(t))) v += 0.15;
      s = Math.max(s, v);
    }
    if (norm(c.nameSpanish) === qn || norm(c.name) === qn || norm(c.name) === norm(en)) s = Math.max(s, 1);
    if (c.imageUrl) s += 0.02;
    if (s > 0.25) scored.push({ c, s });
  }
  scored.sort((a, b) => b.s - a.s || a.c._en.length - b.c._en.length);
  const strip = ({ _en, _es, ...rest }) => rest;
  const top = scored.slice(0, 5).map(({ c, s }) => ({ ...strip(c), score: Math.round(Math.min(1, s) * 100) / 100 }));
  const best = top[0] || null;
  const confidence = !best ? 'none' : best.score >= 0.7 ? 'high' : best.score >= 0.45 ? 'low' : 'none';
  return { best: confidence === 'none' ? null : best, confidence, suggestions: top.slice(confidence === 'none' ? 0 : 1, 5) };
}

function customId(name) {
  return `custom_${norm(name).replace(/ /g, '_').slice(0, 60) || 'ejercicio'}`;
}

// ───── Exportar ─────

function csvCell(v) {
  const s = String(v ?? '');
  return /[;"\n,]/.test(s) ? `"${s.replace(/"/g, '""')}"` : s;
}

/**
 * routines: [{name, exercises: [{exercise, exerciseName, sets, reps, restTime}]}]
 * progress: Map(exerciseId → {currentWeightKg, unit, loadNote})
 * → texto CSV con BOM (Excel lo abre con acentos) y separador ";".
 */
function routinesToCsv(routines, progress = new Map()) {
  const out = ['Rutina;Ejercicio;Series;Repeticiones;Peso (kg);Descanso (s);Notas'];
  for (const r of routines) {
    for (const e of [...(r.exercises || [])].sort((a, b) => (a.order ?? 0) - (b.order ?? 0))) {
      const p = progress.get(String(e.exercise));
      const reps = e.repsMin && e.repsMax ? `${e.repsMin}-${e.repsMax}` : e.reps;
      out.push([
        r.name, e.exerciseName || e.exercise, e.sets, reps,
        p?.currentWeightKg ? String(p.currentWeightKg).replace('.', ',') : '',
        e.restTime ?? '', p?.loadNote || '',
      ].map(csvCell).join(';'));
    }
  }
  return `﻿${out.join('\r\n')}\r\n`;
}

const TEMPLATE = `﻿Rutina;Ejercicio;Series;Repeticiones;Peso (kg);Descanso (s);Notas\r
Pierna;Sentadilla;4;8-10;60;120;\r
Pierna;Prensa de piernas;3;12;140;90;\r
Pierna;Curl femoral;3;10-12;35;60;\r
Empuje;Press banca;4;6-8;50;120;\r
Empuje;Press militar con mancuernas;3;10;14;90;por mancuerna\r
Empuje;Fondos;3;Al fallo;corporal;90;\r
`;

module.exports = {
  parseRoutineCsv, matchExercise, indexCatalog, routinesToCsv, customId, parseReps, parseWeight, toEnglish, norm, splitCsvLine, TEMPLATE,
};
