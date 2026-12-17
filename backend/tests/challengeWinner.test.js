const test = require('node:test');
const assert = require('node:assert');
const { winnerOf } = require('../utils/challengeWinner');

test('winnerOf: gana quien suma más; sin pasos o en empate no hay ganador', () => {
  assert.equal(winnerOf({ a: 100, b: 300 }), 'b');
  assert.equal(winnerOf({ a: 100 }), 'a');
  assert.equal(winnerOf({}), null);
  assert.equal(winnerOf({ a: 0 }), null);
  assert.equal(winnerOf({ a: 200, b: 200 }), null);
});
