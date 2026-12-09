/// Pasos del día a partir del contador acumulado del podómetro (que cuenta
/// desde el último reinicio del celular). Maneja cambio de día y reinicios.
/// Puro y serializable (SharedPreferences).
library;

class DailyStepState {
  final String date; // YYYY-MM-DD local
  final int accumulated; // pasos de hoy en tramos anteriores (antes de un reinicio)
  final int segmentStart; // lectura del sensor al empezar el tramo actual
  final int lastSensor;

  const DailyStepState({
    required this.date,
    required this.accumulated,
    required this.segmentStart,
    required this.lastSensor,
  });

  int get today => accumulated + (lastSensor - segmentStart).clamp(0, 1 << 30);

  Map<String, dynamic> toJson() => {
        'date': date,
        'accumulated': accumulated,
        'segmentStart': segmentStart,
        'lastSensor': lastSensor,
      };

  static DailyStepState? fromJson(Map<String, dynamic>? j) {
    if (j == null || j['date'] is! String) return null;
    int i(String k) => (j[k] as num?)?.toInt() ?? 0;
    return DailyStepState(
      date: j['date'] as String,
      accumulated: i('accumulated'),
      segmentStart: i('segmentStart'),
      lastSensor: i('lastSensor'),
    );
  }
}

String localDateKey(DateTime t) =>
    '${t.year.toString().padLeft(4, '0')}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';

/// Nueva lectura del sensor ([sensorCount] = acumulado desde el arranque).
DailyStepState applyStepReading(DailyStepState? prev, int sensorCount, DateTime now) {
  final today = localDateKey(now);
  if (prev == null) {
    // Primera vez: no sabemos cuántos fueron hoy; contamos desde ahora.
    return DailyStepState(date: today, accumulated: 0, segmentStart: sensorCount, lastSensor: sensorCount);
  }
  final rebooted = sensorCount < prev.lastSensor;
  if (prev.date != today) {
    // Día nuevo: lo caminado desde la última lectura se atribuye al día nuevo.
    final start = rebooted ? 0 : prev.lastSensor;
    return DailyStepState(date: today, accumulated: 0, segmentStart: start, lastSensor: sensorCount);
  }
  if (rebooted) {
    return DailyStepState(date: today, accumulated: prev.today, segmentStart: 0, lastSensor: sensorCount);
  }
  return DailyStepState(
    date: today,
    accumulated: prev.accumulated,
    segmentStart: prev.segmentStart,
    lastSensor: sensorCount,
  );
}
