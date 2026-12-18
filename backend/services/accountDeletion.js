const axios = require('axios');

const { afterLeave } = require('../utils/clubRoles');
const wallet = require('./walletService');

const User = require('../models/User');
const ChangeRequest = require('../models/ChangeRequest');
const Challenge = require('../models/Challenge');
const Club = require('../models/Club');
const ClubEvent = require('../models/ClubEvent');
const ClubOuting = require('../models/ClubOuting');
const EventRegistration = require('../models/EventRegistration');
const LeagueGroup = require('../models/LeagueGroup');
const LiveMessage = require('../models/LiveMessage');
const NutritionPlan = require('../models/NutritionPlan');
const OutingSeries = require('../models/OutingSeries');
const PaymentProof = require('../models/PaymentProof');
const Segment = require('../models/Segment');
const SegmentEffort = require('../models/SegmentEffort');
const SessionComment = require('../models/SessionComment');
const StepEntry = require('../models/StepEntry');
const TrackingLocation = require('../models/TrackingLocation');
const TrackingSession = require('../models/TrackingSession');
const TrainingGroup = require('../models/TrainingGroup');

// Eliminar la cuenta (Perfil → Cuenta → Eliminar cuenta). Borra todo lo del
// usuario y lo saca de lo que comparte con otros (clubes, retos, grupos),
// sin romper lo ajeno. El usuario se borra al final: si algo falla a mitad,
// puede volver a intentarlo. Ver docs/PUBLIC_WEB.md.

// Colecciones en las que cada documento es solo de un usuario.
// tests/accountDeletion.test.js falla si un modelo nuevo con `user` no está
// aquí ni en SHARED.
const OWNED = {
  BodyEntry: 'user',
  BodyProfile: 'user',
  ChatConversation: 'user',
  DailyCheck: 'user',
  DailyStepCredit: 'user',
  ExerciseProgress: 'user',
  GameScore: 'user',
  LeagueMembership: 'user',
  NutritionDay: 'user',
  NutritionPlan: 'user',
  PersonalRecord: 'user',
  PlanTemplate: 'owner',
  Route: 'user',
  Routine: 'user',
  RunRecord: 'user',
  RunWorkout: 'user',
  RunnerProfile: 'user',
  SegmentEffort: 'user',
  Shoe: 'user',
  StepEntry: 'user',
  StravaState: 'user',
  TrainingPlan: 'user',
  TrainingProfile: 'user',
  TrainingSession: 'user',
  UserReward: 'user',
  Wallet: 'user',
  WalletTransaction: 'user',
  WeeklyCheckin: 'user',
  Workout: 'user',
};

// Colecciones compartidas: cada una tiene su propio tratamiento abajo.
const SHARED = [
  'Challenge', 'ChangeRequest', 'Club', 'ClubEvent', 'ClubOuting', 'EventRegistration', 'LeagueGroup', 'LiveMessage',
  'OutingSeries', 'Segment', 'SessionComment', 'TrackingLocation', 'TrackingSession', 'TrainingGroup',
];

const same = (a, b) => String(a) === String(b);

/**
 * Eventos próximos con inscritos en clubes donde el usuario está solo: si
 * borra la cuenta nadie podría atenderlos. Debe cancelarlos o sumar a alguien.
 */
async function blockingEvents(userId, now = new Date()) {
  const clubs = await Club.find({ members: [userId] }).select('_id').lean();
  if (!clubs.length) return [];
  const events = await ClubEvent.find({
    club: { $in: clubs.map((c) => c._id) },
    date: { $gte: now },
    status: { $in: ['published', 'closed'] },
  }).select('title').lean();
  const withPeople = await EventRegistration.distinct('event', {
    event: { $in: events.map((e) => e._id) },
    status: { $in: ['pending_payment', 'payment_review', 'confirmed'] },
  });
  return events.filter((e) => withPeople.some((id) => same(id, e._id))).map((e) => e.title);
}

async function leaveChallenges(userId) {
  for (const c of await Challenge.find({ $or: [{ creator: userId }, { opponent: userId }] })) {
    const rival = same(c.creator, userId) ? c.opponent : c.creator;
    if (!rival) {
      await wallet.refundChallenge(c);
      await StepEntry.deleteMany({ challenge: c._id });
      await c.deleteOne();
      continue;
    }
    // El rival conserva el reto y sus pasos: si terminó, se liquida y queda
    // cerrado; si sigue en curso, vuelve a esperar a alguien.
    const over = wallet.isChallengeOver(c);
    if (c.wager > 0) {
      if (over) {
        for (const u of [userId, rival]) await wallet.syncEarned(u).catch(() => {});
        await wallet.settleChallenge(c);
      } else if (c.wagerState === 'open') {
        await wallet.refundUserStakes(userId, c._id);
      }
    }
    await Challenge.updateOne({ _id: c._id }, { $set: { creator: rival, opponent: null, status: over ? 'finished' : 'waiting' } });
  }
}

async function deleteClub(clubId) {
  const eventIds = await ClubEvent.distinct('_id', { club: clubId });
  const regIds = await EventRegistration.distinct('_id', { event: { $in: eventIds } });
  const groupIds = await TrainingGroup.distinct('_id', { club: clubId });
  await PaymentProof.deleteMany({ registration: { $in: regIds } });
  await EventRegistration.deleteMany({ _id: { $in: regIds } });
  await ClubEvent.deleteMany({ club: clubId });
  await ClubOuting.deleteMany({ club: clubId });
  await OutingSeries.deleteMany({ club: clubId });
  await SessionComment.deleteMany({ group: { $in: groupIds } });
  await ChangeRequest.deleteMany({ group: { $in: groupIds } });
  await TrainingGroup.deleteMany({ club: clubId });
  await Club.deleteOne({ _id: clubId });
}

async function leaveClubs(userId) {
  for (const club of await Club.find({ $or: [{ members: userId }, { owner: userId }] })) {
    const members = club.members.filter((m) => !same(m, userId));
    if (!members.length) {
      await deleteClub(club._id);
      continue;
    }
    const next = afterLeave(club, userId, members);
    club.members = members;
    club.owner = next.owner;
    club.admins = next.admins;
    await club.save();
    // Lo que organizó sigue a nombre de quien queda a cargo.
    const mine = { club: club._id, createdBy: userId };
    const handOver = { $set: { createdBy: next.owner } };
    await ClubEvent.updateMany(mine, handOver);
    await ClubOuting.updateMany(mine, handOver);
    await OutingSeries.updateMany(mine, handOver);
    await TrainingGroup.updateMany(mine, handOver);
  }
  await Club.updateMany(
    { 'outings.attendees': userId },
    { $pull: { 'outings.$[].attendees': userId } },
  );
  await ClubOuting.updateMany(
    { $or: [{ 'rsvps.user': userId }, { 'checkins.user': userId }] },
    { $pull: { rsvps: { user: userId }, checkins: { user: userId } } },
  );
  await TrainingGroup.updateMany(
    { $or: [{ members: userId }, { coaches: userId }, { 'paces.user': userId }] },
    { $pull: { members: userId, coaches: userId, paces: { user: userId } } },
  );
}

async function deleteRuns(userId) {
  const codes = await TrackingSession.distinct('code', { runner: userId });
  await TrackingLocation.deleteMany({ $or: [{ runner: userId }, { roomCode: { $in: codes } }] });
  await LiveMessage.deleteMany({ $or: [{ roomCode: { $in: codes } }, { sender: userId }] });
  await TrackingSession.deleteMany({ runner: userId });
  await TrackingSession.updateMany({ 'reactions.user': userId }, { $pull: { reactions: { user: userId } } });
}

/** Sus marcas se borran; un segmento suyo se conserva solo si otros lo corrieron. */
async function cleanSegments(userId) {
  const touched = await SegmentEffort.distinct('segment', { user: userId });
  const created = await Segment.distinct('_id', { creator: userId });
  await SegmentEffort.deleteMany({ user: userId });
  for (const id of created) {
    if (!(await SegmentEffort.exists({ segment: id }))) await Segment.deleteOne({ _id: id });
  }
  for (const id of touched) {
    await Segment.updateOne({ _id: id }, { $set: { effortCount: await SegmentEffort.countDocuments({ segment: id }) } });
  }
}

/** Le quita a HybridPace el acceso a Strava. Si Strava falla, no detiene el borrado. */
async function revokeStrava(user) {
  if (!user.strava?.accessToken) return;
  await axios.post('https://www.strava.com/oauth/deauthorize', null, {
    headers: { Authorization: `Bearer ${user.strava.accessToken}` },
    timeout: 5000,
  }).catch(() => {});
}

/** Borra la cuenta y sus datos. `user` es el documento de User. */
async function deleteAccount(user) {
  const id = user._id;
  await revokeStrava(user);
  await leaveChallenges(id); // antes del monedero: devuelve o paga apuestas
  await leaveClubs(id);
  await deleteRuns(id);
  await cleanSegments(id);
  await LeagueGroup.updateMany({ members: id }, { $pull: { members: id } });
  await SessionComment.deleteMany({ $or: [{ athlete: id }, { author: id }] });
  await ChangeRequest.deleteMany({ athlete: id });
  await ChangeRequest.updateMany({ resolvedBy: id }, { $set: { resolvedBy: null } });
  // Planes de comidas que hizo como coach: quedan en el atleta, sin su nombre.
  await NutritionPlan.updateMany({ coach: id }, { $set: { coach: null } });
  // La inscripción a un evento es del organizador: queda sin vínculo a la cuenta.
  await EventRegistration.updateMany({ user: id }, { $set: { user: null } });
  for (const [model, field] of Object.entries(OWNED)) {
    await require(`../models/${model}`).deleteMany({ [field]: id });
  }
  await User.deleteOne({ _id: id });
}

module.exports = { deleteAccount, blockingEvents, OWNED, SHARED };
