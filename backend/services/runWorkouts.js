// Rutinas de correr: validar, resumir ("15 min suave · 6 × 800 m @ 4:30 (rec 2
// min) · 10 min suave"), estimar km/tiempo y medir el progreso de la misma
// rutina hecha varias veces. Funciones puras. Ver docs/TRAINING.md.

const TYPES = ['easy', 'long', 'tempo', 'intervals', 'fartlek', 'hills', 'recovery', 'race', 'technique', 'other'];
const KINDS = ['warmup', 'run', 'interval', 'cooldown'];
const TYPE_ES = {
  easy: 'Rodaje suave', long: 'Fondo', tempo: 'Tempo', intervals: 'Series', fartlek: 'Fartlek', hills: 'Cuestas',
  recovery: 'Regenerativo', race: 'Carrera', technique: 'Técnica', other: 'Otro',
};
// Tipo de la sesión de Entrenamiento según la rutina.
const SESSION_TYPE = { easy: 'easy', technique: 'easy', long: 'long', tempo: 'tempo', intervals: 'intervals', fartlek: 'intervals', hills: 'intervals', recovery: 'recovery', race: 'race', other: 'auto' };

const num = (v, lo, hi) => {
  if (v === null || v === undefined || v === '') return null;
  const n = Number(String(v).replace(',', '.'));
  return Number.isFinite(n) && n >= lo && n <= hi ? Math.round(n * 1000) / 1000 : null;
};
const str = (v, max) => String(v ?? '').trim().slice(0, max);

/** Valida el cuerpo de POST/PUT. → {value} | {error} */
function sanitizeWorkout(b = {}) {
  const name = str(b.name, 60);
  if (!name) return { error: 'Ponle nombre a la rutina' };
  const type = TYPES.includes(b.type) ? b.type : 'easy';
  if (!Array.isArray(b.steps) || !b.steps.length) return { error: 'Agrega al menos un paso' };
  if (b.steps.length > 30) return { error: 'Máximo 30 pasos' };
  const steps = [];
  for (const s of b.steps) {
    const kind = KINDS.includes(s?.kind) ? s.kind : null;
    if (!kind) return { error: 'Paso inválido' };
    const step = {
      kind,
      repeat: kind === 'interval' ? Math.round(num(s.repeat, 1, 50) || 1) : 1,
      distanceKm: num(s.distanceKm, 0.01, 100),
      durationMin: num(s.durationMin, 0.05, 600),
      target: str(s.target, 40),
      restDistanceKm: kind === 'interval' ? num(s.restDistanceKm, 0.01, 10) : null,
      restDurationMin: kind === 'interval' ? num(s.restDurationMin, 0.05, 30) : null,
      restTarget: kind === 'interval' ? str(s.restTarget, 40) : '',
      note: str(s.note, 120),
    };
    if (step.distanceKm == null && step.durationMin == null) return { error: 'Cada paso necesita distancia o tiempo' };
    steps.push(step);
  }
  return { value: { name, type, steps, notes: str(b.notes, 500) } };
}

const fmtDist = (km) => (km < 1 ? `${Math.round(km * 1000)} m` : `${String(Math.round(km * 100) / 100).replace('.', ',')} km`);
const fmtMin = (m) => (m < 1 ? `${Math.round(m * 60)} s` : `${String(Math.round(m * 10) / 10).replace('.', ',')} min`);
const amount = (km, min) => (km != null ? fmtDist(km) : fmtMin(min));
const KIND_ES = { warmup: 'calentamiento', run: '', cooldown: 'enfriamiento' };

/** Texto corto de la rutina. */
function summarize(steps = []) {
  return steps.map((s) => {
    if (s.kind === 'interval') {
      const rest = s.restDistanceKm != null || s.restDurationMin != null
        ? ` (rec ${amount(s.restDistanceKm, s.restDurationMin)}${s.restTarget ? ` ${s.restTarget}` : ''})`
        : '';
      return `${s.repeat} × ${amount(s.distanceKm, s.durationMin)}${s.target ? ` @ ${s.target}` : ''}${rest}`;
    }
    const label = KIND_ES[s.kind];
    return `${amount(s.distanceKm, s.durationMin)}${label ? ` ${label}` : ''}${s.target ? ` @ ${s.target}` : ''}`;
  }).join(' · ');
}

const paceToMin = (p) => {
  const m = /^(\d{1,2}):(\d{2})/.exec(String(p || '').trim());
  return m ? +m[1] + +m[2] / 60 : null;
};

/**
 * Km y minutos aproximados. Sin ritmo en el paso, usa `easyPace` (min/km,
 * por defecto 6:30) para convertir tiempo ↔ distancia.
 */
function estimate(steps = [], easyPace = 6.5) {
  let km = 0;
  let min = 0;
  const add = (dKm, dMin, target) => {
    const pace = paceToMin(target) || easyPace;
    if (dKm != null) { km += dKm; min += dMin ?? dKm * pace; } else if (dMin != null) { min += dMin; km += dMin / pace; }
  };
  for (const s of steps) {
    const n = s.kind === 'interval' ? s.repeat || 1 : 1;
    for (let i = 0; i < n; i++) {
      add(s.distanceKm, s.durationMin, s.target);
      if (s.kind === 'interval' && i < n - 1) add(s.restDistanceKm, s.restDurationMin, null);
    }
  }
  return { km: Math.round(km * 10) / 10, min: Math.round(min) };
}

const fmtPace = (m) => {
  if (!(m > 0)) return '—';
  const s = Math.round(m * 60);
  return `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}`;
};

/**
 * Historial de la rutina y tendencia (primeras vs últimas veces).
 * sessions: TrainingSession lean ordenadas por fecha (cualquiera).
 * → { history[{_id, date, title, km, paceMinKm, avgHr, rpe, feeling, source}], trend: {text, paceDeltaSec, hrDelta} | null }
 */
function workoutProgress(sessions = []) {
  const history = [...sessions]
    .sort((a, b) => new Date(a.startDate) - new Date(b.startDate))
    .map((s) => {
      const km = (s.distance || 0) / 1000;
      return {
        _id: s._id,
        date: s.startDate,
        title: s.title,
        km: Math.round(km * 100) / 100,
        paceMinKm: km > 0 && s.movingTime ? Math.round((s.movingTime / 60 / km) * 100) / 100 : null,
        avgHr: s.averageHeartRate || null,
        rpe: s.rpe ?? null,
        feeling: s.feeling ?? null,
        source: s.source,
      };
    });
  const withPace = history.filter((h) => h.paceMinKm);
  if (withPace.length < 2) return { history, trend: null };
  const half = Math.max(1, Math.floor(withPace.length / 2));
  const first = withPace.slice(0, half);
  const last = withPace.slice(-half);
  const avg = (arr, k) => {
    const v = arr.map((x) => x[k]).filter((x) => x != null);
    return v.length ? v.reduce((a, b) => a + b, 0) / v.length : null;
  };
  const p0 = avg(first, 'paceMinKm');
  const p1 = avg(last, 'paceMinKm');
  const h0 = avg(first, 'avgHr');
  const h1 = avg(last, 'avgHr');
  const r0 = avg(first, 'rpe');
  const r1 = avg(last, 'rpe');
  const paceDeltaSec = Math.round((p1 - p0) * 60);
  const hrDelta = h0 != null && h1 != null ? Math.round(h1 - h0) : null;
  const parts = [`Ritmo ${fmtPace(p0)} → ${fmtPace(p1)}/km (${paceDeltaSec <= 0 ? '−' : '+'}${Math.abs(paceDeltaSec)} s)`];
  if (hrDelta != null) parts.push(`FC ${Math.round(h0)} → ${Math.round(h1)} ppm`);
  else if (r0 != null && r1 != null) parts.push(`RPE ${r0.toFixed(1).replace('.', ',')} → ${r1.toFixed(1).replace('.', ',')}`);
  let verdict;
  const easier = (hrDelta != null && hrDelta <= 1) || (hrDelta == null && r0 != null && r1 != null && r1 <= r0);
  if (paceDeltaSec <= -5 && easier) verdict = '📈 Mejoras: más rápido con el mismo esfuerzo o menos.';
  else if (paceDeltaSec <= -5) verdict = '📈 Más rápido, pero también con más esfuerzo: ojo con convertir los suaves en tempo.';
  else if (paceDeltaSec < 5 && hrDelta != null && hrDelta <= -3) verdict = '📈 Mismo ritmo con menos pulso: estás más en forma.';
  else if (paceDeltaSec >= 10 && hrDelta != null && hrDelta >= 3) verdict = '📉 Más lento y con más pulso: puede ser cansancio, calor o poco descanso.';
  else verdict = '➡️ Estable.';
  return { history, trend: { text: `${parts.join(' · ')}. ${verdict}`, paceDeltaSec, hrDelta, times: withPace.length } };
}

module.exports = { sanitizeWorkout, summarize, estimate, workoutProgress, SESSION_TYPE, TYPE_ES, TYPES, paceToMin };
