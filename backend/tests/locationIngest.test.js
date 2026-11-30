const test = require('node:test');
const assert = require('node:assert');
const {
  normalizeBatch,
  shouldReopenSession,
  ingestLocationBatch,
  REOPEN_MAX_AGE_MS,
} = require('../utils/locationIngest');
const { setSessionIdForRoom } = require('../utils/roomSessions');

function fakeLocationModel(existingStamps = []) {
  const inserted = [];
  return {
    inserted,
    find: () => ({
      select: () => ({
        lean: async () => existingStamps.map((t) => ({ timestamp: new Date(t) })),
      }),
    }),
    insertMany: async (docs) => {
      inserted.push(...docs);
      return docs;
    },
  };
}

const point = (ts, extra = {}) => ({ latitude: -12.1, longitude: -77.03, timestamp: ts, ...extra });

test('normalizeBatch descarta puntos inválidos y no-arrays', () => {
  assert.deepStrictEqual(normalizeBatch(null), []);
  const out = normalizeBatch([point(1000), { latitude: 'x', longitude: 2 }, point(2000)]);
  assert.strictEqual(out.length, 2);
});

test('shouldReopenSession solo reabre salas autoClosed con puntos recientes', () => {
  const now = 10_000_000;
  const closed = { status: 'completed', autoClosed: true };
  assert.strictEqual(shouldReopenSession(closed, [point(now - 1000)], now), true);
  assert.strictEqual(shouldReopenSession(closed, [point(now - REOPEN_MAX_AGE_MS - 1)], now), false);
  assert.strictEqual(shouldReopenSession({ status: 'completed', autoClosed: false }, [point(now)], now), false);
  assert.strictEqual(shouldReopenSession({ status: 'active' }, [point(now)], now), false);
  assert.strictEqual(shouldReopenSession(closed, [], now), false);
});

test('ingestLocationBatch es idempotente (ignora timestamps ya guardados y repetidos)', async () => {
  setSessionIdForRoom('ROOM01', 'session-id');
  const TrackingLocation = fakeLocationModel([1000]);
  const events = [];
  const count = await ingestLocationBatch({
    roomCode: 'ROOM01',
    runnerId: 'runner-id',
    points: normalizeBatch([point(1000), point(2000), point(2000), point(3000)]),
    TrackingSession: {},
    TrackingLocation,
    emit: (e, p) => events.push([e, p]),
  });
  assert.strictEqual(count, 2);
  assert.deepStrictEqual(TrackingLocation.inserted.map((d) => d.timestamp.getTime()), [2000, 3000]);
  assert.strictEqual(TrackingLocation.inserted[0].session, 'session-id');
  assert.strictEqual(events.length, 1);
  assert.strictEqual(events[0][0], 'locationBatch');
});

test('ingestLocationBatch emite locationUpdate con un solo punto nuevo y nada si no hay nuevos', async () => {
  setSessionIdForRoom('ROOM02', 'sid');
  const events = [];
  const emit = (e) => events.push(e);
  await ingestLocationBatch({
    roomCode: 'ROOM02', runnerId: 'r', points: normalizeBatch([point(5000)]),
    TrackingSession: {}, TrackingLocation: fakeLocationModel(), emit,
  });
  const none = await ingestLocationBatch({
    roomCode: 'ROOM02', runnerId: 'r', points: normalizeBatch([point(5000)]),
    TrackingSession: {}, TrackingLocation: fakeLocationModel([5000]), emit,
  });
  assert.deepStrictEqual(events, ['locationUpdate']);
  assert.strictEqual(none, 0);
});
