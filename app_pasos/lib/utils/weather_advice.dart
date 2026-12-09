/// Recomendación de la mejor hora para correr (clima, UV y calidad del aire).
/// Puro y testeado; los datos vienen de Open-Meteo (services/weather_service.dart).
library;

import 'dart:math' as math;

class HourForecast {
  final DateTime time;
  final double tempC;
  final double apparentC;
  final int precipProb; // %
  final double uv;
  final int? aqi; // European AQI (0–500; > 60 malo)
  final double windKmh;

  const HourForecast({
    required this.time,
    required this.tempC,
    required this.apparentC,
    this.precipProb = 0,
    this.uv = 0,
    this.aqi,
    this.windKmh = 0,
  });
}

class WeatherAdvice {
  final HourForecast? best;
  final int bestScore;
  final HourForecast? now;
  final int nowScore;
  final List<String> warnings;
  final String summary;

  const WeatherAdvice({
    this.best,
    this.bestScore = 0,
    this.now,
    this.nowScore = 0,
    this.warnings = const [],
    this.summary = '',
  });
}

String uvLabel(double uv) {
  if (uv < 3) return 'Bajo';
  if (uv < 6) return 'Moderado';
  if (uv < 8) return 'Alto';
  if (uv < 11) return 'Muy alto';
  return 'Extremo';
}

/// Escala del European AQI.
String aqiLabel(int? aqi) {
  if (aqi == null) return 'Sin datos';
  if (aqi <= 20) return 'Buena';
  if (aqi <= 40) return 'Aceptable';
  if (aqi <= 60) return 'Moderada';
  if (aqi <= 80) return 'Mala';
  if (aqi <= 100) return 'Muy mala';
  return 'Extrema';
}

/// Puntaje 0–100 de qué tan buena es una hora para correr.
int scoreHour(HourForecast h) {
  var s = 100.0;
  final t = h.apparentC;
  if (t > 20) s -= (t - 20) * 3 + math.max(0, t - 28) * 4;
  if (t < 6) s -= (6 - t) * 3;
  s -= h.precipProb * 0.6;
  if (h.uv > 2) s -= (h.uv - 2) * 6;
  if (h.aqi != null && h.aqi! > 40) s -= (h.aqi! - 40) * 0.8;
  if (h.windKmh > 30) s -= (h.windKmh - 30) * 1.2;
  return s.clamp(0, 100).round();
}

String _hh(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:00';

/// Mejor hora dentro de las próximas 24 h (solo entre [fromHour] y [toHour]
/// para no recomendar la madrugada).
WeatherAdvice adviseBestHour(
  List<HourForecast> hours, {
  DateTime? now,
  int fromHour = 5,
  int toHour = 21,
}) {
  final ref = now ?? DateTime.now();
  final current = DateTime(ref.year, ref.month, ref.day, ref.hour);
  final upcoming = hours
      .where((h) => !h.time.isBefore(current) && h.time.difference(current).inHours < 24)
      .toList();
  if (upcoming.isEmpty) return const WeatherAdvice(summary: 'Sin pronóstico disponible');

  final nowH = upcoming.first;
  final nowScore = scoreHour(nowH);
  final daytime = upcoming.where((h) => h.time.hour >= fromHour && h.time.hour <= toHour).toList();
  final pool = daytime.isEmpty ? upcoming : daytime;
  HourForecast best = pool.first;
  var bestScore = scoreHour(best);
  for (final h in pool.skip(1)) {
    final sc = scoreHour(h);
    if (sc > bestScore) {
      best = h;
      bestScore = sc;
    }
  }

  final warnings = <String>[];
  if (nowH.uv >= 8) warnings.add('UV ${nowH.uv.toStringAsFixed(0)} (${uvLabel(nowH.uv).toLowerCase()}): gorra y bloqueador');
  if (nowH.apparentC >= 28) warnings.add('Sensación de ${nowH.apparentC.round()} °C: baja el ritmo y lleva agua');
  if (nowH.apparentC <= 5) warnings.add('Frío (${nowH.apparentC.round()} °C): abrígate al empezar');
  if (nowH.precipProb >= 60) warnings.add('${nowH.precipProb} % de probabilidad de lluvia');
  if ((nowH.aqi ?? 0) > 60) warnings.add('Aire ${aqiLabel(nowH.aqi).toLowerCase()}: mejor más tarde o en interior');

  String summary;
  if (nowScore >= 75 && nowScore >= bestScore - 10) {
    summary = '¡Buen momento para salir ahora! 🏃';
  } else if (identical(best, nowH)) {
    summary = 'Ahora es lo mejor de las próximas horas.';
  } else {
    final sameDay = best.time.day == current.day;
    summary = 'Mejor hora: ${sameDay ? 'hoy' : 'mañana'} a las ${_hh(best.time)} '
        '(${best.apparentC.round()} °C, UV ${best.uv.toStringAsFixed(0)}).';
  }

  return WeatherAdvice(
    best: best,
    bestScore: bestScore,
    now: nowH,
    nowScore: nowScore,
    warnings: warnings,
    summary: summary,
  );
}
