const test = require('node:test');
const assert = require('node:assert/strict');
const {
  upcomingDays, companionState, replyToDaily, plannedFor, sanitizeAnswer, answerSummary, dailyContextText, weekdayIdx,
} = require('../services/coachCompanion');
const { detectIntent } = require('../services/knowledgeBase');

// Corredor ficticio.
const profile = {
  easyHrMin: 135, easyHrMax: 150, fastHr: 158,
  paces: { easy: ['7:00', '7:30'], marathon: ['6:40', '6:50'], tempo: ['6:00', '6:15'] },
  injuries: [{ _id: 'inj1', zone: 'Rodilla', side: 'izquierda', worseWith: 'bajadas', status: 'active' }],
  fueling: { carbsPerHour: 50 },
  weekTemplate: [
    { kind: 'gym', label: 'Gym' }, { kind: 'easy', label: '' }, { kind: 'quality', label: '' }, { kind: 'gym', label: 'Gym piernas' },
    { kind: 'technique', label: '' }, { kind: 'rest', label: '' }, { kind: 'long', label: '' },
  ],
};
// 2027-03-09 es martes; 2027-03-14 domingo.
const plan = {
  sessions: [
    { date: '2027-03-09', type: 'easy', title: 'Rodaje suave', distanceKm: 8 },
    { date: '2027-03-10', type: 'quality', title: 'Calidad 6x800', distanceKm: 9 },
    { date: '2027-03-14', type: 'long', title: 'Fondo', distanceKm: 18 },
  ],
};

test('weekdayIdx: lunes = 0, domingo = 6', () => {
  assert.equal(weekdayIdx('2027-03-08'), 0);
  assert.equal(weekdayIdx('2027-03-14'), 6);
});

test('plannedFor: plan primero, semana tipo para gym/descanso', () => {
  assert.equal(plannedFor('2027-03-09', { plan, profile }).type, 'easy');
  assert.equal(plannedFor('2027-03-11', { plan, profile }).kind, 'gym'); // jueves gym piernas
  assert.equal(plannedFor('2027-03-11', { plan, profile }).title, 'Gym piernas');
  assert.equal(plannedFor('2027-03-13', { plan, profile }).kind, 'rest');
  assert.equal(plannedFor('2027-03-09', { plan: null, profile }).type, 'easy'); // sin plan: semana tipo
  assert.equal(plannedFor('2027-03-09', { plan: null, profile: null }), null);
});

test('mañana con sesión: "hoy toca" con ritmo suave, FC y bajadas', () => {
  const s = companionState({ today: '2027-03-09', hour: 7, name: 'ana', plan, profile });
  assert.equal(s.stage, 'pre');
  assert.equal(s.ask, 'done');
  assert.match(s.bubble, /^Ana, hoy toca rodaje suave 8 km/);
  assert.match(s.bubble, /7:00–7:30/);
  assert.match(s.bubble, /< 150 ppm/);
  assert.match(s.bubble, /bajadas/);
  assert.deepEqual(s.quickReplies.map((q) => q.id), ['done', 'later', 'skip']);
});

test('tarde sin carrera: "¿ya entrenaste hoy?"', () => {
  const s = companionState({ today: '2027-03-09', hour: 19, plan, profile });
  assert.equal(s.stage, 'ask');
  assert.match(s.bubble, /^¿Ya entrenaste hoy\? Tocaba rodaje suave/);
});

test('con carrera registrada: "vi tu carrera, ¿cómo te fue?"', () => {
  const s = companionState({ today: '2027-03-09', hour: 19, plan, profile, todayRuns: [{ km: 8.2, paceMinKm: 7.25 }] });
  assert.equal(s.stage, 'how');
  assert.equal(s.ask, 'how');
  assert.match(s.bubble, /^Vi tu carrera de 8,2 km a 7:15\/km/);
  assert.equal(s.quickReplies.length, 5);
});

test('fondo largo: recuerda los hidratos', () => {
  const s = companionState({ today: '2027-03-14', hour: 6, plan, profile, weeklyDone: true });
  assert.match(s.bubble, /fondo 18 km/);
  assert.match(s.bubble, /~50 g\/h/);
});

test('domingo sin check-in: ofrece el check-in semanal', () => {
  const s = companionState({ today: '2027-03-14', hour: 18, plan, profile, weeklyDone: false });
  assert.ok(s.actions.some((a) => a.id === 'weekly'));
});

test('descanso y sesión perdida ayer: no se recupera', () => {
  const s = companionState({ today: '2027-03-15', hour: 9, plan, profile: { ...profile, weekTemplate: null } });
  assert.equal(s.stage, 'rest');
  assert.match(s.bubble, /Ayer tocaba fondo 18 km/);
  assert.match(s.bubble, /no se recupera/);
});

test('memoria: el dolor de ayer se pregunta hoy', () => {
  const s = companionState({ today: '2027-03-10', hour: 8, plan, profile, yesterdayCheck: { status: 'done', pain: { label: 'Rodilla izquierda', level: 3 } } });
  assert.match(s.followUp, /Rodilla izquierda estaba en 3\/10/);
});

test('ya respondió hoy: muestra la devolución', () => {
  const s = companionState({ today: '2027-03-09', plan, profile, todayCheck: { status: 'done', reply: '¡Bien ahí!', mood: 'proud' } });
  assert.equal(s.stage, 'answered');
  assert.equal(s.bubble, '¡Bien ahí!');
  assert.equal(s.mood, 'proud');
});

test('semana en PARAR: pregunta cómo sigue', () => {
  const s = companionState({ today: '2027-03-09', plan, profile, weekly: { verdict: 'parar' } });
  assert.equal(s.stage, 'recover');
  assert.match(s.bubble, /fisio/);
});

test('sin perfil ni plan: se presenta', () => {
  const s = companionState({ today: '2027-03-09', name: 'Ana' });
  assert.equal(s.stage, 'intro');
  assert.ok(s.quickReplies.some((q) => q.id === 'profile'));
});

test('respuesta: dolor ≥ 4 → parar y fisio', () => {
  const r = replyToDaily({ today: '2027-03-09', plan, profile }, { status: 'done', feeling: 3, pain: { label: 'Rodilla', level: 5 } });
  assert.equal(r.mood, 'worried');
  assert.match(r.text, /paras y vas al fisio/);
});

test('respuesta: suave con RPE alto → más lento', () => {
  const r = replyToDaily({ today: '2027-03-09', plan, profile }, { status: 'done', feeling: 4, rpe: 8 });
  assert.equal(r.mood, 'proud');
  assert.match(r.text, /RPE 8 es alto para un rodaje suave/);
  assert.match(r.text, /7:00–7:30/);
});

test('respuesta: suave con FC por encima de "rápido"', () => {
  const r = replyToDaily({ today: '2027-03-09', plan, profile, todayRuns: [{ km: 8, avgHr: 163 }] }, { status: 'done', feeling: 4, rpe: 4 });
  assert.match(r.text, /FC media 163/);
});

test('respuesta: se saltó por cansancio → no recuperar', () => {
  const r = replyToDaily({ today: '2027-03-14', plan, profile }, { status: 'skipped', reason: 'tired' });
  assert.match(r.text, /no se recupera/);
  assert.match(r.text, /No metas el fondo entre semana/);
});

test('respuesta: enfermo → no entrenar', () => {
  const r = replyToDaily({ today: '2027-03-09', plan, profile }, { status: 'skipped', reason: 'sick' });
  assert.match(r.text, /48 h sin síntomas/);
});

test('respuesta: fondo hecho → recuperación con hidratos', () => {
  const r = replyToDaily({ today: '2027-03-14', plan, profile, todayRuns: [{ km: 18 }] }, { status: 'done', feeling: 5, rpe: 6 });
  assert.match(r.text, /Fondo hecho/);
  assert.match(r.text, /~50 g\/h/);
});

test('sanitizeAnswer valida y recorta', () => {
  assert.ok(sanitizeAnswer({ status: 'x' }).error);
  const { answer } = sanitizeAnswer({ status: 'done', feeling: 9, rpe: '7', pain: { label: 'Rodilla', level: 12 }, reason: 'tired', notes: 'ok' });
  assert.equal(answer.feeling, 5);
  assert.equal(answer.rpe, 7);
  assert.equal(answer.pain.level, 10);
  assert.equal(answer.reason, null); // solo si se saltó
});

test('resumen para el chat y contexto del diario', () => {
  assert.equal(answerSummary({ status: 'done', feeling: 4, rpe: 5, pain: { label: 'Rodilla', level: 2 } }), '✅ Entrené, me sentí 🙂 (4/5), RPE 5, Rodilla 2/10');
  const ctx = dailyContextText([{ date: '2027-03-09', status: 'skipped', reason: 'time', planned: { title: 'Rodaje suave', km: 8 } }]);
  assert.match(ctx, /DIARIO DEL COACH/);
  assert.match(ctx, /2027-03-09 \(tocaba Rodaje suave 8 km\): ❌ Hoy no entrené \(sin tiempo\)/);
});

test('chat: "¿cómo me fue?" va al diario', () => {
  assert.equal(detectIntent('¿Cómo me fue esta semana?')?.name, 'myDiary');
  assert.equal(detectIntent('muéstrame mi diario')?.name, 'myDiary');
  assert.equal(detectIntent('¿cómo voy esta semana?')?.name, 'weeklyVerdict');
});

test('upcomingDays: semana para los recordatorios', () => {
  const d = upcomingDays({ today: '2027-03-09', plan, profile, days: 7, answeredToday: true, weeklyDone: false });
  assert.equal(d.length, 7);
  assert.equal(d[0].kind, 'run');
  assert.equal(d[0].answered, true);
  assert.match(d[0].hint, /7:00–7:30/);
  assert.equal(d[2].kind, 'gym'); // jueves
  assert.equal(d[5].type, 'long'); // domingo 14
  assert.equal(d[5].weeklyCheckin, true);
  assert.equal(d[4].kind, 'rest');
  assert.equal(upcomingDays({ today: '2027-03-09', days: 3 })[0].kind, null);
});

test('plannedFor: días de gimnasio del plan no son descanso', () => {
  const p = {
    sessions: [{ date: '2027-03-09', type: 'easy', distanceKm: 8, title: 'Rodaje', gymRoutine: 'Core' }],
    gymDays: [{ date: '2027-03-13', routine: 'Pierna' }],
  };
  const sab = plannedFor('2027-03-13', { plan: p, profile: null });
  assert.equal(sab.kind, 'gym');
  assert.equal(sab.title, 'Gym: Pierna');
  const mar = plannedFor('2027-03-09', { plan: p, profile: null });
  assert.equal(mar.kind, 'run');
  assert.equal(mar.gym, 'Core');
  assert.equal(plannedFor('2027-03-14', { plan: p, profile: null }).kind, 'rest');

  const s = companionState({ today: '2027-03-13', hour: 8, plan: p, profile: null });
  assert.equal(s.stage, 'pre');
  assert.match(s.bubble, /Pierna/);
  const run = companionState({ today: '2027-03-09', hour: 8, plan: p, profile: null });
  assert.match(run.bubble, /\+ gym \(Core\)/);
  const up = upcomingDays({ today: '2027-03-09', plan: p, profile: null, days: 5 });
  assert.equal(up[0].title, 'Rodaje + gym (Core)');
  assert.equal(up[4].kind, 'gym');
});
