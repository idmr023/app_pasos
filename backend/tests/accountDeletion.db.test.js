const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const mongoose = require('mongoose');
const { deleteAccount, blockingEvents, OWNED } = require('../services/accountDeletion');

const modelsDir = path.join(__dirname, '..', 'models');
for (const f of fs.readdirSync(modelsDir)) require(path.join(modelsDir, f));
const M = mongoose.models;

// Contra una base de verdad (crea una temporal y la borra). Se salta si no hay
// TEST_MONGODB_URI. No usar la de producción:
//   TEST_MONGODB_URI=mongodb://127.0.0.1:27017 node --test tests/accountDeletion.db.test.js
test('borra lo del usuario y conserva lo de los demás', { skip: !process.env.TEST_MONGODB_URI }, async (t) => {
  await mongoose.connect(process.env.TEST_MONGODB_URI, { dbName: `borrado_${Date.now()}` });
  t.after(async () => {
    await mongoose.connection.dropDatabase();
    await mongoose.disconnect();
  });
  await Promise.all(Object.values(M).map((m) => m.init()));

  const mkUser = (username) => M.User.create({ username, password: 'secreta1', displayName: username });
  const ana = await mkUser('ana');
  const beto = await mkUser('beto');
  const raw = async (model, doc) => (await M[model].collection.insertOne(doc)).insertedId;
  const oid = () => new mongoose.Types.ObjectId();
  const soon = new Date(Date.now() + 5 * 86400000);

  // Un documento de cada uno en las colecciones propias.
  for (const [model, field] of Object.entries(OWNED)) {
    if (['Wallet', 'StepEntry', 'SegmentEffort'].includes(model)) continue;
    for (const u of [ana, beto]) {
      await raw(model, { [field]: u._id, state: String(oid()), week: 'x', key: 'x', name: `n${u.username}`, date: '2026-12-01', day: '2026-12-01' });
    }
  }

  // Retos: en curso con apuesta (creado por ana), terminado (de beto) y sin rival.
  const open = await M.Challenge.create({ code: 'OPEN01', creator: ana._id, opponent: beto._id, status: 'active', endDate: soon, wager: 100, wagerState: 'open' });
  for (const u of [ana, beto]) {
    await M.Wallet.create({ user: u._id, earned: 500, net: -100, ops: [{ k: `stake:${u.username}`, t: 'wager_stake', a: -100, r: String(open._id) }] });
    await raw('StepEntry', { user: u._id, challenge: open._id, date: new Date(), steps: 1000 });
  }
  const over = await M.Challenge.create({ code: 'OVER01', creator: beto._id, opponent: ana._id, status: 'finished', endDate: new Date(0) });
  const alone = await M.Challenge.create({ code: 'SOLO01', creator: ana._id });

  // Un club compartido (ana es la dueña) y otro donde está sola, con inscritos.
  const club = await M.Club.create({ name: 'Juntos', code: 'CLUB01', owner: ana._id, members: [ana._id, beto._id], outings: [{ title: 'v', attendees: [ana._id, beto._id] }] });
  const solo = await M.Club.create({ name: 'Sola', code: 'CLUB02', owner: ana._id, members: [ana._id] });
  await raw('ClubOuting', { club: club._id, createdBy: ana._id, title: 's', date: soon, rsvps: [{ user: ana._id }, { user: beto._id }], checkins: [{ user: ana._id }] });
  const group = await raw('TrainingGroup', { club: club._id, name: 'G', createdBy: ana._id, coaches: [ana._id], members: [ana._id, beto._id], paces: [{ user: ana._id }, { user: beto._id }] });
  await raw('SessionComment', { group, athlete: beto._id, author: ana._id, text: 'x' });
  await raw('SessionComment', { group, athlete: beto._id, author: beto._id, text: 'y' });
  const event = await raw('ClubEvent', { club: solo._id, createdBy: ana._id, slug: 'ev', title: 'Carrera 10K', date: soon, status: 'published' });
  const reg = await raw('EventRegistration', { event, code: 'REG1', status: 'confirmed', user: beto._id, data: { docNumber: '1' } });
  await raw('PaymentProof', { registration: reg });
  await raw('EventRegistration', { event: oid(), code: 'REG2', status: 'confirmed', user: ana._id, data: { docNumber: '2' } });

  // Carreras, ánimos, segmentos y liga.
  for (const [u, other, code] of [[ana, beto, 'RUNANA'], [beto, ana, 'RUNBET']]) {
    await raw('TrackingSession', { code, runner: u._id, status: 'completed', reactions: [{ user: other._id, name: other.username }] });
    await raw('TrackingLocation', { roomCode: code, runner: u._id, latitude: 1, longitude: 1 });
    await raw('LiveMessage', { roomCode: code, sender: other._id, message: 'vamos' });
  }
  const shared = await raw('Segment', { name: 'Cuesta', creator: beto._id, effortCount: 2 });
  const own = await raw('Segment', { name: 'Mi calle', creator: ana._id, effortCount: 1 });
  await raw('SegmentEffort', { segment: shared, user: ana._id, sessionCode: 'RUNANA' });
  await raw('SegmentEffort', { segment: shared, user: beto._id, sessionCode: 'RUNBET' });
  await raw('SegmentEffort', { segment: own, user: ana._id, sessionCode: 'RUNANA' });
  await raw('LeagueGroup', { week: 'w', division: 0, seq: 0, members: [ana._id, beto._id] });

  assert.deepEqual(await blockingEvents(ana._id), ['Carrera 10K']);
  assert.deepEqual(await blockingEvents(beto._id), []);

  await deleteAccount(ana);

  assert.deepEqual(await M.User.distinct('username'), ['beto']);
  for (const [model, field] of Object.entries(OWNED)) {
    assert.equal(await M[model].countDocuments({ [field]: beto._id }), 1, `${model} de beto`);
  }
  // Nada en toda la base nombra la cuenta borrada.
  const db = mongoose.connection.db;
  for (const { name } of await db.listCollections().toArray()) {
    for (const doc of await db.collection(name).find().toArray()) {
      assert.ok(!JSON.stringify(doc).includes(String(ana._id)), `${name} todavía nombra la cuenta borrada`);
    }
  }

  // Beto conserva sus retos, sus pasos y su apuesta en juego.
  const openNow = await M.Challenge.findById(open._id).lean();
  assert.equal(String(openNow.creator), String(beto._id));
  assert.equal(openNow.status, 'waiting');
  assert.equal(openNow.wagerState, 'open');
  assert.equal((await M.Wallet.findOne({ user: beto._id }).lean()).net, -100);
  assert.equal((await M.Challenge.findById(over._id).lean()).status, 'finished');
  assert.equal(await M.Challenge.findById(alone._id), null);

  // El club compartido sigue, a cargo de beto; el de ana sola desaparece.
  assert.equal(String((await M.Club.findById(club._id).lean()).owner), String(beto._id));
  assert.equal(await M.Club.findById(solo._id), null);
  assert.equal(await M.ClubEvent.countDocuments(), 0);
  assert.equal(await M.PaymentProof.countDocuments(), 0);
  assert.deepEqual((await M.EventRegistration.find().lean()).map((r) => [r.code, r.user]), [['REG2', null]]);
  assert.deepEqual(await M.SessionComment.distinct('text'), ['y']);

  assert.deepEqual(await M.TrackingSession.distinct('code'), ['RUNBET']);
  assert.equal(await M.TrackingLocation.countDocuments(), 1);
  assert.equal(await M.LiveMessage.countDocuments(), 0);
  assert.deepEqual((await M.Segment.find().lean()).map((s) => [s.name, s.effortCount]), [['Cuesta', 1]]);
});
