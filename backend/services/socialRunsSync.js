const axios = require('axios');
const SocialRun = require('../models/SocialRun');
const { SOURCE, parseEventPage, eventLinks, sitemapEvents } = require('../utils/socialRuns');

// Copia local de los próximos social runs y carreras de x1platano.com. Solo usa
// páginas que su robots.txt permite (nunca /api/, /calendar/ ni /search), de a
// una por segundo, y solo relee las fichas que cambiaron según el sitemap.
// Se apaga con SOCIAL_RUNS_SYNC=off. Ver docs/SOCIAL_RUNS.md.

const LISTS = [
  '/', '/free',
  '/sport/social-run', '/sport/running', '/sport/trote', '/sport/trail-running', '/sport/media-maraton', '/sport/maraton',
  '/city/lima', '/city/arequipa', '/city/cusco', '/city/trujillo', '/city/piura', '/city/chiclayo', '/city/ica', '/city/iquitos',
];
const INTERVAL_MS = 12 * 60 * 60 * 1000;
const RETRY_MS = 30 * 60 * 1000;
const DELAY_MS = 1000;
const MAX_DETAILS = 150; // por pasada; lo que falte entra en la siguiente
// Los pasados se conservan un año: así no se vuelven a descargar en cada pasada.
const KEEP_PAST_MS = 365 * 24 * 60 * 60 * 1000;

let running = null;
let lastOk = 0;
let lastTry = 0;
// Fichas descartadas (otro deporte, canceladas): id → lastmod con que se leyeron.
const discarded = new Map();

const enabled = () => process.env.SOCIAL_RUNS_SYNC !== 'off';
const sleep = (ms) => new Promise((r) => { setTimeout(r, ms); });

async function fetchText(path) {
  await sleep(DELAY_MS);
  const res = await axios.get(path.startsWith('http') ? path : SOURCE.url + path, {
    timeout: 20000,
    responseType: 'text',
    maxContentLength: 5 * 1024 * 1024,
    headers: { 'User-Agent': 'social-runs-sync/1.0', 'Accept-Language': 'es-PE' },
  });
  return res.data;
}

async function run() {
  const sitemap = sitemapEvents(await fetchText('/sitemap.xml'));
  const found = new Map();
  for (const path of LISTS) {
    try {
      for (const [id, url] of eventLinks(await fetchText(path))) found.set(id, url);
    } catch (e) {
      console.warn(`[SocialRuns] ${path}: ${e.message}`); // un listado caído no frena el resto
    }
  }
  if (!found.size) throw new Error('ningún evento en los listados (¿cambió la web?)');

  const saved = await SocialRun.find({ source: SOURCE.id }).select('externalId url startAt sourceUpdatedAt').lean();
  const known = new Map(saved.map((s) => [s.externalId, s]));
  // Los ya guardados se revisan aunque salgan de los listados (pueden cancelarse).
  for (const s of saved) {
    if (s.startAt > new Date() && !found.has(s.externalId) && sitemap.has(s.externalId)) found.set(s.externalId, s.url);
  }

  const pending = [...found].filter(([id]) => {
    const k = known.get(id);
    const mod = sitemap.get(id);
    if (discarded.has(id)) return Boolean(mod) && mod.getTime() > discarded.get(id);
    return !k || (mod && (!k.sourceUpdatedAt || mod > k.sourceUpdatedAt));
  }).slice(0, MAX_DETAILS);

  let updated = 0;
  for (const [externalId, url] of pending) {
    try {
      const data = parseEventPage(await fetchText(url), { externalId, url });
      if (data) {
        discarded.delete(externalId);
        await SocialRun.updateOne(
          { source: SOURCE.id, externalId },
          { $set: { ...data, sourceUpdatedAt: sitemap.get(externalId) || new Date() } },
          { upsert: true },
        );
        updated++;
      } else {
        discarded.set(externalId, (sitemap.get(externalId) || new Date()).getTime());
        await SocialRun.deleteOne({ source: SOURCE.id, externalId });
      }
    } catch (e) {
      if (e.response?.status === 404 || e.response?.status === 410) await SocialRun.deleteOne({ source: SOURCE.id, externalId });
      else console.warn(`[SocialRuns] evento ${externalId}: ${e.message}`);
    }
  }

  // Retirados de la fuente (solo si el sitemap llegó sano) y pasados.
  if (sitemap.size > 50) {
    await SocialRun.deleteMany({ source: SOURCE.id, externalId: { $nin: [...sitemap.keys()] } });
  }
  await SocialRun.deleteMany({ startAt: { $lt: new Date(Date.now() - KEEP_PAST_MS) } });
  return updated;
}

/** Sincroniza si toca. Nunca lanza ni corre dos veces a la vez. */
function syncSocialRuns() {
  const now = Date.now();
  if (!enabled() || now - lastOk < INTERVAL_MS || now - lastTry < RETRY_MS) return running || Promise.resolve();
  if (!running) {
    lastTry = now;
    running = run()
      .then((n) => { lastOk = Date.now(); console.log(`[SocialRuns] ${n} evento(s) actualizados`); })
      .catch((e) => console.error('[SocialRuns] Error sincronizando:', e.message))
      .finally(() => { running = null; });
  }
  return running;
}

module.exports = { syncSocialRuns, isSyncing: () => running !== null };
