// Importar rutinas de gimnasio desde texto (CSV o lo que arma la importación
// unificada): empareja cada ejercicio con el catálogo (con imagen), arma la
// vista previa y guarda. Lo usan POST /api/gym/routines/import y
// POST /api/import. Ver docs/GYM_MODULE.md.

const Routine = require('../models/Routine');
const Exercise = require('../models/Exercise');
const ExerciseProgress = require('../models/ExerciseProgress');
const routineCsv = require('./routineCsv');

/**
 * Mapea y valida un ejercicio de rutina (POST/PUT /routines).
 * Devuelve { value } o { error } si el rango/incremento es inválido.
 */
function mapRoutineExercise(e, i) {
  const value = {
    exercise: e.exerciseId || e.exercise,
    exerciseName: (e.exerciseName || e.name || '').toString().slice(0, 200),
    sets: Math.min(100, Math.max(1, parseInt(e.sets) || 3)),
    reps: (e.reps || '10').toString().slice(0, 20),
    restTime: Math.min(3600, Math.max(0, parseInt(e.restTime) || 60)),
    order: i,
    repsMin: null,
    repsMax: null,
    incrementKg: 2.5
  };
  const hasMin = e.repsMin !== undefined && e.repsMin !== null && e.repsMin !== '';
  const hasMax = e.repsMax !== undefined && e.repsMax !== null && e.repsMax !== '';
  if (hasMin || hasMax) {
    const min = Number(e.repsMin);
    const max = Number(e.repsMax);
    if (!Number.isInteger(min) || !Number.isInteger(max) || min < 1 || min > max || max > 100) {
      return { error: 'Rango de repeticiones inválido (1 ≤ mín ≤ máx ≤ 100)' };
    }
    value.repsMin = min;
    value.repsMax = max;
  }
  if (e.incrementKg !== undefined && e.incrementKg !== null && e.incrementKg !== '') {
    const inc = Number(e.incrementKg);
    if (!Number.isFinite(inc) || inc <= 0 || inc > 50) {
      return { error: 'Incremento inválido (entre 0 y 50 kg)' };
    }
    value.incrementKg = inc;
  }
  return { value };
}

function mapRoutineExercises(exercises) {
  const out = [];
  for (let i = 0; i < exercises.length; i++) {
    const r = mapRoutineExercise(exercises[i], i);
    if (r.error) return { error: r.error };
    out.push(r.value);
  }
  return { value: out };
}

// Catálogo con imagen para emparejar nombres. Se cachea 10 min.
let catalogCache = { at: 0, list: null };
async function exerciseCatalog() {
  if (catalogCache.list && Date.now() - catalogCache.at < 10 * 60000) return catalogCache.list;
  const rows = await Exercise.aggregate([
    { $match: { $or: [{ gifUrl: { $ne: '' } }, { imageUrl: { $ne: '' } }, { localImage: { $exists: true, $ne: null } }] } },
    { $match: { localImageMime: { $ne: 'image/svg+xml' } } },
    { $project: {
      externalId: 1, name: 1, nameSpanish: 1, category: 1, gifUrl: 1, imageUrl: 1,
      hasLocal: { $cond: [{ $ifNull: ['$localImage', false] }, true, false] },
    } },
    { $sort: { name: 1, nameSpanish: -1 } },
    { $group: { _id: '$name', doc: { $first: '$$ROOT' } } },
    { $replaceRoot: { newRoot: '$doc' } },
  ]);
  const list = rows.map((e) => {
    const id = e.externalId || String(e._id);
    const ext = e.gifUrl || (/wikimedia\.org/.test(e.imageUrl || '') ? '' : e.imageUrl) || '';
    return { id, name: e.name, nameSpanish: e.nameSpanish || '', category: e.category, imageUrl: ext || (e.hasLocal ? `/api/gym/exercise-image/${id}` : '') };
  });
  catalogCache = { at: Date.now(), list: routineCsv.indexCatalog(list) };
  return catalogCache.list;
}

/**
 * Lee el texto y empareja cada ejercicio con el catálogo.
 * choices: { "ri:row": { exerciseId, exerciseName } | { custom: true } | { skip: true } }
 * → { routines, skipped, matched, total } o { error, skipped }
 */
async function previewRoutineImport(userId, text, { defaultName = 'Rutina importada', defaultUnit = 'kg', choices } = {}) {
  const parsed = routineCsv.parseRoutineCsv(text, { defaultName, defaultUnit });
  if (!parsed.routines.length) return { error: 'No encontré ejercicios. Revisa que haya una columna con el nombre del ejercicio.', skipped: parsed.skipped };
  if (parsed.routines.length > 20) return { error: 'Máximo 20 rutinas por archivo', skipped: parsed.skipped };
  const catalog = await exerciseCatalog();
  const existing = new Set((await Routine.find({ user: userId }).select('name').lean()).map((r) => r.name.toLowerCase()));
  const picks = choices && typeof choices === 'object' ? choices : {};

  const routines = parsed.routines.map((r, ri) => ({
    name: r.name,
    exists: existing.has(r.name.toLowerCase()),
    rows: r.rows.map((row, i) => {
      const m = routineCsv.matchExercise(row.input, catalog);
      const pick = picks[`${ri}:${i}`];
      // Nombre a mostrar: el español del catálogo o, si no hay, lo que escribió el usuario.
      let exercise = m.best ? { id: m.best.id, name: m.best.nameSpanish || row.input, catalogName: m.best.name, imageUrl: m.best.imageUrl } : null;
      // custom: el usuario prefiere dejarlo con su nombre, sin catálogo ni imagen.
      if (pick?.custom) exercise = null;
      else if (pick?.exerciseId) {
        const c = catalog.find((x) => x.id === String(pick.exerciseId));
        exercise = { id: String(pick.exerciseId).slice(0, 100), name: String(pick.exerciseName || c?.nameSpanish || c?.name || row.input).slice(0, 200), catalogName: c?.name || '', imageUrl: c?.imageUrl || pick.imageUrl || '' };
      }
      return {
        ...row,
        skip: !!pick?.skip,
        confidence: pick?.custom ? 'custom' : pick?.exerciseId ? 'chosen' : m.confidence,
        exercise,
        suggestions: m.suggestions.map((x) => ({ id: x.id, name: x.nameSpanish || x.name, imageUrl: x.imageUrl, score: x.score })),
      };
    }),
  }));
  return {
    routines,
    skipped: parsed.skipped,
    matched: routines.reduce((a, r) => a + r.rows.filter((x) => x.exercise).length, 0),
    total: routines.reduce((a, r) => a + r.rows.length, 0),
  };
}

/**
 * Crea las rutinas de la vista previa (si el nombre existe: "Nombre (2)") y
 * deja el peso actual de cada ejercicio en su progresión de carga.
 * → { created: [{_id, name, count}], weights } o { error }
 */
async function saveRoutineImport(userId, routines) {
  const existing = new Set((await Routine.find({ user: userId }).select('name').lean()).map((r) => r.name.toLowerCase()));
  const created = [];
  let weights = 0;
  for (const r of routines) {
    const rows = r.rows.filter((x) => !x.skip);
    if (!rows.length) continue;
    let name = r.name;
    for (let n = 2; existing.has(name.toLowerCase()); n++) name = `${r.name.slice(0, 54)} (${n})`;
    existing.add(name.toLowerCase());
    const mapped = mapRoutineExercises(rows.slice(0, 50).map((x) => ({
      exerciseId: x.exercise?.id || routineCsv.customId(x.input),
      // El nombre que escribió el usuario manda si no hubo coincidencia.
      exerciseName: x.exercise ? x.exercise.name : x.input,
      sets: x.sets,
      reps: x.reps,
      restTime: x.restTime,
      repsMin: x.repsMin,
      repsMax: x.repsMax,
    })));
    if (mapped.error) return { error: `${r.name}: ${mapped.error}` };
    const routine = await Routine.create({ user: userId, name, exercises: mapped.value });
    created.push({ _id: routine._id, name, count: mapped.value.length });
    for (const x of rows) {
      if (x.weightKg == null) continue;
      const id = x.exercise?.id || routineCsv.customId(x.input);
      await ExerciseProgress.findOneAndUpdate(
        { user: userId, exercise: id },
        { $set: {
          exerciseName: (x.exercise?.name || x.input).slice(0, 200),
          currentWeightKg: x.weightKg,
          previousWeightKg: 0,
          unit: x.unit,
          ...(x.loadNote ? { loadNote: x.loadNote } : {}),
          status: x.weightKg > 0 ? 'progressing' : 'calibrating',
          stallCount: 0, bridgeTargetKg: 0, bridgeHeavySets: 0, next: null,
        } },
        { upsert: true },
      );
      weights++;
    }
  }
  return { created, weights };
}

module.exports = { mapRoutineExercise, mapRoutineExercises, exerciseCatalog, previewRoutineImport, saveRoutineImport };
