const test = require('node:test');
const assert = require('node:assert');
const {
  parseEventPage, eventLinks, sitemapEvents, locate, nearby, isUpcoming,
} = require('../utils/socialRuns');

const REF = { externalId: '10', url: 'https://x1platano.com/events/10/demo' };

function page({ sport = 'running', meta = 'Distancias: 6K, 10K. Texto', ...over } = {}) {
  const ev = {
    '@type': 'SportsEvent',
    name: 'Jueves en el malecón',
    startDate: '2026-12-18T01:30:00.000Z',
    eventStatus: 'https://schema.org/EventScheduled',
    description: 'Social run nocturno del club',
    location: { name: 'Parque Kennedy', address: { addressLocality: 'Miraflores', addressRegion: 'Lima' } },
    organizer: { name: 'Club Demo' },
    offers: { price: 0 },
    ...over,
  };
  const crumbs = { '@type': 'BreadcrumbList', itemListElement: [{}, { item: `https://x1platano.com/sport/${sport}` }, {}] };
  return `<meta name="description" content="${meta}"/>`
    + [ev, crumbs].map((j) => `<script type="application/ld+json">${JSON.stringify(j)}</script>`).join('');
}

test('ficha: datos, ubicación aproximada y sin descripción ni imagen', () => {
  const r = parseEventPage(page({ image: ['https://img/x.jpg'] }), REF);
  assert.equal(r.kind, 'social');
  assert.deepEqual(r.distancesKm, [6, 10]);
  assert.equal(r.price, 0);
  assert.equal(r.approx, true);
  assert.equal(r.allDay, false);
  assert.ok(!('description' in r) && !('image' in r));
});

test('ficha: coordenadas exactas, carrera, sin precio y sin hora', () => {
  const r = parseEventPage(page({
    name: 'Media Maratón Demo', description: 'Competencia con chip', startDate: '2026-12-19T05:00:00.000Z',
    location: { name: 'Meta', address: { addressLocality: 'Lima' }, geo: { latitude: -12.16, longitude: -77.03 } },
    offers: { priceCurrency: 'PEN' }, meta: 'Distancias: 21.1K, 2026K. X',
  }), REF);
  assert.equal(r.kind, 'race');
  assert.equal(r.approx, false);
  assert.equal(r.price, null);
  assert.equal(r.allDay, true);
  assert.deepEqual(r.distancesKm, [21.1]);
});

test('descarta otros deportes, cancelados y páginas sin datos', () => {
  assert.equal(parseEventPage(page({ sport: 'aguas-abiertas' }), REF), null);
  assert.equal(parseEventPage(page({ sport: 'navidad', name: 'Nadada navideña', description: 'Mar abierto' }), REF), null);
  assert.ok(parseEventPage(page({ sport: 'navidad', name: 'Santa Run' }), REF));
  assert.equal(parseEventPage(page({ eventStatus: 'https://schema.org/EventCancelled' }), REF), null);
  assert.equal(parseEventPage('<html></html>', REF), null);
});

test('enlaces y sitemap', () => {
  const links = eventLinks('<a href="/events/7/a-b"></a><a href="/events/7/a-b"></a><a href="/organizers/x"></a>');
  assert.deepEqual([...links], [['7', 'https://x1platano.com/events/7/a-b']]);
  const sm = sitemapEvents('<url><loc>https://x1platano.com/events/7/a-b</loc><lastmod>2026-11-10T16:32:40.708Z</lastmod></url><url><loc>https://x1platano.com/city</loc></url>');
  assert.equal(sm.size, 1);
  assert.equal(sm.get('7').toISOString(), '2026-11-10T16:32:40.708Z');
});

test('locate: tildes, desconocidos y coordenadas fuera del Perú', () => {
  assert.ok(locate(null, 'José Luis Bustamante y Rivero').lat < -16);
  assert.equal(locate(null, 'constructor').lat, null);
  assert.ok(locate(null, 'Pativilca, Barranca').lat > -11);
  assert.ok(locate(null, '', 'Cusco').lat < -13);
  assert.equal(locate({ latitude: 40, longitude: -3 }, 'Cusco').approx, true);
});

test('nearby: radio, orden por fecha, filtros y más cercano', () => {
  const now = Date.parse('2026-12-17T12:00:00Z');
  const base = { kind: 'social', price: 0, allDay: false };
  const runs = [
    { ...base, name: 'cusco', startAt: '2026-12-18T12:00:00Z', lat: -13.53, lng: -71.97 },
    { ...base, name: 'tarde', startAt: '2026-12-20T12:00:00Z', lat: -12.12, lng: -77.03 },
    { ...base, name: 'pronto', startAt: '2026-12-19T12:00:00Z', lat: -12.15, lng: -77.02, price: 20 },
    { ...base, name: 'sin lugar', startAt: '2026-12-19T12:00:00Z', lat: null, lng: null },
    { ...base, name: 'pasado', startAt: '2026-12-17T08:00:00Z', lat: -12.12, lng: -77.03 },
  ];
  const me = { lat: -12.12, lng: -77.03, now };
  assert.deepEqual(nearby(runs, { ...me, radiusKm: 25 }).runs.map((r) => r.name), ['pronto', 'tarde']);
  assert.deepEqual(nearby(runs, { ...me, radiusKm: 25, free: true }).runs.map((r) => r.name), ['tarde']);
  assert.equal(nearby(runs, { now }).runs.length, 4);
  const far = nearby(runs.slice(0, 1), { ...me, radiusKm: 25 });
  assert.equal(far.runs.length, 0);
  assert.ok(far.nearestKm > 400);
});

test('un evento sin hora sigue vigente todo el día', () => {
  const now = Date.parse('2026-12-19T23:00:00Z');
  assert.equal(isUpcoming({ startAt: '2026-12-19T05:00:00Z', allDay: true }, now), true);
  assert.equal(isUpcoming({ startAt: '2026-12-19T05:00:00Z', allDay: false }, now), false);
});
