// Coach compañero: el avatar de la pantalla de Inicio. Sabe qué toca hoy
// (plan activo o semana tipo del perfil), si ya hay una carrera o gym
// registrado y qué dijiste ayer, y decide qué preguntar: "¿ya entrenaste?",
// "¿cómo te fue?", "¿cómo sigue la rodilla?"… Con tu respuesta da una
// devolución corta con las reglas del coach (dolor ≥ 4 → parar, suave de
// verdad, no recuperar sesiones perdidas…). Funciones puras: todo lo que
// necesitan llega en `input`. Ver docs/COACH_COMPANION.md.

const { addDays, fastHrOf } = require('./weeklyCoach');

const RUN_TYPES = new Set(['easy', 'long', 'tempo', 'intervals', 'quality', 'technique', 'recovery', 'race']);
const TYPE_ES = {
  easy: 'rodaje suave', long: 'fondo', tempo: 'tempo', intervals: 'series', quality: 'calidad',
  technique: 'técnica + suave', recovery: 'regenerativo', race: 'carrera', rest: 'descanso', gym: 'gym', cross: 'cruzado',
};
const FEELING_EMOJI = { 1: '😫', 2: '😕', 3: '😐', 4: '🙂', 5: '🤩' };
const r1 = (n) => Math.round(n * 10) / 10;
const kmTxt = (n) => `${String(r1(n)).replace('.', ',')} km`;
const paceTxt = (m) => {
  if (!(m > 0)) return null;
  const s = Math.round(m * 60);
  return `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}/km`;
};
const paceToMin = (p) => {
  const m = /^(\d{1,2}):(\d{2})$/.exec(String(p || '').trim());
  return m ? +m[1] + +m[2] / 60 : null;
};
const weekdayIdx = (dateStr) => (new Date(`${dateStr}T12:00:00Z`).getUTCDay() + 6) % 7; // 0 = lunes

/**
 * Qué toca un día, contando toda la actividad con rutina: carrera del plan
 * (y su gimnasio si es día combinado), días solo de gimnasio del plan
 * (`gymDays`) y, si el plan no dice nada, la semana tipo del perfil.
 * Devuelve {kind, type, title, km, description, gym, source} o null si no hay
 * con qué saberlo. kind: run | gym | rest | cross. `gym` = rutina de gimnasio
 * del día (también en días de correr).
 */
function plannedFor(dateStr, { plan, profile }) {
  const tplDay = profile?.weekTemplate?.length === 7 ? profile.weekTemplate[weekdayIdx(dateStr)] : null;
  if (plan) {
    const s = (plan.sessions || []).find((x) => x.date === dateStr);
    const gymDay = (plan.gymDays || []).find((g) => g.date === dateStr);
    if (s && RUN_TYPES.has(s.type) && (s.distanceKm || 0) > 0) {
      const gym = s.gymRoutine || gymDay?.routine || null;
      return { kind: 'run', type: s.type, title: s.title || TYPE_ES[s.type], km: s.distanceKm, description: s.description || '', gym, done: !!s.done, source: 'plan' };
    }
    // Día solo de gimnasio en el plan: es día de entreno, no de descanso.
    if (gymDay || s?.gymRoutine) {
      const name = gymDay?.routine || s.gymRoutine;
      return { kind: 'gym', type: 'gym', title: `Gym: ${name}`, km: 0, gym: name, source: 'plan' };
    }
    // El plan no tiene nada ese día: si la semana tipo dice gym, es gym.
    if (tplDay?.kind === 'gym') return { kind: 'gym', type: 'gym', title: tplDay.label || 'Gym', km: 0, source: 'template' };
    if (tplDay?.kind === 'cross') return { kind: 'cross', type: 'cross', title: tplDay.label || 'Cruzado', km: 0, source: 'template' };
    return { kind: 'rest', type: 'rest', title: 'Descanso', km: 0, source: 'plan' };
  }
  if (!tplDay) return null;
  const kind = tplDay.kind === 'gym' ? 'gym' : tplDay.kind === 'rest' ? 'rest' : tplDay.kind === 'cross' ? 'cross' : 'run';
  return { kind, type: tplDay.kind, title: tplDay.label || TYPE_ES[tplDay.kind] || tplDay.kind, km: 0, source: 'template' };
}

/** "suave 7:30–8:00/km, < 155 ppm" según el tipo y el perfil. */
function intensityHint(type, profile) {
  const pc = profile?.paces || {};
  const range = (r) => (Array.isArray(r) && r.length === 2 ? `${r[0]}–${r[1]}/km` : null);
  const hr = profile?.easyHrMax ? `< ${profile.easyHrMax} ppm` : null;
  if (['easy', 'long', 'recovery', 'technique'].includes(type)) {
    return [range(pc.easy) && `suave ${range(pc.easy)}`, hr].filter(Boolean).join(', ') || null;
  }
  if (type === 'tempo') return range(pc.tempo) ? `tempo ${range(pc.tempo)}` : null;
  if (type === 'race') return range(pc.marathon) ? `ritmo maratón ${range(pc.marathon)}` : null;
  return null;
}

function activeInjuries(profile) {
  return (profile?.injuries || []).filter((i) => i && i.status !== 'resolved');
}
const injuryLabel = (i) => `${i.zone || 'molestia'}${i.side && i.side !== 'na' ? ` ${i.side}` : ''}`.trim();

/**
 * Estado del avatar para hoy.
 * input: { today, hour, name, plan, profile, todayRuns[{km, paceMinKm, avgHr, source}],
 *          todayGym, todayCheck, yesterdayCheck, weekly {weekStart, verdict}, weeklyDone }
 * → { stage, mood, bubble, ask, quickReplies[], planned, runs, followUp, actions[] }
 *   ask: 'done' (¿entrenaste?) | 'how' (¿cómo te fue?) | 'rest' (día de descanso) | 'recover' | null
 */
function companionState(input) {
  const { today, hour = 12, name, plan, profile, todayRuns = [], todayGym = false, todayCheck, yesterdayCheck, weekly, weeklyDone } = input;
  const cap = (t) => t.charAt(0).toUpperCase() + t.slice(1);
  const nm = name ? cap(String(name)) : null;
  // "Ana, vi tu carrera…" / "Vi tu carrera…"
  const say = (t) => (nm ? `${nm}, ${t.charAt(0).toLowerCase()}${t.slice(1)}` : cap(t));
  const planned = plannedFor(today, { plan, profile });
  const yPlanned = plannedFor(addDays(today, -1), { plan, profile });
  const injuries = activeInjuries(profile);
  const runKm = todayRuns.reduce((a, r) => a + (r.km || 0), 0);
  const actions = [];
  const isSunday = weekdayIdx(today) === 6;
  if (isSunday && !weeklyDone && (profile || plan)) actions.push({ id: 'weekly', label: '📝 Check-in del domingo' });

  // Memoria de ayer: dolor o mala sensación → se pregunta hoy.
  let followUp = null;
  if (yesterdayCheck?.pain?.level >= 2) {
    followUp = `Ayer ${yesterdayCheck.pain.label || 'la molestia'} estaba en ${yesterdayCheck.pain.level}/10. ¿Cómo amaneció?`;
  } else if (yesterdayCheck?.feeling && yesterdayCheck.feeling <= 2) {
    followUp = 'Ayer terminaste sin fuerzas. ¿Descansaste mejor?';
  } else if (yesterdayCheck?.reason === 'sick') {
    followUp = 'Ayer no estabas bien de salud. Necesitas 48 h sin fiebre antes de volver a correr.';
  }
  const missedYesterday = !yesterdayCheck && yPlanned?.kind === 'run' && yPlanned.source === 'plan' && !yPlanned.done;

  const base = { planned, runs: todayRuns, followUp, actions, today };

  if (todayCheck) {
    const mood = todayCheck.mood || (todayCheck.status === 'done' ? 'proud' : 'calm');
    return {
      ...base, stage: 'answered', mood, ask: null,
      bubble: todayCheck.reply || '¡Anotado! Nos vemos mañana.',
      quickReplies: [{ id: 'edit', label: '✏️ Cambiar respuesta' }, { id: 'chat', label: '💬 Hablar con el coach' }],
    };
  }

  // Semana en pausa por el veredicto del domingo.
  if (weekly && ['parar', 'no-entrenar'].includes(weekly.verdict)) {
    return {
      ...base, stage: 'recover', mood: 'worried', ask: 'recover',
      bubble: say(`esta semana toca ${weekly.verdict === 'parar' ? 'parar y ver al fisio' : 'no entrenar hasta estar sin síntomas'}. ¿Cómo te sientes hoy?`),
      quickReplies: [{ id: 'better', label: '🙂 Mejor' }, { id: 'same', label: '😐 Igual' }, { id: 'worse', label: '😣 Peor' }],
    };
  }

  // Ya hay algo registrado hoy: preguntar cómo fue.
  if (runKm > 0 || (todayGym && planned?.kind !== 'run')) {
    const r = todayRuns[0];
    let what;
    if (runKm > 0) {
      const pace = paceTxt(r?.paceMinKm);
      what = `Vi tu carrera de ${kmTxt(runKm)}${pace && todayRuns.length === 1 ? ` a ${pace}` : ''} 💪`;
      if (planned?.kind === 'run' && planned.km > 0 && runKm < planned.km * 0.6) what += ` (tocaban ${kmTxt(planned.km)})`;
    } else {
      what = 'Vi tu sesión de gym 💪';
    }
    return {
      ...base, stage: 'how', mood: 'cheer', ask: 'how',
      bubble: say(`${what}. ¿Cómo te fue?`),
      quickReplies: [1, 2, 3, 4, 5].map((f) => ({ id: `feel${f}`, label: FEELING_EMOJI[f] })),
    };
  }

  if (!planned) {
    if (!profile && !plan) {
      return {
        ...base, stage: 'intro', mood: 'happy', ask: null,
        bubble: `¡Hola${nm ? ` ${nm}` : ''}! Soy tu coach. Cuéntame a qué carrera vas y cómo es tu semana, y te voy siguiendo día a día.`,
        quickReplies: [{ id: 'profile', label: '🏃 Armar mi perfil' }, { id: 'chat', label: '💬 Hablar' }],
      };
    }
    return {
      ...base, stage: 'ask', mood: 'curious', ask: 'done',
      bubble: nm ? `${nm}, ¿entrenaste hoy?` : '¿Entrenaste hoy?',
      quickReplies: doneReplies(),
    };
  }

  if (planned.kind === 'rest') {
    const tip = missedYesterday
      ? `Ayer tocaba ${`${yPlanned.title.toLowerCase()} ${yPlanned.km ? kmTxt(yPlanned.km) : ''}`.trim()} y no vi nada. No lo recuperes hoy: una sesión perdida no se recupera.`
      : 'Hoy es descanso 😴. Descansar también es entrenar: duerme bien y come bien.';
    return {
      ...base, stage: 'rest', mood: 'sleepy', ask: 'rest',
      bubble: say(tip),
      quickReplies: [{ id: 'rested', label: '👍 Descansando' }, { id: 'trained', label: '🏃 Igual entrené' }],
    };
  }

  // Toca entrenar y no hay nada registrado aún.
  const what = planned.kind === 'run'
    ? `${planned.title}${planned.km ? ` ${kmTxt(planned.km)}` : ''}${planned.gym ? ` + gym (${planned.gym})` : ''}`
    : planned.title;
  const hint = planned.kind === 'run' ? intensityHint(planned.type, profile) : null;
  const tips = [];
  if (hint) tips.push(`(${hint})`);
  const downhill = injuries.find((i) => /bajad/i.test(i.worseWith || ''));
  if (planned.kind === 'run' && downhill) tips.push(`Ojo con las bajadas por tu ${injuryLabel(downhill)}.`);
  if (planned.type === 'long' && planned.km >= 16) {
    const g = profile?.fueling?.carbsPerHour;
    tips.push(`Lleva hidratos${g ? ` (~${g} g/h)` : ''}.`);
  }
  if (missedYesterday) tips.push('Lo de ayer no se recupera: haz solo lo de hoy.');

  if (hour < 12) {
    return {
      ...base, stage: 'pre', mood: 'happy', ask: 'done',
      bubble: say(`hoy toca ${what.charAt(0).toLowerCase()}${what.slice(1)}. ${tips.join(' ')}`.trim()),
      quickReplies: doneReplies(),
    };
  }
  return {
    ...base, stage: 'ask', mood: 'curious', ask: 'done',
    bubble: `${nm ? `${nm}, ¿ya` : '¿Ya'} entrenaste hoy? Tocaba ${what.charAt(0).toLowerCase()}${what.slice(1)}. ${tips.join(' ')}`.trim(),
    quickReplies: doneReplies(),
  };
}

function doneReplies() {
  return [{ id: 'done', label: '✅ Ya entrené' }, { id: 'later', label: '⏰ Más tarde' }, { id: 'skip', label: '❌ Hoy no' }];
}

/**
 * Devolución a la respuesta del día.
 * answer: { status: done|skipped|rest, feeling?, rpe?, pain?{label, level}, reason?, notes? }
 * → { mood, text }
 */
function replyToDaily(input, answer) {
  const { profile, todayRuns = [], plan, today } = input;
  const planned = plannedFor(today, { plan, profile });
  const lines = [];
  let mood = 'happy';
  const pain = answer.pain && answer.pain.level != null ? answer.pain : null;
  const painName = pain?.label || 'la molestia';

  if (answer.status === 'skipped') {
    mood = 'calm';
    switch (answer.reason) {
      case 'sick':
        mood = 'worried';
        lines.push('Bien hecho no salir. Con fiebre o síntomas del cuello para abajo no se entrena: vuelve con 48 h sin síntomas.');
        break;
      case 'pain':
        mood = 'worried';
        lines.push(pain?.level >= 4
          ? `${painName} en ${pain.level}/10: paras y vas al fisio. No vuelvas a correr hasta que te vea.`
          : 'Bien parado. Si el dolor llega a 4/10, te cambia la pisada o dura más de 3 días, fisio.');
        break;
      case 'tired':
        lines.push('Escuchar al cuerpo también es entrenar. Duerme y come bien.');
        break;
      case 'time':
        lines.push('Pasa. Si otro día tienes 20–30 min, un suave corto vale más que nada.');
        break;
      case 'weather':
        lines.push('Mañana sigues con lo que toque.');
        break;
      default:
        lines.push('Anotado.');
    }
    if (planned?.kind === 'run') lines.push('No lo recuperes mañana: una sesión perdida no se recupera, sigue la hoja.');
    if (planned?.type === 'long') lines.push('No metas el fondo entre semana.');
    return { mood, text: lines.join(' ') };
  }

  if (answer.status === 'rest') {
    mood = 'sleepy';
    lines.push('Perfecto. Mañana con piernas frescas.');
    if (pain?.level >= 2) lines.push(`${painName} en ${pain.level}/10: vigílala; si sube a 4, fisio.`);
    return { mood, text: lines.join(' ') };
  }

  // Entrenó.
  const feeling = answer.feeling || null;
  const rpe = answer.rpe || null;
  const type = planned?.kind === 'run' ? planned.type : null;
  const easyType = ['easy', 'recovery', 'long', 'technique'].includes(type);
  const run = todayRuns[0];
  const fastHr = fastHrOf(profile);

  if (pain?.level >= 4) {
    mood = 'worried';
    lines.push(`${painName} en ${pain.level}/10: paras y vas al fisio. Nada de correr hasta que te vea.`);
    return { mood, text: lines.join(' ') };
  }

  if (feeling >= 4) {
    mood = 'proud';
    lines.push(type === 'long' ? '¡Fondo hecho! 💪' : '¡Bien ahí! 💪');
  } else if (feeling === 3) {
    mood = 'happy';
    lines.push('Sesión hecha. Así se construye.');
  } else if (feeling) {
    mood = 'worried';
    lines.push('Día duro. Mañana suave o descanso; si se repite dos días seguidos, bajamos.');
  } else {
    mood = 'proud';
    lines.push('¡Anotado! 💪');
  }

  if (easyType && rpe >= 7) {
    const easy = profile?.paces?.easy;
    lines.push(`RPE ${rpe} es alto para un ${TYPE_ES[type]}: el próximo, más lento${Array.isArray(easy) ? ` (${easy[0]}–${easy[1]}/km)` : ''}${profile?.easyHrMax ? ` y bajo ${profile.easyHrMax} ppm` : ''}.`);
  } else if (easyType && run?.avgHr && fastHr && run.avgHr > fastHr) {
    lines.push(`FC media ${run.avgHr}: eso ya es rápido para ti. Suave de verdad la próxima.`);
  } else if (easyType && run?.paceMinKm && Array.isArray(profile?.paces?.easy)) {
    const fast = paceToMin(profile.paces.easy[0]);
    if (fast && run.paceMinKm < fast - 0.15) lines.push(`Ibas a ${paceTxt(run.paceMinKm)}, más rápido que tu suave: frena un poco.`);
  }
  if (type === 'long') {
    const g = profile?.fueling?.carbsPerHour;
    lines.push(`Recupera: carbohidrato + proteína en la próxima hora${g ? ` y revisa si comiste ~${g} g/h en el fondo` : ''}.`);
  }
  if (pain?.level >= 2) lines.push(`${painName} en ${pain.level}/10: vigila. Si sube a 4, cambia la pisada o dura más de 3 días, fisio.`);
  if (planned?.kind === 'run' && planned.km > 0) {
    const km = todayRuns.reduce((a, r) => a + (r.km || 0), 0);
    if (km > planned.km * 1.25) lines.push(`Hiciste ${kmTxt(km)} y tocaban ${kmTxt(planned.km)}: no te pases, que la carga se acumula.`);
  }
  return { mood, text: lines.join(' ') };
}

/**
 * Próximos días para los recordatorios: [{date, kind, type, title, km, hint,
 * answered, weeklyCheckin}]. `weeklyCheckin` marca los domingos en que falta
 * el check-in semanal.
 */
function upcomingDays({ today, plan, profile, days = 7, answeredToday = false, weeklyDone = false }) {
  const out = [];
  for (let i = 0; i < days; i++) {
    const date = addDays(today, i);
    const p = plannedFor(date, { plan, profile });
    out.push({
      date,
      kind: p?.kind || null,
      type: p?.type || null,
      title: p?.title ? `${p.title}${p.kind === 'run' && p.gym ? ` + gym (${p.gym})` : ''}` : null,
      km: p?.km || 0,
      hint: p?.kind === 'run' ? intensityHint(p.type, profile) : null,
      done: !!p?.done,
      answered: i === 0 ? answeredToday : false,
      weeklyCheckin: weekdayIdx(date) === 6 && (i > 0 || !weeklyDone) && !!(plan || profile),
    });
  }
  return out;
}

/** Resumen de la respuesta del usuario para la conversación del chat. */
function answerSummary(answer) {
  const parts = [];
  if (answer.status === 'done') parts.push('✅ Entrené');
  else if (answer.status === 'rest') parts.push('😴 Día de descanso');
  else parts.push(`❌ Hoy no entrené${answer.reason ? ` (${{ tired: 'cansancio', pain: 'dolor', time: 'sin tiempo', sick: 'enfermo', weather: 'clima', other: 'otro motivo' }[answer.reason]})` : ''}`);
  if (answer.feeling) parts.push(`me sentí ${FEELING_EMOJI[answer.feeling]} (${answer.feeling}/5)`);
  if (answer.rpe) parts.push(`RPE ${answer.rpe}`);
  if (answer.pain?.level != null) parts.push(`${answer.pain.label || 'dolor'} ${answer.pain.level}/10`);
  let s = parts.join(', ');
  if (answer.notes) s += `. ${answer.notes}`;
  return s;
}

/** Valida y limpia la respuesta del día. Devuelve {answer} o {error}. */
function sanitizeAnswer(b = {}) {
  const status = ['done', 'skipped', 'rest'].includes(b.status) ? b.status : null;
  if (!status) return { error: 'status debe ser done, skipped o rest' };
  const int = (v, lo, hi) => {
    const n = Math.round(Number(v));
    return v == null || v === '' || !Number.isFinite(n) ? null : Math.min(hi, Math.max(lo, n));
  };
  const pain = b.pain && b.pain.level != null && b.pain.level !== ''
    ? { injuryId: b.pain.injuryId ? String(b.pain.injuryId).slice(0, 40) : undefined, label: String(b.pain.label || '').slice(0, 60), level: int(b.pain.level, 0, 10) }
    : null;
  const reasons = ['tired', 'pain', 'time', 'sick', 'weather', 'other'];
  return {
    answer: {
      status,
      feeling: int(b.feeling, 1, 5),
      rpe: int(b.rpe, 1, 10),
      pain,
      reason: status === 'skipped' && reasons.includes(b.reason) ? b.reason : null,
      notes: String(b.notes || '').trim().slice(0, 500),
    },
  };
}

/** Líneas de los últimos días para el contexto del chat. */
function dailyContextText(checks = []) {
  if (!checks.length) return '';
  const lines = checks.map((c) => {
    const p = c.planned ? ` (tocaba ${c.planned.title || c.planned.type}${c.planned.km ? ` ${c.planned.km} km` : ''})` : '';
    return `- ${c.date}${p}: ${answerSummary(c)}`;
  });
  return `DIARIO DEL COACH (respuestas a "¿cómo te fue?"; úsalo para dar seguimiento):\n${lines.join('\n')}`;
}

module.exports = {
  companionState, replyToDaily, plannedFor, intensityHint, upcomingDays, answerSummary, sanitizeAnswer, dailyContextText, FEELING_EMOJI, weekdayIdx,
};
