// Coach semanal de maratón: decide seguir / mantener / bajar (o parar / no
// entrenar) con los mismos umbrales que muestra la app, ajusta la semana
// siguiente día por día y elige UNA cosa a vigilar. Funciones puras: las
// rutas (routes/coach.js) juntan los datos. Ver docs/RUNNING_COACH.md.
//
// Reglas (en orden de prioridad):
//   fiebre o síntomas del cuello para abajo      → no-entrenar
//   dolor ≥ 4/10, cambia la pisada o > 3 días    → parar (y fisio)
//   ACWR > 1,5 o TSB < −30 o riesgo "alto"*      → bajar ~25 %
//   ACWR 1,3–1,5 o TSB < −20                     → mantener el volumen
//   resto                                        → seguir la hoja
//   * el riesgo de Mi progreso solo cuenta lo grabado con la app: si hay datos
//     de Entrenamiento (Strava) y dicen otra cosa, mandan esos.

const DAY_MS = 86400000;
const DAY_NAMES = ['Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb', 'Dom'];
const MONTHS = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'];
const RUN_TYPES = new Set(['easy', 'long', 'tempo', 'intervals', 'race', 'quality', 'technique', 'recovery']);
const TYPE_LABEL = {
  easy: 'rodaje suave', long: 'fondo', tempo: 'tempo', intervals: 'series', quality: 'calidad',
  race: 'carrera', technique: 'técnica + suave', recovery: 'regenerativo', rest: 'descanso', gym: 'gym',
};

const VERDICT_TEXT = {
  'no-entrenar': 'NO ENTRENAR',
  parar: 'PARAR',
  bajar: 'BAJAR',
  mantener: 'MANTENER',
  seguir: 'SEGUIR',
};

const roundHalf = (n) => Math.round(n * 2) / 2;
const fmtNum = (n, d = 1) => String(Math.round(n * 10 ** d) / 10 ** d).replace('.', ',');

function parseDay(str) {
  const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(String(str || ''));
  return m ? new Date(Date.UTC(+m[1], +m[2] - 1, +m[3])) : null;
}
function dayStr(d) { return d.toISOString().slice(0, 10); }
function addDays(str, n) { return dayStr(new Date(parseDay(str).getTime() + n * DAY_MS)); }
function weekdayIdx(str) { return (parseDay(str).getUTCDay() + 6) % 7; } // 0 = lunes
function dayLabel(str) {
  const d = parseDay(str);
  return `${DAY_NAMES[weekdayIdx(str)]} ${d.getUTCDate()} ${MONTHS[d.getUTCMonth()]}`;
}
function mondayOf(str) { return addDays(str, -weekdayIdx(str)); }

function isRun(s) { return s && RUN_TYPES.has(s.type) && (s.distanceKm || 0) > 0; }

function paceRange(r) { return Array.isArray(r) && r.length === 2 ? `${r[0]}–${r[1]}/km` : null; }

/** Umbral de "vas rápido" en un rodaje: explícito, o FC suave máx + 5. */
function fastHrOf(profile) {
  if (profile?.fastHr) return profile.fastHr;
  if (profile?.easyHrMax) return profile.easyHrMax + 5;
  return null;
}

function injuryName(inj) {
  if (!inj) return 'la molestia';
  const side = inj.side && inj.side !== 'na' ? ` ${inj.side}` : '';
  return `${inj.zone}${side}`;
}

/** Evalúa el dolor y la salud del check-in. */
function healthFlags(checkin, profile) {
  const pains = (checkin?.pains || []).filter((p) => p && p.level != null);
  const byId = new Map((profile?.injuries || []).map((i) => [String(i._id), i]));
  const name = (p) => p.label || injuryName(byId.get(String(p.injuryId)));
  const stop = pains.filter((p) => p.level >= 4 || p.changesGait || (p.days || 0) > 3);
  const mild = pains.filter((p) => !stop.includes(p) && p.level >= 2);
  const sick = !!(checkin?.sick?.fever || checkin?.sick?.belowNeck);
  return { pains, stop, mild, sick, name };
}

/**
 * Decide el veredicto.
 * @param {object} input { training: {acwr, tsb, ...}|null, injuryRisk: {level}|null, checkin, profile }
 */
function decideVerdict(input) {
  const { training, injuryRisk, checkin, profile } = input;
  const reasons = [];
  const h = healthFlags(checkin, profile);

  if (h.sick) {
    const what = checkin.sick.fever ? 'fiebre' : 'síntomas del cuello para abajo';
    return { verdict: 'no-entrenar', why: `tienes ${what}: no se entrena hasta estar 48 h sin síntomas.`, reasons: [`Salud: ${what}.`] };
  }
  if (h.stop.length) {
    const p = h.stop[0];
    const parts = [];
    if (p.level >= 4) parts.push(`${p.level}/10`);
    if (p.changesGait) parts.push('te cambia la pisada');
    if ((p.days || 0) > 3) parts.push(`lleva ${p.days} días`);
    return { verdict: 'parar', why: `dolor en ${h.name(p)} (${parts.join(', ')}): paras de correr y vas al fisio.`, reasons: [`Dolor: ${h.name(p)} ${parts.join(', ')}.`] };
  }

  const acwr = training?.acwr ?? null;
  const tsb = training?.tsb ?? null;
  const hasTraining = acwr != null || tsb != null;
  const risk = injuryRisk?.level || null;
  if (acwr != null) reasons.push(`ACWR ${fmtNum(acwr, 2)}`);
  if (tsb != null) reasons.push(`TSB ${fmtNum(tsb)}`);
  if (risk && risk !== 'unknown') reasons.push(`riesgo ${riskLabel(risk)} en Mi progreso`);

  const trainingSaysHigh = (acwr != null && acwr > 1.5) || (tsb != null && tsb < -30);
  // Riesgo "alto" de Mi progreso: cuenta si no hay datos de Entrenamiento o si no se contradicen.
  const riskCounts = risk === 'high' && (!hasTraining || trainingSaysHigh || (acwr != null && acwr > 1.3) || (tsb != null && tsb < -20));
  if (trainingSaysHigh || riskCounts) {
    const cause = acwr != null && acwr > 1.5 ? `ACWR ${fmtNum(acwr, 2)} (> 1,5)`
      : tsb != null && tsb < -30 ? `TSB ${fmtNum(tsb)} (< −30)`
        : 'riesgo de lesión alto en Mi progreso';
    return { verdict: 'bajar', why: `${cause}: bajas ~25 % esta semana.`, reasons };
  }
  if (risk === 'high' && hasTraining) reasons.push('Mi progreso marca riesgo alto, pero Entrenamiento (más completo) no: mando lo de Entrenamiento.');

  if ((acwr != null && acwr > 1.3) || (tsb != null && tsb < -20)) {
    const cause = acwr != null && acwr > 1.3 ? `ACWR ${fmtNum(acwr, 2)} (1,3–1,5)` : `TSB ${fmtNum(tsb)} (< −20)`;
    return { verdict: 'mantener', why: `${cause}: mantienes el volumen, no subes.`, reasons };
  }
  if (!hasTraining) {
    return { verdict: 'seguir', why: 'sin datos de carga de Entrenamiento; sin dolor ni fiebre: sigues la hoja.', reasons: [...reasons, 'Faltan ACWR/TSB: importa tus sesiones de Strava.'] };
  }
  if (acwr != null && acwr < 0.8) {
    return { verdict: 'seguir', why: `ACWR ${fmtNum(acwr, 2)} (carga baja): sigues la hoja sin recuperar lo perdido.`, reasons };
  }
  return { verdict: 'seguir', why: `ACWR ${acwr != null ? fmtNum(acwr, 2) : '—'} y TSB ${tsb != null ? fmtNum(tsb) : '—'} en rango: sigues la hoja.`, reasons };
}

function riskLabel(level) {
  return { low: 'bajo', moderate: 'moderado', high: 'alto' }[level] || level;
}

/**
 * Ajusta la semana siguiente. Devuelve [{date, text}] solo con lo que cambia.
 */
function weekChanges(verdict, input) {
  const { nextWeekPlan = [], profile, checkin, kmDone, shoes = [] } = input;
  const plan = [...nextWeekPlan].sort((a, b) => (a.date < b.date ? -1 : 1));
  const changes = new Map(); // date → text
  const set = (date, text) => changes.set(date, text);
  const easyPace = paceRange(profile?.paces?.easy);
  const easyHr = profile?.easyHrMax ? `< ${profile.easyHrMax} ppm` : null;
  const easyTag = [easyPace, easyHr].filter(Boolean).join(', ');
  const runs = plan.filter(isRun);
  const long = runs.filter((s) => s.type === 'long').sort((a, b) => b.distanceKm - a.distanceKm)[0] || null;
  const template = profile?.weekTemplate || [];

  if (verdict === 'no-entrenar') {
    for (const s of runs) set(s.date, `${cap(TYPE_LABEL[s.type] || 'carrera')} ${fmtNum(s.distanceKm)} km → descanso. Con 48 h sin síntomas, como mucho suave 30–40 min.`);
    for (const e of checkin?.nextEvents || []) set(e.date, `${e.name}: la saltas.`);
    return toList(changes);
  }
  if (verdict === 'parar') {
    for (const s of runs) set(s.date, `${cap(TYPE_LABEL[s.type] || 'carrera')} ${fmtNum(s.distanceKm)} km → sin correr. Fisio${s === runs[0] ? ' esta semana' : ''}; bici o caminar solo si no duele.`);
    template.forEach((d, i) => {
      if (d?.kind === 'gym' && /pierna|pantorrilla|tobillo/i.test(d.label || '')) {
        const date = plan.length ? addDays(mondayOf(plan[0].date), i) : null;
        if (date) set(date, 'Gym sin carga en la pierna lesionada: lo que te deje el fisio + tren superior y core.');
      }
    });
    for (const e of checkin?.nextEvents || []) set(e.date, `${e.name}: la saltas.`);
    return toList(changes);
  }

  // Volumen
  let factor = 1;
  if (verdict === 'bajar') factor = 0.75;
  if (verdict === 'mantener') {
    const plannedNext = runs.reduce((a, s) => a + s.distanceKm, 0);
    if (kmDone > 0 && plannedNext > kmDone) factor = Math.max(0.6, kmDone / plannedNext);
  }
  if (factor < 1) {
    for (const s of runs) {
      if (s.type === 'race') continue;
      const km = roundHalf(s.distanceKm * factor);
      if (km >= s.distanceKm) continue;
      const tag = s.type === 'easy' || s.type === 'long' || s.type === 'recovery' ? (easyTag ? ` (${easyTag})` : '') : '';
      set(s.date, `${cap(TYPE_LABEL[s.type] || 'carrera')}: ${fmtNum(s.distanceKm)} → ${fmtNum(km)} km${tag}.`);
    }
  }

  // Días especiales del perfil (p. ej. cumpleaños 24K como fondo de la semana)
  const from = plan[0]?.date;
  const to = from ? addDays(mondayOf(from), 6) : null;
  for (const sd of profile?.specialDays || []) {
    if (!from || !sd.date || sd.date < mondayOf(from) || sd.date > to) continue;
    const there = plan.find((s) => s.date === sd.date);
    const km = roundHalf((sd.km || 0) * (sd.kind === 'long' && factor < 1 ? factor : 1));
    if (there && Math.abs((there.distanceKm || 0) - km) < 0.5) continue;
    set(sd.date, `${sd.label}: ${fmtNum(km)} km como ${TYPE_LABEL[sd.kind] || 'fondo'} de la semana${easyTag && sd.kind === 'long' ? ` (${easyTag})` : ''}.`);
    if (sd.kind === 'long' && long && long.date !== sd.date) set(long.date, `Fondo ${fmtNum(long.distanceKm)} km → descanso o suave corto (el fondo ya fue el ${dayLabel(sd.date)}).`);
  }

  // Carreras y eventos de la semana
  for (const e of checkin?.nextEvents || []) {
    if (!e.date) continue;
    const rule = eventAdvice(e, { verdict, profile, plan, long, factor, easyTag });
    for (const [date, text] of rule) set(date, text);
  }

  // Zapatillas en el límite: cambio antes del fondo
  const worn = shoes.filter((s) => s.active !== false && !s.retired && s.km >= (s.limitKm || 800));
  if (worn.length && long) {
    const prev = changes.get(long.date);
    set(long.date, `${prev ? `${prev} ` : ''}Antes del fondo, cambia de zapatillas: ${worn.map((s) => `${s.name} (${Math.round(s.km)} km)`).join(', ')} pasó los ${worn[0].limitKm || 800} km.`);
  }
  return toList(changes);
}

function eventAdvice(e, { verdict, profile, plan, long, factor, easyTag }) {
  const out = [];
  const rules = profile?.rules || {};
  const kneeDown = (profile?.injuries || []).some((i) => i.status !== 'resolved' && /bajad/i.test(i.worseWith || ''));
  const km = e.km || 0;
  const name = e.name || 'Carrera';
  const sameDay = plan.find((s) => s.date === e.date);

  if (e.kind === 'trail') {
    const after = (rules.asphaltFrom && e.date >= rules.asphaltFrom) || (rules.trailUntil && e.date > rules.trailUntil);
    if (after) {
      out.push([e.date, `${name} (trail): la saltas. Desde el ${fmtDate(rules.asphaltFrom || rules.trailUntil)} tus fondos son en asfalto.`]);
      return out;
    }
  }
  if (verdict === 'bajar' && long && km > long.distanceKm * factor + 0.5) {
    out.push([e.date, `${name} ${fmtNum(km)} km: la saltas esta semana (toca bajar).`]);
    return out;
  }
  const marathonPace = paceRange(profile?.paces?.marathon);
  const downhill = kneeDown && e.kind === 'trail' ? ' Camina las bajadas.' : '';
  if (long && km >= long.distanceKm * 0.6) {
    out.push([e.date, `${name} ${fmtNum(km)} km: la corres como tu fondo, suave${easyTag ? ` (${easyTag})` : ''}, sin competir.${downhill}`]);
    if (long.date !== e.date) out.push([long.date, `Fondo ${fmtNum(long.distanceKm)} km → descanso (el fondo es ${name}).`]);
  } else {
    const quality = plan.find((s) => ['quality', 'tempo', 'intervals'].includes(s.type));
    out.push([e.date, `${name} ${fmtNum(km)} km: la corres como calidad, como mucho a ritmo maratón${marathonPace ? ` (${marathonPace})` : ''}.${downhill}`]);
    if (quality && quality.date !== e.date) out.push([quality.date, `${cap(TYPE_LABEL[quality.type])} → rodaje suave ${fmtNum(quality.distanceKm)} km (la calidad es ${name}).`]);
  }
  if (sameDay && !isRun(sameDay) && sameDay.type === 'rest') {
    // la carrera cae en el día de descanso: el día siguiente pasa a descanso
    const next = plan.find((s) => s.date === addDays(e.date, 1));
    if (next && isRun(next) && next.type !== 'long') out.push([next.date, `${cap(TYPE_LABEL[next.type])} → descanso (vienes de ${name}).`]);
  }
  return out;
}

function fmtDate(str) {
  const d = parseDay(str);
  return d ? `${d.getUTCDate()} ${MONTHS[d.getUTCMonth()]}` : str;
}
function cap(s) { return s ? s[0].toUpperCase() + s.slice(1) : s; }
function toList(map) {
  return [...map.entries()].sort((a, b) => (a[0] < b[0] ? -1 : 1)).map(([date, text]) => ({ date, day: dayLabel(date), text }));
}

/** Una sola cosa a vigilar, la más importante. */
function pickWatch(verdict, input) {
  const { checkin, profile, shoes = [], weekSessions = [], training, injuryRisk, nextWeekPlan = [] } = input;
  const h = healthFlags(checkin, profile);
  if (verdict === 'no-entrenar') return 'Vuelve solo con 48 h sin fiebre ni síntomas, y empieza con un suave corto.';
  if (verdict === 'parar') return 'Que el fisio te diga cuándo y cómo volver; no pruebes "a ver si ya no duele" en una bajada.';
  if (h.mild.length) {
    const p = h.mild[0];
    return `${cap(h.name(p))} en ${p.level}/10: si llega a 4, te cambia la pisada o dura más de 3 días, paras.`;
  }
  const warn = shoes.filter((s) => s.active !== false && !s.retired && s.km >= (s.warnKm || 600) && s.km < (s.limitKm || 800));
  if (warn.length) return `${warn[0].name} lleva ${Math.round(warn[0].km)} km: a los ${warn[0].limitKm || 800} el cambio es obligatorio antes de los fondos.`;
  const fast = fastHrOf(profile);
  if (fast) {
    const easy = weekSessions.filter((s) => ['easy', 'recovery', 'long'].includes(s.type) && s.avgHr);
    const over = easy.filter((s) => s.avgHr > fast);
    if (over.length) return `${over.length} de ${easy.length} rodajes suaves pasaron de ${fast} ppm: ibas rápido. Suave es ${profile.easyHrMin || ''}${profile.easyHrMin ? '–' : '< '}${profile.easyHrMax || fast} ppm, aunque el reloj diga zona 3.`;
  }
  const sleep = checkin?.sleepAvg ?? profile?.sleepHours;
  if (sleep != null && sleep < 6) return `Duermes ${fmtNum(sleep)} h: tu recuperación es el límite. Si un día amaneces molido, ese día va suave o descanso.`;
  if (training?.acwr != null && training.acwr > 1.2 && verdict === 'seguir') return `ACWR ${fmtNum(training.acwr, 2)}: cerca de 1,3. No sumes km extra.`;
  if (injuryRisk?.level === 'moderate') return 'Mi progreso marca riesgo moderado: no subas más del 10 % la semana que viene.';
  const long = nextWeekPlan.filter((s) => s.type === 'long').sort((a, b) => b.distanceKm - a.distanceKm)[0];
  if (long && long.distanceKm >= 16) {
    const carbs = profile?.fueling?.carbsPerHour || 50;
    return `Fondo de ${fmtNum(long.distanceKm)} km: ~${carbs} g de carbohidratos por hora con agua${profile?.fueling?.products ? ` (${profile.fueling.products})` : ''}, y sal temprano por el calor.`;
  }
  return 'No salgas rápido: los primeros km a tu ritmo, no al del grupo.';
}

/**
 * Decisión completa de la semana: { verdict, why, reasons, changes, watch }.
 */
function coachWeek(input) {
  const d = decideVerdict(input);
  return {
    verdict: d.verdict,
    why: d.why,
    reasons: d.reasons,
    changes: weekChanges(d.verdict, input),
    watch: pickWatch(d.verdict, input),
  };
}

/** Texto del coach en el formato pedido: veredicto, cambios, una cosa a vigilar. */
function formatReply(decision, { name } = {}) {
  const lines = [];
  const hi = name ? `${name}, ` : '';
  lines.push(`1. ${VERDICT_TEXT[decision.verdict] || decision.verdict}: ${hi}${decision.why}`);
  lines.push('');
  lines.push('2. Cambios de la semana:');
  if (!decision.changes.length) lines.push('Ninguno. Sigue la hoja tal cual.');
  for (const c of decision.changes) lines.push(`- ${c.day}: ${c.text}`);
  lines.push('');
  lines.push(`3. Vigila: ${decision.watch}`);
  return lines.join('\n');
}

module.exports = {
  decideVerdict, weekChanges, pickWatch, coachWeek, formatReply, healthFlags, fastHrOf, mondayOf, addDays, dayLabel, VERDICT_TEXT,
};
