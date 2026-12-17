const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const mongoose = require('mongoose');
const { OWNED, SHARED } = require('../services/accountDeletion');

const modelsDir = path.join(__dirname, '..', 'models');
for (const f of fs.readdirSync(modelsDir)) require(path.join(modelsDir, f));
const M = mongoose.models;

/** Campos de un esquema (con subdocumentos) que apuntan a User. */
function userRefs(schema) {
  const out = [];
  schema.eachPath((name, type) => {
    const refs = [type.options?.ref, type.options?.type?.[0]?.ref];
    if (refs.includes('User')) out.push(name);
    if (type.schema) out.push(...userRefs(type.schema).map((n) => `${name}.${n}`));
  });
  return out;
}

// Si agregas un modelo con datos de un usuario, decide qué pasa al eliminar
// la cuenta: OWNED (se borra) o SHARED (tratamiento propio).
test('toda colección con datos de usuario tiene su borrado definido', () => {
  const withUser = Object.values(M).filter((m) => userRefs(m.schema).length).map((m) => m.modelName).sort();
  assert.ok(['Club', 'Workout', 'LeagueGroup', 'TrackingSession'].every((m) => withUser.includes(m)));
  assert.deepEqual(withUser, [...Object.keys(OWNED), ...SHARED].sort());
  for (const [model, field] of Object.entries(OWNED)) assert.equal(M[model].schema.path(field)?.options.ref, 'User', model);
});
