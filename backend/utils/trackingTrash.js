// Papelera de recorridos grabados: el corredor elimina una carrera y queda
// TRASH_DAYS días recuperable; después se borra con sus puntos GPS y mensajes.
const TRASH_DAYS = 15;
const DAY_MS = 24 * 60 * 60 * 1000;

/** Fecha a partir de la cual una carrera eliminada en `deletedAt` se purga. */
function purgeDateFor(deletedAt) {
  return new Date(new Date(deletedAt).getTime() + TRASH_DAYS * DAY_MS);
}

/** Días completos que le quedan en la papelera (mínimo 0). */
function daysLeft(deletedAt, now = new Date()) {
  const ms = purgeDateFor(deletedAt).getTime() - now.getTime();
  return Math.max(0, Math.ceil(ms / DAY_MS));
}

/** Las carreras eliminadas antes de este instante ya vencieron. */
function purgeCutoff(now = new Date()) {
  return new Date(now.getTime() - TRASH_DAYS * DAY_MS);
}

/**
 * Borra definitivamente sesiones (y sus puntos GPS + chat/ánimos).
 * `filter` se combina con deletedAt != null para no tocar carreras visibles.
 */
async function hardDeleteSessions(filter) {
  // require perezoso: los tests de las funciones puras no cargan mongoose.
  const TrackingSession = require('../models/TrackingSession');
  const TrackingLocation = require('../models/TrackingLocation');
  const LiveMessage = require('../models/LiveMessage');

  const sessions = await TrackingSession.find({ $and: [filter, { deletedAt: { $ne: null } }] })
    .select('_id code')
    .lean();
  if (sessions.length === 0) return 0;

  const ids = sessions.map((s) => s._id);
  const codes = sessions.map((s) => s.code);
  await Promise.all([
    TrackingLocation.deleteMany({ $or: [{ session: { $in: ids } }, { roomCode: { $in: codes } }] }),
    LiveMessage.deleteMany({ roomCode: { $in: codes } }),
  ]);
  await TrackingSession.deleteMany({ _id: { $in: ids } });
  return sessions.length;
}

/** Purga lo vencido (de un usuario o de todos). */
function purgeExpiredTrash(userId, now = new Date()) {
  const filter = { deletedAt: { $ne: null, $lte: purgeCutoff(now) } };
  if (userId) filter.runner = userId;
  return hardDeleteSessions(filter);
}

module.exports = { TRASH_DAYS, purgeDateFor, daysLeft, purgeCutoff, hardDeleteSessions, purgeExpiredTrash };
