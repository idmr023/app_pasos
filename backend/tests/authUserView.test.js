const test = require('node:test');
const assert = require('node:assert/strict');
const { userView } = require('../routes/auth');

test('userView: incluye accountType (atleta por defecto) y nunca la contraseña', () => {
  const v = userView({ _id: 'u1', username: 'ana', displayName: 'Ana', role: 'user', password: 'hash', strava: { accessToken: 'x' } });
  assert.equal(v.accountType, 'athlete');
  assert.equal(v.hasStrava, true);
  assert.equal(v.password, undefined);
  assert.equal(userView({ _id: 'u2', accountType: 'coach' }).accountType, 'coach');
});
