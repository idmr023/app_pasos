/**
 * Nombre visible de un espectador de la carrera en vivo.
 *
 * Para entrar a la sala (ver al corredor + chat) hace falta un nombre: el
 * corredor escucha por voz quién lo anima y el chat deja de llenarse de
 * "Invitado". Se exige en el servidor (handshake del socket) y no solo en la
 * UI, así un cliente viejo o un script no puede saltárselo.
 */
const MIN_LEN = 2;
const MAX_LEN = 30;

// Nombres que no identifican a nadie: equivalen a no haber puesto nombre.
const PLACEHOLDERS = new Set(['invitado', 'espectador', 'anonimo', 'anónimo', 'guest', 'null', 'undefined']);

/**
 * Devuelve el nombre limpio (2–30 caracteres, con al menos una letra o
 * número) o `null` si no sirve.
 */
function normalizeSpectatorName(raw) {
  if (typeof raw !== 'string') return null;
  const clean = raw
    // eslint-disable-next-line no-control-regex
    .replace(/[\u0000-\u001f\u007f<>]/g, '')
    .replace(/\s+/g, ' ')
    .trim()
    .slice(0, MAX_LEN)
    .trim();
  if (clean.length < MIN_LEN) return null;
  if (!/[\p{L}\p{N}]/u.test(clean)) return null;
  if (PLACEHOLDERS.has(clean.toLowerCase())) return null;
  return clean;
}

const NAME_REQUIRED = 'NAME_REQUIRED';

module.exports = { normalizeSpectatorName, NAME_REQUIRED, MIN_LEN, MAX_LEN };
