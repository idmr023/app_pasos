// Ingesta de lotes de ubicaciones del corredor. La comparten el evento
// Socket.IO `locationBatch` (apps antiguas) y `POST /tracking/:roomCode/locations`
// (vía principal: HTTP aguanta mucho mejor los cortes de datos móviles que
// una conexión abierta). Es idempotente: un punto ya guardado (mismo
// roomCode + timestamp) no se duplica, así el cliente puede reintentar.
const { normalizeLocationPoint, samplePoints } = require('./plannedRoute');
const { getSessionIdForRoom } = require('./roomSessions');

const MAX_BATCH_POINTS = 500;
// Una sala cerrada por desconexión (autoClosed) solo se reabre si llegan
// puntos recientes: la cola guardada de una carrera vieja no debe revivirla.
const REOPEN_MAX_AGE_MS = 2 * 60 * 1000;

function normalizeBatch(rawPoints) {
  const raw = Array.isArray(rawPoints) ? rawPoints.slice(0, MAX_BATCH_POINTS) : [];
  return raw.map(normalizeLocationPoint).filter(Boolean);
}

function shouldReopenSession(session, points, now = Date.now()) {
  if (!session || session.status !== 'completed' || !session.autoClosed) return false;
  if (!points || points.length === 0) return false;
  const newest = Math.max(...points.map((p) => p.timestamp));
  return now - newest <= REOPEN_MAX_AGE_MS;
}

/**
 * Guarda los puntos nuevos y los retransmite a la sala.
 * @param {object} opts
 * @param {Array} opts.points puntos ya normalizados
 * @param {Function} opts.emit (event, payload) => void, hacia los espectadores
 * @returns {Promise<number>} cantidad de puntos nuevos guardados
 */
async function ingestLocationBatch({ roomCode, runnerId, points, TrackingSession, TrackingLocation, emit }) {
  if (points.length === 0) return 0;
  const sessionId = await getSessionIdForRoom(roomCode, TrackingSession);
  const stamps = points.map((p) => new Date(p.timestamp));
  const existing = await TrackingLocation.find({
    roomCode,
    timestamp: { $in: stamps },
  }).select('timestamp -_id').lean();
  const seen = new Set(existing.map((e) => new Date(e.timestamp).getTime()));
  // También deduplica dentro del mismo lote.
  const fresh = [];
  for (const p of points) {
    if (seen.has(p.timestamp)) continue;
    seen.add(p.timestamp);
    fresh.push(p);
  }
  if (fresh.length === 0) return 0;

  await TrackingLocation.insertMany(
    fresh.map((p) => ({
      ...p,
      roomCode,
      session: sessionId,
      runner: runnerId,
      timestamp: new Date(p.timestamp),
    })),
    { ordered: false },
  );
  if (fresh.length === 1) {
    emit('locationUpdate', fresh[0]);
  } else {
    emit('locationBatch', { points: samplePoints(fresh, 300) });
  }
  return fresh.length;
}

module.exports = {
  MAX_BATCH_POINTS,
  REOPEN_MAX_AGE_MS,
  normalizeBatch,
  shouldReopenSession,
  ingestLocationBatch,
};
