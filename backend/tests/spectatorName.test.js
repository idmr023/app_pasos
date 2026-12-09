const test = require('node:test');
const assert = require('node:assert/strict');
const { normalizeSpectatorName } = require('../utils/spectatorName');

test('nombre de espectador: obligatorio y limpio', () => {
  assert.equal(normalizeSpectatorName('  Ana   María '), 'Ana María');
  assert.equal(normalizeSpectatorName('Jo'), 'Jo');
  assert.equal(normalizeSpectatorName('😀 Lu'), '😀 Lu');
  assert.equal(normalizeSpectatorName('x'.repeat(50)).length, 30);
  assert.equal(normalizeSpectatorName('<b>Ana</b>'), 'bAna/b');
  for (const bad of [undefined, null, 42, '', '   ', 'a', '!!', '😀😀', 'Invitado', 'invitado', 'undefined']) {
    assert.equal(normalizeSpectatorName(bad), null, String(bad));
  }
});
