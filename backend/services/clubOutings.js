// Salidas grupales de clubes con base de datos: genera las salidas de las
// series recurrentes, migra las salidas antiguas (embebidas en Club.outings)
// y arma las respuestas para la app. La lógica pura está en
// utils/outingSchedule.js. Ver docs/PANEL.md (fase 1).

const ClubOuting = require('../models/ClubOuting');
const OutingSeries = require('../models/OutingSeries');
const { occurrences, normalizeLocation, MATERIALIZE_DAYS } = require('../utils/outingSchedule');

const HOUR = 3600000;
const same = (a, b) => String(a?._id ?? a) === String(b?._id ?? b);

/** Pasa las salidas antiguas de `Club.outings` a la colección ClubOuting (una vez). */
async function migrateLegacyOutings(club) {
  if (!club.outings?.length) return;
  const docs = club.outings
    .filter((o) => o.date)
    .map((o) => ({
      club: club._id,
      createdBy: o.createdBy,
      title: o.title || 'Salida grupal',
      date: o.date,
      meetingPoint: o.meetingPoint || '',
      rsvps: (o.attendees || []).map((u) => ({ user: u, at: o.date })),
    }));
  if (docs.length) await ClubOuting.insertMany(docs);
  club.outings = [];
  await club.save();
}

/** Crea (si faltan) las salidas de las series activas para los próximos días. */
async function materializeSeries(clubId, now = new Date(), seriesList = null) {
  const series = seriesList || (await OutingSeries.find({ club: clubId, active: true }).lean());
  const from = new Date(now.getTime() - 3 * HOUR); // la de hace un rato aún admite check-in
  const to = new Date(now.getTime() + MATERIALIZE_DAYS * 24 * HOUR);
  const ops = [];
  for (const s of series) {
    for (const date of occurrences(s, from, to)) {
      ops.push({
        updateOne: {
          filter: { series: s._id, date },
          update: {
            $setOnInsert: {
              club: s.club,
              series: s._id,
              createdBy: s.createdBy,
              title: s.title,
              description: s.description,
              date,
              meetingPoint: s.meetingPoint,
              location: s.location,
              route: s.route,
              distanceKm: s.distanceKm,
              paceGroups: s.paceGroups,
              capacity: s.capacity,
              rsvps: [],
              checkins: [],
            },
          },
          upsert: true,
        },
      });
    }
  }
  if (!ops.length) return;
  try {
    await ClubOuting.bulkWrite(ops, { ordered: false });
  } catch (e) {
    // Dos peticiones a la vez pueden crear la misma salida: el índice único
    // lo impide y el duplicado se ignora.
    if (e?.code !== 11000 && !(e?.writeErrors || []).every((w) => w.code === 11000)) throw e;
  }
}

/** Migra + genera: llamar antes de listar salidas de un club. */
async function syncClubOutings(club, now = new Date()) {
  await migrateLegacyOutings(club);
  await materializeSeries(club._id, now);
}

/** Resumen de una salida para listas. */
function outingSummary(o, userId) {
  const mine = (o.rsvps || []).find((r) => same(r.user, userId));
  return {
    _id: o._id,
    title: o.title,
    date: o.date,
    meetingPoint: o.meetingPoint || '',
    location: normalizeLocation(o.location),
    distanceKm: o.distanceKm || 0,
    hasRoute: (o.route || []).length > 1,
    paceGroups: o.paceGroups || [],
    capacity: o.capacity || 0,
    attendees: (o.rsvps || []).length,
    checkins: (o.checkins || []).length,
    going: Boolean(mine),
    myPaceGroup: mine?.paceGroup ?? null,
    checkedIn: (o.checkins || []).some((c) => same(c.user, userId)),
    cancelled: Boolean(o.cancelled),
    recurring: Boolean(o.series),
    seriesId: o.series || null,
    createdBy: o.createdBy?._id ?? o.createdBy ?? null,
  };
}

/** Detalle: ruta + lista de inscritos (con grupo y asistencia). `o` con rsvps/checkins.user poblados. */
function outingDetail(o, userId) {
  const checked = new Map((o.checkins || []).map((c) => [String(c.user?._id ?? c.user), c]));
  const person = (u) => ({ _id: u?._id ?? u, name: u?.displayName || u?.username || 'Corredor', avatar: u?.avatar });
  const people = (o.rsvps || []).map((r) => ({
    ...person(r.user),
    paceGroup: r.paceGroup ?? null,
    checkedIn: checked.has(String(r.user?._id ?? r.user)),
    checkedInAt: checked.get(String(r.user?._id ?? r.user))?.at ?? null,
  }));
  // Quien llegó sin inscribirse también aparece.
  for (const c of o.checkins || []) {
    if (!people.some((p) => same(p._id, c.user))) {
      people.push({ ...person(c.user), paceGroup: null, checkedIn: true, checkedInAt: c.at, walkIn: true });
    }
  }
  return { ...outingSummary(o, userId), description: o.description || '', route: o.route || [], people };
}

module.exports = { syncClubOutings, materializeSeries, migrateLegacyOutings, outingSummary, outingDetail };
