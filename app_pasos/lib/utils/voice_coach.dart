/// Coach de voz durante la carrera: entiende la pregunta dicha ("¿cómo voy?")
/// y arma la respuesta para el TTS. Puro y testeado.
library;

enum VoiceQuery { status, pace, distance, time, remaining, unknown }

class RunSnapshot {
  final double distanceKm;
  final Duration elapsed;
  final double? currentPaceMinKm;
  final double? avgPaceMinKm;
  final double? remainingKm; // si hay ruta planificada / meta

  const RunSnapshot({
    required this.distanceKm,
    required this.elapsed,
    this.currentPaceMinKm,
    this.avgPaceMinKm,
    this.remainingKm,
  });
}

String _norm(String s) {
  const from = 'áéíóúüñÁÉÍÓÚÜÑ';
  const to = 'aeiouunAEIOUUN';
  final b = StringBuffer();
  for (final ch in s.split('')) {
    final i = from.indexOf(ch);
    b.write(i >= 0 ? to[i] : ch);
  }
  return b.toString().toLowerCase();
}

VoiceQuery parseVoiceQuery(String text) {
  final n = _norm(text);
  if (n.trim().isEmpty) return VoiceQuery.unknown;
  if (RegExp(r'(cuanto|que) (me )?falta|falta(n)? (para|cuanto)|cuanto queda|para la meta').hasMatch(n)) {
    return VoiceQuery.remaining;
  }
  if (RegExp(r'ritmo|velocidad|que tan rapido|pace').hasMatch(n)) return VoiceQuery.pace;
  if (RegExp(r'tiempo|cuanto (rato|llevo corriendo)|minutos|hora').hasMatch(n)) return VoiceQuery.time;
  if (RegExp(r'distancia|kilometro|km|cuanto (llevo|he corrido|corri)|metros').hasMatch(n)) {
    return VoiceQuery.distance;
  }
  if (RegExp(r'como (voy|vamos|va)|resumen|estado|que tal|como estoy').hasMatch(n)) return VoiceQuery.status;
  return VoiceQuery.unknown;
}

/// "5 minutos 30 segundos por kilómetro"
String spokenPace(double? minPerKm) {
  if (minPerKm == null || !minPerKm.isFinite || minPerKm <= 0 || minPerKm > 30) {
    return 'todavía sin ritmo';
  }
  var m = minPerKm.floor();
  var s = ((minPerKm - m) * 60).round();
  if (s == 60) {
    m++;
    s = 0;
  }
  return s == 0 ? '$m minutos por kilómetro' : '$m minutos $s segundos por kilómetro';
}

/// "3 coma 25 kilómetros" / "850 metros"
String spokenDistance(double km) {
  if (km < 1) return '${(km * 1000).round()} metros';
  final fixed = km.toStringAsFixed(2);
  final parts = fixed.split('.');
  final dec = parts[1] == '00' ? '' : ' coma ${int.parse(parts[1])}';
  final whole = int.parse(parts[0]);
  return '$whole$dec ${whole == 1 && dec.isEmpty ? 'kilómetro' : 'kilómetros'}';
}

String spokenDuration(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes % 60;
  final s = d.inSeconds % 60;
  final parts = <String>[];
  if (h > 0) parts.add('$h ${h == 1 ? 'hora' : 'horas'}');
  if (m > 0) parts.add('$m ${m == 1 ? 'minuto' : 'minutos'}');
  if (h == 0 && s > 0) parts.add('$s segundos');
  return parts.isEmpty ? '0 segundos' : parts.join(' ');
}

String voiceAnswer(VoiceQuery q, RunSnapshot s) {
  switch (q) {
    case VoiceQuery.pace:
      return 'Ritmo actual: ${spokenPace(s.currentPaceMinKm)}. Promedio: ${spokenPace(s.avgPaceMinKm)}.';
    case VoiceQuery.distance:
      return 'Llevas ${spokenDistance(s.distanceKm)}.';
    case VoiceQuery.time:
      return 'Llevas ${spokenDuration(s.elapsed)} corriendo.';
    case VoiceQuery.remaining:
      if (s.remainingKm == null) {
        return 'No cargaste una ruta. Llevas ${spokenDistance(s.distanceKm)}.';
      }
      final rem = s.remainingKm!.clamp(0, 1000).toDouble();
      if (rem < 0.05) return '¡Ya llegaste a la meta! Excelente.';
      final eta = s.avgPaceMinKm != null && s.avgPaceMinKm! > 0
          ? ' A tu ritmo, unos ${spokenDuration(Duration(seconds: (rem * s.avgPaceMinKm! * 60).round()))}.'
          : '';
      return 'Te faltan ${spokenDistance(rem)}.$eta';
    case VoiceQuery.status:
    case VoiceQuery.unknown:
      return 'Llevas ${spokenDistance(s.distanceKm)} en ${spokenDuration(s.elapsed)}, '
          'a ${spokenPace(s.avgPaceMinKm)}.'
          '${s.remainingKm != null && s.remainingKm! > 0.05 ? ' Te faltan ${spokenDistance(s.remainingKm!)}.' : ''}';
  }
}
