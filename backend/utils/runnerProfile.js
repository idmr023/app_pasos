// Validación del perfil de corredor y del check-in semanal (sin Mongo).

const DATE = /^\d{4}-\d{2}-\d{2}$/;
const MONTH = /^\d{4}-\d{2}$/;
const PACE = /^\d{1,2}:[0-5]\d$/;
const TIME = /^(\d{1,2}:)?\d{1,2}:[0-5]\d(\/km)?$/;
const DAY_KINDS = ['rest', 'easy', 'quality', 'long', 'gym', 'technique', 'cross'];

const str = (v, max) => (v == null ? undefined : String(v).trim().slice(0, max) || undefined);
const date = (v) => (DATE.test(String(v || '')) ? String(v) : undefined);
function num(v, lo, hi) {
  const n = Number(String(v ?? '').replace(',', '.'));
  return v === '' || v == null || !Number.isFinite(n) || n < lo || n > hi ? undefined : n;
}
const bool = (v) => (v == null ? undefined : !!v);
function paceRange(v) {
  if (!Array.isArray(v) || v.length !== 2) return undefined;
  const r = v.map((p) => String(p).trim());
  return r.every((p) => PACE.test(p)) ? r : undefined;
}
const list = (v, max) => (Array.isArray(v) ? v.slice(0, max) : []);

function clean(obj) {
  for (const k of Object.keys(obj)) {
    if (obj[k] === undefined) delete obj[k];
    else if (obj[k] && typeof obj[k] === 'object' && !Array.isArray(obj[k])) clean(obj[k]);
  }
  return obj;
}

/** Normaliza lo que manda la app para guardar el perfil. */
function sanitizeProfile(b = {}) {
  const goal = b.goal || {};
  const paces = b.paces || {};
  const rules = b.rules || {};
  const fueling = b.fueling || {};
  const template = Array.isArray(b.weekTemplate) && b.weekTemplate.length === 7
    ? b.weekTemplate.map((d) => ({ kind: DAY_KINDS.includes(d?.kind) ? d.kind : 'rest', label: str(d?.label, 80) || '' }))
    : undefined;
  return clean({
    birthDate: date(b.birthDate),
    runningSince: MONTH.test(String(b.runningSince || '')) ? b.runningSince : undefined,
    city: str(b.city, 60),
    hrMax: num(b.hrMax, 120, 230),
    easyHrMin: num(b.easyHrMin, 80, 220),
    easyHrMax: num(b.easyHrMax, 80, 220),
    fastHr: num(b.fastHr, 80, 230),
    sleepHours: num(b.sleepHours, 2, 12),
    physicalJob: bool(b.physicalJob),
    lowBudget: bool(b.lowBudget),
    notes: str(b.notes, 600),
    marks: list(b.marks, 20).map((m) => clean({
      label: str(m?.label, 60), distanceKm: num(m?.distanceKm, 0.1, 400),
      time: TIME.test(String(m?.time || '').trim()) ? String(m.time).trim() : undefined,
      date: date(m?.date), notes: str(m?.notes, 200),
    })).filter((m) => m.label),
    injuries: list(b.injuries, 10).map((i) => clean({
      ...(i?._id ? { _id: String(i._id) } : {}),
      zone: str(i?.zone, 40),
      side: ['derecha', 'izquierda', 'ambas', 'na'].includes(i?.side) ? i.side : 'na',
      diagnosis: str(i?.diagnosis, 200), worseWith: str(i?.worseWith, 100),
      status: ['active', 'recovering', 'resolved'].includes(i?.status) ? i.status : 'active',
      since: date(i?.since), notes: str(i?.notes, 300),
    })).filter((i) => i.zone),
    goal: {
      raceName: str(goal.raceName, 80), raceDate: date(goal.raceDate), distanceKm: num(goal.distanceKm, 1, 400),
      targetMin: TIME.test(String(goal.targetMin || '')) ? goal.targetMin : undefined,
      targetMax: TIME.test(String(goal.targetMax || '')) ? goal.targetMax : undefined,
      priority: str(goal.priority, 120),
    },
    paces: { easy: paceRange(paces.easy), marathon: paceRange(paces.marathon), tempo: paceRange(paces.tempo) },
    weekTemplate: template,
    lessons: list(b.lessons, 20).map((l) => str(l, 200)).filter(Boolean),
    fueling: { carbsPerHour: num(fueling.carbsPerHour, 0, 150), products: str(fueling.products, 200) },
    rules: {
      trailUntil: date(rules.trailUntil), trailEveryWeeks: num(rules.trailEveryWeeks, 1, 8),
      asphaltFrom: date(rules.asphaltFrom), summerEarly: bool(rules.summerEarly),
    },
    specialDays: list(b.specialDays, 20).map((d) => clean({
      date: date(d?.date), label: str(d?.label, 80), km: num(d?.km, 0, 100),
      kind: DAY_KINDS.includes(d?.kind) ? d.kind : 'long',
    })).filter((d) => d.date && d.label),
  });
}

/** Normaliza el check-in del domingo. */
function sanitizeCheckin(b = {}) {
  return clean({
    pains: list(b.pains, 10).map((p) => clean({
      injuryId: str(p?.injuryId, 40), label: str(p?.label, 60),
      level: num(p?.level, 0, 10), changesGait: !!p?.changesGait, days: num(p?.days, 0, 7) ?? 0,
    })).filter((p) => p.level != null),
    sleepAvg: num(b.sleepAvg, 0, 14),
    sick: { fever: !!b.sick?.fever, belowNeck: !!b.sick?.belowNeck },
    nextEvents: list(b.nextEvents, 10).map((e) => clean({
      date: date(e?.date), name: str(e?.name, 80), km: num(e?.km, 0, 400),
      kind: ['race', 'trail', 'other'].includes(e?.kind) ? e.kind : 'race',
    })).filter((e) => e.date && e.name),
    notes: str(b.notes, 1000),
  });
}

/** Edad cumplida en `today` (YYYY-MM-DD). */
function ageOn(birthDate, today) {
  if (!DATE.test(String(birthDate || '')) || !DATE.test(String(today || ''))) return null;
  const [by, bm, bd] = birthDate.split('-').map(Number);
  const [ty, tm, td] = today.split('-').map(Number);
  return ty - by - (tm < bm || (tm === bm && td < bd) ? 1 : 0);
}

const KIND_ES = { rest: 'descanso', easy: 'rodaje suave', quality: 'calidad', long: 'fondo largo', gym: 'gym', technique: 'técnica + suave', cross: 'cruzado' };
const WEEKDAYS = ['Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb', 'Dom'];
const SIDE = (s) => (s && s !== 'na' ? ` ${s}` : '');

/**
 * Perfil del corredor como texto para el Coach del chat (IA o base). Solo
 * datos que el propio usuario escribió; nada inventado.
 */
function profileContextText(p, lastCheckin, today) {
  if (!p) return '';
  const out = [];
  const age = ageOn(p.birthDate, today);
  const head = [age != null ? `${age} años` : null, p.runningSince ? `corre desde ${p.runningSince}` : null, p.city].filter(Boolean);
  if (head.length) out.push(`- ${head.join(', ')}.`);
  if (p.marks?.length) out.push(`- Marcas: ${p.marks.map((m) => `${m.label}${m.time ? ` ${m.time}` : ''}${m.notes ? ` (${m.notes})` : ''}`).join('; ')}.`);
  const inj = (p.injuries || []).filter((i) => i.status !== 'resolved');
  if (inj.length) out.push(`- Lesiones: ${inj.map((i) => `${i.zone}${SIDE(i.side)}${i.diagnosis ? `: ${i.diagnosis}` : ''}${i.worseWith ? ` (molesta en ${i.worseWith})` : ''}${i.status === 'recovering' ? ' [recuperándose]' : ''}`).join('; ')}.`);
  if (p.hrMax || p.easyHrMax) {
    out.push(`- FC: máx ${p.hrMax || '?'}; su suave es ${p.easyHrMin || '?'}–${p.easyHrMax || '?'} ppm (aunque la app lo marque zona 3, para él/ella eso es suave)${p.fastHr ? `; por encima de ${p.fastHr} va rápido` : ''}.`);
  }
  const life = [p.sleepHours ? `duerme ${p.sleepHours} h` : null, p.physicalJob ? 'trabajo físico' : null, p.lowBudget ? 'poco presupuesto' : null].filter(Boolean);
  if (life.length) out.push(`- Vida: ${life.join(', ')}.`);
  const g = p.goal || {};
  if (g.raceName || g.raceDate) out.push(`- Objetivo: ${g.raceName || 'carrera'}${g.raceDate ? ` el ${g.raceDate}` : ''}${g.targetMin ? `, meta ${g.targetMin}${g.targetMax ? `–${g.targetMax}` : ''}` : ''}${g.priority ? ` (${g.priority})` : ''}.`);
  const pc = p.paces || {};
  const paces = [['suave', pc.easy], ['maratón', pc.marathon], ['tempo', pc.tempo]].filter(([, r]) => r?.length === 2).map(([n, r]) => `${n} ${r[0]}–${r[1]}/km`);
  if (paces.length) out.push(`- Ritmos: ${paces.join(', ')}.`);
  if (p.weekTemplate?.length === 7) out.push(`- Semana tipo: ${p.weekTemplate.map((d, i) => `${WEEKDAYS[i]} ${d.label || KIND_ES[d.kind] || d.kind}`).join(' · ')}.`);
  if (p.specialDays?.length) out.push(`- Días especiales: ${p.specialDays.map((d) => `${d.date} ${d.label}${d.km ? ` ${d.km} km` : ''}`).join('; ')}.`);
  if (p.fueling?.carbsPerHour || p.fueling?.products) out.push(`- Nutrición en fondos: ${p.fueling.carbsPerHour ? `~${p.fueling.carbsPerHour} g carbohidratos/h` : ''}${p.fueling.products ? ` (${p.fueling.products})` : ''}, con agua.`);
  if (p.lessons?.length) out.push(`- Lo que ya aprendió: ${p.lessons.join(' / ')}.`);
  const r = p.rules || {};
  if (r.trailUntil || r.asphaltFrom) out.push(`- Trail técnico hasta ${r.trailUntil || '?'}${r.trailEveryWeeks ? ` (cada ${r.trailEveryWeeks} semanas)` : ''}; fondos en asfalto desde ${r.asphaltFrom || '?'}.`);
  if (p.notes) out.push(`- Notas: ${p.notes}`);
  if (lastCheckin?.decision) {
    out.push(`- Último check-in (semana del ${lastCheckin.weekStart}): ${String(lastCheckin.decision.verdict || '').toUpperCase()}, ${lastCheckin.decision.why}`);
  }
  if (!out.length) return '';
  return `PERFIL DE CORREDOR (lo escribió el usuario; háblale como su coach: directo, cercano, sin rodeos, honesto aunque no le guste; no inventes números):\n${out.join('\n')}`;
}

module.exports = { sanitizeProfile, sanitizeCheckin, ageOn, profileContextText, DAY_KINDS };
