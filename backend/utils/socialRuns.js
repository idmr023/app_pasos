// Lógica pura de los social runs: lee la ficha pública de un evento (JSON-LD de
// schema.org), la clasifica, la ubica y filtra por cercanía. Sin red ni base de
// datos. Ver docs/SOCIAL_RUNS.md.
const { haversine } = require('./geo');
const PLACES = require('../data/peruPlaces');

const SOURCE = { id: 'x1platano', name: 'x1Plátano', url: 'https://x1platano.com' };

const RUN_SPORTS = new Set(['running', 'social-run', 'trote', 'trail-running', 'maraton', 'media-maraton', 'ultra-maraton']);
// Categorías que mezclan deportes: solo entran si el texto habla de correr.
const MIXED_SPORTS = new Set(['navidad', 'entrenamientos']);
const DAY_MS = 24 * 60 * 60 * 1000;
const LIMA_OFFSET_MS = 5 * 60 * 60 * 1000; // Perú: UTC-5 todo el año

/** "José Luis  Bustamante" → "jose luis bustamante" */
function placeKey(s) {
  return String(s || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().replace(/\s+/g, ' ').trim();
}

function inPeru(lat, lng) {
  return Number.isFinite(lat) && Number.isFinite(lng) && lat > -18.6 && lat < 0.2 && lng > -81.6 && lng < -68.4;
}

/** Coordenadas exactas si la ficha las trae; si no, el centro del distrito o ciudad. */
function locate(geo, locality, region) {
  const lat = Number(geo?.latitude);
  const lng = Number(geo?.longitude);
  if (geo && inPeru(lat, lng)) return { lat, lng, approx: false };
  // "Pativilca, Barranca" → prueba completo y luego la primera parte.
  const key = [placeKey(locality || region), placeKey(String(locality || '').split(',')[0])].find((k) => Object.hasOwn(PLACES, k));
  const p = key ? PLACES[key] : null;
  return p ? { lat: p[0], lng: p[1], approx: true } : { lat: null, lng: null, approx: true };
}

function jsonLdBlocks(html) {
  const out = [];
  for (const m of html.matchAll(/<script[^>]*application\/ld\+json[^>]*>([\s\S]*?)<\/script>/g)) {
    try { out.push(JSON.parse(m[1])); } catch { /* bloque mal formado: se ignora */ }
  }
  return out;
}

/** "… Distancias: 6K, 10K. …" → [6, 10] */
function parseDistances(html) {
  const meta = html.match(/<meta name="description" content="([^"]*)"/)?.[1] || '';
  const list = meta.match(/Distancias?:\s*((?:\d+(?:[.,]\d+)?\s?K(?:,\s*)?)+)/i)?.[1] || '';
  const km = [...list.matchAll(/(\d+(?:[.,]\d+)?)\s?K/gi)]
    .map((m) => Number(m[1].replace(',', '.')))
    .filter((n) => n > 0 && n <= 200); // a veces el año se cuela como distancia
  return [...new Set(km)].sort((a, b) => a - b);
}

/** ¿Salida de comunidad o carrera con competencia? */
function classify({ name, description, sport }) {
  if (sport === 'social-run' || sport === 'trote' || sport === 'entrenamientos') return 'social';
  const social = /social\s*run|after\s*run|beer\s*run|entrenamiento|entreno|grupal|\btrote\b|\bfondo\b|run(?:ning)?\s*(?:club|crew)|salida\s+(?:de|en|con)\s/;
  return social.test(placeKey(name)) || social.test(placeKey(description)) ? 'social' : 'race';
}

const clip = (s, n) => String(s || '').replace(/\s+/g, ' ').trim().slice(0, n);

/**
 * Ficha HTML → datos para `SocialRun`, o null si no es un evento de correr
 * vigente. La descripción solo se usa para clasificar; no se guarda.
 */
function parseEventPage(html, { externalId, url }) {
  const blocks = jsonLdBlocks(html);
  const ev = blocks.find((b) => b?.startDate && b?.name);
  if (!ev || /Cancelled|Postponed/i.test(ev.eventStatus || '')) return null;
  const startAt = new Date(ev.startDate);
  if (Number.isNaN(startAt.getTime())) return null;

  const crumbs = blocks.find((b) => b?.['@type'] === 'BreadcrumbList')?.itemListElement || [];
  const sport = String(crumbs[1]?.item || '').split('/').pop();
  const text = placeKey(`${ev.name} ${ev.description || ''}`);
  const mixedRun = MIXED_SPORTS.has(sport)
    && /\b(run|running|corre|correr|corremos|trote|carrera)\b/.test(text) && !/\b(nadada|natacion|swim|ciclismo)\b/.test(text);
  if (!RUN_SPORTS.has(sport) && !mixedRun) return null;

  const address = ev.location?.address || {};
  const locality = clip(address.addressLocality, 80);
  const offer = Array.isArray(ev.offers) ? ev.offers[0] : ev.offers;
  const rawPrice = offer?.price;
  const price = rawPrice === undefined || rawPrice === null || rawPrice === '' ? NaN : Number(rawPrice);
  return {
    source: SOURCE.id,
    externalId: String(externalId),
    url,
    name: clip(ev.name, 160),
    kind: classify({ name: ev.name, description: ev.description, sport }),
    trail: sport === 'trail-running',
    startAt,
    allDay: (startAt.getTime() - LIMA_OFFSET_MS) % DAY_MS === 0, // medianoche de Lima = sin hora
    organizer: clip(ev.organizer?.name, 120),
    place: clip(ev.location?.name, 160),
    locality,
    region: clip(address.addressRegion, 80),
    ...locate(ev.location?.geo, locality, address.addressRegion),
    distancesKm: parseDistances(html),
    price: Number.isFinite(price) && price >= 0 ? price : null,
  };
}

/** Enlaces a fichas dentro de un listado → Map id → url absoluta. */
function eventLinks(html) {
  const out = new Map();
  for (const m of html.matchAll(/href="(\/events\/(\d+)\/[a-z0-9-]+)"/gi)) out.set(m[2], SOURCE.url + m[1]);
  return out;
}

/** Sitemap → Map id → Date de última modificación (o null). */
function sitemapEvents(xml) {
  const out = new Map();
  for (const m of xml.matchAll(/<url>([\s\S]*?)<\/url>/g)) {
    const id = m[1].match(/<loc>[^<]*\/events\/(\d+)\//)?.[1];
    if (!id) continue;
    const d = new Date(m[1].match(/<lastmod>([^<]+)</)?.[1] || NaN);
    out.set(id, Number.isNaN(d.getTime()) ? null : d);
  }
  return out;
}

/** Desde cuándo un evento sigue vigente: 2 h de gracia, o todo el día si no hay hora. */
function isUpcoming(run, now = Date.now()) {
  return new Date(run.startAt).getTime() + (run.allDay ? DAY_MS : 2 * 60 * 60 * 1000) > now;
}

/**
 * Filtra y ordena por fecha. Con `lat`/`lng` agrega `distanceKm` y aplica el
 * radio; `nearestKm` es el más cercano aunque quede fuera del radio.
 */
function nearby(runs, { lat, lng, radiusKm = null, kind = null, free = false, now = Date.now() } = {}) {
  const hasPos = Number.isFinite(lat) && Number.isFinite(lng);
  let list = runs
    .filter((r) => isUpcoming(r, now) && (!kind || r.kind === kind) && (!free || r.price === 0))
    .map((r) => ({
      ...r,
      distanceKm: hasPos && r.lat != null && r.lng != null
        ? Math.round(haversine(lat, lng, r.lat, r.lng) / 100) / 10 : null,
    }));
  const known = list.map((r) => r.distanceKm).filter((d) => d !== null);
  const nearestKm = known.length ? Math.min(...known) : null;
  if (hasPos && radiusKm) list = list.filter((r) => r.distanceKm !== null && r.distanceKm <= radiusKm);
  list.sort((a, b) => new Date(a.startAt) - new Date(b.startAt) || (a.distanceKm ?? Infinity) - (b.distanceKm ?? Infinity));
  return { runs: list, nearestKm };
}

module.exports = {
  SOURCE, placeKey, locate, parseDistances, classify, parseEventPage, eventLinks, sitemapEvents, isUpcoming, nearby,
};
