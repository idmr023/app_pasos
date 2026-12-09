import 'gpx.dart';

/// Resumen de un entreno a partir de un .gpx (Strava, Garmin, Coros, reloj…)
/// para la bitácora del plan: fecha local, km, duración y un id estable para
/// no subir dos veces el mismo archivo.
class GpxActivity {
  final String name;
  final double km;
  final String? date; // YYYY-MM-DD local; null si el GPX no trae horas
  final int? durationSec;
  final DateTime? start;
  final String externalId;

  const GpxActivity({required this.name, required this.km, this.date, this.durationSec, this.start, required this.externalId});

  double? get paceMinKm => durationSec != null && km >= 0.1 ? durationSec! / 60 / km : null;

  GpxActivity withDate(String d) =>
      GpxActivity(name: name, km: km, date: d, durationSec: durationSec, start: start, externalId: externalId);
}

// <time> dentro de cada punto (sin saltar al siguiente si uno no trae hora).
final _trkptTime = RegExp(r'<(trkpt|rtept)\b[^>]*>(?:(?!</\1>)[\s\S])*?<time>\s*([^<\s]+)\s*</time>', caseSensitive: false);

String localDateKeyFor(DateTime utc, int tzOffsetMin) {
  final d = utc.toUtc().add(Duration(minutes: tzOffsetMin));
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)}';
}

/// Lanza [GpxParseException] si el archivo no es un recorrido válido.
GpxActivity summarizeGpxActivity(String xml, {String fallbackName = 'Entreno GPX', required int tzOffsetMin}) {
  final route = parseGpx(xml, fallbackName: fallbackName);
  final km = route.cumulative.last / 1000;
  if (km < 0.1) throw GpxParseException('El recorrido es demasiado corto (menos de 100 m)');

  final times = <DateTime>[];
  for (final m in _trkptTime.allMatches(xml)) {
    final t = DateTime.tryParse(m.group(2)!);
    if (t != null) times.add(t.toUtc());
  }
  DateTime? start;
  int? durationSec;
  if (times.length >= 2) {
    times.sort();
    start = times.first;
    final secs = times.last.difference(start).inSeconds;
    if (secs > 0 && secs < 7 * 86400) durationSec = secs;
  } else if (times.length == 1) {
    start = times.first;
  }
  final first = route.points.first;
  final id = start != null
      ? 'gpx:${start.millisecondsSinceEpoch}'
      : 'gpx:${first.lat.toStringAsFixed(5)},${first.lng.toStringAsFixed(5)}:${km.toStringAsFixed(2)}';
  return GpxActivity(
    name: route.name,
    km: double.parse(km.toStringAsFixed(2)),
    date: start != null ? localDateKeyFor(start, tzOffsetMin) : null,
    durationSec: durationSec,
    start: start,
    externalId: id,
  );
}
