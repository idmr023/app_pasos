/// Nombre visible del espectador en la sala en vivo. Espejo de
/// `backend/utils/spectatorName.js` (el servidor rechaza la conexión con
/// `NAME_REQUIRED` si no es válido): mantener ambos sincronizados.
const int spectatorNameMax = 30;

const _placeholders = {'invitado', 'espectador', 'anonimo', 'anónimo', 'guest', 'null', 'undefined'};

/// Nombre limpio (2–30 caracteres, con alguna letra o número) o `null`.
String? normalizeSpectatorName(String? raw) {
  if (raw == null) return null;
  var clean = raw
      .replaceAll(RegExp(r'[\u0000-\u001f\u007f<>]'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (clean.length > spectatorNameMax) clean = clean.substring(0, spectatorNameMax).trim();
  if (clean.length < 2) return null;
  if (!RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(clean)) return null;
  if (_placeholders.contains(clean.toLowerCase())) return null;
  return clean;
}

/// Clave de SharedPreferences con el último nombre usado (se precarga).
const spectatorNamePrefKey = 'spectator_name';
