const test = require('node:test');
const assert = require('node:assert/strict');
const kb = require('../services/knowledgeBase');

const top = (q) => kb.search(q)[0]?.doc.id;

test('base de conocimiento: ids únicos y respuestas no vacías', () => {
  const ids = new Set();
  for (const d of kb.KB) {
    assert.ok(!ids.has(d.id), `id duplicado ${d.id}`);
    ids.add(d.id);
    assert.ok(d.title && d.answer && d.answer.length > 40, d.id);
  }
});

test('búsqueda: encuentra la entrada correcta con distintas formas de preguntar', () => {
  assert.equal(top('¿Cuántos pasos debo dar al día?'), 'pasos-diarios');
  assert.equal(top('como empiezo a correr'), 'empezar-a-correr');
  assert.equal(top('¿Qué como antes de correr?'), 'comer-antes');
  assert.equal(top('que como despues de entrenar'), 'comer-despues');
  assert.equal(top('me duele la rodilla'), 'lesiones-comunes');
  assert.equal(top('cómo BORRO una carrera'), 'app-eliminar-carrera');
  assert.equal(top('como veo mi carrera en 3D'), 'app-3d');
  assert.equal(top('compartir en historias de instagram'), 'app-3d');
  assert.equal(top('me duele el pecho'), 'senales-alarma');
  assert.equal(top('qué es fartlek'), 'tipos-entrenamiento');
  assert.equal(top('el gps no cuenta los km'), 'app-bateria-gps');
  assert.ok(kb.isConfident(kb.search('zona 2 frecuencia cardiaca')[0]));
});

test('búsqueda: no inventa con preguntas fuera de tema', () => {
  assert.ok(!kb.isConfident(kb.search('receta de ceviche')[0]));
  const out = kb.composeOfflineAnswer({ intentAnswer: null, hits: kb.search('receta de ceviche') });
  assert.match(out.reply, /No encontré/);
  assert.ok(out.suggestions.length > 0);
});

test('intenciones: preguntas generales NO se toman como datos del usuario', () => {
  assert.equal(kb.detectIntent('¿Cuántos pasos debo dar al día?'), null);
  assert.equal(kb.detectIntent('como mejoro mi ritmo'), null);
  assert.equal(kb.detectIntent('¿Cuántos pasos llevo hoy?').name, 'mySteps');
  assert.equal(kb.detectIntent('cuál fue mi última carrera').name, 'lastRun');
  assert.equal(kb.detectIntent('mi carrera más rápida').params.by, 'pace');
  assert.equal(kb.detectIntent('cuantos km llevo esta semana').params.period, 'week');
  assert.equal(kb.detectIntent('hola').name, 'greeting');
});

test('calculadora de ritmo: 2 de 3 datos', () => {
  const a = kb.computeCalculator(kb.detectIntent('10 km en 55 min'));
  assert.match(a, /5:30 min\/km/);
  const b = kb.computeCalculator(kb.detectIntent('a ritmo 5:30 min/km cuanto tardo en 21k'));
  assert.match(b, /1:56:02/);
  const c = kb.computeCalculator(kb.detectIntent('a que ritmo hago 5 km en 30 min'));
  assert.match(c, /6:00 min\/km/);
});

test('predicción (Riegel): distancia objetivo es la que va después de "cuánto haría"', () => {
  const i = kb.detectIntent('si corro 5 km en 27 min cuanto haria en 10k');
  assert.equal(i.name, 'predict');
  assert.equal(i.params.targetKm, 10);
  assert.deepEqual(i.params.base, { km: 5, sec: 1620 });
  assert.match(kb.computeCalculator(i), /56:18/);
  assert.equal(kb.detectIntent('cuanto haria en media maraton').params.targetKm, 21.0975);
});

test('IMC, agua y calorías', () => {
  assert.match(kb.computeCalculator(kb.detectIntent('mi imc si peso 68 kg y mido 1,65')), /24[.,]9/);
  assert.match(kb.computeCalculator(kb.detectIntent('cuanta agua debo tomar si peso 70 kg')), /2[.,]5 L/);
  assert.match(kb.computeCalculator(kb.detectIntent('calorias corriendo 5 km'), { weight: 60 }), /300 kcal/);
  // Sin peso ni perfil: pide el dato en vez de inventar.
  assert.match(kb.computeCalculator(kb.detectIntent('cual es mi imc')), /necesito/);
});

test('resolveIntent: usa los datos del usuario (modelos simulados)', async () => {
  const user = { _id: 'u1', displayName: 'Jessica Pérez', level: 2, xp: 3500 };
  const run = { totalDistance: 8.4, avgPace: 5.75, startedAt: new Date('2026-12-01T06:00:00Z'), endedAt: new Date('2026-12-01T06:48:18Z') };
  const chain = (v) => ({ sort: () => chain(v), select: () => chain(v), lean: async () => v });
  const models = {
    TrackingSession: { findOne: () => chain(run), find: () => chain([run]) },
    StepEntry: { aggregate: async () => [{ _id: 'x', steps: 6400 }] },
  };
  assert.match(await kb.resolveIntent(kb.detectIntent('mi ultima carrera'), user, models), /8[.,]40 km/);
  assert.match(await kb.resolveIntent(kb.detectIntent('cuantos pasos llevo hoy'), user, models), /6,400|6\.400|6400/);
  assert.match(await kb.resolveIntent(kb.detectIntent('mi nivel'), user, models), /2,500|2\.500|2500 XP/);
  assert.match(await kb.resolveIntent({ name: 'greeting', params: {} }, user, models), /Jessica/);
  const pred = await kb.resolveIntent(kb.detectIntent('cuanto haria en 10k'), user, models);
  assert.match(pred, /predicción para \*\*10/);
});

test('contexto RAG para el LLM incluye dato calculado y fuentes', () => {
  const ctx = kb.buildRagContext({ intentAnswer: 'X', hits: kb.search('que como antes de correr') });
  assert.match(ctx, /DATO CALCULADO/);
  assert.match(ctx, /Qué comer antes/);
});

test('intenciones nuevas: plan de hoy, riesgo de lesión y récords', () => {
  const kb = require('../services/knowledgeBase');
  assert.equal(kb.detectIntent('¿Qué me toca hoy?').name, 'planToday');
  assert.equal(kb.detectIntent('¿tengo riesgo de lesión?').name, 'injuryRisk');
  assert.equal(kb.detectIntent('cuáles son mis récords').name, 'myRecords');
  assert.equal(kb.search('cuando cambio mis zapatillas', { k: 1 })[0].doc.id, 'app-zapatillas');
});
