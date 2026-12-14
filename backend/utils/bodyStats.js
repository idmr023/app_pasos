// Peso y medidas (Sprint 8, fase 5a). Lógica pura, sin base de datos:
// validar un registro, tendencia del peso, ritmo de cambio, objetivo e IMC.
// Ver docs/BODY.md.
//
// Tendencia: media móvil exponencial al estilo "Hacker's Diet" (α = 0,1 por
// día). Un pesaje suelto sube o baja 1–2 kg por agua y sal; la tendencia no.
// Si faltan días se aplica el decaimiento de esos días: α = 1 − 0,9^días.

const DAY_MS = 86400000;
const ALPHA = 0.1;

// Campos de medidas (cm) y sus límites. El orden es el de la pantalla.
const MEASURES = {
  waistCm: { label: 'Cintura', min: 30, max: 250 },
  hipCm: { label: 'Cadera', min: 30, max: 250 },
  chestCm: { label: 'Pecho', min: 30, max: 250 },
  armCm: { label: 'Brazo', min: 10, max: 100 },
  thighCm: { label: 'Muslo', min: 20, max: 150 },
};

const LIMITS = {
  weightKg: { min: 25, max: 350 },
  bodyFatPct: { min: 3, max: 70 },
  ...MEASURES,
};

const DATE_RE = /^\d{4}-\d{2}-\d{2}$/;

function isDate(s) {
  if (typeof s !== 'string' || !DATE_RE.test(s)) return false;
  const d = new Date(`${s}T00:00:00Z`);
  return !Number.isNaN(d.getTime()) && d.toISOString().slice(0, 10) === s;
}

function dayNum(s) {
  return Math.round(new Date(`${s}T00:00:00Z`).getTime() / DAY_MS);
}

function addDays(s, n) {
  return new Date(new Date(`${s}T00:00:00Z`).getTime() + n * DAY_MS).toISOString().slice(0, 10);
}

function round(n, d = 1) {
  const f = 10 ** d;
  return Math.round(n * f) / f;
}

function num(v) {
  if (v === null || v === undefined || v === '') return null;
  const n = typeof v === 'string' ? Number(v.replace(',', '.')) : Number(v);
  return Number.isFinite(n) ? n : NaN;
}

/**
 * Valida un registro del cuerpo. `date` (YYYY-MM-DD) no puede ser futura
 * respecto de `today`. Al menos un valor. Devuelve el registro limpio; un
 * campo vacío queda en `null` (sirve para borrar ese valor al editar).
 */
function normalizeEntry(body = {}, { today } = {}) {
  const date = body.date ?? today;
  if (!isDate(date)) throw new Error('Fecha inválida (usa AAAA-MM-DD)');
  if (today && date > today) throw new Error('La fecha no puede ser futura');
  const out = { date };
  let count = 0;
  for (const [k, lim] of Object.entries(LIMITS)) {
    const v = num(body[k]);
    if (Number.isNaN(v)) throw new Error(`Valor inválido en ${k}`);
    if (v !== null && (v < lim.min || v > lim.max)) {
      const name = k === 'weightKg' ? 'El peso' : k === 'bodyFatPct' ? 'La grasa corporal' : `${lim.label}`;
      throw new Error(`${name} debe estar entre ${lim.min} y ${lim.max}`);
    }
    out[k] = v === null ? null : round(v, 1);
    if (v !== null) count++;
  }
  if (!count) throw new Error('Escribe al menos el peso o una medida');
  out.note = typeof body.note === 'string' ? body.note.trim().slice(0, 140) : '';
  return out;
}

/**
 * Serie de peso con tendencia. `entries` en cualquier orden; solo cuentan
 * las que tienen peso. → [{ date, weightKg, trend }] por fecha ascendente.
 */
function trendSeries(entries) {
  const pts = entries
    .filter((e) => Number.isFinite(e.weightKg) && isDate(e.date))
    .sort((a, b) => (a.date < b.date ? -1 : a.date > b.date ? 1 : 0));
  const out = [];
  let trend = null;
  let prev = null;
  for (const e of pts) {
    if (trend === null) trend = e.weightKg;
    else {
      const gap = Math.max(1, dayNum(e.date) - dayNum(prev));
      const a = 1 - (1 - ALPHA) ** gap;
      trend += a * (e.weightKg - trend);
    }
    prev = e.date;
    out.push({ date: e.date, weightKg: e.weightKg, trend: round(trend, 2) });
  }
  return out;
}

/**
 * Ritmo de cambio en kg/semana: pendiente (mínimos cuadrados) de la tendencia
 * en los últimos `days` días. Necesita ≥ 3 pesajes que abarquen ≥ 7 días.
 */
function weeklyRate(series, today, days = 28) {
  const from = addDays(today, -days);
  const pts = series.filter((p) => p.date >= from && p.date <= today);
  if (pts.length < 3) return null;
  const xs = pts.map((p) => dayNum(p.date));
  if (xs[xs.length - 1] - xs[0] < 7) return null;
  const n = pts.length;
  const mx = xs.reduce((s, x) => s + x, 0) / n;
  const my = pts.reduce((s, p) => s + p.trend, 0) / n;
  let sxy = 0;
  let sxx = 0;
  for (let i = 0; i < n; i++) {
    sxy += (xs[i] - mx) * (pts[i].trend - my);
    sxx += (xs[i] - mx) ** 2;
  }
  return sxx ? round((sxy / sxx) * 7, 2) : null;
}

function bmi(weightKg, heightCm) {
  if (!Number.isFinite(weightKg) || !Number.isFinite(heightCm) || heightCm < 100 || heightCm > 250) return null;
  const m = heightCm / 100;
  return round(weightKg / (m * m), 1);
}

function bmiLabel(v) {
  if (v == null) return null;
  return v < 18.5 ? 'bajo' : v < 25 ? 'normal' : v < 30 ? 'sobrepeso' : 'obesidad';
}

/**
 * Objetivo de peso: cuánto falta y, al ritmo actual, cuándo se llega.
 * `eta` es null si el ritmo va en contra, es casi cero o tardaría > 2 años.
 */
function goalProgress({ current, start, goalKg, goalDate, rate, today }) {
  if (!Number.isFinite(goalKg) || !Number.isFinite(current)) return null;
  const remaining = round(goalKg - current, 1);
  const direction = remaining < 0 ? 'lose' : 'gain';
  const reached = Math.abs(remaining) < 0.3;
  let percent = null;
  if (Number.isFinite(start) && Math.abs(goalKg - start) >= 0.3) {
    percent = Math.max(0, Math.min(100, Math.round(((start - current) / (start - goalKg)) * 100)));
  }
  let eta = null;
  let onTrack = null;
  if (!reached && rate != null && Math.abs(rate) >= 0.05 && Math.sign(rate) === Math.sign(remaining)) {
    const weeks = remaining / rate;
    if (weeks <= 104) eta = addDays(today, Math.ceil(weeks * 7));
  }
  if (!reached && goalDate && isDate(goalDate)) onTrack = eta != null && eta <= goalDate;
  // Ritmo necesario para llegar a la fecha (kg/semana), si hay fecha futura.
  let neededRate = null;
  if (!reached && goalDate && isDate(goalDate) && goalDate > today) {
    neededRate = round(remaining / ((dayNum(goalDate) - dayNum(today)) / 7), 2);
  }
  return { goalKg, goalDate: goalDate || null, remaining, direction, reached, percent, eta, onTrack, neededRate };
}

/**
 * Aviso de salud según el ritmo. Para un corredor, bajar > 1 % del peso por
 * semana cuesta rendimiento y aumenta el riesgo de lesión; subir > 0,5
 * kg/semana suele ser grasa, no músculo.
 */
function rateWarning(rate, weightKg, neededRate) {
  const pct = (r) => (Number.isFinite(weightKg) && weightKg > 0 ? (-r / weightKg) * 100 : 0);
  if (rate != null && rate < 0 && pct(rate) > 1) {
    return 'Bajas más del 1 % de tu peso por semana: a ese ritmo pierdes músculo y rendimiento. Come un poco más los días de fondo.';
  }
  if (rate != null && rate > 0.5) {
    return 'Subes más de 0,5 kg por semana: si buscas músculo, con 0,25 kg basta.';
  }
  if (neededRate != null && neededRate < 0 && pct(neededRate) > 1) {
    return 'Para llegar a tu fecha tendrías que bajar más del 1 % por semana. Mejor mueve la fecha.';
  }
  return null;
}

/** Medidas: último valor y cambio contra ~30 días antes (o el primero). */
function measureSummary(entries, today) {
  const sorted = [...entries].sort((a, b) => (a.date < b.date ? -1 : 1));
  const from = addDays(today, -30);
  const out = [];
  for (const [k, def] of Object.entries(MEASURES)) {
    const vals = sorted.filter((e) => Number.isFinite(e[k]));
    if (!vals.length) continue;
    const last = vals[vals.length - 1];
    const base = [...vals].reverse().find((e) => e.date <= from) || vals[0];
    out.push({
      key: k,
      label: def.label,
      value: last[k],
      date: last.date,
      change: base === last ? null : round(last[k] - base[k], 1),
      since: base === last ? null : base.date,
    });
  }
  const fat = sorted.filter((e) => Number.isFinite(e.bodyFatPct));
  if (fat.length) {
    const last = fat[fat.length - 1];
    const base = [...fat].reverse().find((e) => e.date <= from) || fat[0];
    out.unshift({
      key: 'bodyFatPct',
      label: 'Grasa corporal',
      value: last.bodyFatPct,
      date: last.date,
      change: base === last ? null : round(last.bodyFatPct - base.bodyFatPct, 1),
      since: base === last ? null : base.date,
    });
  }
  return out;
}

/** Cambio de la tendencia contra `days` días atrás (el punto más cercano anterior). */
function trendChange(series, today, days) {
  if (series.length < 2) return null;
  const last = series[series.length - 1];
  const from = addDays(today, -days);
  const base = [...series].reverse().find((p) => p.date <= from);
  if (!base || base === last) return null;
  return round(last.trend - base.trend, 1);
}

/**
 * Resumen para la pantalla y para el coach.
 * `entries`: [{ date, weightKg, bodyFatPct, waistCm, … }].
 * `profile`: { heightCm, goalWeightKg, goalDate, goalStartKg }.
 */
function bodySummary(entries, profile = {}, today) {
  const series = trendSeries(entries);
  const last = series[series.length - 1] || null;
  const rate = weeklyRate(series, today);
  const current = last ? last.trend : null;
  const goal = goalProgress({
    current,
    start: profile.goalStartKg,
    goalKg: profile.goalWeightKg,
    goalDate: profile.goalDate,
    rate,
    today,
  });
  const b = bmi(last?.weightKg, profile.heightCm);
  return {
    latest: last ? { date: last.date, weightKg: last.weightKg } : null,
    trend: current,
    change7: trendChange(series, today, 7),
    change30: trendChange(series, today, 30),
    ratePerWeek: rate,
    bmi: b,
    bmiLabel: bmiLabel(b),
    goal,
    warning: last ? rateWarning(rate, last.trend, goal?.neededRate) : null,
    measures: measureSummary(entries, today),
    count: entries.length,
  };
}

module.exports = {
  MEASURES,
  LIMITS,
  isDate,
  addDays,
  normalizeEntry,
  trendSeries,
  weeklyRate,
  bmi,
  bmiLabel,
  goalProgress,
  rateWarning,
  measureSummary,
  bodySummary,
};
