import 'package:latlong2/latlong.dart';

import 'package:app_pasos/providers/tracking_provider.dart';
import 'package:app_pasos/services/route_3d_export.dart';

/// Foto inmutable del recorrido para las vistas 3D del tracking en vivo.
/// `points` y `altitudes` salen del mismo filtro de `locations`, así que
/// quedan alineados índice a índice.
class LiveRouteSnapshot {
  final List<LatLng> points;
  final List<double?> altitudes;

  /// Hora de cada punto (alineada con [points]) para colorear por ritmo.
  final List<DateTime?> times;
  final double distanceKm;
  final Duration elapsed;
  final bool isLive;
  final String title;

  /// true en la pantalla del corredor (el pin dice "Tú").
  final bool isRunnerSelf;

  const LiveRouteSnapshot({
    required this.points,
    required this.altitudes,
    this.times = const [],
    required this.distanceKm,
    required this.elapsed,
    required this.isLive,
    required this.title,
    required this.isRunnerSelf,
  });

  /// Ritmo medio (min/km); 0 si aún no hay distancia.
  double get paceMinPerKm => distanceKm > 0.01 ? elapsed.inMilliseconds / 60000 / distanceKm : 0;

  /// Pantalla del corredor: tiempo del cronómetro propio.
  factory LiveRouteSnapshot.runner(TrackingProvider p, {String title = 'Tu carrera'}) {
    final (pts, alts) = pointsOf(p.locations);
    return LiveRouteSnapshot(
      points: pts,
      altitudes: alts,
      times: timesOf(p.locations),
      distanceKm: p.currentDistance,
      elapsed: p.elapsedTime,
      isLive: !p.trackingStopped,
      title: title,
      isRunnerSelf: true,
    );
  }

  /// Pantalla del espectador: tiempo = ahora − inicio (o fin − inicio si
  /// la carrera terminó).
  factory LiveRouteSnapshot.spectator(TrackingProvider p, {DateTime? now}) {
    final (pts, alts) = pointsOf(p.locations);
    final info = p.finishedSessionSummary ?? const {};
    final start = DateTime.tryParse(info['startedAt']?.toString() ?? '');
    final end = DateTime.tryParse(info['endedAt']?.toString() ?? '');
    final live = !p.trackingStopped;
    var elapsed = Duration.zero;
    if (start != null) {
      final until = live ? (now ?? DateTime.now()) : (end ?? now ?? DateTime.now());
      elapsed = until.difference(start);
      if (elapsed.isNegative) elapsed = Duration.zero;
    }
    final total = info['totalDistance'];
    final runnerName = info['runnerName'];
    return LiveRouteSnapshot(
      points: pts,
      altitudes: alts,
      times: timesOf(p.locations),
      distanceKm: !live && total is num ? total.toDouble() : p.currentDistance,
      elapsed: elapsed,
      isLive: live,
      title: runnerName != null ? 'Carrera de $runnerName' : (info['title']?.toString() ?? 'Carrera en vivo'),
      isRunnerSelf: false,
    );
  }

  /// Filtro único de `locations` → puntos + altitud del GPS (alineados).
  static (List<LatLng>, List<double?>) pointsOf(List<Map<String, dynamic>> locations) {
    final pts = <LatLng>[];
    final alts = <double?>[];
    for (final l in locations) {
      final lat = l['latitude'], lng = l['longitude'];
      if (lat is! num || lng is! num) continue;
      pts.add(LatLng(lat.toDouble(), lng.toDouble()));
      final a = l['altitude'];
      alts.add(a is num ? a.toDouble() : null);
    }
    return (pts, alts);
  }

  /// Mismo filtro que [pointsOf], pero con la hora (`timestamp`) de cada punto.
  static List<DateTime?> timesOf(List<Map<String, dynamic>> locations) => [
        for (final l in locations)
          if (l['latitude'] is num && l['longitude'] is num) _time(l['timestamp']),
      ];

  static DateTime? _time(dynamic v) {
    if (v is num) return DateTime.fromMillisecondsSinceEpoch(v.toInt());
    if (v is String) return DateTime.tryParse(v);
    if (v is DateTime) return v;
    return null;
  }

  String get nowLabel => isRunnerSelf ? 'Tú' : 'Ahora';

  Route3DStats get stats => Route3DStats(title: title, distanceKm: distanceKm, duration: elapsed);
}
