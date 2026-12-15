/**
 * RAG del Coach sin depender de un LLM.
 *
 * 1. `search(query)`: BM25 sobre data/knowledgeBase.js (título, tags y
 *    preguntas pesan más que el cuerpo), con normalización de acentos,
 *    stopwords, sinónimos y un stemmer ligero para español.
 * 2. `detectIntent(text)`: reconoce preguntas que se responden con números
 *    exactos (calculadoras: ritmo, predicción de tiempo, IMC, agua, calorías)
 *    o con los datos del usuario (pasos, carreras, racha, nivel, retos).
 * 3. `answerOffline(...)`: arma la respuesta final sin IA. Con IA, chatService
 *    usa (1) y (2) como contexto del prompt y cita las fuentes.
 *
 * Todo lo de este archivo es puro salvo `resolveIntent`, que lee MongoDB
 * (los modelos se inyectan para poder testear con dobles).
 */
const KB = require('../data/knowledgeBase');

// ───────────────────────── Texto ─────────────────────────

const STOPWORDS = new Set(`a al algo algun alguna algunas alguno algunos ante aqui asi aun cada como con contra cual cuales cualquier cuando de del desde donde dos e el ella ellas ello ellos en entre era eres es esa esas ese eso esos esta estaba estan estar estas este esto estos estoy fue fueron ha han has hasta hay la las le les lo los mas me mi mis mucho muy nada ni no nos nosotros o os otra otro para pero poco por porque puedo puede que quien se sea ser si sin sobre son su sus tal tambien te tengo ti tu tus u un una uno unos y ya yo hola favor quiero quisiera saber dime decir explica explicame ayuda ayudame necesito podrias puedes debo deberia hacer hago tener buen buena bueno cosa cosas favor gracias`.split(/\s+/));

// Sinónimos → forma canónica (antes del stemming).
const SYNONYMS = {
  trotar: 'correr', trote: 'correr', running: 'correr', run: 'correr', corro: 'correr', corri: 'correr', corriendo: 'correr', carreras: 'carrera',
  km: 'kilometro', kms: 'kilometro', kilometros: 'kilometro', k: 'kilometro',
  pace: 'ritmo', velocidad: 'ritmo', rapido: 'ritmo', rapida: 'ritmo',
  agua: 'hidratacion', hidratarme: 'hidratacion', hidratar: 'hidratacion', beber: 'hidratacion', tomar: 'hidratacion',
  adelgazar: 'bajar peso', engordar: 'peso', grasa: 'peso', kilos: 'peso',
  pesas: 'fuerza', gym: 'gimnasio', gimnasio: 'gimnasio', musculo: 'musculo', musculos: 'musculo',
  pulso: 'frecuencia cardiaca', pulsaciones: 'frecuencia cardiaca', fc: 'frecuencia cardiaca',
  tenis: 'zapatillas', zapatos: 'zapatillas', calzado: 'zapatillas',
  borrar: 'eliminar', quitar: 'eliminar', suprimir: 'eliminar',
  '3d': 'tresd', relieve: 'tresd', desnivel: 'tresd', desniveles: 'tresd', montana: 'tresd',
  instagram: 'historia', stories: 'historia', story: 'historia', historias: 'historia',
  dolor: 'dolor', duele: 'dolor', molestia: 'dolor', molesta: 'dolor',
  dormir: 'sueno', duermo: 'sueno', cansado: 'cansancio', cansada: 'cansancio',
  amigo: 'espectador', amigos: 'espectador', ver: 'espectador', seguir: 'espectador',
};

function stripAccents(s) {
  return s.normalize('NFD').replace(/[̀-ͯ]/g, '');
}

function normalize(text) {
  return stripAccents(String(text || '').toLowerCase())
    .replace(/ñ/g, 'n')
    .replace(/[^a-z0-9\s]/g, ' ')
    .replace(/\s+/g, ' ')
    .trim();
}

const SUFFIXES = ['amientos', 'imientos', 'amiento', 'imiento', 'aciones', 'iciones', 'acion', 'icion', 'mente', 'iendo', 'ando', 'adas', 'idas', 'ados', 'idos', 'ada', 'ida', 'ado', 'ido', 'ces', 'es', 'ar', 'er', 'ir', 'as', 'os', 's', 'a', 'o', 'e'];

/** Stemmer ligero: quita una terminación frecuente dejando ≥ 4 letras. */
function stem(word) {
  if (word.length <= 4 || /^\d+$/.test(word)) return word;
  for (const suf of SUFFIXES) {
    if (word.endsWith(suf) && word.length - suf.length >= 4) {
      return word.slice(0, -suf.length);
    }
  }
  return word;
}

// Frases ambiguas antes de quitar stopwords ("¿qué como?" = comer, no "cómo").
const PHRASES = [
  [/\b(que|lo que) (como|comer|desayuno|ceno|almuerzo)\b/g, '$1 comer comida'],
  [/\bcomo (antes|despues)\b/g, 'comer $1'],
];

function tokenize(text) {
  const out = [];
  let norm = normalize(text);
  for (const [re, rep] of PHRASES) norm = norm.replace(re, rep);
  for (const raw of norm.split(' ')) {
    if (!raw || STOPWORDS.has(raw)) continue;
    const syn = SYNONYMS[raw];
    const words = syn ? syn.split(' ') : [raw];
    for (const w of words) {
      if (w.length < 2 && !/\d/.test(w)) continue;
      out.push(stem(w));
    }
  }
  return out;
}

// ───────────────────────── Índice BM25 ─────────────────────────

const FIELD_WEIGHTS = { title: 3, tags: 3, questions: 2, answer: 1 };
const K1 = 1.2;
const B = 0.75;

function buildIndex(docs) {
  const entries = docs.map((doc) => {
    const tf = new Map();
    let len = 0;
    for (const [field, weight] of Object.entries(FIELD_WEIGHTS)) {
      const value = Array.isArray(doc[field]) ? doc[field].join(' . ') : doc[field] || '';
      for (const t of tokenize(value)) {
        tf.set(t, (tf.get(t) || 0) + weight);
        len += weight;
      }
    }
    return { doc, tf, len };
  });
  const df = new Map();
  for (const e of entries) for (const t of e.tf.keys()) df.set(t, (df.get(t) || 0) + 1);
  const avgLen = entries.reduce((a, e) => a + e.len, 0) / Math.max(1, entries.length);
  return { entries, df, avgLen, n: entries.length };
}

const INDEX = buildIndex(KB);

/**
 * Devuelve hasta `k` documentos con `score` (BM25) y `coverage` (fracción de
 * términos distintos de la consulta que aparecen en el documento).
 */
function search(query, { k = 3, index = INDEX } = {}) {
  const qTokens = [...new Set(tokenize(query))];
  if (qTokens.length === 0) return [];
  const results = [];
  for (const e of index.entries) {
    let score = 0;
    let matched = 0;
    for (const t of qTokens) {
      const f = e.tf.get(t);
      if (!f) continue;
      matched++;
      const df = index.df.get(t) || 0;
      const idf = Math.log(1 + (index.n - df + 0.5) / (df + 0.5));
      score += idf * ((f * (K1 + 1)) / (f + K1 * (1 - B + (B * e.len) / index.avgLen)));
    }
    if (score > 0) results.push({ doc: e.doc, score, coverage: matched / qTokens.length });
  }
  results.sort((a, b) => b.score - a.score);
  return results.slice(0, k);
}

/** ¿El resultado es suficientemente bueno para responder solo con él? */
function isConfident(hit) {
  return !!hit && hit.score >= 2.2 && hit.coverage >= 0.3;
}

// ───────────────────────── Formatos ─────────────────────────

function fmtDuration(totalSec) {
  const s = Math.max(0, Math.round(totalSec));
  const h = Math.floor(s / 3600);
  const m = Math.floor((s % 3600) / 60);
  const sec = s % 60;
  return h > 0
    ? `${h}:${String(m).padStart(2, '0')}:${String(sec).padStart(2, '0')}`
    : `${m}:${String(sec).padStart(2, '0')}`;
}

function fmtPace(minPerKm) {
  if (!minPerKm || !Number.isFinite(minPerKm)) return 'n/d';
  let m = Math.floor(minPerKm);
  let s = Math.round((minPerKm - m) * 60);
  if (s === 60) { m += 1; s = 0; }
  return `${m}:${String(s).padStart(2, '0')}`;
}

function fmtNum(n, d = 0) {
  return Number(n).toLocaleString('es-PE', { minimumFractionDigits: d, maximumFractionDigits: d });
}

function fmtKm(km) {
  return fmtNum(km, km >= 100 ? 0 : km >= 10 ? 1 : 2);
}

// ───────────────────────── Parsers de números ─────────────────────────

const RACE_DISTANCES = [
  [/media\s*marat[oó]n|\b21\s*k\b|\b21[.,]1/, 21.0975],
  [/marat[oó]n|\b42\s*k\b|\b42[.,]2/, 42.195],
];

function parseDistanceKm(text) {
  const t = text.toLowerCase();
  for (const [re, km] of RACE_DISTANCES) if (re.test(t)) return km;
  const m = t.match(/(\d+(?:[.,]\d+)?)\s*(?:k\b|km\b|kms\b|kil[oó]metros?\b)/);
  if (m) return parseFloat(m[1].replace(',', '.'));
  const mt = t.match(/(\d+(?:[.,]\d+)?)\s*(?:m\b|metros\b)/);
  if (mt) return parseFloat(mt[1].replace(',', '.')) / 1000;
  return null;
}

/** Tiempo total en segundos: "52:30", "1:45:10", "1 h 20 min", "50 min", "45 minutos". */
function parseTimeSec(text) {
  const t = text.toLowerCase();
  // Evitar confundir el ritmo "5:30 min/km" con un tiempo.
  const noPace = t.replace(/(\d+:\d{2})\s*(?:min)?\s*(?:\/|por)\s*(?:km|kil[oó]metro)/g, ' ')
    .replace(/ritmo\s*(?:de\s*)?\d+:\d{2}/g, ' ');
  const hms = noPace.match(/\b(\d{1,2}):(\d{2}):(\d{2})\b/);
  if (hms) return +hms[1] * 3600 + +hms[2] * 60 + +hms[3];
  const ms = noPace.match(/\b(\d{1,3}):(\d{2})\b/);
  if (ms) return +ms[1] * 60 + +ms[2];
  const h = noPace.match(/(\d+(?:[.,]\d+)?)\s*(?:h\b|hr\b|hrs\b|horas?\b)/);
  const m = noPace.match(/(\d+)\s*(?:min\b|mins\b|minutos?\b|')/);
  const s = noPace.match(/(\d+)\s*(?:s\b|seg\b|segundos?\b)/);
  if (!h && !m) return null;
  return (h ? parseFloat(h[1].replace(',', '.')) * 3600 : 0) + (m ? +m[1] * 60 : 0) + (s ? +s[1] : 0);
}

/** Ritmo en min/km: "5:30 min/km", "ritmo de 6:00", "ritmo 6 min". */
function parsePace(text) {
  const t = text.toLowerCase();
  let m = t.match(/(\d{1,2}):(\d{2})\s*(?:min)?\s*(?:\/|por)\s*(?:km|kil[oó]metro)/);
  if (!m) m = t.match(/ritmo\s*(?:de\s*|a\s*)?(\d{1,2}):(\d{2})/);
  if (m) return +m[1] + +m[2] / 60;
  const m2 = t.match(/ritmo\s*(?:de\s*|a\s*)?(\d{1,2}(?:[.,]\d+)?)\s*(?:min)/) || t.match(/(\d{1,2}(?:[.,]\d+)?)\s*min\s*(?:\/|por)\s*km/);
  if (m2) return parseFloat(m2[1].replace(',', '.'));
  return null;
}

function parseWeightKg(text) {
  const m = text.toLowerCase().match(/(\d{2,3}(?:[.,]\d+)?)\s*(?:kg\b|kilos?\b|kilogramos?\b)/);
  return m ? parseFloat(m[1].replace(',', '.')) : null;
}

function parseHeightCm(text) {
  const t = text.toLowerCase();
  const m = t.match(/(\d)[.,](\d{1,2})\s*(?:m\b|metros?\b)?/);
  if (m && /mid|altura|estatura|mido|m\b|metro/.test(t)) {
    const v = parseFloat(`${m[1]}.${m[2].padEnd(2, '0')}`);
    if (v > 1 && v < 2.5) return v * 100;
  }
  const cm = t.match(/(\d{3})\s*(?:cm\b|cent[ií]metros?\b)/);
  if (cm) return +cm[1];
  return null;
}

// ───────────────────────── Intenciones ─────────────────────────

const FIRST_PERSON = /\b(mi|mis|llevo|llevamos|he|hice|corri|tengo|voy|me falta|me faltan|mio|mia)\b/;

/**
 * Detecta qué se pregunta. Devuelve `{ name, params }` o `null`.
 * Puro: no toca la base de datos.
 */
function detectIntent(raw) {
  const text = String(raw || '');
  const n = normalize(text);
  if (!n) return null;

  if (/^(hola|holi|buenas|buenos dias|buenas tardes|buenas noches|hey|que tal)\b/.test(n) && n.split(' ').length <= 4) {
    return { name: 'greeting', params: {} };
  }
  if (/^(gracias|muchas gracias|genial|perfecto|ok|okey|listo|vale)\b/.test(n) && n.split(' ').length <= 4) {
    return { name: 'thanks', params: {} };
  }

  const dist = parseDistanceKm(text);
  const time = parseTimeSec(text);
  const pace = parsePace(text);
  const weight = parseWeightKg(text);
  const height = parseHeightCm(text);

  // Predicción: "cuánto haría en 10k", "predice mi media maratón".
  const predictRe = /(predic|prono|cuanto (haria|tardaria|hare|tardare|puedo hacer)|que tiempo (haria|podria|hare)|en cuanto (haria|correria))/;
  const pm = n.match(predictRe);
  // Distancia objetivo = la que aparece DESPUÉS de "¿cuánto haría…?"
  // ("si corro 5 km en 27 min, ¿cuánto haría en 10K?" → 10K).
  const targetKm = pm ? parseDistanceKm(n.slice(pm.index)) || dist : null;
  if (pm && targetKm) {
    const from = text.match(/(?:si\s+)?(?:corro|hago|hice|corri)\s+(.+?)\s+en\s+([\d:]+(?:\s*(?:min|minutos|h|horas))?)/i);
    let base = null;
    if (from) {
      const d1 = parseDistanceKm(from[1]);
      const t1 = parseTimeSec(from[2].includes(':') || /min|h/.test(from[2]) ? from[2] : `${from[2]} min`);
      if (d1 && t1 && Math.abs(d1 - targetKm) > 1e-6) base = { km: d1, sec: t1 };
    }
    return { name: 'predict', params: { targetKm, base } };
  }

  // Calculadora de ritmo: necesita 2 de 3 (distancia, tiempo, ritmo).
  const known = [dist != null, time != null, pace != null].filter(Boolean).length;
  if (known >= 2 && /(ritmo|tiempo|tardo|tardaria|haria|cuanto|calcula|velocidad|en\b|a\b)/.test(n)) {
    return { name: 'paceCalc', params: { km: dist, sec: time, pace } };
  }

  if (/\bimc\b|masa corporal|peso ideal/.test(n)) {
    return { name: 'bmi', params: { weight, height } };
  }
  if (/(cuanta agua|cuantos litros|cuanto liquido|agua (debo|tengo que|al dia|diaria)|hidratarme cuanto)/.test(n)) {
    return { name: 'water', params: { weight } };
  }
  if (/(calorias|kcal|quemo|queme|gasto)/.test(n) && (dist || time || /pasos/.test(n))) {
    const steps = n.match(/(\d[\d.]*)\s*pasos/);
    return {
      name: 'calories',
      params: {
        km: dist,
        steps: steps ? parseInt(steps[1].replace(/\./g, ''), 10) : null,
        weight,
        walking: /camin|pasos/.test(n),
      },
    };
  }

  // Plan de entrenamiento y riesgo de lesión (datos propios aunque no se
  // diga "mi": "¿qué toca hoy?").
  if (/(que (me )?toca|toca hoy|mi plan\b|plan de (hoy|entrenamiento)|que corro hoy|entreno de hoy|hoy que corro)/.test(n)) {
    return { name: 'planToday', params: {} };
  }
  if (/(mi diario|como me (fue|ha ido|esta yendo)|como (vengo|voy) entrenando|que te dije (ayer|hoy)|mis (ultimos|ultimas) (dias|entrenos|sesiones))/.test(n)) {
    return { name: 'myDiary', params: {} };
  }
  if (/(veredicto|check-?in|reporte (de la )?semana|como voy (esta|la) semana|que hago (esta|la) semana|que cambio (esta|la) semana|sigo la hoja|bajo (el )?volumen)/.test(n)) {
    return { name: 'weeklyVerdict', params: {} };
  }
  if (/(riesgo de (lesion|lesionarme)|me (voy a |puedo |podria )?lesionar|estoy sobreentrenad|sobrecarga|mucha carga)/.test(n)) {
    return { name: 'injuryRisk', params: {} };
  }

  // Datos del usuario: requieren primera persona para no robar preguntas
  // generales ("¿cuántos pasos debo dar al día?" va a la base).
  const mine = FIRST_PERSON.test(n);
  if (!mine) return null;

  if (/(records|recordes|marcas personales|\bprs?\b|mejores (tiempos|marcas)|mejor tiempo en)/.test(n)) {
    return { name: 'myRecords', params: {} };
  }

  if (/pasos/.test(n)) {
    return { name: 'mySteps', params: { period: /semana/.test(n) ? 'week' : /mes/.test(n) ? 'month' : 'today' } };
  }
  if (/\b(mejor|mas larga|mas rapida|record|marca personal|maximo)\b/.test(n) && /(carrera|correr|km|kilometro|ritmo)/.test(n)) {
    return { name: 'bestRun', params: { by: /rapid|ritmo/.test(n) ? 'pace' : 'distance' } };
  }
  if (/(ultima|ultimo|reciente)/.test(n) && /(carrera|corrida|salida|correr|recorrido)/.test(n)) {
    return { name: 'lastRun', params: {} };
  }
  if (/(km|kilometro|distancia)/.test(n) && /(semana|mes|total|llevo|acumul|ano)/.test(n)) {
    return { name: 'myKm', params: { period: /semana/.test(n) ? 'week' : /ano/.test(n) ? 'year' : /total|siempre/.test(n) ? 'all' : 'month' } };
  }
  if (/(racha|gimnasio|entrenamiento|entreno|rutina|workout)/.test(n)) {
    return { name: 'myGym', params: {} };
  }
  if (/(nivel|xp|experiencia|subir de nivel)/.test(n)) {
    return { name: 'myLevel', params: {} };
  }
  if (/(reto|retos|desafio|rival)/.test(n)) {
    return { name: 'myChallenges', params: {} };
  }
  return null;
}

const RIEGEL = 1.06;

function riegel(baseKm, baseSec, targetKm) {
  return baseSec * Math.pow(targetKm / baseKm, RIEGEL);
}

/** Calculadoras puras (no necesitan base de datos). */
function computeCalculator(intent, profile = {}) {
  const p = intent.params;
  switch (intent.name) {
    case 'paceCalc': {
      let { km, sec, pace } = p;
      if (km && sec) {
        pace = sec / 60 / km;
        return `🧮 **${fmtKm(km)} km en ${fmtDuration(sec)}** = ritmo **${fmtPace(pace)} min/km** (${fmtNum(km / (sec / 3600), 1)} km/h).`;
      }
      if (km && pace) {
        sec = pace * 60 * km;
        return `🧮 A **${fmtPace(pace)} min/km**, ${fmtKm(km)} km te toman **${fmtDuration(sec)}**.`;
      }
      if (sec && pace) {
        km = sec / 60 / pace;
        return `🧮 En **${fmtDuration(sec)}** a **${fmtPace(pace)} min/km** recorres **${fmtKm(km)} km**.`;
      }
      return null;
    }
    case 'bmi': {
      const w = p.weight || profile.weight;
      const h = p.height || profile.height;
      if (!w || !h) {
        return 'Para calcular tu IMC necesito **peso y altura**. Ej.: *"mi IMC si peso 68 kg y mido 1,65"*, o regístralos en tu **Perfil**.';
      }
      // Truncado a 1 decimal: 24,98 no debe mostrarse "25,0 (normal)".
      const bmi = Math.floor((w / Math.pow(h / 100, 2)) * 10) / 10;
      const cls = bmi < 18.5 ? 'bajo peso' : bmi < 25 ? 'normal' : bmi < 30 ? 'sobrepeso' : 'obesidad';
      const lo = 18.5 * Math.pow(h / 100, 2);
      const hi = 24.9 * Math.pow(h / 100, 2);
      return `🧮 Con **${fmtNum(w, 1)} kg** y **${fmtNum(h / 100, 2)} m**, tu IMC es **${fmtNum(bmi, 1)}** (${cls} según la OMS).\nRango "normal" para tu altura: **${fmtNum(lo, 0)}–${fmtNum(hi, 0)} kg**.\n\n_El IMC no distingue músculo de grasa: tómalo como referencia._`;
    }
    case 'water': {
      const w = p.weight || profile.weight;
      if (!w) return 'Una guía práctica es **35 ml por kg** de peso al día. Dime tu peso (ej. *"¿cuánta agua si peso 70 kg?"*) y lo calculo.';
      const base = w * 0.035;
      return `💧 Con **${fmtNum(w, 0)} kg**: unos **${fmtNum(base, 1)} L al día** como base.\n- Días de entrenamiento: suma **0,5–1 L por hora** de ejercicio.\n- Con calor o mucho sudor, agrega electrolitos.`;
    }
    case 'calories': {
      const w = p.weight || profile.weight || 70;
      let km = p.km;
      if (!km && p.steps) km = p.steps / 1300;
      if (!km) return null;
      const perKm = p.walking ? 0.5 : 1.0;
      const kcal = w * km * perKm;
      return `🔥 ${p.walking ? 'Caminando' : 'Corriendo'} **${fmtKm(km)} km** con **${fmtNum(w, 0)} kg** gastas aprox. **${fmtNum(kcal, 0)} kcal**${profile.weight || p.weight ? '' : ' (calculé con 70 kg: registra tu peso en el Perfil)'}.\n\n_Estimación: ~${perKm} kcal por kg y km._`;
    }
    case 'predict': {
      if (!p.base) return null;
      const t = riegel(p.base.km, p.base.sec, p.targetKm);
      return predictionText(p.base, p.targetKm, t);
    }
    case 'greeting':
      return null;
    default:
      return null;
  }
}

function predictionText(base, targetKm, sec) {
  const label = targetKm === 21.0975 ? 'media maratón' : targetKm === 42.195 ? 'maratón' : `${fmtKm(targetKm)} km`;
  return `🔮 Partiendo de **${fmtKm(base.km)} km en ${fmtDuration(base.sec)}**${base.label ? ` (${base.label})` : ''}, tu predicción para **${label}** es **${fmtDuration(sec)}** (ritmo ${fmtPace(sec / 60 / targetKm)} min/km).\n\n_Fórmula de Riegel: supone que entrenas para esa distancia. Para 21K/42K necesitas tiradas largas._`;
}

// ───────────────────────── Datos del usuario (MongoDB) ─────────────────────────

function startOfDay(d = new Date()) {
  const s = new Date(d);
  s.setHours(0, 0, 0, 0);
  return s;
}

function periodStart(period) {
  const now = new Date();
  if (period === 'today') return startOfDay(now);
  if (period === 'week') return new Date(startOfDay(now).getTime() - 6 * 86400000);
  if (period === 'month') return new Date(now.getFullYear(), now.getMonth(), 1);
  if (period === 'year') return new Date(now.getFullYear(), 0, 1);
  return new Date(0);
}

const PERIOD_LABEL = { today: 'hoy', week: 'en los últimos 7 días', month: 'este mes', year: 'este año', all: 'en total' };

function runLine(r) {
  const date = r.startedAt ? new Date(r.startedAt).toLocaleDateString('es-PE', { day: 'numeric', month: 'short' }) : '';
  const secs = r.startedAt && r.endedAt ? (new Date(r.endedAt) - new Date(r.startedAt)) / 1000 : 0;
  return `**${fmtKm(r.totalDistance || 0)} km**${secs > 0 ? ` en ${fmtDuration(secs)}` : ''}, ritmo ${fmtPace(r.avgPace)} min/km${date ? ` (${date})` : ''}`;
}

/**
 * Resuelve las intenciones que necesitan datos. `models` = { StepEntry,
 * TrackingSession, Workout, Challenge }. Devuelve texto markdown o null.
 */
async function resolveIntent(intent, user, models) {
  if (!intent) return null;
  const profile = { weight: user?.weight > 0 ? user.weight : null, height: user?.height > 0 ? user.height : null };
  const name = user?.displayName || user?.username || '';
  const runFilter = { runner: user._id, status: 'completed', deletedAt: null, sport: { $ne: 'ride' }, totalDistance: { $gt: 0.05 } };

  switch (intent.name) {
    case 'greeting':
      return `¡Hola${name ? `, ${name.split(' ')[0]}` : ''}! 👋 Soy tu Coach. Pregúntame por **tus pasos, tu última carrera, tu mejor marca**, pídeme **calcular un ritmo** o **predecir tu 10K**, o consúltame de running, fuerza y nutrición.`;
    case 'thanks':
      return '¡De nada! 💪 Aquí estoy cuando quieras. ¿Salimos a sumar pasos?';

    case 'predict': {
      const direct = computeCalculator(intent, profile);
      if (direct) return direct;
      const since = new Date(Date.now() - 120 * 86400000);
      const runs = await models.TrackingSession.find({ ...runFilter, totalDistance: { $gte: 2 }, startedAt: { $gte: since } })
        .select('totalDistance avgPace startedAt endedAt')
        .lean();
      // La carrera con mejor "rendimiento" = mejor tiempo equivalente al objetivo.
      let best = null;
      for (const r of runs) {
        const sec = r.endedAt && r.startedAt ? (new Date(r.endedAt) - new Date(r.startedAt)) / 1000 : (r.avgPace || 0) * 60 * r.totalDistance;
        if (!sec) continue;
        const pred = riegel(r.totalDistance, sec, intent.params.targetKm);
        if (!best || pred < best.pred) best = { pred, km: r.totalDistance, sec, label: new Date(r.startedAt).toLocaleDateString('es-PE', { day: 'numeric', month: 'short' }) };
      }
      if (!best) {
        return 'Para predecir tu tiempo necesito una carrera tuya de **al menos 2 km** en los últimos 4 meses (grábala en **Tracking**), o dime una marca: *"si corro 5 km en 27 min, ¿cuánto haría en 10K?"*.';
      }
      return predictionText({ km: best.km, sec: best.sec, label: `tu carrera del ${best.label}` }, intent.params.targetKm, best.pred);
    }

    case 'mySteps': {
      const since = periodStart(intent.params.period);
      const perDay = await models.StepEntry.aggregate([
        { $match: { user: user._id, date: { $gte: since } } },
        { $group: { _id: { $dateToString: { format: '%Y-%m-%d', date: '$date' } }, steps: { $max: '$steps' } } },
      ]);
      const total = perDay.reduce((a, d) => a + d.steps, 0);
      if (intent.params.period === 'today') {
        const left = Math.max(0, 10000 - total);
        return total > 0
          ? `👟 Hoy llevas **${fmtNum(total)} pasos** (≈ ${fmtKm(total / 1300)} km).${left > 0 ? ` Te faltan **${fmtNum(left)}** para los 10.000: unos **${Math.ceil(left / 100)} min** caminando.` : ' ¡Ya pasaste los 10.000! 🎉'}`
          : '👟 Hoy todavía no registraste pasos. Regístralos en la pestaña **Pasos** (cuentan para tus retos y tu monedero).';
      }
      const days = perDay.length;
      return `👟 ${PERIOD_LABEL[intent.params.period]} sumas **${fmtNum(total)} pasos** en ${days} día${days === 1 ? '' : 's'} con registro${days ? ` (promedio **${fmtNum(total / days)}/día**)` : ''}.`;
    }

    case 'lastRun': {
      const r = await models.TrackingSession.findOne(runFilter).sort({ startedAt: -1 })
        .select('title totalDistance avgPace startedAt endedAt').lean();
      if (!r) return '🏃 Aún no tienes carreras grabadas. Inicia una en la pestaña **Tracking** y aparecerá aquí.';
      return `🏃 Tu última carrera: ${runLine(r)}.\nÁbrela en **Tracking → Mis carreras** para ver parciales, elevación y la **vista 3D**.`;
    }

    case 'bestRun': {
      const sort = intent.params.by === 'pace' ? { avgPace: 1 } : { totalDistance: -1 };
      const filter = intent.params.by === 'pace' ? { ...runFilter, totalDistance: { $gte: 1 }, avgPace: { $gt: 2 } } : runFilter;
      const r = await models.TrackingSession.findOne(filter).sort(sort)
        .select('title totalDistance avgPace startedAt endedAt').lean();
      if (!r) return '🏆 Todavía no hay carreras para comparar. ¡La primera siempre es récord!';
      return intent.params.by === 'pace'
        ? `⚡ Tu carrera **más rápida** (≥ 1 km): ${runLine(r)}.`
        : `🏆 Tu carrera **más larga**: ${runLine(r)}.`;
    }

    case 'myKm': {
      const since = periodStart(intent.params.period);
      const runs = await models.TrackingSession.find({ ...runFilter, startedAt: { $gte: since } })
        .select('totalDistance').lean();
      const km = runs.reduce((a, r) => a + (r.totalDistance || 0), 0);
      return runs.length
        ? `📈 ${PERIOD_LABEL[intent.params.period][0].toUpperCase()}${PERIOD_LABEL[intent.params.period].slice(1)} corriste **${fmtKm(km)} km** en ${runs.length} carrera${runs.length === 1 ? '' : 's'} (promedio ${fmtKm(km / runs.length)} km).`
        : `📈 No hay carreras grabadas ${PERIOD_LABEL[intent.params.period]}. ¿Sales hoy? 😉`;
    }

    case 'planToday': {
      if (!models.TrainingPlan) return null;
      const plan = await models.TrainingPlan.findOne({ user: user._id, active: true }).lean();
      if (!plan) return '📅 Aún no tienes un plan. Créalo en **Explorar → Plan de carrera**: eliges tu carrera (5K, 10K, 21K o 42K), la fecha y los días por semana, y te armo el calendario.';
      const { localDateStr, sessionForDate, planProgress } = require('./planGenerator');
      const today = localDateStr(new Date(), plan.tzOffsetMin);
      const s = sessionForDate(plan, today);
      const prog = planProgress(plan, today);
      const days = Math.round((Date.parse(plan.raceDate) - Date.parse(today)) / 86400000);
      const head = s
        ? `📅 **Hoy toca: ${s.title}** — ${s.distanceKm} km. ${s.description}${s.done ? ' ✅ ¡Ya la hiciste!' : ''}`
        : `📅 Hoy es **descanso** en tu plan.${prog.next ? ` Próxima sesión: **${prog.next.title}** (${prog.next.distanceKm} km) el ${prog.next.date}.` : ''}`;
      return `${head}\nFaltan **${days} días** para tu ${plan.goalLabel}${plan.raceName ? ` (${plan.raceName})` : ''}. Cumplimiento: ${prog.adherence ?? 0} %.`;
    }

    case 'injuryRisk': {
      const { assessInjuryRisk } = require('../utils/runStats');
      const since = new Date(Date.now() - 35 * 86400000);
      const runs = await models.TrackingSession.find({ ...runFilter, startedAt: { $gte: since } })
        .select('startedAt endedAt totalDistance avgPace').lean();
      const r = assessInjuryRisk(runs);
      const icon = { high: '🔴', moderate: '🟠', low: '🟢', unknown: '⚪' }[r.level];
      const detail = r.level === 'unknown' ? '' : `\nÚltimos 7 días: **${fmtKm(r.acuteKm)} km** vs media **${fmtKm(r.baseWeeklyKm)} km/sem**${r.acwr != null ? ` (ACWR ${r.acwr})` : ''}.`;
      return `${icon} ${r.message}${detail}${r.tips.length ? `\n${r.tips.map((t) => `- ${t}`).join('\n')}` : ''}\nMás detalle en **Explorar → Mi progreso**.`;
    }

    case 'weeklyVerdict': {
      if (!models.WeeklyCheckin) return null;
      const last = await models.WeeklyCheckin.findOne({ user: user._id }).sort({ weekStart: -1 }).lean();
      if (!last || !last.reply) {
        return '🗓️ Aún no haces tu check-in semanal. Ve a **Explorar → Coach de maratón**: llena tu perfil (lesiones, FC suave, semana tipo) y cada domingo anota dolor, sueño y carreras. Te doy el veredicto (seguir / mantener / bajar) y qué cambia día por día.';
      }
      return `🗓️ Tu último check-in (semana del ${last.weekStart}):\n\n${last.reply}\n\nPara actualizarlo: **Explorar → Coach de maratón → Check-in**.`;
    }

    case 'myDiary': {
      if (!models.DailyCheck) return null;
      const days = await models.DailyCheck.find({ user: user._id }).sort({ date: -1 }).limit(7).lean();
      if (!days.length) return '📓 Aún no me has contado cómo te fue ningún día. En **Inicio** te pregunto "¿ya entrenaste?" y "¿cómo te fue?": con eso voy armando tu diario.';
      const { answerSummary } = require('./coachCompanion');
      const done = days.filter((d) => d.status === 'done');
      const feels = done.map((d) => d.feeling).filter(Boolean);
      const avg = feels.length ? feels.reduce((a, b) => a + b, 0) / feels.length : null;
      const pains = days.filter((d) => d.pain?.level >= 2);
      const lines = days.map((d) => `- **${d.date}**${d.planned?.title ? ` (${d.planned.title}${d.planned.km ? ` ${d.planned.km} km` : ''})` : ''}: ${answerSummary(d)}`);
      const tail = [];
      tail.push(`Entrenaste ${done.length} de ${days.length} días anotados${avg ? `, sensación media ${avg.toFixed(1).replace('.', ',')}/5` : ''}.`);
      if (pains.length) tail.push(`Ojo: ${pains[0].pain.label || 'dolor'} apareció ${pains.length} día${pains.length === 1 ? '' : 's'}; si llega a 4/10, fisio.`);
      return `📓 Tus últimos días:\n${lines.join('\n')}\n\n${tail.join(' ')}`;
    }

    case 'myRecords': {
      if (!models.RunRecord) return null;
      const recs = await models.RunRecord.find({ user: user._id }).sort({ distance: 1 }).lean();
      if (!recs.length) return '🏅 Aún no tienes récords. Se calculan solos al terminar cada carrera: tu mejor 1K, 5K, 10K, 21K y 42K dentro de cualquier salida.';
      const { labelFor } = require('../utils/bestEfforts');
      return `🏅 Tus récords personales:\n${recs.map((r) => `- **${labelFor(r.distance)}**: ${fmtDuration(r.seconds)} (${fmtPace(r.seconds / 60 / (r.distance / 1000))}/km)`).join('\n')}`;
    }

    case 'myGym': {
      const last = await models.Workout.findOne({ user: user._id }).sort({ date: -1 }).select('routineName date duration').lean();
      const monthCount = await models.Workout.countDocuments({ user: user._id, date: { $gte: periodStart('month') } });
      if (!last) return '💪 Aún no registras entrenamientos. Crea una rutina en **Gimnasio** y empieza tu racha.';
      const days = Math.floor((Date.now() - new Date(last.date)) / 86400000);
      return `💪 Último entrenamiento: **${last.routineName || 'Entreno libre'}** ${days === 0 ? 'hoy' : days === 1 ? 'ayer' : `hace ${days} días`} (${Math.round((last.duration || 0) / 60)} min). Este mes llevas **${monthCount}** entrenamiento${monthCount === 1 ? '' : 's'}.`;
    }

    case 'myLevel': {
      const level = user.level || 0;
      const xp = user.xp || 0;
      const nextTotal = (1000 * (level + 1) * (level + 2)) / 2;
      const left = Math.max(0, nextTotal - xp);
      return `⭐ Estás en **nivel ${level}** con **${fmtNum(xp)} XP**. Te faltan **${fmtNum(left)} XP** para el nivel ${level + 1}, o sea unos **${fmtNum(left * 10)} pasos**.`;
    }

    case 'myChallenges': {
      const list = await models.Challenge.find({ status: 'active', $or: [{ creator: user._id }, { opponent: user._id }] })
        .populate('creator opponent', 'displayName username').limit(5).lean();
      if (!list.length) return '🤝 No tienes retos activos. Crea uno en **Pasos → Crear reto** y compártele el código a un amigo.';
      const lines = [];
      for (const ch of list) {
        const totals = await models.StepEntry.aggregate([
          { $match: { challenge: ch._id } },
          { $group: { _id: '$user', steps: { $sum: '$steps' } } },
        ]);
        const mineSteps = totals.find((t) => String(t._id) === String(user._id))?.steps || 0;
        const rival = String(ch.creator?._id) === String(user._id) ? ch.opponent : ch.creator;
        const theirs = rival ? totals.find((t) => String(t._id) === String(rival._id))?.steps || 0 : 0;
        const diff = mineSteps - theirs;
        lines.push(`- vs **${rival?.displayName || rival?.username || 'esperando rival'}**: ${fmtNum(mineSteps)} vs ${fmtNum(theirs)} → ${diff >= 0 ? `ganas por ${fmtNum(diff)} 🟢` : `te faltan ${fmtNum(-diff)} 🔴`}`);
      }
      return `🤝 Tus retos activos:\n${lines.join('\n')}`;
    }

    default:
      return computeCalculator(intent, profile);
  }
}

// ───────────────────────── Respuesta sin IA ─────────────────────────

const DEFAULT_SUGGESTIONS = [
  '¿Cuántos pasos llevo hoy?',
  '¿Cuál fue mi última carrera?',
  '¿Cuánto haría en 10K?',
  '¿A qué ritmo hago 5 km en 30 min?',
  '¿Qué como antes de correr?',
  '¿Cómo veo mi carrera en 3D?',
  '¿Qué me toca hoy?',
  '¿Tengo riesgo de lesión?',
];

function sourcesOf(hits) {
  return hits.map((h) => ({ id: h.doc.id, title: h.doc.title, category: h.doc.category }));
}

function relatedSuggestions(hits, skipId) {
  return hits
    .filter((h) => h.doc.id !== skipId && h.doc.questions?.length)
    .slice(0, 3)
    .map((h) => {
      const q = h.doc.questions[0];
      return `¿${q.charAt(0).toUpperCase()}${q.slice(1)}?`;
    });
}

/**
 * Respuesta final sin LLM. `intentAnswer` (si hubo) manda; si no, la mejor
 * entrada de la base si es confiable; si no, una guía de qué preguntar.
 */
function composeOfflineAnswer({ intentAnswer, hits }) {
  const top = hits[0];
  if (intentAnswer) {
    return {
      reply: intentAnswer,
      sources: [],
      suggestions: relatedSuggestions(hits, null).slice(0, 2).concat(DEFAULT_SUGGESTIONS).slice(0, 3),
    };
  }
  if (isConfident(top)) {
    const related = hits.slice(1).filter((h) => h.score >= top.score * 0.5);
    let reply = top.doc.answer;
    if (related.length) {
      reply += `\n\n**Relacionado:** ${related.map((h) => h.doc.title).join(' · ')}`;
    }
    return { reply, sources: sourcesOf([top]), suggestions: relatedSuggestions(hits, top.doc.id) };
  }
  return {
    reply: `No encontré eso en mi base de conocimiento 🤔. Puedo ayudarte con:\n- 📊 tus datos (pasos, carreras, racha, nivel, retos)\n- 🧮 calcular ritmos, predecir tiempos, IMC, agua y calorías\n- 📚 running, fuerza, nutrición, recuperación y uso de la app${top ? `\n\n¿Quizás buscabas **${top.doc.title}**?` : ''}`,
    sources: [],
    suggestions: top ? relatedSuggestions(hits, null).concat(DEFAULT_SUGGESTIONS).slice(0, 4) : DEFAULT_SUGGESTIONS.slice(0, 4),
  };
}

/** Bloque de contexto para el prompt del LLM (RAG). */
function buildRagContext({ intentAnswer, hits }) {
  const parts = [];
  if (intentAnswer) {
    parts.push(`DATO CALCULADO PARA ESTA PREGUNTA (exacto: úsalo tal cual, no lo recalcules):\n${intentAnswer}`);
  }
  const useful = hits.filter((h) => h.score >= 1.2);
  if (useful.length) {
    parts.push('BASE DE CONOCIMIENTO DE LA APP (fuente confiable; prioriza esto y no lo contradigas):\n' +
      useful.map((h, i) => `[${i + 1}] ${h.doc.title}\n${h.doc.answer}`).join('\n\n'));
  }
  return parts.join('\n\n');
}

module.exports = {
  KB,
  normalize,
  tokenize,
  stem,
  search,
  isConfident,
  detectIntent,
  computeCalculator,
  resolveIntent,
  composeOfflineAnswer,
  buildRagContext,
  sourcesOf,
  parseDistanceKm,
  parseTimeSec,
  parsePace,
  fmtDuration,
  fmtPace,
  riegel,
  DEFAULT_SUGGESTIONS,
};
