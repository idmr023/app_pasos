import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Entrenamiento de gimnasio en curso, guardado en el celular.
///
/// Si el usuario cambia de app unos minutos, Android puede cerrar HybridPace
/// para liberar memoria: todo lo que estaba solo en memoria (series marcadas,
/// pesos, reloj) se perdía. `WorkoutScreen` guarda aquí su estado en cada
/// cambio y `MainShell` lo reabre al volver.
class WorkoutDraftStore {
  static const _key = 'workout_draft_v1';

  /// Un borrador más viejo ya no es "el entrenamiento de hoy": se descarta.
  static const maxAge = Duration(hours: 12);

  /// Guarda [draft] (JSON). Nunca lanza: perder un guardado no debe romper el
  /// entrenamiento.
  static Future<void> save(Map<String, dynamic> draft, {DateTime? now}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _key,
        jsonEncode({
          ...draft,
          'savedAt': (now ?? DateTime.now()).millisecondsSinceEpoch,
        }),
      );
    } catch (_) {}
  }

  /// Borrador vigente, o null. Borra los vencidos y los dañados. Al cerrar
  /// sesión se borra (`AuthProvider.logout`): no pasa de una cuenta a otra.
  static Future<Map<String, dynamic>?> load({DateTime? now}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw == null) return null;
      Map<String, dynamic>? draft;
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) draft = decoded;
      } catch (_) {}
      final savedAt = (draft?['savedAt'] as num?)?.toInt();
      final age = savedAt == null
          ? null
          : (now ?? DateTime.now()).difference(DateTime.fromMillisecondsSinceEpoch(savedAt));
      final valid = draft != null && age != null && !age.isNegative && age <= maxAge;
      if (!valid) {
        await prefs.remove(_key);
        return null;
      }
      return draft;
    } catch (_) {
      return null;
    }
  }

  static Future<void> clear() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_key);
    } catch (_) {}
  }
}
