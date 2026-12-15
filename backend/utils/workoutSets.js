// Tipos de serie del entrenamiento y resumen de una sesión.
//
// - normal:  serie de trabajo.
// - warmup:  calentamiento. No cuenta para récords, progresión ni volumen.
// - drop:    drop set (se baja el peso sin descanso). Suma volumen, pero no
//            entra al motor de progresión ni a los récords.
// - failure: serie al fallo. Es de trabajo: cuenta para todo.

const SET_TYPES = ['normal', 'warmup', 'drop', 'failure'];

function normalizeSetType(raw) {
  return SET_TYPES.includes(raw) ? raw : 'normal';
}

/** Serie que mide la carga de trabajo (récords y progresión). */
function isWorkingSet(s) {
  const t = s && s.type ? s.type : 'normal';
  return t === 'normal' || t === 'failure';
}

/** Volumen en kg (peso × reps) de las series que no son calentamiento. */
function setsVolume(setLogs) {
  return (setLogs || []).reduce((sum, s) => {
    if (!s || s.type === 'warmup') return sum;
    return sum + (Number(s.weightKg) || 0) * (Number(s.reps) || 0);
  }, 0);
}

/** Volumen total de un workout ya guardado o por guardar (`exercises[].setLogs`). */
function workoutVolume(exercises) {
  return Math.round((exercises || []).reduce((sum, e) => sum + setsVolume(e.setLogs), 0) * 10) / 10;
}

/** Series de trabajo de un workout (sin calentamientos). */
function workingSetCount(exercises) {
  return (exercises || []).reduce(
    (n, e) => n + (e.setLogs || []).filter((s) => s && s.type !== 'warmup').length,
    0
  );
}

/** Peso máximo de las series de trabajo; sin ellas, de todas (apps antiguas). */
function topWorkingWeight(setLogs) {
  const logs = setLogs || [];
  const working = logs.filter(isWorkingSet);
  const pool = working.length ? working : logs.filter((s) => s.type !== 'warmup');
  return pool.reduce((m, s) => Math.max(m, Number(s.weightKg) || 0), 0);
}

module.exports = {
  SET_TYPES,
  normalizeSetType,
  isWorkingSet,
  setsVolume,
  workoutVolume,
  workingSetCount,
  topWorkingWeight,
};
