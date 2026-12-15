// Importa un plan propio pegado desde una hoja de cálculo (Google Sheets,
// Excel, Claude Sheets…): una fila por sesión con fecha, tipo/descripción y
// km. Sirve para seguir "la hoja que manda" en vez del plan automático.

const MONTHS = { ene: 1, feb: 2, mar: 3, abr: 4, may: 5, jun: 6, jul: 7, ago: 8, sep: 9, set: 9, oct: 10, nov: 11, dic: 12 };
const DAY_MS = 86400000;

function pad(n) { return String(n).padStart(2, '0'); }
function iso(y, m, d) {
  const dt = new Date(Date.UTC(y, m - 1, d));
  if (dt.getUTCFullYear() !== y || dt.getUTCMonth() !== m - 1 || dt.getUTCDate() !== d) return null;
  return `${y}-${pad(m)}-${pad(d)}`;
}

/** Busca una fecha en una celda. Devuelve {y?, m, d} (y puede faltar). */
function findDate(cell) {
  const c = String(cell).trim().toLowerCase();
  let m = /^(\d{4})-(\d{1,2})-(\d{1,2})/.exec(c);
  if (m) return { y: +m[1], m: +m[2], d: +m[3] };
  m = /^(\d{1,2})[/.-](\d{1,2})(?:[/.-](\d{2,4}))?$/.exec(c);
  if (m) return { y: m[3] ? (m[3].length === 2 ? 2000 + +m[3] : +m[3]) : null, m: +m[2], d: +m[1] };
  m = /(?:^|\s)(\d{1,2})\s*(?:de\s+)?(ene|feb|mar|abr|may|jun|jul|ago|sep|set|oct|nov|dic)[a-z]*\.?(?:\s*(?:de\s+)?(\d{4}))?/.exec(c);
  if (m) return { y: m[3] ? +m[3] : null, m: MONTHS[m[2]], d: +m[1] };
  return null;
}

/** Tipo de sesión por palabras clave (en cualquier celda de la fila). */
function typeOf(text) {
  const t = text.toLowerCase();
  if (/marat[oó]n de|carrera|race\b|competencia/.test(t) && !/ritmo (de )?(marat|carrera)/.test(t)) return 'race';
  if (/descanso|rest\b|libre/.test(t)) return 'rest';
  if (/\bgym\b|gimnasio|fuerza|core|tren superior|piernas/.test(t) && !/rodaje|fondo|km/.test(t)) return 'gym';
  if (/fondo|largo|tirada|long/.test(t)) return 'long';
  if (/series|intervalo|cuestas|fartlek|calidad|pista|repeticiones|\d+\s*[x×]\s*\d+/.test(t)) return 'quality';
  if (/tempo|umbral|ritmo marat|ritmo carrera|progresivo/.test(t)) return 'tempo';
  if (/t[eé]cnica|drills|cambios de ritmo/.test(t)) return 'technique';
  if (/regenera|recupera/.test(t)) return 'recovery';
  if (/suave|rodaje|easy|trote|z2/.test(t)) return 'easy';
  return 'easy';
}

const TITLE = { race: 'Carrera', long: 'Fondo', tempo: 'Tempo', quality: 'Calidad', technique: 'Técnica + suave', recovery: 'Regenerativo', easy: 'Rodaje suave' };

function splitRow(line) {
  if (line.includes('\t')) return line.split('\t');
  if (line.includes(';')) return line.split(';');
  if (line.includes('|')) return line.split('|').filter((c, i, a) => !(c.trim() === '' && (i === 0 || i === a.length - 1)));
  return line.split(',');
}

/** km de la fila: celda con "km" o la última celda numérica razonable. */
function kmOf(cells, dateCellIdx) {
  for (const c of cells) {
    const m = /(\d+(?:[.,]\d+)?)\s*(?:k\b|km)/i.exec(c);
    if (m) return parseFloat(m[1].replace(',', '.'));
  }
  for (let i = cells.length - 1; i >= 0; i--) {
    if (i === dateCellIdx) continue;
    const c = cells[i].trim();
    if (/^\d+(?:[.,]\d+)?$/.test(c)) {
      const v = parseFloat(c.replace(',', '.'));
      if (v > 0 && v <= 60) return v;
    }
  }
  return null;
}

/**
 * @param {string} text  filas pegadas (TSV, CSV con ; o ,, o tabla markdown)
 * @param {object} opts  { defaultYear }
 * @returns {{ sessions: Array, skipped: Array<{line:number, text:string, reason:string}> }}
 */
function parsePlanTable(text, { defaultYear = new Date().getUTCFullYear() } = {}) {
  const sessions = [];
  const skipped = [];
  const gymDays = [];
  let year = defaultYear;
  let lastMonth = null;
  const lines = String(text || '').split(/\r?\n/);
  lines.forEach((raw, i) => {
    const line = raw.trim();
    if (!line || /^[-|:\s]+$/.test(line)) return;
    const cells = splitRow(line).map((c) => c.trim());
    let found = null;
    let idx = -1;
    for (let k = 0; k < cells.length && !found; k++) {
      found = findDate(cells[k]);
      if (found) idx = k;
    }
    if (!found) {
      if (sessions.length || /\d/.test(line)) skipped.push({ line: i + 1, text: line.slice(0, 80), reason: 'sin fecha' });
      return;
    }
    if (found.y) year = found.y;
    else if (lastMonth && found.m < lastMonth) year += 1; // pasó de dic a ene
    lastMonth = found.m;
    const date = iso(found.y || year, found.m, found.d);
    if (!date) { skipped.push({ line: i + 1, text: line.slice(0, 80), reason: 'fecha inválida' }); return; }
    const rest = cells.filter((_, k) => k !== idx).join(' ').trim();
    const type = typeOf(rest);
    if (type === 'rest') return;
    const weekday = /^(lun|mar|mi[eé]|jue|vie|s[aá]b|dom)[a-z]*\.?$/i;
    const description = cells.filter((_, k) => k !== idx).filter((c) => c && !/^\d+(?:[.,]\d+)?$/.test(c) && !weekday.test(c)).join(' · ').slice(0, 200);
    // Gimnasio: no es sesión de carrera, pero es día de entreno (no descanso).
    if (type === 'gym') { gymDays.push({ date, routine: description.slice(0, 60) || 'Gimnasio' }); return; }
    const km = kmOf(cells, idx);
    if (!km) { skipped.push({ line: i + 1, text: line.slice(0, 80), reason: 'sin km' }); return; }
    sessions.push({ date, type, distanceKm: Math.round(km * 10) / 10, title: TITLE[type], description });
  });
  // Una sesión por día: si hay dos, se suman.
  const byDate = new Map();
  for (const s of sessions) {
    const prev = byDate.get(s.date);
    if (!prev) byDate.set(s.date, s);
    else {
      prev.distanceKm = Math.round((prev.distanceKm + s.distanceKm) * 10) / 10;
      prev.description = [prev.description, s.description].filter(Boolean).join(' + ').slice(0, 200);
      if (s.type === 'long' || s.type === 'race') { prev.type = s.type; prev.title = s.title; }
    }
  }
  return { sessions: [...byDate.values()].sort((a, b) => (a.date < b.date ? -1 : 1)), skipped, gymDays: mergeGymDays(gymDays) };
}

/** Un registro por fecha; si hay dos rutinas el mismo día, se juntan. */
function mergeGymDays(list) {
  const byDate = new Map();
  for (const g of list || []) {
    if (!g || !/^\d{4}-\d{2}-\d{2}$/.test(g.date)) continue;
    const name = String(g.routine || g.gym || 'Gimnasio').trim().slice(0, 60) || 'Gimnasio';
    const prev = byDate.get(g.date);
    if (!prev) byDate.set(g.date, { date: g.date, routine: name });
    else if (!prev.routine.split(' + ').includes(name)) prev.routine = `${prev.routine} + ${name}`.slice(0, 60);
  }
  return [...byDate.values()].sort((a, b) => (a.date < b.date ? -1 : 1));
}

function mondayStr(dateStr) {
  const d = new Date(`${dateStr}T00:00:00Z`);
  const dow = (d.getUTCDay() + 6) % 7;
  return new Date(d.getTime() - dow * DAY_MS).toISOString().slice(0, 10);
}

/** Arma el documento TrainingPlan a partir de las sesiones importadas. */
function buildImportedPlan(sessions, { raceDate, goalKm, goalLabel, gymDays = [] } = {}) {
  if (!sessions.length) throw new Error('No encontré sesiones con fecha y km');
  const race = sessions.filter((s) => s.type === 'race').pop();
  const end = raceDate || race?.date || sessions[sessions.length - 1].date;
  const start = sessions[0].date;
  const firstMonday = mondayStr(start);
  const weekIdx = (d) => Math.round((Date.parse(mondayStr(d)) - Date.parse(firstMonday)) / (7 * DAY_MS)) + 1;
  const weeksMap = new Map();
  const out = sessions.filter((s) => s.date <= end).map((s) => {
    const w = weekIdx(s.date);
    const wk = weeksMap.get(w) || { index: w, phase: 'custom', weekStart: mondayStr(s.date), targetKm: 0 };
    wk.targetKm = Math.round((wk.targetKm + s.distanceKm) * 10) / 10;
    weeksMap.set(w, wk);
    return { ...s, week: w, done: false };
  });
  const km = Number(goalKm) || race?.distanceKm || 42.2;
  return {
    goalKm: km,
    goalLabel: goalLabel || (km >= 42 ? 'Maratón' : km >= 21 ? 'Media maratón' : `${km}K`),
    startDate: start,
    raceDate: end,
    daysPerWeek: Math.round(out.length / Math.max(1, weeksMap.size)),
    weeks: [...weeksMap.values()].sort((a, b) => a.index - b.index),
    sessions: out,
    gymDays: mergeGymDays(gymDays).filter((g) => g.date >= mondayStr(start) && g.date <= end),
    source: 'imported',
  };
}

module.exports = { parsePlanTable, buildImportedPlan, mergeGymDays, findDate, typeOf };
