// Rutinas de resistencia (correr, trail, bici, natación): validar, resumir
// ("15 min suave · 6 × 800 m @ 4:30 (rec 2 min) · 10 min suave"; en natación
// "8 × 100 m libre @ 1:45 (cada 2:00)"), estimar km/tiempo y medir el progreso
// de la misma rutina hecha varias veces. Funciones puras. Ver docs/TRAINING.md.

const TYPES = ['easy', 'long', 'tempo', 'intervals', 'fartlek', 'hills', 'recovery', 'race', 'technique', 'other'];
const KINDS = ['warmup', 'run', 'interval', 'cooldown', 'drill'];
const SPORTS = ['run', 'trail', 'ride', 'swim'];
const SPORT_ES = { run: 'Correr', trail: 'Trail', ride: 'Bici', swim: 'Natación' };
// Natación: estilos y material.
const STROKES = ['free', 'back', 'breast', 'fly', 'im', 'kick', 'choice'];
const STROKE_ES = { free: 'libre', back: 'espalda', breast: 'pecho', fly: 'mariposa', im: 'combinado', kick: 'patada', choice: 'a elección' };
const EQUIPMENT = ['pull', 'board', 'fins', 'paddles', 'snorkel'];
const EQUIPMENT_ES = { pull: 'pull', board: 'tabla', fins: 'aletas', paddles: 'palas', snorkel: 'snorkel' };
// Ritmos por defecto cuando el paso no trae objetivo (min/km).
const DEFAULT_RIDE_KMH = 25;
const DEFAULT_SWIM_PER100 = 2; // 2:00 / 100 m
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
  const sport = SPORTS.includes(b.sport) ? b.sport : 'run';
  const swim = sport === 'swim';
  const poolLengthM = swim && [25, 50].includes(Number(b.poolLengthM)) ? Number(b.poolLengthM) : null;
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
      elevationGainM: sport === 'trail' || sport === 'ride' ? num(s.elevationGainM, 1, 5000) : null,
      stroke: swim && STROKES.includes(s.stroke) ? s.stroke : '',
      equipment: swim && Array.isArray(s.equipment) ? [...new Set(s.equipment.filter((e) => EQUIPMENT.includes(e)))] : [],
      sendOffSec: swim && kind === 'interval' ? num(s.sendOffSec, 10, 900) : null,
    };
    if (step.sendOffSec != null) step.sendOffSec = Math.round(step.sendOffSec);
    if (step.elevationGainM != null) step.elevationGainM = Math.round(step.elevationGainM);
    if (step.distanceKm == null && step.durationMin == null) return { error: 'Cada paso necesita distancia o tiempo' };
    steps.push(step);
  }
  return { value: { name, type, sport, poolLengthM, steps, notes: str(b.notes, 500) } };
}

const fmtDist = (km) => (km < 1 ? `${Math.round(km * 1000)} m` : `${String(Math.round(km * 100) / 100).replace('.', ',')} km`);
const fmtMeters = (km) => `${Math.round(km * 1000)} m`;
const fmtMin = (m) => (m < 1 ? `${Math.round(m * 60)} s` : `${String(Math.round(m * 10) / 10).replace('.', ',')} min`);
const fmtClock = (sec) => `${Math.floor(sec / 60)}:${String(Math.round(sec % 60)).padStart(2, '0')}`;
const KIND_ES = { warmup: 'calentamiento', run: '', cooldown: 'enfriamiento', drill: 'técnica' };

/** Texto corto de la rutina. `sport` cambia unidades y detalles. */
function summarize(steps = [], sport = 'run') {
  const swim = sport === 'swim';
  const amount = (km, min) => (km != null ? (swim ? fmtMeters(km) : fmtDist(km)) : fmtMin(min));
  const extras = (s) => {
    const out = [];
    if (swim && s.stroke) out.push(STROKE_ES[s.stroke]);
    if (swim && s.equipment?.length) out.push(`con ${s.equipment.map((e) => EQUIPMENT_ES[e] || e).join(' + ')}`);
    return out.length ? ` ${out.join(' ')}` : '';
  };
  const gain = (s) => (s.elevationGainM ? ` D+ ${s.elevationGainM} m` : '');
  return steps.map((s) => {
    if (s.kind === 'interval') {
      const rest = s.restDistanceKm != null || s.restDurationMin != null
        ? ` (rec ${amount(s.restDistanceKm, s.restDurationMin)}${s.restTarget ? ` ${s.restTarget}` : ''})`
        : '';
      const sendOff = swim && s.sendOffSec ? ` (cada ${fmtClock(s.sendOffSec)})` : '';
      return `${s.repeat} × ${amount(s.distanceKm, s.durationMin)}${extras(s)}${s.target ? ` @ ${s.target}` : ''}${gain(s)}${sendOff || rest}`;
    }
    const label = KIND_ES[s.kind];
    return `${amount(s.distanceKm, s.durationMin)}${label ? ` ${label}` : ''}${extras(s)}${s.target ? ` @ ${s.target}` : ''}${gain(s)}`;
  }).join(' · ');
}

const paceToMin = (p) => {
  const m = /^(\d{1,2}):(\d{2})/.exec(String(p || '').trim());
  return m ? +m[1] + +m[2] / 60 : null;
};

/** "28 km/h" o "28kmh" → km/h. */
const speedOf = (t) => {
  const m = /(\d{1,2}(?:[.,]\d)?)\s*km\s*\/?\s*h/i.exec(String(t || ''));
  return m ? Number(m[1].replace(',', '.')) : null;
};

/**
 * Ritmo en min/km de un paso según el deporte y su objetivo.
 * Correr: "4:30" = min/km. Trail: igual, por defecto suave × 1,25.
 * Bici: "28 km/h". Natación: "1:45" = por 100 m.
 */
function paceFor(target, sport, easyPace) {
  if (sport === 'ride') {
    const v = speedOf(target);
    return 60 / (v > 0 ? v : DEFAULT_RIDE_KMH);
  }
  if (sport === 'swim') return (paceToMin(target) || DEFAULT_SWIM_PER100) * 10;
  const p = paceToMin(target);
  if (p) return p;
  return sport === 'trail' ? easyPace * 1.25 : easyPace;
}

/**
 * Km y minutos aproximados. Sin objetivo en el paso usa `easyPace` (min/km,
 * por defecto 6:30) al correr, 25 km/h en bici y 2:00/100 m al nadar. En
 * natación, "sales cada" fija el tiempo de cada repetición (descanso incluido).
 * En trail y bici, cada 100 m de D+ suma el tiempo de 1 km (trail) o 1 km de bici.
 */
function estimate(steps = [], easyPace = 6.5, sport = 'run') {
  let km = 0;
  let min = 0;
  const add = (dKm, dMin, target) => {
    const pace = paceFor(target, sport, easyPace);
    if (dKm != null) { km += dKm; min += dMin ?? dKm * pace; } else if (dMin != null) { min += dMin; km += dMin / pace; }
  };
  for (const s of steps) {
    const n = s.kind === 'interval' ? s.repeat || 1 : 1;
    const sendOffMin = sport === 'swim' && s.kind === 'interval' && s.sendOffSec ? s.sendOffSec / 60 : null;
    for (let i = 0; i < n; i++) {
      if (sendOffMin != null) {
        if (s.distanceKm != null) km += s.distanceKm; else km += (s.durationMin || 0) / paceFor(s.target, sport, easyPace);
        min += sendOffMin;
        continue;
      }
      add(s.distanceKm, s.durationMin, s.target);
      if (s.kind === 'interval' && i < n - 1) add(s.restDistanceKm, s.restDurationMin, null);
    }
    if (s.elevationGainM && (sport === 'trail' || sport === 'ride')) {
      min += (s.elevationGainM / 100) * paceFor(s.target, sport, easyPace) * n;
    }
  }
  return { km: Math.round(km * (sport === 'swim' ? 1000 : 10)) / (sport === 'swim' ? 1000 : 10), min: Math.round(min) };
}

const fmtPace = (m) => {
  if (!(m > 0)) return '—';
  const s = Math.round(m * 60);
  return `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}`;
};

// Umbrales de "mejora" en segundos de la unidad de ritmo de cada deporte.
const PROGRESS_UNIT = {
  run: { per: 1, unit: '/km', small: 5, big: 10 },
  trail: { per: 1, unit: '/km', small: 5, big: 10 },
  ride: { per: 1, unit: '/km', small: 3, big: 6 },
  swim: { per: 0.1, unit: '/100 m', small: 2, big: 4 },
};
const fmtSpeed = (paceMinKm) => `${String(Math.round((60 / paceMinKm) * 10) / 10).replace('.', ',')} km/h`;

/**
 * Historial de la rutina y tendencia (primeras vs últimas veces).
 * sessions: TrainingSession lean ordenadas por fecha (cualquiera).
 * sport: el de la rutina; en bici la tendencia sale en km/h y al nadar por 100 m.
 * → { history[{_id, date, title, km, paceMinKm, avgHr, rpe, feeling, source}], trend: {text, paceDeltaSec, hrDelta} | null }
 * `paceDeltaSec` va en la unidad del deporte (s/km; al nadar s/100 m).
 */
function workoutProgress(sessions = [], sport = 'run') {
  const u = PROGRESS_UNIT[sport] || PROGRESS_UNIT.run;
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
  const paceDeltaSec = Math.round((p1 - p0) * 60 * u.per);
  const hrDelta = h0 != null && h1 != null ? Math.round(h1 - h0) : null;
  const parts = [sport === 'ride'
    ? `Velocidad ${fmtSpeed(p0)} → ${fmtSpeed(p1)}`
    : `Ritmo ${fmtPace(p0 * u.per)} → ${fmtPace(p1 * u.per)}${u.unit} (${paceDeltaSec <= 0 ? '−' : '+'}${Math.abs(paceDeltaSec)} s)`];
  if (hrDelta != null) parts.push(`FC ${Math.round(h0)} → ${Math.round(h1)} ppm`);
  else if (r0 != null && r1 != null) parts.push(`RPE ${r0.toFixed(1).replace('.', ',')} → ${r1.toFixed(1).replace('.', ',')}`);
  let verdict;
  const easier = (hrDelta != null && hrDelta <= 1) || (hrDelta == null && r0 != null && r1 != null && r1 <= r0);
  if (paceDeltaSec <= -u.small && easier) verdict = '📈 Mejoras: más rápido con el mismo esfuerzo o menos.';
  else if (paceDeltaSec <= -u.small) verdict = '📈 Más rápido, pero también con más esfuerzo: ojo con convertir los suaves en tempo.';
  else if (paceDeltaSec < u.small && hrDelta != null && hrDelta <= -3) verdict = '📈 Mismo ritmo con menos pulso: estás más en forma.';
  else if (paceDeltaSec >= u.big && hrDelta != null && hrDelta >= 3) verdict = '📉 Más lento y con más pulso: puede ser cansancio, calor o poco descanso.';
  else verdict = '➡️ Estable.';
  return { history, trend: { text: `${parts.join(' · ')}. ${verdict}`, paceDeltaSec, hrDelta, times: withPace.length } };
}

module.exports = {
  sanitizeWorkout, summarize, estimate, workoutProgress, SESSION_TYPE, TYPE_ES, TYPES, paceToMin,
  SPORTS, SPORT_ES, STROKES, STROKE_ES, EQUIPMENT, EQUIPMENT_ES, speedOf,
};
